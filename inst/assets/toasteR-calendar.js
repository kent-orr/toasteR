/* toasteR — TOAST UI Calendar output binding for Shiny
 *
 * Renders a TOAST UI Calendar from the JSON payload produced by
 * renderCalendar(), forwards calendar events to Shiny inputs, and exposes
 * custom-message handlers (add/set/update/delete/view/navigate/date) that mutate
 * the calendar in place.
 *
 * The R data.frame is the source of truth: gestures such as a drag or a delete
 * are reported to Shiny but never applied here. The server decides what they
 * mean and pushes the result back through a proxy call.
 */
(function () {
  "use strict";

  // Registry of live calendars keyed by output id, so message handlers can find
  // the instance to mutate.
  var toasterCalendars = {};

  var JS_RE = /^<js>([\s\S]*)<\/js>$/;

  // How deep toPlain() will walk before giving up. Calendar event payloads are
  // shallow; anything deeper is a back-reference we do not want anyway.
  var MAX_DEPTH = 8;

  // Event payload fields that are DOM/browser objects rather than data.
  var SKIP_KEYS = { nativeEvent: true, gridSelectionElements: true };

  function hasOwn(obj, key) {
    return Object.prototype.hasOwnProperty.call(obj, key);
  }

  // Recursively revive `<js>...</js>` sentinel strings (produced by js()) into
  // live JavaScript values/functions.
  //
  // SECURITY: this evaluates its input, so it must only ever be applied to the
  // calendar *configuration* the app author wrote — never to event data, which
  // routinely carries user-supplied titles and locations. renderValue() applies
  // it to payload.options only; payload.events is left alone.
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

  // --- Date handling ---------------------------------------------------------

  // TOAST UI Calendar hands back TZDate wrappers rather than Date objects, and
  // JSON.stringify() renders those as `{}`. Convert both to a UTC ISO 8601
  // string, which R parses unambiguously.
  function toIso(value) {
    if (value === null || value === undefined) return null;
    var d = value;
    if (typeof value.toDate === "function") d = value.toDate();
    // Duck-typed rather than `instanceof Date`, which is false for a Date that
    // crossed a realm boundary (an iframe, or the test harness's vm context).
    if (!d || typeof d.toISOString !== "function" || typeof d.getTime !== "function") {
      return null;
    }
    if (isNaN(d.getTime())) return null;
    return d.toISOString();
  }

  function isDateLike(value) {
    if (!value || typeof value !== "object") return false;
    return (
      typeof value.toDate === "function" ||
      (typeof value.toISOString === "function" && typeof value.getTime === "function")
    );
  }

  // Build a plain, JSON-serializable value from a calendar event payload.
  // Payloads carry back-references (the calendar instance, DOM nodes) and
  // functions that cannot be serialized, so copy only safe properties.
  function toPlain(value, depth, seen) {
    depth = depth || 0;
    seen = seen || [];

    if (value === null || value === undefined) return null;
    if (typeof value === "function") return undefined;
    if (typeof value !== "object") return value;
    if (isDateLike(value)) return toIso(value);
    if (typeof value.nodeType === "number") return undefined; // DOM node
    if (depth >= MAX_DEPTH || seen.indexOf(value) !== -1) return undefined;

    seen = seen.concat([value]);

    if (Array.isArray(value)) {
      var arr = [];
      for (var i = 0; i < value.length; i++) {
        var item = toPlain(value[i], depth + 1, seen);
        arr.push(item === undefined ? null : item);
      }
      return arr;
    }

    var out = {};
    for (var k in value) {
      if (!hasOwn(value, k) || hasOwn(SKIP_KEYS, k)) continue;
      var v = toPlain(value[k], depth + 1, seen);
      if (v !== undefined) out[k] = v;
    }
    return out;
  }

  function serializeEvent(ev, action) {
    var out = toPlain(ev);
    // Every forwarded value must be an object carrying `action`; a handler that
    // is passed a primitive (or nothing) must not throw in strict mode.
    if (!out || typeof out !== "object" || Array.isArray(out)) {
      out = { value: out === undefined ? null : out };
    }
    out.action = action;
    return out;
  }

  // --- Calendar plumbing -----------------------------------------------------

  function getCalendarGlobal() {
    // The CDN's UMD build assigns `tui.Calendar`, even though the package is
    // named @toast-ui/calendar; some bundles expose `toastui.Calendar` instead.
    if (typeof tui !== "undefined" && tui && tui.Calendar) return tui.Calendar;
    if (typeof toastui !== "undefined" && toastui && toastui.Calendar) {
      return toastui.Calendar;
    }
    return null;
  }

  function callSafely(cal, method) {
    if (!cal || typeof cal[method] !== "function") return null;
    try {
      return cal[method]();
    } catch (e) {
      return null;
    }
  }

  // Report the visible range as `input$<id>_range` so the server can load only
  // the events currently on screen.
  function sendRange(id, cal) {
    if (typeof Shiny === "undefined") return;
    Shiny.setInputValue(
      id + "_range",
      {
        start: toIso(callSafely(cal, "getDateRangeStart")),
        end: toIso(callSafely(cal, "getDateRangeEnd")),
        view: callSafely(cal, "getViewName")
      },
      { priority: "event" }
    );
  }

  function renderCalendar(el, payload) {
    var CalendarCtor = getCalendarGlobal();
    if (!CalendarCtor) {
      console.error(
        "toasteR: TOAST UI Calendar (tui.Calendar) is not loaded. Check the CDN script."
      );
      return;
    }

    // Tear down any existing calendar on this element before re-creating.
    var existing = toasterCalendars[el.id];
    if (existing) {
      try {
        existing.destroy();
      } catch (e) {
        /* ignore */
      }
      delete toasterCalendars[el.id];
      el.innerHTML = "";
    }

    var options = payload.options || {};
    var config = {};
    for (var key in options) {
      if (hasOwn(options, key)) {
        config[key] = options[key];
      }
    }

    var cal = new CalendarCtor(el, config);
    toasterCalendars[el.id] = cal;

    if (payload.events && payload.events.length) {
      cal.createEvents(payload.events);
    }

    // Forward requested events to Shiny as `input[el.id]`.
    var listen = payload.listen;
    if (typeof listen === "string") listen = [listen];
    if (Array.isArray(listen)) {
      listen.forEach(function (name) {
        cal.on(name, function (ev) {
          if (typeof Shiny !== "undefined") {
            Shiny.setInputValue(el.id, serializeEvent(ev, name), {
              priority: "event"
            });
          }
        });
      });
    }

    sendRange(el.id, cal);
  }

  // --- Shiny output binding --------------------------------------------------
  if (typeof Shiny !== "undefined") {
    var binding = new Shiny.OutputBinding();

    binding.find = function (scope) {
      return scope.find(".toaster-calendar");
    };

    binding.renderValue = function (el, data) {
      // A NULL from the server means "no data yet" (e.g. the reactive is still
      // waiting on req()). Leave whatever is on screen alone.
      if (data === null || data === undefined) return;

      var payload = typeof data === "string" ? JSON.parse(data) : data;
      if (!payload || typeof payload !== "object") return;

      // Config only — never the event data. See reviveJs().
      payload.options = reviveJs(payload.options);
      renderCalendar(el, payload);
    };

    Shiny.outputBindings.register(binding, "toasteR.calendarOutput");

    // --- Custom-message handlers --------------------------------------------
    function withCalendar(msg, fn) {
      var cal = toasterCalendars[msg.id];
      if (!cal) {
        console.warn("toasteR: no calendar found for id '" + msg.id + "'");
        return;
      }
      fn(cal);
    }

    Shiny.addCustomMessageHandler("toaster-calendar-add-event", function (msg) {
      withCalendar(msg, function (cal) {
        cal.createEvents(msg.events || []);
      });
    });

    Shiny.addCustomMessageHandler("toaster-calendar-set-events", function (msg) {
      withCalendar(msg, function (cal) {
        cal.clear();
        cal.createEvents(msg.events || []);
      });
    });

    Shiny.addCustomMessageHandler("toaster-calendar-update-event", function (msg) {
      withCalendar(msg, function (cal) {
        cal.updateEvent(msg.eventId, msg.calendarId, msg.changes || {});
      });
    });

    Shiny.addCustomMessageHandler("toaster-calendar-delete-event", function (msg) {
      withCalendar(msg, function (cal) {
        cal.deleteEvent(msg.eventId, msg.calendarId);
      });
    });

    Shiny.addCustomMessageHandler("toaster-calendar-set-view", function (msg) {
      withCalendar(msg, function (cal) {
        cal.changeView(msg.view);
        sendRange(msg.id, cal);
      });
    });

    Shiny.addCustomMessageHandler("toaster-calendar-navigate", function (msg) {
      withCalendar(msg, function (cal) {
        if (msg.to === "prev") {
          cal.prev();
        } else if (msg.to === "today") {
          cal.today();
        } else {
          cal.next();
        }
        sendRange(msg.id, cal);
      });
    });

    Shiny.addCustomMessageHandler("toaster-calendar-set-date", function (msg) {
      withCalendar(msg, function (cal) {
        cal.setDate(msg.date);
        sendRange(msg.id, cal);
      });
    });

    // Drop the highlight left behind by a drag whose form was cancelled.
    // Guarded because the method arrived in TOAST UI Calendar 2.x and a pinned
    // older build should degrade rather than throw.
    Shiny.addCustomMessageHandler(
      "toaster-calendar-clear-selection",
      function (msg) {
        withCalendar(msg, function (cal) {
          if (typeof cal.clearGridSelections === "function") {
            cal.clearGridSelections();
          }
        });
      }
    );

    // --- datetime-local input binding ---------------------------------------
    //
    // Shiny's own text binding does not claim `input[type=datetime-local]`, so
    // calendarDateTimeInput() would otherwise report nothing.
    //
    // The value is passed through verbatim: "2026-08-05T09:00", a wall clock
    // with no zone attached. Converting here would mean reading the zone off
    // the viewer's machine, which makes one booking mean different things to
    // different people. R combines the wall clock with an explicit timezone
    // instead — see calendarForm()'s `tz`.
    if (typeof Shiny.InputBinding === "function") {
      var datetimeBinding = new Shiny.InputBinding();

      // Shiny hands input bindings a jQuery object in older versions and a
      // plain DOM node in newer ones (1.14 does the latter, while output
      // bindings still get jQuery). Calling the wrong one throws during
      // Shiny's startup scan, and because that scan is a promise chain the
      // rejection aborts initialisation for the *whole page* — no outputs
      // bind at all. Support both rather than pin a version.
      datetimeBinding.find = function (scope) {
        if (scope && typeof scope.find === "function") {
          return scope.find("input.toaster-datetime");
        }
        var root = scope && scope.querySelectorAll ? scope : document;
        return Array.prototype.slice.call(
          root.querySelectorAll("input.toaster-datetime")
        );
      };

      datetimeBinding.getValue = function (el) {
        return el.value === "" ? null : el.value;
      };

      datetimeBinding.setValue = function (el, value) {
        el.value = value === null || value === undefined ? "" : value;
      };

      datetimeBinding.subscribe = function (el, callback) {
        // Typing a date fires `input` per component; committing fires `change`.
        // The first is rate-limited, the second is not.
        el.toasterOnInput = function () {
          callback(true);
        };
        el.toasterOnChange = function () {
          callback(false);
        };
        el.addEventListener("input", el.toasterOnInput);
        el.addEventListener("change", el.toasterOnChange);
      };

      datetimeBinding.unsubscribe = function (el) {
        if (el.toasterOnInput) {
          el.removeEventListener("input", el.toasterOnInput);
          el.toasterOnInput = null;
        }
        if (el.toasterOnChange) {
          el.removeEventListener("change", el.toasterOnChange);
          el.toasterOnChange = null;
        }
      };

      datetimeBinding.getRatePolicy = function () {
        return { policy: "debounce", delay: 250 };
      };

      Shiny.inputBindings.register(
        datetimeBinding,
        "toasteR.calendarDateTimeInput"
      );
    }
  }
})();
