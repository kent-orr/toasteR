# toasteR audit — table editing in Shiny for R-native users

*Scope: full source review of the package as of `06dae35` ("initial commit"), focused on
one question: how well suited is toasteR, today, for making table editing in Shiny
intuitive and stable for R-native users?*

*Update: the seven bugs below have since been fixed with regression tests, and gap D has
since been closed. The findings are kept as written — the "Fixed" notes record what
changed. Gaps A, B, C, E, F and G are still open and are the substance of the answer.*

## Verdict

The bones are right. The layered API (`renderGrid()` → `Column()` → `js()` → proxy
functions), the decision to mutate the grid in place via custom messages instead of
re-rendering, and the honest `rowKey` documentation are all the correct architecture for
an editing-first grid wrapper. As a **rendering** wrapper it is already pleasant.

As an **editing** wrapper it was not yet stable. There was one confirmed bug that broke
the package's own README/demo at the moment a user edits a numeric cell, one injection
vector, and — more importantly for the stated goal — three architectural gaps that every
R-native user will hit within the first hour of building a real CRUD app: type
round-tripping, server/client state divergence, and rowKey↔row mapping.

The bugs are now fixed. The gaps are not, and they are the ones that matter: until an
edit round-trips with its type intact and there is one documented answer to "which copy
of my data is real", the README's promise ("first-class support for editing and CRUD
workflows") stays ahead of the implementation.

---

## What is already good

- **Clean separation of concerns.** `render.R` builds config, `output.R` builds the
  container, `proxy.R` sends mutations, `toasteR.js` is a single readable binding.
- **Proxy CRUD instead of re-render** (`R/proxy.R`, `inst/toasteR.js:155-194`) preserves
  scroll/sort/selection — the single most important design decision for editing UX, and
  it was made correctly.
- **Events forwarded with `priority: "event"`** (`inst/toasteR.js:119-121`), so editing
  the same cell twice to the same value still triggers observers. A subtle detail many
  wrappers get wrong.
- **Module-safe proxies** — `session$ns(outputId)` in every proxy function.
- **Careful merge precedence** (`... > .opts > options`) with duplicate-key dedup, in
  both `renderGrid()` and `Column()`, and it is tested.
- **Escape hatches everywhere** (`...`, `.opts`, `js()`), true to the
  low-barrier/high-ceiling goal.

---

## Confirmed bugs

> **Status: all fixed.** Every bug in this section has been addressed, with
> regression tests. The R suite covers payload construction, column validation,
> the CDN dependency wiring, and all five proxy functions; `tests/js/test-binding.js`
> drives the browser binding in a stubbed realm (run by `tests/testthat/test-js-binding.R`,
> skipped when node is absent). The architectural gaps in the next section
> remain open.

### 1. `editor = "number"` does not exist in TOAST UI Grid — breaks README, docs, and demo

TOAST UI Grid ships exactly five built-in editors: `text`, `password`, `checkbox`,
`radio`, `select` (see
[custom-editor.md](https://github.com/nhn/tui.grid/blob/master/packages/toast-ui.grid/docs/en/custom-editor.md)).
There is no `"number"` editor. It is referenced in:

- `README.md:59` — `Column("Score", "score", editor = "number", ...)`
- `R/columns.R:22` — documented as a valid editor type
- `inst/examples/crud/app.R:54` — the shipped demo app
- `tests/testthat/test-render.R:30` — tested for serialization only, so the test passes
  while the feature is broken in the browser

The grid renders fine; the failure happens at the worst moment — when the user
double-clicks the Score cell to edit it, tui.grid fails to resolve the editor. The
first thing a new user does with the demo throws in the console.

`"datePicker"` (`R/columns.R:23`) has the same flavor of problem: it is a real editor,
but it requires the `tui-date-picker` JS/CSS bundles, which `grid_source()`
(`R/output.R:21-37`) never loads. Documented as available, broken in practice.

**Fixed.** `toasteR.js` now defines a `NumberEditor` class and swaps it in wherever a
column asks for `editor = "number"`; its `getValue()` returns a *number*, so editing a
numeric cell no longer stringifies it. `Column()` validates editor names in R, so a typo
names the offending column instead of failing silently in the browser. The date picker's
JavaScript turns out to be bundled inside the Grid distribution (it is a regular npm
dependency), so only its stylesheet was missing — `grid_source()` now loads it by default,
opt out with `datePicker = FALSE`.

### 2. `reviveJs()` walks user data and `eval()`s it — injection vector

`inst/toasteR.js:139` calls `reviveJs(payload)` on the **entire** payload, including
`options.data`. Any cell value matching `<js>...</js>` is `eval()`d in the browser
(`inst/toasteR.js:23`). Render a data.frame containing user-entered content (form
input, DB rows, CSV upload) and any user can execute arbitrary JS in every viewer's
session by typing `<js>fetch(...)</js>` into a stored field.

**Fixed.** `reviveConfig()` walks the config and deliberately skips `data`, so a cell
value that looks like a sentinel renders as ordinary text. Covered by two harness tests
(top-level and nested) that fail if the old whole-payload revival is restored.

### 3. CDN assets injected as raw tags — duplicated, unpinned, online-only

`grid_source()` emits bare `<link>`/`<script>` tags rather than an
`htmltools::htmlDependency()` (`R/output.R:24-29`). Consequences:

- Two `gridOutput()` calls on one page load `tui-grid.js` twice (htmlDependency
  dedups; raw tags don't). Re-executing the bundle re-creates `tui.Grid` mid-session.
- Default `version = "latest"` means apps can break overnight when NHN publishes a new
  major — the opposite of "stable". Default to a pinned, tested version.
- No offline/air-gapped use, which is common in the corporate environments where Shiny
  CRUD apps actually live. Vendoring ~250KB of assets under `inst/` keeps the "no build
  step" promise *and* removes the CDN dependency.

Related nit: the toasteR htmlDependency uses `src = system.file(package = "toasteR")`
(`R/output.R:33`) — the package **root** — so DESCRIPTION, R sources, etc. become
web-servable. Point it at a dedicated `inst/assets/` directory.

A fourth problem surfaced while fixing this: the CDN serves tagged builds under
`v<version>/`, but `grid_source()` built `.../grid/%s`, so the `version = "4.21.21"`
shown in its own documentation produced a 404.

**Fixed.** All three assets are now real `htmlDependency()` objects (so two grids on a
page load the bundle once), the default version is pinned to `4.21.22` rather than
`latest`, `tui_cdn_base()` adds the `v` prefix and accepts either form, and the binding
moved to `inst/assets/` so only it is web-servable. Vendoring the assets for offline use
remains worthwhile but needs network access this environment does not have.

### 4. `Column()` leaks a stray `editable` key into every column config

`editable` defaults to `FALSE` (not `NULL`) in `R/columns.R:68`, and
`Filter(Negate(is.null), args)` (`R/columns.R:100`) keeps it, so **every** column
serializes `"editable": false` — not a tui.grid column option. Harmless today, but it's
noise in every payload and a trap if tui.grid ever assigns that key meaning.

**Fixed.** `editable` now defaults to `NULL` and is never serialized. It stays as R-side
sugar: `TRUE` selects a text editor, `FALSE` strips any editor supplied.

### 5. `renderGrid()` is not a real Shiny render function

It returns a bare closure (`R/render.R:116`) instead of going through
`shiny::createRenderFunction()`/`markRenderFunction()`. Practical costs:

- A reactive that isn't ready yet (returns `NULL`, or a `req()` upstream) hits
  `stop("Reactive must return a data.frame")` (`R/render.R:118`) and paints a red error
  in the UI. R-native users expect the DT/plotly behavior: render nothing until data
  exists. `if (is.null(data)) return(NULL)` is the minimum.
- No proper integration with `outputOptions()`, async/promises, or snapshot testing.

**Fixed.** `renderGrid()` now goes through `shiny::createRenderFunction()`, returning
`NULL` (rendering nothing, leaving any existing grid alone) when the expression yields
`NULL`. Payload construction moved to an internal `grid_payload()`, which is what the
unit tests exercise directly.

### 6. `flatten_columns()` unwrap heuristic can corrupt raw definitions

The `while` loop (`R/render.R:20-22`) unwraps any single-element list-of-list. A raw
(non-`Column()`) definition with exactly one list-valued key — e.g.
`list(list(filter = list(type = "select")))` — gets unwrapped into its inner value,
silently producing a broken column.

**Fixed.** `Column()` tags its output with a `toasteR_column` class and `flatten_columns()`
recurses only into genuinely unnamed containers, so raw definitions pass through intact.

### 7. Minor JS edge

`binding.renderValue` (`inst/toasteR.js:136-141`) doesn't guard `data == null`;
`renderGrid(el, null)` then throws on `payload.theme`.

**Fixed.** `renderValue` returns early on `null`/`undefined`, leaving the existing grid
in place — which is what pairs with the `NULL` handling in fix 5.

---

## Architectural gaps — the actual answer to "intuitive and stable for R-native users"

These are not bugs; they are the missing half of the editing story. An R-native user
thinks in data.frames with typed columns. toasteR currently hands them JSON-shaped
lists with stringly-typed values and asks them to reconcile two diverging copies of
their data by hand.

### A. Types don't survive the round trip

Everything a text editor produces is a **string**. Edit `score` from `91` to `92` and:

- `input$grid$value` is `"92"` (character), not `92`.
- `gridGetData()` returns rows where edited cells are character and untouched cells are
  numeric — a mixed-type column that silently becomes character under the README's own
  recommended pattern (`do.call(rbind, lapply(input$grid_data, as.data.frame))`,
  `R/proxy.R:204-207`). That pattern also breaks outright when a row contains `NULL`s,
  and drops `Date`/`POSIXct`/factor classes entirely.

This is the #1 thing that will make an R user distrust the package. **Fix:** capture
column classes at render time, ship them in the payload, and provide a
`grid_to_df(input$grid_data)` (or automatic coercion of event values) that restores
types on the way back. The package already knows the data.frame's types in
`renderGrid()` — the information just isn't being used.

### B. Two sources of truth, no synchronization story

- Proxy calls (`gridAddRow()` etc.) mutate the browser copy only; `rv$data` on the
  server silently diverges.
- Conversely, `renderGrid(rv$data)` re-renders on any invalidation of `rv$data` —
  destroying the grid (`inst/toasteR.js:89-98`) and wiping every unsaved client-side
  edit, plus scroll/sort/filter state.

The shipped demo (`inst/examples/crud/app.R`) exhibits the divergence: edits and
added/removed rows never update `rv$data`, and nothing warns the user this is the case.
There is no helper and no documented pattern for either canonical flow:

1. **Server-authoritative:** every `editingFinish`/`afterChange` event is applied to the
   server copy; renders are suppressed except on true resets.
2. **Client-authoritative:** the browser owns state during editing; `gridGetData()`
   snapshots on save.

**Fix:** pick one as the blessed pattern, provide a helper for it (e.g. an
`editData()`-style reactive that folds edit events into a data.frame, keyed by rowKey),
and make the demo model it. "Stable" editing is precisely this — never surprising the
user about which copy of the data is real.

### C. rowKey is a browser concept with no bridge back to R

`rowKey` is assigned by the grid, is not a positional index, and after sorts/adds/
removes an R user has no way to map it back to a row of their data.frame short of
manual bookkeeping. The docs explain rowKey honestly (good), but explanation isn't a
bridge. **Fix:** support an id column (`renderGrid(df, key = "id")`) that toasteR
carries through events and `gridGetData()` output, so users join on their own keys.

### D. Default event coverage misses real edits

`events = "editingFinish"` (`R/render.R:107`) misses clipboard paste (which fires
`afterChange`, not `editingFinish`) and checkbox/`check` interactions — so a user who
pastes a value sees nothing arrive in R, and it also fires when an edit ends *without*
a change. For an editing-first package, default to `afterChange` (or both), and
consider per-event inputs (`input$grid_editingFinish`) instead of multiplexing through
one input with an `action` discriminator.

**Fixed, and the gap turned out to be wider than "paste".** Checking the shipped bundle
settled it: `tui-grid.js` triggers 34 events, and none of them fire when a row is added
or removed. Deletes were not merely under-reported, they were unreportable — the browser
dropped a row and the server had no way to find out. `addRow`, `removeRow` and
`resetData` are now synthesized by the binding at the moment it makes the change, and
carry what R cannot otherwise get: the browser-assigned `rowKey` of a new row, and the
data of a removed one, snapshotted before it goes.

`gridMode()` binds each action to the event that reports it, on the calendar's
precedent — an affordance and its event are two halves of one feature, and `"crud"`
(the default) forwards `editingFinish`, `afterChange`, `addRow`, `removeRow` and
`resetData`. `mode` also gives users their own row CRUD, as a right-click menu, so the
cycle is no longer server-only; `origin` distinguishes `"user"` from `"server"`.

Per-event inputs are still not offered — one input with an `action` discriminator turned
out to be the right shape once row events joined cell events, since a single observer
folding the whole cycle into a server-side copy is the pattern gap B wants.

### E. No validation story

tui.grid has a rich column `validation` option (required, dataType, min/max, regExp,
validatorFn) — arguably the most important editing feature for "stable" — and `Column()`
doesn't surface it (reachable only via `...`, undocumented). The only revert tool is
manual `gridSetValue()` after the fact, which flashes the invalid value first.

### F. Auto-columns ignore R types

`renderGrid(df, editable = TRUE)` gives **every** column a text editor
(`R/render.R:131-137`) — numeric, logical, factor, Date alike. The R-native expectation
is type-aware defaults: checkbox for logical, `select` populated from factor levels,
number(-validated) for numeric, datePicker for Date. The information is free at render
time; using it would be the single biggest "intuitive" win per line of code.

### G. Small ergonomics

- `head(mtcars)` in the README quietly drops rownames — the car names, i.e. the most
  interesting column. Surface rownames as a column (or document the loss).
- `gridGetData()`'s request/response-via-`input$grid_data` is unfamiliar to R users;
  fine as a mechanism, but it needs the type-restoring helper from (A) to be usable.

---

## Test coverage

122 lines of tests cover R-side serialization only. Untested: all four proxy functions
(payloads are testable today with `shiny::testServer()`), everything in `toasteR.js`,
and any actual browser behavior — despite `shinytest2` already sitting in `Suggests`.
The `editor = "number"` bug is exactly the class of failure a single shinytest2 smoke
test (render → edit a cell → assert `input$grid`) would have caught: the current tests
assert that broken config serializes correctly.

---

## Prioritized recommendations

1. **Fix `editor = "number"`** (register a custom number editor in `toasteR.js`, or map
   to text + number validation); gate/document `datePicker` on its assets. *(bug, breaks
   the demo)*
2. **Stop reviving `<js>` in data** — revive config only. *(security)*
3. **Type round-trip**: ship column classes in the payload; add `grid_to_df()` and
   coerce event values. *(gap A — the top R-native complaint)*
4. **One blessed sync pattern + helper** folding edit events into a server-side
   data.frame; rewrite the demo around it. *(gap B — the "stable" in the question)*
5. ~~**Default events to include `afterChange`**~~ *(gap D — done, along with the row
   lifecycle events the grid never had)*; add key-column support for rowKey↔row
   mapping. *(gap C)*
6. **Vendor grid assets as a pinned `htmlDependency`** (dedup, offline, reproducible).
7. **Surface `validation` in `Column()`**; type-aware auto-columns. *(gaps E, F)*
8. **Add one shinytest2 smoke test** exercising a real edit, plus `testServer()` tests
   for proxy payloads.

Items 1–2 are small. Items 3–5 are the difference between "a grid you can render" and
"a grid an R user can trust to edit data" — they are where the package's stated mission
lives.
