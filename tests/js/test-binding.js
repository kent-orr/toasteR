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

  // Enough of a grid to exercise the row-mutation helpers for real: rows are
  // stored, rowKeys are handed out the way tui.grid hands them out (max + 1,
  // never reused), and every call is logged. The internal bookkeeping props are
  // included on each row because stripping them is part of what is under test.
  function FakeGrid(config) {
    this.config = config;
    this.events = {};
    this.calls = [];
    this.nextKey = 0;
    this.rows = [];
    (config.data || []).forEach((row) => this.makeRow(row));
    state.grids.push(this);
  }
  FakeGrid.prototype.makeRow = function (row, at) {
    const stored = Object.assign({}, row, {
      rowKey: this.nextKey++,
      sortKey: 0,
      uniqueKey: "u",
      rowSpanMap: {},
      _attributes: { checked: false },
      _relationListItemMap: {},
      _disabledPriority: {}
    });
    this.rows.splice(at === undefined ? this.rows.length : at, 0, stored);
    return stored;
  };
  FakeGrid.prototype.on = function (name, fn) {
    this.events[name] = fn;
  };
  FakeGrid.prototype.destroy = function () {
    this.destroyed = true;
  };
  FakeGrid.prototype.log = function (name, args) {
    this.calls.push([name, ...Array.prototype.slice.call(args)]);
  };
  FakeGrid.prototype.appendRow = function (row, options) {
    this.log("appendRow", arguments);
    this.makeRow(row || {}, options && options.at);
  };
  FakeGrid.prototype.removeRow = function (rowKey) {
    this.log("removeRow", arguments);
    const i = this.getIndexOfRow(rowKey);
    if (i !== -1) this.rows.splice(i, 1);
  };
  FakeGrid.prototype.resetData = function (data) {
    this.log("resetData", arguments);
    this.rows = [];
    (data || []).forEach((row) => this.makeRow(row));
  };
  FakeGrid.prototype.setValue = function () {
    this.log("setValue", arguments);
  };
  FakeGrid.prototype.getRowCount = function () {
    return this.rows.length;
  };
  FakeGrid.prototype.getRowAt = function (i) {
    return this.rows[i] || null;
  };
  FakeGrid.prototype.getIndexOfRow = function (rowKey) {
    return this.rows.findIndex((r) => r.rowKey === rowKey);
  };
  FakeGrid.prototype.getRow = function (rowKey) {
    return this.getRowAt(this.getIndexOfRow(rowKey));
  };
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

test("a grid that fails to build leaves no DOM for the next render to stack on", () => {
  // Regression: the teardown was reached only through the registry, so a
  // constructor that threw after mounting (tui.grid does this when an external
  // like tui.Pagination is missing) left an orphaned half-grid on the element
  // and nothing registered. The next render found no entry, skipped the
  // teardown, and appended a second grid beside the wreckage — while every
  // proxy call reported "no grid found".
  const state = loadBinding();
  const el = fakeElement("div");
  el.id = "grid";
  const payload = {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: null
  };

  const RealGrid = state.sandbox.tui.Grid;
  state.sandbox.tui.Grid = function () {
    el.innerHTML = "<half-built-grid>"; // mounted, then blew up
    throw new Error("boom");
  };
  state.binding.renderValue(el, JSON.stringify(payload));

  assert.equal(el.innerHTML, "", "a failed build must not leave its DOM behind");
  assert.ok(
    state.warnings.some((w) => w.includes("boom")),
    "the failure should be reported, not swallowed"
  );

  state.sandbox.tui.Grid = RealGrid;
  state.binding.renderValue(el, JSON.stringify(payload));
  assert.equal(state.grids.length, 1, "exactly one grid should survive");
});

test("an element is cleared even when nothing is registered for it", () => {
  const state = loadBinding();
  const el = fakeElement("div");
  el.id = "grid";
  el.innerHTML = "<orphan>";

  state.binding.renderValue(
    el,
    JSON.stringify({
      options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
      events: null
    })
  );

  assert.equal(el.innerHTML, "");
});

test("a rebuilt grid is the one the proxy handlers reach", () => {
  const state = loadBinding();
  const el = fakeElement("div");
  el.id = "grid";
  const payload = {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: ["addRow"]
  };

  state.binding.renderValue(el, JSON.stringify(payload));
  state.binding.renderValue(el, JSON.stringify(payload));

  state.handlers["toaster-grid-add-row"]({ id: "grid", data: [{ a: 2 }] });

  assert.equal(state.grids.length, 2);
  assert.equal(state.grids[0].getRowCount(), 1, "the stale grid must not move");
  assert.equal(state.grids[1].getRowCount(), 2, "the live grid takes the row");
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

// --- Row lifecycle events --------------------------------------------------
//
// TOAST UI Grid fires nothing when a row is added or removed, so these events
// are toasteR's own. They are what makes the CRUD cycle visible from R.

const CRUD_EVENTS = ["editingFinish", "afterChange", "addRow", "removeRow", "resetData"];

// A grid with three rows (rowKeys 0, 1, 2) and the full CRUD event set.
function crudGrid(state, actions) {
  return render(state, {
    options: {
      data: [{ a: "one" }, { a: "two" }, { a: "three" }],
      columns: [{ name: "a", editor: "text" }]
    },
    events: CRUD_EVENTS,
    actions: actions || null
  });
}

function eventsNamed(state, action) {
  return state.inputs
    .filter((i) => i.name === "grid" && i.value.action === action)
    .map((i) => plain(i.value));
}

test("removing a row reports the row as it was, and its key", () => {
  const state = loadBinding();
  const grid = crudGrid(state);

  state.handlers["toaster-grid-remove-row"]({ id: "grid", rowKey: 1 });

  assert.equal(grid.getRowCount(), 2, "the row should actually be gone");
  const sent = eventsNamed(state, "removeRow");
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0], {
    action: "removeRow",
    rowKey: 1,
    index: 1,
    // The row's data, captured before the removal — afterwards there is
    // nothing left to read.
    row: { rowKey: 1, a: "two" },
    origin: "server"
  });
});

test("forwarded rows carry no internal grid bookkeeping", () => {
  const state = loadBinding();
  crudGrid(state);

  state.handlers["toaster-grid-remove-row"]({ id: "grid", rowKey: 0 });

  const row = eventsNamed(state, "removeRow")[0].row;
  ["sortKey", "uniqueKey", "rowSpanMap", "_attributes"].forEach((prop) => {
    assert.ok(!(prop in row), `${prop} should be stripped from the row`);
  });
});

test("removing several keys reports one event each", () => {
  const state = loadBinding();
  crudGrid(state);

  state.handlers["toaster-grid-remove-row"]({ id: "grid", rowKey: [0, 2] });

  assert.deepEqual(
    eventsNamed(state, "removeRow").map((e) => e.rowKey),
    [0, 2]
  );
});

test("a rowKey matching no row removes nothing and reports nothing", () => {
  const state = loadBinding();
  const grid = crudGrid(state);

  state.handlers["toaster-grid-remove-row"]({ id: "grid", rowKey: 99 });

  assert.equal(grid.getRowCount(), 3);
  assert.deepEqual(eventsNamed(state, "removeRow"), []);
});

test("adding a row reports the rowKey the grid assigned", () => {
  const state = loadBinding();
  crudGrid(state);

  // The server cannot predict this key — learning it is the whole point.
  state.handlers["toaster-grid-add-row"]({
    id: "grid",
    data: [{ a: "four" }],
    at: null
  });

  const sent = eventsNamed(state, "addRow");
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0], {
    action: "addRow",
    rowKey: 3,
    index: 3,
    row: { rowKey: 3, a: "four" },
    origin: "server"
  });
});

test("adding several rows at a position reports each, in order", () => {
  const state = loadBinding();
  crudGrid(state);

  state.handlers["toaster-grid-add-row"]({
    id: "grid",
    data: [{ a: "x" }, { a: "y" }],
    at: 0
  });

  assert.deepEqual(
    eventsNamed(state, "addRow").map((e) => [e.rowKey, e.index, e.row.a]),
    [
      [3, 0, "x"],
      [4, 1, "y"]
    ]
  );
});

test("resetData reports the new row count", () => {
  const state = loadBinding();
  crudGrid(state);

  state.handlers["toaster-grid-reset-data"]({
    id: "grid",
    data: [{ a: "only" }]
  });

  assert.deepEqual(eventsNamed(state, "resetData"), [
    { action: "resetData", rowCount: 1, origin: "server" }
  ]);
});

test("setValue is left to the grid's own afterChange", () => {
  const state = loadBinding();
  const grid = crudGrid(state);

  state.handlers["toaster-grid-set-value"]({
    id: "grid",
    rowKey: 0,
    columnName: "a",
    value: "edited"
  });

  assert.deepEqual(plain(grid.calls), [["setValue", 0, "a", "edited"]]);
  // Emitting here too would report one change twice.
  assert.deepEqual(state.inputs, []);
});

test("row events a grid was not asked to forward stay silent", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: { data: [{ a: 1 }], columns: [{ name: "a" }] },
    events: ["editingFinish"]
  });

  state.handlers["toaster-grid-add-row"]({ id: "grid", data: [{ a: 2 }] });
  state.handlers["toaster-grid-remove-row"]({ id: "grid", rowKey: 0 });

  // The mutations still happen; they just go unreported.
  assert.equal(grid.getRowCount(), 1);
  assert.deepEqual(state.inputs, []);
});

test("synthetic events are never registered as grid listeners", () => {
  const state = loadBinding();
  const grid = crudGrid(state);

  // grid.on() for an event tui.grid never fires would be dead weight.
  assert.deepEqual(Object.keys(grid.events).sort(), [
    "afterChange",
    "editingFinish"
  ]);
});

// --- Row actions (user-driven CRUD) ----------------------------------------

const CRUD_ACTIONS = {
  create: true,
  remove: true,
  menu: true,
  labels: {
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
  }
};

// The groups tui.grid would build for a right-click on the given row. Copied
// into host arrays so assertions over them compare by value; the items
// themselves are left alone, since their `action` closures are the point.
function menuGroups(grid, rowKey) {
  return Array.from(grid.config.contextMenu({ rowKey, columnName: "a" })).map(
    (group) => Array.from(group)
  );
}

// The row-action group: the one toasteR contributes, if any.
function menuItems(grid, rowKey) {
  const groups = menuGroups(grid, rowKey);
  return groups.length > 1 ? groups[0] : [];
}

test("the row menu offers insert and delete on a row", () => {
  const state = loadBinding();
  const grid = crudGrid(state, CRUD_ACTIONS);

  assert.deepEqual(
    menuItems(grid, 1).map((i) => i.label),
    ["Insert row above", "Insert row below", "Delete row"]
  );
});

test("deleting from the row menu removes the row and reports origin 'user'", () => {
  const state = loadBinding();
  const grid = crudGrid(state, CRUD_ACTIONS);

  menuItems(grid, 1).find((i) => i.name === "toasterRemove").action();

  assert.equal(grid.getRowCount(), 2);
  assert.deepEqual(eventsNamed(state, "removeRow"), [
    {
      action: "removeRow",
      rowKey: 1,
      index: 1,
      row: { rowKey: 1, a: "two" },
      origin: "user"
    }
  ]);
});

test("inserting from the row menu lands on the right side of the row", () => {
  const state = loadBinding();
  const grid = crudGrid(state, CRUD_ACTIONS);

  menuItems(grid, 1).find((i) => i.name === "toasterInsertAbove").action();
  menuItems(grid, 1).find((i) => i.name === "toasterInsertBelow").action();

  assert.deepEqual(
    grid.rows.map((r) => r.a),
    ["one", undefined, "two", undefined, "three"]
  );
  assert.deepEqual(
    eventsNamed(state, "addRow").map((e) => [e.index, e.origin]),
    [
      [1, "user"],
      [3, "user"]
    ]
  );
});

test("a right-click on no row offers a plain append", () => {
  const state = loadBinding();
  const grid = crudGrid(state, CRUD_ACTIONS);

  const items = menuItems(grid, null);
  assert.deepEqual(
    items.map((i) => i.name),
    ["toasterAppend"],
    "with no row there is nothing to insert relative to, and nothing to delete"
  );

  items[0].action();
  assert.equal(grid.getRowCount(), 4);
  assert.equal(eventsNamed(state, "addRow")[0].index, 3);
});

test("actions the mode withholds do not appear in the menu", () => {
  const state = loadBinding();
  const grid = crudGrid(state, { ...CRUD_ACTIONS, create: false });

  assert.deepEqual(
    menuItems(grid, 1).map((i) => i.name),
    ["toasterRemove"]
  );
});

test("the row menu does not cost the user tui.grid's own items", () => {
  // Supplying a contextMenu replaces the grid's default menu outright, so those
  // items are rebuilt rather than silently dropped.
  const state = loadBinding();
  const grid = crudGrid(state, CRUD_ACTIONS);
  const groups = menuGroups(grid, 1);

  assert.equal(groups.length, 2, "row actions, then the grid's own group");
  assert.deepEqual(
    groups[1].map((i) => i.name),
    ["copy", "copyColumns", "copyRows", "export"]
  );
  // The action strings are the grid's own; it dispatches them itself.
  assert.equal(groups[1][0].action, "copy");
  assert.deepEqual(
    Array.from(groups[1][3].subMenu).map((i) => i.action),
    ["txtExport", "csvExport", "excelExport"]
  );
});

test("the grid's own items survive even when no row action applies", () => {
  const state = loadBinding();
  // delete-only, right-clicked where there is no row: nothing of ours applies.
  const grid = crudGrid(state, { ...CRUD_ACTIONS, create: false });
  const groups = menuGroups(grid, null);

  assert.equal(groups.length, 1);
  assert.equal(groups[0][0].name, "copy");
});

test("no menu is installed when the mode allows no row actions", () => {
  const state = loadBinding();
  const grid = crudGrid(state, {
    create: false,
    remove: false,
    menu: true,
    labels: CRUD_ACTIONS.labels
  });

  assert.equal(grid.config.contextMenu, undefined);
});

test("menu = FALSE keeps the events but installs no menu", () => {
  const state = loadBinding();
  const grid = crudGrid(state, { ...CRUD_ACTIONS, menu: false });

  assert.equal(grid.config.contextMenu, undefined);

  state.handlers["toaster-grid-remove-row"]({ id: "grid", rowKey: 0 });
  assert.equal(eventsNamed(state, "removeRow").length, 1);
});

test("an app-supplied contextMenu wins over the row menu", () => {
  const state = loadBinding();
  const grid = render(state, {
    options: {
      data: [{ a: 1 }],
      columns: [{ name: "a" }],
      contextMenu: "<js>() => [[{name: 'mine', label: 'Mine'}]]</js>"
    },
    events: CRUD_EVENTS,
    actions: CRUD_ACTIONS
  });

  assert.deepEqual(plain(grid.config.contextMenu()), [
    [{ name: "mine", label: "Mine" }]
  ]);
});

test("custom menu labels reach the menu", () => {
  const state = loadBinding();
  const grid = crudGrid(state, {
    ...CRUD_ACTIONS,
    labels: { ...CRUD_ACTIONS.labels, remove: "Remove this person" }
  });

  assert.equal(
    menuItems(grid, 0).find((i) => i.name === "toasterRemove").label,
    "Remove this person"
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
