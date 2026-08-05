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

    // Forward requested events to Shiny as `input[el.id]`.
    var events = payload.events;
    if (typeof events === "string") events = [events];
    if (Array.isArray(events)) {
      events.forEach(function (name) {
        grid.on(name, function (ev) {
          if (typeof Shiny !== "undefined") {
            Shiny.setInputValue(el.id, serializeEvent(ev, name), {
              priority: "event"
            });
          }
        });
      });
    }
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
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-remove-row", function (msg) {
      withGrid(msg, function (grid) {
        var keys = Array.isArray(msg.rowKey) ? msg.rowKey : [msg.rowKey];
        keys.forEach(function (rk) {
          grid.removeRow(rk);
        });
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-reset-data", function (msg) {
      withGrid(msg, function (grid) {
        grid.resetData(msg.data || []);
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-set-value", function (msg) {
      withGrid(msg, function (grid) {
        grid.setValue(msg.rowKey, msg.columnName, msg.value);
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-get-data", function (msg) {
      withGrid(msg, function (grid) {
        Shiny.setInputValue(msg.id + "_data", grid.getData(), {
          priority: "event"
        });
      });
    });
  }
})();
