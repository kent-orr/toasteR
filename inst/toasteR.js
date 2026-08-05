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

  // Recursively revive `<js>...</js>` sentinel strings (produced by js()) into
  // live JavaScript values/functions.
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
        if (Object.prototype.hasOwnProperty.call(value, k)) {
          value[k] = reviveJs(value[k]);
        }
      }
      return value;
    }
    return value;
  }

  // Build a plain, JSON-serializable object from a TOAST UI Grid event. Grid
  // events carry back-references (the grid instance, the native DOM event) and
  // functions that cannot be serialized, so copy only safe properties.
  function serializeEvent(ev, action) {
    var out = { action: action };
    if (!ev || typeof ev !== "object") return out;
    for (var k in ev) {
      if (!Object.prototype.hasOwnProperty.call(ev, k)) continue;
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
        console.warn("toasteR: failed to apply theme '" + payload.theme + "'", e);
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
      if (Object.prototype.hasOwnProperty.call(options, key)) {
        config[key] = options[key];
      }
    }
    config.el = el;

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
      // `data` is the JSON string returned by renderGrid() on the server.
      var payload = typeof data === "string" ? JSON.parse(data) : data;
      reviveJs(payload);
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
