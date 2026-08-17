/* toasteR — TOAST UI Grid output binding for Shiny
 *
 * Renders a TOAST UI Grid from the JSON payload produced by renderGrid(),
 * forwards grid events to Shiny inputs, and exposes CRUD custom-message
 * handlers (add/remove/reset/setValue/getData) that mutate the grid in place.
 *
 * TOAST UI Grid fires no event of its own when a row is added or removed — its
 * event bus covers cells, selection and paging only. Every row mutation
 * therefore goes through the helpers in the "Row mutations" section below,
 * which perform the change and then report it to Shiny as a synthetic
 * `addRow`/`removeRow`/`resetData` event. That is what makes the CRUD cycle
 * observable from R: a delete looks the same to the server whether the user
 * asked for it in the browser or gridRemoveRow() did.
 */
(function () {
  "use strict";

  // Registry of live grids keyed by output id. Each entry holds the grid
  // instance plus the state the CRUD layer needs: which events this grid
  // forwards, and which row actions its users are allowed.
  var toasterGrids = {};

  var JS_RE = /^<js>([\s\S]*)<\/js>$/;

  // Events synthesized by toasteR rather than fired by TOAST UI Grid. Listed so
  // they are never handed to grid.on(), which would silently register a
  // listener for an event the grid never triggers.
  var TOASTER_EVENTS = { addRow: true, removeRow: true, resetData: true };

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

  // Send one event to Shiny as `input[<output id>]`, if this grid was asked to
  // forward that event. Gating here rather than at the call site means a
  // mutation still happens when nobody is listening; it just goes unreported.
  function emit(entry, action, fields) {
    if (!entry || !entry.events[action]) return;
    if (typeof Shiny === "undefined") return;

    var out = { action: action };
    for (var k in fields) {
      if (hasOwn(fields, k)) out[k] = fields[k];
    }
    Shiny.setInputValue(entry.id, out, { priority: "event" });
  }

  // --- Row mutations ---------------------------------------------------------

  // Bookkeeping TOAST UI Grid keeps on every row. getRow() hands these back
  // alongside the real columns (getData() strips them), so strip them too and a
  // forwarded row looks like the data.frame row it came from.
  var INTERNAL_ROW_PROPS = [
    "sortKey",
    "uniqueKey",
    "rowSpanMap",
    "_relationListItemMap",
    "_disabledPriority",
    "_attributes"
  ];

  function cleanRow(row) {
    if (!row || typeof row !== "object") return null;
    var out = {};
    for (var k in row) {
      if (!hasOwn(row, k)) continue;
      if (INTERNAL_ROW_PROPS.indexOf(k) !== -1) continue;
      var v = row[k];
      if (typeof v === "function") continue;
      try {
        JSON.stringify(v);
        out[k] = v;
      } catch (e) {
        /* not serializable — omit */
      }
    }
    return out;
  }

  // The set of rowKeys currently in the grid, used to work out which rows an
  // append produced.
  function rowKeyIndex(grid) {
    var seen = {};
    var n = grid.getRowCount();
    for (var i = 0; i < n; i++) {
      var row = grid.getRowAt(i);
      if (row) seen[row.rowKey] = true;
    }
    return seen;
  }

  // Add rows, then report each one with the rowKey the grid assigned. That key
  // is the whole point: it is generated in the browser, and before this event
  // existed the server had no way to learn it and so no way to address the row
  // it had just created.
  //
  // The new keys are found by diffing the grid's key set rather than by reading
  // back the insertion index, because appendRow() re-applies the current sort —
  // a row inserted "at 2" does not necessarily stay at 2. The diff is skipped
  // entirely when nothing is listening.
  function addRows(entry, rows, at, origin) {
    var grid = entry.grid;
    var watching = !!entry.events.addRow;
    var before = watching ? rowKeyIndex(grid) : null;

    rows.forEach(function (row, i) {
      // Preserve the requested order when inserting at a fixed position.
      grid.appendRow(row, at === null || at === undefined ? {} : { at: at + i });
    });

    if (!watching) return;

    var n = grid.getRowCount();
    for (var i = 0; i < n; i++) {
      var row = grid.getRowAt(i);
      if (!row || hasOwn(before, row.rowKey)) continue;
      emit(entry, "addRow", {
        rowKey: row.rowKey,
        index: i,
        row: cleanRow(row),
        origin: origin
      });
    }
  }

  // Remove rows, reporting each with the data it held. The snapshot has to be
  // taken first: once the row is gone there is nothing left to read, and the
  // server may never have had a copy of it.
  function removeRows(entry, keys, origin) {
    var grid = entry.grid;
    var watching = !!entry.events.removeRow;

    keys.forEach(function (rowKey) {
      var row = watching ? grid.getRow(rowKey) : null;
      var index = watching ? grid.getIndexOfRow(rowKey) : -1;

      grid.removeRow(rowKey);

      // A key that matched no row removed nothing, so report nothing.
      if (watching && row) {
        emit(entry, "removeRow", {
          rowKey: rowKey,
          index: index,
          row: cleanRow(row),
          origin: origin
        });
      }
    });
  }

  function resetRowData(entry, data, origin) {
    entry.grid.resetData(data);
    emit(entry, "resetData", {
      rowCount: entry.grid.getRowCount(),
      origin: origin
    });
  }

  // --- Row actions (user-driven CRUD) ----------------------------------------

  var DEFAULT_MENU_LABELS = {
    above: "Insert row above",
    below: "Insert row below",
    append: "Add row",
    remove: "Delete row",
    copy: "Copy",
    copyColumns: "Copy Columns",
    copyRows: "Copy Rows",
    export: "Export",
    txtExport: "Text Export",
    csvExport: "CSV Export",
    excelExport: "Excel Export"
  };

  function menuItem(name, label, action) {
    return { name: name, label: label, action: action };
  }

  // TOAST UI Grid builds a copy/export menu of its own, and supplying a
  // `contextMenu` replaces it wholesale — with no way to ask for those items
  // back, since the builder is private. Rebuild them here so toasteR's row menu
  // does not quietly cost the user Copy and Export. The `action` strings are
  // the grid's own; it dispatches them itself.
  function builtinMenuGroup(labels) {
    return [
      menuItem("copy", labels.copy, "copy"),
      menuItem("copyColumns", labels.copyColumns, "copyColumns"),
      menuItem("copyRows", labels.copyRows, "copyRows"),
      {
        name: "export",
        label: labels.export,
        subMenu: [
          menuItem("txtExport", labels.txtExport, "txtExport"),
          menuItem("csvExport", labels.csvExport, "csvExport"),
          menuItem("excelExport", labels.excelExport, "excelExport")
        ]
      }
    ];
  }

  function insertBlankRow(entry, rowKey, offset) {
    var at = entry.grid.getIndexOfRow(rowKey);
    addRows(entry, [{}], at < 0 ? null : at + offset, "user");
  }

  // Build TOAST UI Grid's contextMenu groups from the row actions this grid
  // allows, followed by the grid's own copy/export items. The menu is the only
  // route by which a *user*, rather than the server, can add or remove a row —
  // and it goes through the same helpers a proxy call does, so the change
  // reports itself either way. Only `origin` differs.
  function rowMenuGroups(entry, params) {
    var actions = entry.actions;
    if (!actions) return [];

    var labels = actions.labels || DEFAULT_MENU_LABELS;
    var rowKey = params ? params.rowKey : null;
    var onRow = rowKey !== null && rowKey !== undefined;
    var items = [];

    if (actions.create) {
      if (onRow) {
        items.push(
          menuItem("toasterInsertAbove", labels.above, function () {
            insertBlankRow(entry, rowKey, 0);
          })
        );
        items.push(
          menuItem("toasterInsertBelow", labels.below, function () {
            insertBlankRow(entry, rowKey, 1);
          })
        );
      } else {
        // Right-clicked somewhere with no row under it (an empty grid, the
        // dummy rows below the data): appending is the only sensible insert.
        items.push(
          menuItem("toasterAppend", labels.append, function () {
            addRows(entry, [{}], null, "user");
          })
        );
      }
    }

    if (actions.remove && onRow) {
      items.push(
        menuItem("toasterRemove", labels.remove, function () {
          removeRows(entry, [rowKey], "user");
        })
      );
    }

    var builtin = builtinMenuGroup(labels);
    return items.length ? [items, builtin] : [builtin];
  }

  function wantsRowMenu(actions, config) {
    return !!(
      actions &&
      actions.menu &&
      (actions.create || actions.remove) &&
      // An app author who supplied their own contextMenu wins: the grid shows
      // one menu, and theirs is the more specific instruction.
      !hasOwn(config, "contextMenu")
    );
  }

  // --- Rendering -------------------------------------------------------------

  function getGridGlobal() {
    if (typeof tui !== "undefined" && tui && tui.Grid) return tui.Grid;
    if (typeof Grid !== "undefined") return Grid; // eslint-disable-line no-undef
    return null;
  }

  function eventSet(events) {
    var set = {};
    if (typeof events === "string") events = [events];
    if (Array.isArray(events)) {
      events.forEach(function (name) {
        if (typeof name === "string") set[name] = true;
      });
    }
    return set;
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
        existing.grid.destroy();
      } catch (e) {
        /* ignore */
      }
      delete toasterGrids[el.id];
    }

    // Clear unconditionally, registry entry or not. A constructor that threw
    // after mounting — which is what tui.grid does when an external it expects
    // on the global is missing — leaves a half-built grid on the element and
    // nothing registered. Clearing only when an entry exists let that wreckage
    // survive, so the next render stacked a second grid beside it.
    el.innerHTML = "";

    var options = payload.options || {};
    var config = {};
    for (var key in options) {
      if (hasOwn(options, key)) {
        config[key] = options[key];
      }
    }
    config.el = el;
    normalizeEditors(config.columns);

    // The entry is built before the grid so the context menu can close over it;
    // `grid` is filled in below, before anything can click a menu item.
    var entry = {
      id: el.id,
      grid: null,
      events: eventSet(payload.events),
      actions: payload.actions || null
    };

    if (wantsRowMenu(entry.actions, config)) {
      config.contextMenu = function (params) {
        return rowMenuGroups(entry, params);
      };
    }

    // A build that fails is reported rather than swallowed: the alternative is
    // a page that looks merely empty while every proxy call quietly warns that
    // it cannot find the grid.
    try {
      entry.grid = new GridCtor(config);
    } catch (e) {
      el.innerHTML = "";
      console.error(
        "toasteR: failed to build the grid for '" + el.id + "'. " +
          "A paged grid needs tui.Pagination, and an Excel export needs XLSX; " +
          "both are externals of the Grid bundle rather than part of it.",
        e
      );
      return;
    }

    toasterGrids[el.id] = entry;

    // Forward the grid's own events. toasteR's synthetic ones are emitted by
    // the mutation helpers above, so registering them here would only attach a
    // listener to an event the grid never fires.
    for (var name in entry.events) {
      if (!hasOwn(entry.events, name) || hasOwn(TOASTER_EVENTS, name)) continue;
      (function (eventName) {
        entry.grid.on(eventName, function (ev) {
          if (typeof Shiny !== "undefined") {
            Shiny.setInputValue(el.id, serializeEvent(ev, eventName), {
              priority: "event"
            });
          }
        });
      })(name);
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
      var entry = toasterGrids[msg.id];
      if (!entry) {
        console.warn("toasteR: no grid found for id '" + msg.id + "'");
        return;
      }
      fn(entry);
    }

    Shiny.addCustomMessageHandler("toaster-grid-add-row", function (msg) {
      withGrid(msg, function (entry) {
        addRows(entry, msg.data || [], msg.at, "server");
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-remove-row", function (msg) {
      withGrid(msg, function (entry) {
        var keys = Array.isArray(msg.rowKey) ? msg.rowKey : [msg.rowKey];
        removeRows(entry, keys, "server");
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-reset-data", function (msg) {
      withGrid(msg, function (entry) {
        resetRowData(entry, msg.data || [], "server");
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-set-value", function (msg) {
      withGrid(msg, function (entry) {
        // No synthetic event here: TOAST UI Grid fires its own `afterChange`
        // for a programmatic setValue, with origin "cell". Emitting as well
        // would report one change twice.
        entry.grid.setValue(msg.rowKey, msg.columnName, msg.value);
      });
    });

    Shiny.addCustomMessageHandler("toaster-grid-get-data", function (msg) {
      withGrid(msg, function (entry) {
        Shiny.setInputValue(msg.id + "_data", entry.grid.getData(), {
          priority: "event"
        });
      });
    });
  }
})();
