/* Harness for inst/assets/toasteR.js.
 *
 * The binding is loaded into a fresh V8 realm with stand-ins for Shiny, the
 * DOM, and tui.Grid, so the config the grid would actually be constructed with
 * can be inspected. Run directly (`node tests/js/test-binding.js`) or via
 * tests/testthat/test-js-binding.R, which passes the installed asset path.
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
  path.join(__dirname, "..", "..", "inst", "assets", "toasteR.js");
const source = fs.readFileSync(assetPath, "utf8");

// --- Test doubles ----------------------------------------------------------

function fakeElement(tag) {
  const attrs = {};
  return {
    tagName: tag,
    style: {},
    value: "",
    innerHTML: "",
    setAttribute(k, v) {
      attrs[k] = v;
    },
    getAttribute(k) {
      return attrs[k];
    },
    select() {
      this.selected = true;
    }
  };
}

// Builds a fresh sandbox (and therefore a fresh grid registry) per scenario.
function loadBinding() {
  const state = {
    grids: [],
    inputs: [],
    handlers: {},
    binding: null,
    warnings: []
  };

  function FakeGrid(config) {
    this.config = config;
    this.events = {};
    this.calls = [];
    state.grids.push(this);
  }
  FakeGrid.prototype.on = function (name, fn) {
    this.events[name] = fn;
  };
  FakeGrid.prototype.destroy = function () {
    this.destroyed = true;
  };
  ["appendRow", "removeRow", "resetData", "setValue"].forEach((m) => {
    FakeGrid.prototype[m] = function () {
      this.calls.push([m, ...Array.prototype.slice.call(arguments)]);
    };
  });
  FakeGrid.prototype.getData = function () {
    return [{ a: 1 }];
  };
  FakeGrid.applyTheme = function (name) {
    state.theme = name;
  };

  const sandbox = {
    console: {
      warn: (...a) => state.warnings.push(a.join(" ")),
      error: (...a) => state.warnings.push(a.join(" "))
    },
    document: { createElement: fakeElement },
    tui: { Grid: FakeGrid },
    Shiny: {
      OutputBinding: function () {},
      outputBindings: {
        register(binding) {
          state.binding = binding;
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

  vm.createContext(sandbox);
  vm.runInContext(source, sandbox, { filename: assetPath });
  state.sandbox = sandbox;
  return state;
}

// Payloads are handed over as JSON strings, exactly as Shiny delivers them.
function render(state, payload, id) {
  const el = fakeElement("div");
  el.id = id || "grid";
  state.binding.renderValue(el, JSON.stringify(payload));
  return state.grids[state.grids.length - 1];
}

// Objects built inside the vm realm carry that realm's prototypes, which
// assert/strict treats as unequal. Round-trip through JSON to compare by value.
function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

const tests = [];
function test(name, fn) {
  tests.push([name, fn]);
}

// --- Tests -----------------------------------------------------------------

test("js() sentinels in the column config are revived into functions", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ a: 1 }],
      columns: [{ name: "a", formatter: "<js>(p) => p.value * 2</js>" }]
    },
    events: null
  });

  const formatter = grid.config.columns[0].formatter;
  assert.equal(typeof formatter, "function", "formatter should be revived");
  assert.equal(formatter({ value: 21 }), 42);
});

test("js() sentinels in row DATA are never evaluated", () => {
  // Cell values carry untrusted content. Evaluating one would let whoever
  // supplied the value run script in every viewer's session.
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ a: "<js>globalThis.__pwned = true</js>" }],
      columns: [{ name: "a", editor: "text" }]
    },
    events: null
  });

  assert.equal(
    state.sandbox.__pwned,
    undefined,
    "data must not be evaluated as JavaScript"
  );
  assert.equal(
    grid.config.data[0].a,
    "<js>globalThis.__pwned = true</js>",
    "the value should survive as an ordinary string"
  );
});

test("nested js() sentinels in data are also left alone", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ a: { nested: ["<js>globalThis.__pwned_nested = true</js>"] } }],
      columns: [{ name: "a" }]
    },
    events: null
  });

  assert.equal(state.sandbox.__pwned_nested, undefined);
  assert.equal(typeof grid.config.data[0].a.nested[0], "string");
});

test("editor = 'number' is swapped for toasteR's numeric editor class", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ score: 1 }],
      columns: [{ name: "score", editor: "number" }]
    },
    events: null
  });

  const editor = grid.config.columns[0].editor;
  assert.equal(typeof editor, "object", "editor should become {type: Class}");
  assert.equal(typeof editor.type, "function", "type should be a constructor");
});

test("the numeric editor returns numbers, not strings", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ score: 1 }],
      columns: [
        {
          name: "score",
          editor: { type: "number", options: { min: 0, step: 0.5 } }
        }
      ]
    },
    events: null
  });

  const Editor = grid.config.columns[0].editor.type;
  const inst = new Editor({
    value: 5,
    columnInfo: { editor: { options: { min: 0, step: 0.5 } } }
  });

  const el = inst.getElement();
  assert.equal(el.type, "number");
  assert.equal(el.getAttribute("min"), 0);
  assert.equal(el.getAttribute("step"), 0.5);

  el.value = "42";
  assert.strictEqual(inst.getValue(), 42, "should be numeric 42, not '42'");

  el.value = "";
  assert.strictEqual(inst.getValue(), null, "blank should clear to null");
});

test("built-in editor names are passed through untouched", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ a: 1 }],
      columns: [{ name: "a", editor: "text" }, { name: "b", editor: "select" }]
    },
    events: null
  });

  assert.equal(grid.config.columns[0].editor, "text");
  assert.equal(grid.config.columns[1].editor, "select");
});

test("a NULL value leaves any existing grid in place", () => {
  const state = loadBinding();
  const el = fakeElement("div");
  el.id = "grid";
  state.binding.renderValue(
    el,
    JSON.stringify({ options: { data: [{ a: 1 }], columns: [{ name: "a" }] } })
  );
  assert.equal(state.grids.length, 1);

  state.binding.renderValue(el, null);
  state.binding.renderValue(el, undefined);

  assert.equal(state.grids.length, 1, "no grid should be rebuilt or destroyed");
  assert.ok(!state.grids[0].destroyed, "the existing grid should survive");
});

test("re-rendering destroys the previous grid instance", () => {
  const state = loadBinding();
  const payload = {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: null
  };
  render(state, payload);
  render(state, payload);

  assert.equal(state.grids.length, 2);
  assert.ok(state.grids[0].destroyed, "the stale grid should be torn down");
});

test("requested events are forwarded to Shiny with event priority", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: ["editingFinish"]
  });

  grid.events.editingFinish({
    rowKey: 2,
    columnName: "a",
    value: "9",
    instance: grid, // circular back-reference; must be dropped
    nativeEvent: {},
    stop: function () {}
  });

  assert.equal(state.inputs.length, 1);
  const sent = state.inputs[0];
  assert.equal(sent.name, "grid");
  assert.equal(sent.opts.priority, "event");
  assert.deepEqual(plain(sent.value), {
    action: "editingFinish",
    rowKey: 2,
    columnName: "a",
    value: "9"
  });
});

test("CRUD message handlers reach the right grid", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: null
  });

  state.handlers["toaster-grid-add-row"]({
    id: "grid",
    data: [{ a: 2 }, { a: 3 }],
    at: null
  });
  state.handlers["toaster-grid-remove-row"]({ id: "grid", rowKey: [1, 2] });
  state.handlers["toaster-grid-set-value"]({
    id: "grid",
    rowKey: 1,
    columnName: "a",
    value: 7
  });
  state.handlers["toaster-grid-get-data"]({ id: "grid" });

  const names = grid.calls.map((c) => c[0]);
  assert.deepEqual(names, [
    "appendRow",
    "appendRow",
    "removeRow",
    "removeRow",
    "setValue"
  ]);

  const fetched = state.inputs[state.inputs.length - 1];
  assert.equal(fetched.name, "grid_data");
  assert.deepEqual(fetched.value, [{ a: 1 }]);
});

test("inserting at a position preserves the order of the rows sent", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: null
  });

  state.handlers["toaster-grid-add-row"]({
    id: "grid",
    data: [{ a: "first" }, { a: "second" }],
    at: 0
  });

  assert.deepEqual(plain(grid.calls[0]), ["appendRow", { a: "first" }, { at: 0 }]);
  assert.deepEqual(plain(grid.calls[1]), ["appendRow", { a: "second" }, { at: 1 }]);
});

test("messages for an unknown grid warn instead of throwing", () => {
  const state = loadBinding();
  state.handlers["toaster-grid-add-row"]({ id: "nope", data: [{ a: 1 }] });
  assert.ok(
    state.warnings.some((w) => w.includes("no grid found")),
    "should warn about the missing grid"
  );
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
