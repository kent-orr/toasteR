/* Harness for inst/assets/toasteR-calendar.js.
 *
 * The binding is loaded into a fresh V8 realm with stand-ins for Shiny, the DOM,
 * and toastui.Calendar, so the config the calendar would actually be constructed
 * with can be inspected. Run directly (`node tests/js/test-calendar-binding.js`)
 * or via tests/testthat/test-calendar-js-binding.R, which passes the installed
 * asset path.
 *
 * Exits non-zero on the first failed assertion.
 */
"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const assetPath =
  process.argv[2] ||
  path.join(__dirname, "..", "..", "inst", "assets", "toasteR-calendar.js");
const source = fs.readFileSync(assetPath, "utf8");

// --- Test doubles ----------------------------------------------------------

function fakeElement(tag) {
  return {
    tagName: tag,
    style: {},
    innerHTML: ""
  };
}

// An <input> that records its listeners, so subscribe/unsubscribe can be
// checked without a DOM.
function fakeInput(value) {
  const listeners = {};
  return {
    tagName: "INPUT",
    value: value === undefined ? "" : value,
    listeners,
    addEventListener(name, fn) {
      (listeners[name] = listeners[name] || []).push(fn);
    },
    removeEventListener(name, fn) {
      listeners[name] = (listeners[name] || []).filter((f) => f !== fn);
    },
    fire(name) {
      (listeners[name] || []).forEach((fn) => fn());
    },
    listenerCount() {
      return Object.keys(listeners).reduce(
        (n, k) => n + listeners[k].length,
        0
      );
    }
  };
}

// TOAST UI Calendar hands back TZDate wrappers, not Date objects.
function TZDate(iso) {
  this.iso = iso;
}
TZDate.prototype.toDate = function () {
  return new Date(this.iso);
};

// Builds a fresh sandbox (and therefore a fresh calendar registry) per scenario.
// `globalName` selects which global the Calendar constructor hangs off: the CDN
// UMD build uses `tui`, other bundles use `toastui`.
function loadBinding(globalName) {
  const state = {
    calendars: [],
    inputs: [],
    handlers: {},
    binding: null,
    inputBindings: {},
    warnings: []
  };

  function FakeCalendar(container, config) {
    this.container = container;
    this.config = config;
    this.handlers = {};
    this.calls = [];
    this.rangeStart = new TZDate("2026-08-01T00:00:00Z");
    this.rangeEnd = new TZDate("2026-08-31T23:59:59Z");
    this.view = config && config.defaultView ? config.defaultView : "month";
    state.calendars.push(this);
  }
  FakeCalendar.prototype.on = function (name, fn) {
    this.handlers[name] = fn;
  };
  FakeCalendar.prototype.destroy = function () {
    this.destroyed = true;
  };
  [
    "createEvents",
    "clear",
    "updateEvent",
    "deleteEvent",
    "next",
    "prev",
    "today",
    "setDate",
    "clearGridSelections"
  ].forEach((m) => {
    FakeCalendar.prototype[m] = function () {
      this.calls.push([m, ...Array.prototype.slice.call(arguments)]);
    };
  });
  FakeCalendar.prototype.changeView = function (name) {
    this.calls.push(["changeView", name]);
    this.view = name;
  };
  FakeCalendar.prototype.getViewName = function () {
    return this.view;
  };
  FakeCalendar.prototype.getDateRangeStart = function () {
    return this.rangeStart;
  };
  FakeCalendar.prototype.getDateRangeEnd = function () {
    return this.rangeEnd;
  };

  const sandbox = {
    console: {
      warn: (...a) => state.warnings.push(a.join(" ")),
      error: (...a) => state.warnings.push(a.join(" "))
    },
    document: { createElement: fakeElement },
    Shiny: {
      OutputBinding: function () {},
      InputBinding: function () {},
      outputBindings: {
        register(binding) {
          state.binding = binding;
        }
      },
      inputBindings: {
        register(binding, name) {
          state.inputBindings[name] = binding;
        }
      },
      addCustomMessageHandler(name, fn) {
        state.handlers[name] = fn;
      },
      setInputValue(name, value, opts) {
        state.inputs.push({ name, value, opts });
      }
    }
  };

  sandbox[globalName || "tui"] = { Calendar: FakeCalendar };

  vm.createContext(sandbox);
  vm.runInContext(source, sandbox, { filename: assetPath });
  state.sandbox = sandbox;
  return state;
}

// Payloads are handed over as JSON strings, exactly as Shiny delivers them.
function render(state, payload, id) {
  const el = fakeElement("div");
  el.id = id || "cal";
  state.binding.renderValue(el, JSON.stringify(payload));
  return state.calendars[state.calendars.length - 1];
}

function basicPayload(extra) {
  return Object.assign(
    {
      options: { defaultView: "month", usageStatistics: false },
      events: [
        {
          id: "a",
          calendarId: "1",
          title: "Kickoff",
          start: "2026-08-05T09:00:00+00:00",
          end: "2026-08-05T10:00:00+00:00"
        }
      ],
      listen: null
    },
    extra || {}
  );
}

// Objects built inside the vm realm carry that realm's prototypes, which
// assert/strict treats as unequal. Round-trip through JSON to compare by value.
function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

function inputNamed(state, name) {
  const hits = state.inputs.filter((i) => i.name === name);
  return hits[hits.length - 1];
}

const tests = [];
function test(name, fn) {
  tests.push([name, fn]);
}

// --- Tests -----------------------------------------------------------------

test("the calendar is constructed on the element with the payload options", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload());

  assert.equal(cal.container.id, "cal");
  assert.equal(cal.config.defaultView, "month");
  assert.equal(cal.config.usageStatistics, false);
  assert.ok(
    !("events" in cal.config),
    "events are drawn with createEvents(), not passed to the constructor"
  );
});

test("a bundle exposing toastui.Calendar is found too", () => {
  const state = loadBinding("toastui");
  const cal = render(state, basicPayload());
  assert.equal(cal.container.id, "cal");
});

test("events are drawn with createEvents()", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload());

  assert.deepEqual(plain(cal.calls[0][0]), "createEvents");
  assert.equal(cal.calls[0][1].length, 1);
  assert.equal(cal.calls[0][1][0].title, "Kickoff");
});

test("an empty event set does not call createEvents()", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ events: [] }));
  assert.equal(cal.calls.length, 0);
});

test("js() sentinels in the options are revived into functions", () => {
  const state = loadBinding();
  const cal = render(
    state,
    basicPayload({
      options: {
        defaultView: "week",
        template: { time: "<js>(e) => e.title.toUpperCase()</js>" }
      }
    })
  );

  const tmpl = cal.config.template.time;
  assert.equal(typeof tmpl, "function", "template should be revived");
  assert.equal(tmpl({ title: "hi" }), "HI");
});

test("js() sentinels in EVENT data are never evaluated", () => {
  // Titles and locations routinely carry user-supplied content. Evaluating one
  // would let whoever supplied it run script in every viewer's session.
  const state = loadBinding();
  const cal = render(
    state,
    basicPayload({
      events: [
        {
          id: "a",
          calendarId: "1",
          title: "<js>globalThis.__pwned = true</js>",
          start: "2026-08-05T09:00:00+00:00"
        }
      ]
    })
  );

  assert.equal(
    state.sandbox.__pwned,
    undefined,
    "event data must not be evaluated as JavaScript"
  );
  assert.equal(
    cal.calls[0][1][0].title,
    "<js>globalThis.__pwned = true</js>",
    "the value should survive as an ordinary string"
  );
});

test("the visible range is reported after the first render", () => {
  const state = loadBinding();
  render(state, basicPayload());

  const range = inputNamed(state, "cal_range");
  assert.ok(range, "cal_range should be set");
  assert.equal(range.opts.priority, "event");
  assert.deepEqual(plain(range.value), {
    start: "2026-08-01T00:00:00.000Z",
    end: "2026-08-31T23:59:59.000Z",
    view: "month"
  });
});

test("listened-for events are forwarded to Shiny with event priority", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ listen: ["selectDateTime"] }));

  cal.handlers.selectDateTime({
    start: new TZDate("2026-08-05T09:00:00Z"),
    end: new TZDate("2026-08-05T10:00:00Z"),
    isAllday: false,
    nativeEvent: { target: {} }, // browser object; must be dropped
    gridSelectionElements: [{}]
  });

  const sent = inputNamed(state, "cal");
  assert.equal(sent.opts.priority, "event");
  assert.deepEqual(plain(sent.value), {
    start: "2026-08-05T09:00:00.000Z",
    end: "2026-08-05T10:00:00.000Z",
    isAllday: false,
    action: "selectDateTime"
  });
});

test("a nested event object keeps its id and calendarId", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ listen: ["beforeUpdateEvent"] }));

  cal.handlers.beforeUpdateEvent({
    event: { id: "a", calendarId: "work", title: "Kickoff" },
    changes: { start: new TZDate("2026-08-05T11:00:00Z") }
  });

  assert.deepEqual(plain(inputNamed(state, "cal").value), {
    event: { id: "a", calendarId: "work", title: "Kickoff" },
    changes: { start: "2026-08-05T11:00:00.000Z" },
    action: "beforeUpdateEvent"
  });
});

test("circular references in an event payload do not hang the browser", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ listen: ["clickEvent"] }));

  const payload = { event: { id: "a" } };
  payload.event.self = payload; // back-reference, as the real API supplies

  cal.handlers.clickEvent(payload);

  assert.deepEqual(plain(inputNamed(state, "cal").value), {
    event: { id: "a" },
    action: "clickEvent"
  });
});

test("a drag is reported but NOT applied — R stays the source of truth", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ listen: ["beforeUpdateEvent"] }));
  const before = cal.calls.length;

  cal.handlers.beforeUpdateEvent({
    event: { id: "a", calendarId: "1" },
    changes: { start: new TZDate("2026-08-05T11:00:00Z") }
  });

  assert.equal(cal.calls.length, before, "the binding must not call updateEvent");
});

test("a NULL value leaves any existing calendar in place", () => {
  const state = loadBinding();
  const el = fakeElement("div");
  el.id = "cal";
  state.binding.renderValue(el, JSON.stringify(basicPayload()));
  assert.equal(state.calendars.length, 1);

  state.binding.renderValue(el, null);
  state.binding.renderValue(el, undefined);

  assert.equal(state.calendars.length, 1, "nothing should be rebuilt");
  assert.ok(!state.calendars[0].destroyed, "the existing calendar should survive");
});

test("re-rendering destroys the previous calendar instance", () => {
  const state = loadBinding();
  render(state, basicPayload());
  render(state, basicPayload());

  assert.equal(state.calendars.length, 2);
  assert.ok(state.calendars[0].destroyed, "the stale calendar should be torn down");
});

test("add/update/delete handlers reach the right calendar", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ events: [] }));

  state.handlers["toaster-calendar-add-event"]({
    id: "cal",
    events: [{ id: "b", calendarId: "1", title: "Added" }]
  });
  state.handlers["toaster-calendar-update-event"]({
    id: "cal",
    eventId: "b",
    calendarId: "1",
    changes: { title: "Renamed" }
  });
  state.handlers["toaster-calendar-delete-event"]({
    id: "cal",
    eventId: "b",
    calendarId: "1"
  });

  assert.deepEqual(
    cal.calls.map((c) => c[0]),
    ["createEvents", "updateEvent", "deleteEvent"]
  );
  assert.deepEqual(plain(cal.calls[1]), [
    "updateEvent",
    "b",
    "1",
    { title: "Renamed" }
  ]);
  assert.deepEqual(plain(cal.calls[2]), ["deleteEvent", "b", "1"]);
});

test("set-events clears before drawing the replacement set", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ events: [] }));

  state.handlers["toaster-calendar-set-events"]({
    id: "cal",
    events: [{ id: "b", calendarId: "1", title: "Only" }]
  });

  assert.deepEqual(
    cal.calls.map((c) => c[0]),
    ["clear", "createEvents"]
  );
});

test("navigation maps to next/prev/today and re-reports the range", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ events: [] }));

  state.handlers["toaster-calendar-navigate"]({ id: "cal", to: "next" });
  state.handlers["toaster-calendar-navigate"]({ id: "cal", to: "prev" });
  state.handlers["toaster-calendar-navigate"]({ id: "cal", to: "today" });

  assert.deepEqual(
    cal.calls.map((c) => c[0]),
    ["next", "prev", "today"]
  );
  assert.equal(
    state.inputs.filter((i) => i.name === "cal_range").length,
    4,
    "one range report per render and per navigation"
  );
});

test("changing the view is applied and re-reported", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ events: [] }));

  state.handlers["toaster-calendar-set-view"]({ id: "cal", view: "week" });

  assert.deepEqual(plain(cal.calls[0]), ["changeView", "week"]);
  assert.equal(inputNamed(state, "cal_range").value.view, "week");
});

test("setting a date jumps the calendar", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ events: [] }));

  state.handlers["toaster-calendar-set-date"]({ id: "cal", date: "2026-12-01" });

  assert.deepEqual(plain(cal.calls[0]), ["setDate", "2026-12-01"]);
});

test("messages for an unknown calendar warn instead of throwing", () => {
  const state = loadBinding();
  state.handlers["toaster-calendar-add-event"]({ id: "nope", events: [] });
  assert.ok(
    state.warnings.some((w) => w.includes("no calendar found")),
    "should warn about the missing calendar"
  );
});

// --- Clearing a grid selection ---------------------------------------------

test("clearing the selection drops a cancelled drag's highlight", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ events: [] }));

  state.handlers["toaster-calendar-clear-selection"]({ id: "cal" });

  assert.deepEqual(
    cal.calls.map((c) => c[0]),
    ["clearGridSelections"]
  );
});

test("clearing the selection is a no-op on a build without the method", () => {
  const state = loadBinding();
  const cal = render(state, basicPayload({ events: [] }));
  cal.clearGridSelections = undefined;

  assert.doesNotThrow(() =>
    state.handlers["toaster-calendar-clear-selection"]({ id: "cal" })
  );
});

// --- datetime-local input binding -------------------------------------------

function datetimeBinding(state) {
  const binding = state.inputBindings["toasteR.calendarDateTimeInput"];
  assert.ok(binding, "the datetime input binding should be registered");
  return binding;
}

test("the datetime binding claims only its own inputs (jQuery scope)", () => {
  const state = loadBinding();
  const binding = datetimeBinding(state);

  let selector = null;
  binding.find({
    find(sel) {
      selector = sel;
      return [];
    }
  });

  assert.equal(selector, "input.toaster-datetime");
});

test("the datetime binding accepts a plain DOM scope", () => {
  // Shiny 1.14 hands input bindings a DOM node, not a jQuery object. Calling
  // scope.find() on it throws inside Shiny's startup scan, and because that
  // scan is a promise chain the rejection aborts initialisation for the whole
  // page — every output on it silently stays blank.
  const state = loadBinding();
  const binding = datetimeBinding(state);
  const el = fakeInput("2026-08-05T09:00");

  let selector = null;
  const found = binding.find({
    querySelectorAll(sel) {
      selector = sel;
      return [el];
    }
  });

  assert.equal(selector, "input.toaster-datetime");
  // Compared by identity: the array is built inside the vm realm, so its
  // prototype differs from the test realm's and deepEqual would object.
  assert.equal(found.length, 1);
  assert.equal(found[0], el);
});

test("a DOM scope with no matching inputs yields an empty, iterable result", () => {
  const state = loadBinding();
  const binding = datetimeBinding(state);

  const found = binding.find({ querySelectorAll: () => [] });

  assert.equal(found.length, 0);
  assert.equal(typeof found.forEach, "function");
});

test("the datetime value is reported verbatim, with no timezone applied", () => {
  // The zone is decided in R. Converting here would read it off the viewer's
  // machine and make one booking mean different things to different people.
  const state = loadBinding();
  const binding = datetimeBinding(state);

  assert.equal(binding.getValue(fakeInput("2026-08-05T09:00")), "2026-08-05T09:00");
});

test("an empty datetime input reports null rather than an empty string", () => {
  const state = loadBinding();
  const binding = datetimeBinding(state);

  assert.equal(binding.getValue(fakeInput("")), null);
});

test("setValue writes a value and clears on null", () => {
  const state = loadBinding();
  const binding = datetimeBinding(state);
  const el = fakeInput("");

  binding.setValue(el, "2026-08-05T09:00");
  assert.equal(el.value, "2026-08-05T09:00");

  binding.setValue(el, null);
  assert.equal(el.value, "");
});

test("both typing and committing notify Shiny", () => {
  const state = loadBinding();
  const binding = datetimeBinding(state);
  const el = fakeInput("");
  const seen = [];

  binding.subscribe(el, (deferred) => seen.push(deferred));
  el.fire("input");
  el.fire("change");

  // Typing is rate-limited; committing is immediate.
  assert.deepEqual(seen, [true, false]);
});

test("unsubscribing removes every listener it added", () => {
  const state = loadBinding();
  const binding = datetimeBinding(state);
  const el = fakeInput("");

  binding.subscribe(el, () => {});
  assert.equal(el.listenerCount(), 2);

  binding.unsubscribe(el);
  assert.equal(el.listenerCount(), 0);

  // A modal that opens and closes repeatedly must not accumulate handlers.
  assert.doesNotThrow(() => binding.unsubscribe(el));
});

test("keystrokes are debounced rather than sent per component", () => {
  const state = loadBinding();
  const policy = datetimeBinding(state).getRatePolicy();

  assert.equal(policy.policy, "debounce");
  assert.ok(policy.delay > 0);
});

// --- Runner ----------------------------------------------------------------

let failed = 0;
for (const [name, fn] of tests) {
  try {
    fn();
    console.log(`ok   ${name}`);
  } catch (err) {
    failed++;
    console.error(`FAIL ${name}\n     ${err.message}`);
  }
}

console.log(`\n${tests.length - failed}/${tests.length} passed`);
process.exit(failed === 0 ? 0 : 1);
