/* toasteR — TOAST UI Grid output binding for Shiny
 *
 * Renders a TOAST UI Grid from the JSON payload produced by renderGrid(),
 * forwards grid events to Shiny inputs, and exposes CRUD custom-message
 * handlers (add/remove/reset/setValue/getData) that mutate the grid in place.
 */
(function () {
  "use strict";

  // Registry of live grids keyed by output id, so message handlers can find
  // the instance to mutate.
  var toasterGrids = {};

  // Per-grid metadata that is not part of the Grid config: the R column types
  // (used to coerce edited values back), the name of the user's key column, and
  // whether gridSync() asked for wholesale data pushes. Kept separate from
  // toasterGrids because gridSync() can enable syncing before the grid renders.
  var toasterMeta = {};

  function metaFor(id) {
    if (!toasterMeta[id]) {
      toasterMeta[id] = { types: {}, key: null, sync: false };
    }
    return toasterMeta[id];
  }

  var JS_RE = /^<js>([\s\S]*)<\/js>$/;

  function hasOwn(obj, key) {
    return Object.prototype.hasOwnProperty.call(obj, key);
  }

  // Recursively revive `<js>...</js>` sentinel strings (produced by js()) into
  // live JavaScript values/functions.
  //
  // SECURITY: this evaluates its input, so it must only ever be applied to the
  // grid *configuration* the app author wrote — never to row data. See
  // reviveConfig().
  function reviveJs(value) {
    if (typeof value === "string") {
      var m = value.match(JS_RE);
      if (m) {
        // eslint-disable-next-line no-eval
        return (0, eval)("(" + m[1] + ")");
      }
      return value;
    }
    if (Array.isArray(value)) {
      for (var i = 0; i < value.length; i++) {
        value[i] = reviveJs(value[i]);
      }
      return value;
    }
    if (value && typeof value === "object") {
      for (var k in value) {
        if (hasOwn(value, k)) {
          value[k] = reviveJs(value[k]);
        }
      }
      return value;
    }
    return value;
  }

  // Revive js() sentinels across the grid config while deliberately skipping
  // `data`. Cell values routinely carry untrusted content (form input, database
  // rows, uploaded files); evaluating a `<js>...</js>` string that arrived that
  // way would let whoever supplied the value run script in every viewer's
  // session.
  function reviveConfig(options) {
    if (!options || typeof options !== "object") return options;
    for (var key in options) {
      if (!hasOwn(options, key) || key === "data") continue;
      options[key] = reviveJs(options[key]);
    }
    return options;
  }

  // --- Custom cell editors ---------------------------------------------------

  // TOAST UI Grid ships five built-in editors (text, password, checkbox, radio,
  // select) plus datePicker. There is no built-in numeric editor, so toasteR
  // supplies one: `editor = "number"` in R is swapped for this class before the
  // grid is constructed.
  //
  // Returning a Number from getValue() also keeps numeric columns numeric after
  // an edit, instead of silently turning them into strings.
  function NumberEditor(props) {
    var el = document.createElement("input");
    el.type = "number";
    el.className = "toaster-number-editor";

    var opts =
      (props.columnInfo &&
        props.columnInfo.editor &&
        props.columnInfo.editor.options) ||
      {};
    ["min", "max", "step"].forEach(function (attr) {
      if (opts[attr] !== undefined && opts[attr] !== null) {
        el.setAttribute(attr, opts[attr]);
      }
    });

    el.value =
      props.value === null || props.value === undefined
        ? ""
        : String(props.value);

    // The grid sizes the editing layer; fill it so the input matches the cell.
    el.style.width = "100%";
    el.style.height = "100%";
    el.style.border = "none";
    el.style.padding = "0 5px";
    el.style.boxSizing = "border-box";

    this.el = el;
  }

  NumberEditor.prototype.getElement = function () {
    return this.el;
  };

  NumberEditor.prototype.getValue = function () {
    var raw = this.el.value;
    if (raw === "" || raw === null || raw === undefined) return null;
    var n = Number(raw);
    return isNaN(n) ? raw : n;
  };

  NumberEditor.prototype.mounted = function () {
    this.el.select();
  };

  // Editor names implemented by toasteR rather than by TOAST UI Grid itself.
  var CUSTOM_EDITORS = { number: NumberEditor };

  // Swap toasteR editor names for their implementing classes. Accepts both
  // `editor: "number"` and `editor: {type: "number", options: {...}}`.
  function normalizeEditors(columns) {
    if (!Array.isArray(columns)) return;
    columns.forEach(function (col) {
      if (!col || typeof col !== "object") return;
      var editor = col.editor;
      if (typeof editor === "string") {
        if (hasOwn(CUSTOM_EDITORS, editor)) {
          col.editor = { type: CUSTOM_EDITORS[editor] };
        }
      } else if (
        editor &&
        typeof editor === "object" &&
        typeof editor.type === "string" &&
        hasOwn(CUSTOM_EDITORS, editor.type)
      ) {
        editor.type = CUSTOM_EDITORS[editor.type];
      }
    });
  }

  // --- Type round-tripping ---------------------------------------------------

  // Every editor except toasteR's own numeric one hands back a string. R sees
  // that as a character value, so a numeric column silently turns into text the
  // first time somebody edits it. renderGrid() ships the column types along
  // with the data; here they are used to put the value back into the shape R
  // expects before it crosses the wire.
  //
  // Date/POSIXct/factor stay as strings: they have no JSON representation, and
  // grid_to_df()/gridSync() rebuild them on the R side using the same types.
  function coerceValue(value, info) {
    if (!info || value === undefined) return value;
    if (value === null) return null;

    if (info.type === "double" || info.type === "integer") {
      if (value === "") return null;
      var n = Number(value);
      return isNaN(n) ? value : n;
    }

    if (info.type === "logical") {
      if (typeof value === "boolean") return value;
      if (value === "") return null;
      if (typeof value === "number") return value !== 0;
      var s = String(value).toLowerCase();
      if (s === "true" || s === "t" || s === "yes" || s === "1") return true;
      if (s === "false" || s === "f" || s === "no" || s === "0") return false;
      return value;
    }

    return value;
  }

  // Grid rows carry TOAST UI Grid's own bookkeeping alongside the user's
  // fields. rowKey is genuinely useful in R, the rest is noise.
  var INTERNAL_FIELDS = { sortKey: true, uniqueKey: true, rowSpanMap: true };

  function sanitizeRows(rows, types) {
    if (!Array.isArray(rows)) return [];
    return rows.map(function (row) {
      var out = {};
      if (!row || typeof row !== "object") return out;
      for (var k in row) {
        if (!hasOwn(row, k)) continue;
        if (INTERNAL_FIELDS[k] || k.charAt(0) === "_") continue;
        if (typeof row[k] === "function") continue;
        out[k] = coerceValue(row[k], types[k]);
      }
      return out;
    });
  }

  // Read a row's user-supplied key. The grid is the only thing that knows which
  // row a rowKey refers to after sorting, adding and removing.
  function keyOf(grid, rowKey, keyColumn) {
    if (!keyColumn || rowKey === undefined || rowKey === null) return undefined;
    try {
      var row = grid.getRow(rowKey);
      return row ? row[keyColumn] : undefined;
    } catch (e) {
      return undefined;
    }
  }

  function asArray(x) {
    if (x === null || x === undefined) return [];
    return Array.isArray(x) ? x : [x];
  }

  // The other direction: turn the user's own row identifiers back into the
  // rowKeys the Grid API speaks. Without this, `key` would be a one-way street —
  // R could see which row changed but could not address it.
  function resolveRowKeys(grid, msg, meta) {
    if (msg.key === null || msg.key === undefined) return asArray(msg.rowKey);

    if (!meta.key) {
      console.warn(
        "toasteR: `key` was supplied but this grid was not rendered with " +
          "renderGrid(key = ...); ignoring."
      );
      return [];
    }

    var rows = grid.getData() || [];
    return asArray(msg.key)
      .map(function (wanted) {
        for (var i = 0; i < rows.length; i++) {
          if (String(rows[i][meta.key]) === String(wanted)) return rows[i].rowKey;
        }
        console.warn("toasteR: no row with key '" + wanted + "'");
        return undefined;
      })
      .filter(function (rk) {
        return rk !== undefined && rk !== null;
      });
  }

  // Reduce every kind of change event to one shape: a list of
  // {rowKey, columnName, value, prevValue, key} entries.
  //
  // `afterChange` reports a `changes` array (one entry per cell, so a clipboard
  // paste arrives whole); `editingFinish` and friends describe a single cell in
  // their top-level fields. Normalizing here means R code can always iterate
  // `ev$changes` regardless of which event it subscribed to.
  function normalizeChanges(ev, grid, meta) {
    if (!ev || typeof ev !== "object") return [];

    var raw;
    if (Array.isArray(ev.changes)) {
      raw = ev.changes;
    } else if (ev.columnName !== undefined && ev.rowKey !== undefined) {
      raw = [ev];
    } else {
      return [];
    }

    return raw.map(function (c) {
      var info = meta.types[c.columnName];
      var out = {
        rowKey: c.rowKey,
        columnName: c.columnName,
        value: coerceValue(c.value, info)
      };
      if (c.prevValue !== undefined) {
        out.prevValue = coerceValue(c.prevValue, info);
      }
      var k = keyOf(grid, c.rowKey, meta.key);
      if (k !== undefined) out.key = k;
      return out;
    });
  }

  // --- Event forwarding ------------------------------------------------------

  // Build a plain, JSON-serializable object from a TOAST UI Grid event. Grid
  // events carry back-references (the grid instance, the native DOM event) and
  // functions that cannot be serialized, so copy only safe properties.
  function serializeEvent(ev, action) {
    var out = { action: action };
    if (!ev || typeof ev !== "object") return out;
    for (var k in ev) {
      if (!hasOwn(ev, k)) continue;
      if (k === "instance" || k === "nativeEvent") continue;
      var v = ev[k];
      if (typeof v === "function") continue;
      try {
        JSON.stringify(v); // skip anything with circular refs / DOM nodes
        out[k] = v;
      } catch (e) {
        /* not serializable — omit */
      }
    }
    return out;
  }

  function getGridGlobal() {
    if (typeof tui !== "undefined" && tui && tui.Grid) return tui.Grid;
    if (typeof Grid !== "undefined") return Grid; // eslint-disable-line no-undef
    return null;
  }

  function renderGrid(el, payload) {
    var GridCtor = getGridGlobal();
    if (!GridCtor) {
      console.error(
        "toasteR: TOAST UI Grid (tui.Grid) is not loaded. Check the CDN script."
      );
      return;
    }

    if (payload.theme) {
      try {
        GridCtor.applyTheme(payload.theme);
      } catch (e) {
        console.warn(
          "toasteR: failed to apply theme '" + payload.theme + "'",
          e
        );
      }
    }

    // Tear down any existing grid on this element before re-creating.
    var existing = toasterGrids[el.id];
    if (existing) {
      try {
        existing.destroy();
      } catch (e) {
        /* ignore */
      }
      delete toasterGrids[el.id];
      el.innerHTML = "";
    }

    var options = payload.options || {};
    var config = {};
    for (var key in options) {
      if (hasOwn(options, key)) {
        config[key] = options[key];
      }
    }
    config.el = el;
    normalizeEditors(config.columns);

    var grid = new GridCtor(config);
    toasterGrids[el.id] = grid;

    // Metadata travels beside the config, never into the Grid constructor.
    // `sync` is deliberately preserved: gridSync() enables it once, at server
    // start-up, and a later re-render must not switch it back off.
    var meta = metaFor(el.id);
    meta.types = payload.types || {};
    meta.key = payload.key || null;

    // Forward requested events to Shiny as `input[el.id]`, and also as
    // `input[el.id + "_" + eventName]` so an observer can watch one event
    // without filtering on `action`.
    var events = payload.events;
    if (typeof events === "string") events = [events];
    if (Array.isArray(events)) {
      events.forEach(function (name) {
        grid.on(name, function (ev) {
          if (typeof Shiny === "undefined") return;

          var out = serializeEvent(ev, name);
          var changes = normalizeChanges(ev, grid, meta);

          if (changes.length) {
            out.changes = changes;
            // Flatten single-cell edits onto the event itself, so
            // input$grid$value / $rowKey / $columnName read the same way for
            // afterChange as they always have for editingFinish.
            if (changes.length === 1) {
              var c = changes[0];
              out.rowKey = c.rowKey;
              out.columnName = c.columnName;
              out.value = c.value;
              if (c.prevValue !== undefined) out.prevValue = c.prevValue;
              if (c.key !== undefined) out.key = c.key;
            }
          } else if (out.rowKey !== undefined) {
            // Non-edit events (click, check, ...) still get a key so the row
            // can be identified in R.
            var k = keyOf(grid, out.rowKey, meta.key);
            if (k !== undefined) out.key = k;
          }

          Shiny.setInputValue(el.id, out, { priority: "event" });
          Shiny.setInputValue(el.id + "_" + name, out, { priority: "event" });
        });
      });
    }
  }

  // Send the grid's full contents to `input[id + "_sync"]`, which gridSync()
  // watches. Only proxy calls that change which rows exist trigger this — a
  // per-cell edit is described by its event and needs no resend.
  function pushSync(id) {
    var meta = toasterMeta[id];
    var grid = toasterGrids[id];
    if (!meta || !meta.sync || !grid || typeof Shiny === "undefined") return;
    Shiny.setInputValue(id + "_sync", sanitizeRows(grid.getData(), meta.types), {
      priority: "event"
    });
  }

  // --- Shiny output binding --------------------------------------------------
  if (typeof Shiny !== "undefined") {
    var binding = new Shiny.OutputBinding();

    binding.find = function (scope) {
      return scope.find(".toaster-grid");
    };

    binding.renderValue = function (el, data) {
      // A NULL from the server means "no data yet" (e.g. the reactive is still
      // waiting on req()). Leave whatever is on screen alone rather than
      // tearing the grid down.
      if (data === null || data === undefined) return;

      // `data` is the JSON string returned by renderGrid() on the server.
      var payload = typeof data === "string" ? JSON.parse(data) : data;
      if (!payload || typeof payload !== "object") return;

      reviveConfig(payload.options);
      renderGrid(el, payload);
    };

    Shiny.outputBindings.register(binding, "toasteR.gridOutput");

    // --- CRUD custom-message handlers ---------------------------------------
    function withGrid(msg, fn) {
      var grid = toasterGrids[msg.id];
      if (!grid) {
        console.warn("toasteR: no grid found for id '" + msg.id + "'");
        return;
      }
      fn(grid);
    }

    Shiny.addCustomMessageHandler("toaster-grid-add-row", function (msg) {
      withGrid(msg, function (grid) {
        var opts = msg.at === null || msg.at === undefined ? {} : { at: msg.at };
        var rows = msg.data || [];
        rows.forEach(function (row, i) {
          // Preserve requested order when inserting at a fixed position.
          var o = opts.at === undefined ? opts : { at: opts.at + i };
          grid.appendRow(row, o);
        });
        pushSync(msg.id);
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-remove-row", function (msg) {
      withGrid(msg, function (grid) {
        resolveRowKeys(grid, msg, metaFor(msg.id)).forEach(function (rk) {
          grid.removeRow(rk);
        });
        pushSync(msg.id);
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-reset-data", function (msg) {
      withGrid(msg, function (grid) {
        grid.resetData(msg.data || []);
        pushSync(msg.id);
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-set-value", function (msg) {
      withGrid(msg, function (grid) {
        resolveRowKeys(grid, msg, metaFor(msg.id)).forEach(function (rk) {
          grid.setValue(rk, msg.columnName, msg.value);
        });
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-get-data", function (msg) {
      withGrid(msg, function (grid) {
        var meta = metaFor(msg.id);
        Shiny.setInputValue(
          msg.id + "_data",
          sanitizeRows(grid.getData(), meta.types),
          { priority: "event" }
        );
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-validate", function (msg) {
      withGrid(msg, function (grid) {
        var result;
        try {
          result = grid.validate();
        } catch (e) {
          console.warn("toasteR: validate() failed", e);
          result = [];
        }
        Shiny.setInputValue(msg.id + "_validation", result || [], {
          priority: "event"
        });
      });
    });

    // gridSync() turns on wholesale data pushes for one grid. It arrives at
    // server start-up, before the grid exists, so it writes to the metadata
    // registry rather than going through withGrid().
    Shiny.addCustomMessageHandler("toaster-grid-sync", function (msg) {
      metaFor(msg.id).sync = msg.enable !== false;
    });
  }
})();
