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
    // Rows the grid would report back, keyed by rowKey. Tests override this to
    // exercise key lookup and getData().
    this.rows = (config.data || []).map((row, i) =>
      Object.assign({ rowKey: i, sortKey: i, uniqueKey: String(i) }, row)
    );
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
    return this.rows;
  };
  FakeGrid.prototype.getRow = function (rowKey) {
    return this.rows.filter((r) => r.rowKey === rowKey)[0];
  };
  FakeGrid.prototype.validate = function () {
    return this.errors || [];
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
    rowKey: 0,
    columnName: "a",
    value: "9",
    instance: grid, // circular back-reference; must be dropped
    nativeEvent: {},
    stop: function () {}
  });

  // Once as input$grid, once as input$grid_editingFinish.
  assert.equal(state.inputs.length, 2);
  const sent = state.inputs[0];
  assert.equal(sent.name, "grid");
  assert.equal(sent.opts.priority, "event");
  assert.equal(state.inputs[1].name, "grid_editingFinish");
  assert.deepEqual(plain(sent.value), {
    action: "editingFinish",
    rowKey: 0,
    columnName: "a",
    value: "9",
    changes: [{ rowKey: 0, columnName: "a", value: "9" }]
  });
});

test("edited values are coerced back to their R type", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ score: 91, ok: true }],
      columns: [{ name: "score" }, { name: "ok" }]
    },
    events: ["afterChange"],
    types: { score: { type: "double" }, ok: { type: "logical" } }
  });

  // A text editor hands back strings for both columns.
  grid.events.afterChange({
    origin: "cell",
    changes: [
      { rowKey: 0, columnName: "score", value: "92", prevValue: 91 },
      { rowKey: 0, columnName: "ok", value: "false", prevValue: true }
    ]
  });

  const changes = plain(state.inputs[0].value.changes);
  assert.strictEqual(changes[0].value, 92, "should be numeric 92, not '92'");
  assert.strictEqual(changes[1].value, false, "should be boolean false");
});

test("a blank numeric edit clears to null rather than an empty string", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: { data: [{ score: 1 }], columns: [{ name: "score" }] },
    events: ["afterChange"],
    types: { score: { type: "double" } }
  });

  grid.events.afterChange({
    origin: "delete",
    changes: [{ rowKey: 0, columnName: "score", value: "" }]
  });

  assert.strictEqual(plain(state.inputs[0].value.value), null);
});

test("a clipboard paste arrives as a multi-cell changes list", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ a: 1 }, { a: 2 }],
      columns: [{ name: "a" }]
    },
    events: ["afterChange"],
    types: { a: { type: "double" } }
  });

  grid.events.afterChange({
    origin: "paste",
    changes: [
      { rowKey: 0, columnName: "a", value: "10" },
      { rowKey: 1, columnName: "a", value: "20" }
    ]
  });

  const sent = plain(state.inputs[0].value);
  assert.equal(sent.changes.length, 2);
  assert.equal(sent.origin, "paste");
  // Multi-cell changes are not flattened, so there is no single value to read.
  assert.equal(sent.value, undefined);
});

test("changes carry the row's key when a key column is declared", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ id: "u1", a: 1 }, { id: "u2", a: 2 }],
      columns: [{ name: "id" }, { name: "a" }]
    },
    events: ["afterChange"],
    types: { id: { type: "character" }, a: { type: "double" } },
    key: "id"
  });

  grid.events.afterChange({
    origin: "cell",
    changes: [{ rowKey: 1, columnName: "a", value: "5" }]
  });

  const sent = plain(state.inputs[0].value);
  assert.equal(sent.key, "u2", "the R-side identifier, not the grid's rowKey");
  assert.equal(sent.changes[0].key, "u2");
});

test("proxies can address rows by the user's own key", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ id: "p1", a: 1 }, { id: "p2", a: 2 }, { id: "p3", a: 3 }],
      columns: [{ name: "id" }, { name: "a" }]
    },
    events: null,
    key: "id"
  });

  state.handlers["toaster-grid-remove-row"]({ id: "grid", key: ["p3", "p1"] });
  state.handlers["toaster-grid-set-value"]({
    id: "grid",
    key: "p2",
    columnName: "a",
    value: 9
  });

  assert.deepEqual(plain(grid.calls), [
    ["removeRow", 2],
    ["removeRow", 0],
    ["setValue", 1, "a", 9]
  ]);
});

test("an unknown key warns instead of removing the wrong row", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: { data: [{ id: "p1" }], columns: [{ name: "id" }] },
    events: null,
    key: "id"
  });

  state.handlers["toaster-grid-remove-row"]({ id: "grid", key: "nope" });

  assert.equal(grid.calls.length, 0);
  assert.ok(state.warnings.some((w) => w.includes("no row with key")));
});

test("a key sent to a grid with no key column is refused, not guessed at", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: { data: [{ id: "p1" }], columns: [{ name: "id" }] },
    events: null
  });

  state.handlers["toaster-grid-remove-row"]({ id: "grid", key: "p1" });

  assert.equal(grid.calls.length, 0);
  assert.ok(state.warnings.some((w) => w.includes("renderGrid(key")));
});

test("validate() results are reported to input$<id>_validation", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: null
  });
  grid.errors = [
    { rowKey: 0, errors: [{ columnName: "a", errorCode: "REQUIRED" }] }
  ];

  state.handlers["toaster-grid-validate"]({ id: "grid" });

  const sent = state.inputs[state.inputs.length - 1];
  assert.equal(sent.name, "grid_validation");
  assert.equal(plain(sent.value)[0].errors[0].errorCode, "REQUIRED");
});

test("gridSync() pushes full data after row-shape changes, not after edits", () => {
  const state = loadBinding();
  // gridSync() enables syncing at server start-up, before the grid renders.
  state.handlers["toaster-grid-sync"]({ id: "grid", enable: true });

  const grid = render(state, {
    options: { data: [{ a: "1" }], columns: [{ name: "a" }] },
    events: ["afterChange"],
    types: { a: { type: "double" } }
  });

  const syncs = () => state.inputs.filter((i) => i.name === "grid_sync");

  grid.events.afterChange({
    origin: "cell",
    changes: [{ rowKey: 0, columnName: "a", value: "2" }]
  });
  assert.equal(syncs().length, 0, "a per-cell edit needs no full resend");

  state.handlers["toaster-grid-add-row"]({ id: "grid", data: [{ a: 3 }] });
  state.handlers["toaster-grid-remove-row"]({ id: "grid", rowKey: 0 });
  state.handlers["toaster-grid-reset-data"]({ id: "grid", data: [] });
  assert.equal(syncs().length, 3, "add/remove/reset each resend");

  const rows = plain(syncs()[0].value);
  assert.deepEqual(rows, [{ rowKey: 0, a: 1 }], "typed, internals stripped");
});

test("syncing survives a re-render", () => {
  const state = loadBinding();
  state.handlers["toaster-grid-sync"]({ id: "grid", enable: true });

  const payload = {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: null
  };
  render(state, payload);
  render(state, payload);

  state.handlers["toaster-grid-reset-data"]({ id: "grid", data: [] });
  assert.ok(state.inputs.some((i) => i.name === "grid_sync"));
});

test("grids nobody is syncing never pay for the resend", () => {
  const state = loadBinding();
  render(state, {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: null
  });

  state.handlers["toaster-grid-add-row"]({ id: "grid", data: [{ a: 2 }] });
  assert.ok(!state.inputs.some((i) => i.name === "grid_sync"));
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
  assert.deepEqual(plain(fetched.value), [{ rowKey: 0, a: 1 }]);
});

test("getData() coerces cells back to their R types", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ score: 91, ok: true }],
      columns: [{ name: "score" }, { name: "ok" }]
    },
    events: null,
    types: { score: { type: "double" }, ok: { type: "logical" } }
  });
  // Simulate the state after a text editor stringified both cells.
  grid.rows = [{ rowKey: 0, sortKey: 0, score: "92", ok: "false" }];

  state.handlers["toaster-grid-get-data"]({ id: "grid" });

  const rows = plain(state.inputs[state.inputs.length - 1].value);
  assert.deepEqual(rows, [{ rowKey: 0, score: 92, ok: false }]);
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
