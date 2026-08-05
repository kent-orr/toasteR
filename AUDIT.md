# toasteR audit — table editing in Shiny for R-native users

*Scope: full source review of the package as of `06dae35` ("initial commit"), focused on
one question: how well suited is toasteR, today, for making table editing in Shiny
intuitive and stable for R-native users?*

*Update: the seven bugs below, and the seven architectural gaps after them, have since
been addressed with tests. The findings are kept as written — the "Fixed" / "Closed"
notes record what changed.*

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

The bugs are now fixed, and so are the gaps. An edit round-trips with its type intact,
`gridSync()` is the one documented answer to "which copy of my data is real", and a key
column bridges rowKey back to a row of the user's data.frame. The README's promise
("first-class support for editing and CRUD workflows") and the implementation now agree.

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
> skipped when node is absent).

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

> **Status: all closed.** Each gap below carries a "Closed" note describing what
> was built. The R suite covers the type map, `grid_to_df()`, `gridSync()`'s
> change folding (through `shiny::testServer()`), type-aware auto-columns, the key
> column, and row names; `tests/js/test-binding.js` covers value coercion, the
> normalized event shape, key resolution in both directions, validation, and the
> sync channel.

These were not bugs; they were the missing half of the editing story. An R-native user
thinks in data.frames with typed columns. toasteR handed them JSON-shaped lists with
stringly-typed values and asked them to reconcile two diverging copies of their data by
hand.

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

**Closed.** `renderGrid()` now captures each column's class (`R/types.R`) and ships the
map beside the config. The binding uses it to coerce edited values before they reach
Shiny, so `input$grid$value` is `92`, not `"92"`; `getData()` is coerced the same way.
`grid_to_df()` rebuilds a fully typed data.frame on the R side — including `Date`,
`POSIXct` and factor columns, which have no JSON representation — turns absent cells
into `NA` instead of erroring, and drops the grid's internal bookkeeping fields.
`renderGrid()` records the types it sent, so `grid_to_df(input$grid_data, "grid")` needs
nothing else; a `template` data.frame works outside a session.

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

**Closed.** Server-authoritative is the blessed pattern, and `gridSync()` (`R/sync.R`)
implements it: it returns a reactive holding the current data.frame, folding in every
change the browser reports, keyed by the user's own key column. Only changed cells cross
the wire; after `gridAddRow()`/`gridRemoveRow()`/`gridResetData()` — which change *which*
rows exist, and which no per-cell event describes — the binding resends the full set to a
private `_sync` input. That resend is opt-in per grid, so grids nobody syncs never pay
for it, and it survives a re-render. Passing a reactive as the source makes a new value
reset the tracked state, which is the one moment re-rendering is correct. The demo app is
rewritten around it and prints the synced data.frame next to the grid.

### C. rowKey is a browser concept with no bridge back to R

`rowKey` is assigned by the grid, is not a positional index, and after sorts/adds/
removes an R user has no way to map it back to a row of their data.frame short of
manual bookkeeping. The docs explain rowKey honestly (good), but explanation isn't a
bridge. **Fix:** support an id column (`renderGrid(df, key = "id")`) that toasteR
carries through events and `gridGetData()` output, so users join on their own keys.

**Closed.** `renderGrid(df, key = "id")` builds the bridge in both directions. Outbound,
every reported change carries `key`, read out of the grid at the moment of the event, so
it is correct after sorts, adds and removes; if explicit columns omit the key, a hidden
one is added so the value is there to read. Inbound — the half that would otherwise have
stayed a one-way street — `gridRemoveRow()` and `gridSetValue()` accept `key =` in place
of `rowKey`, and the binding resolves it against the key column. An unmatched key warns
rather than acting on the wrong row.

### D. Default event coverage misses real edits

`events = "editingFinish"` (`R/render.R:107`) misses clipboard paste (which fires
`afterChange`, not `editingFinish`) and checkbox/`check` interactions — so a user who
pastes a value sees nothing arrive in R, and it also fires when an edit ends *without*
a change. For an editing-first package, default to `afterChange` (or both), and
consider per-event inputs (`input$grid_editingFinish`) instead of multiplexing through
one input with an `action` discriminator.

**Closed.** The default is now `"afterChange"`, which covers typed edits, clipboard paste
and deletion and does not fire when nothing changed. Rather than trade one event shape
for another, the binding normalizes: every change event carries a `changes` list, and a
single-cell change is also flattened onto the event, so `input$grid$rowKey`/`$columnName`/
`$value` read exactly as before while a paste arrives whole. Events are additionally
published as `input$<id>_<eventName>`, so an observer can watch one event without
filtering on `action` — the multiplexed input stays for those who prefer it.

### E. No validation story

tui.grid has a rich column `validation` option (required, dataType, min/max, regExp,
validatorFn) — arguably the most important editing feature for "stable" — and `Column()`
doesn't surface it (reachable only via `...`, undocumented). The only revert tool is
manual `gridSetValue()` after the fact, which flashes the invalid value first.

**Closed.** `Column(validation = ...)` is a documented parameter with every supported
rule spelled out, and `gridValidate()` reports the current violations to
`input$<id>_validation` (rowKey plus the offending columns) so a save can be refused
before it happens rather than corrected after. The demo models exactly that.

### F. Auto-columns ignore R types

`renderGrid(df, editable = TRUE)` gives **every** column a text editor
(`R/render.R:131-137`) — numeric, logical, factor, Date alike. The R-native expectation
is type-aware defaults: checkbox for logical, `select` populated from factor levels,
number(-validated) for numeric, datePicker for Date. The information is free at render
time; using it would be the single biggest "intuitive" win per line of code.

**Closed.** Auto-generated columns are built from the type map: `number` for numeric
(with `step = 1` for integers) plus right alignment, a TRUE/FALSE `select` for logicals,
a `select` of the levels for factors, `datePicker` for `Date`, and a date-time picker for
`POSIXct`. Alignment applies whether or not the column is editable.

### G. Small ergonomics

- `head(mtcars)` in the README quietly drops rownames — the car names, i.e. the most
  interesting column. Surface rownames as a column (or document the loss).
- `gridGetData()`'s request/response-via-`input$grid_data` is unfamiliar to R users;
  fine as a mechanism, but it needs the type-restoring helper from (A) to be usable.

**Closed.** `renderGrid()` surfaces row names as a leading column when they are genuine
character labels, and ignores them when they are just positions (`iris[c(3, 7), ]` gets
no spurious column). `rownames = FALSE`/`TRUE`/`"car"` overrides the choice. And
`gridGetData()` now pairs with `grid_to_df()`, which is what makes it usable — the README
and its own examples point at it instead of the `rbind`/`as.data.frame` pattern that
dropped classes and broke on missing cells.

---

## Test coverage

122 lines of tests cover R-side serialization only. Untested: all four proxy functions
(payloads are testable today with `shiny::testServer()`), everything in `toasteR.js`,
and any actual browser behavior — despite `shinytest2` already sitting in `Suggests`.
The `editor = "number"` bug is exactly the class of failure a single shinytest2 smoke
test (render → edit a cell → assert `input$grid`) would have caught: the current tests
assert that broken config serializes correctly.

**Since addressed.** The R suite now covers payload construction, column validation, the
type map, `grid_to_df()`, every proxy payload, and `gridSync()`'s edit folding driven
through `shiny::testServer()`. `tests/js/test-binding.js` drives the binding in a stubbed
realm (24 cases, run from `tests/testthat/test-js-binding.R`, skipped when node is
absent). A real-browser `shinytest2` smoke test is still the honest remaining gap: the
node harness stubs `tui.Grid`, so it proves toasteR hands the Grid the right config and
handles what the Grid hands back, not that the Grid agrees.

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
5. **Default events to include `afterChange`**; add key-column support for
   rowKey↔row mapping. *(gaps C, D)*
6. **Vendor grid assets as a pinned `htmlDependency`** (dedup, offline, reproducible).
7. **Surface `validation` in `Column()`**; type-aware auto-columns. *(gaps E, F)*
8. **Add one shinytest2 smoke test** exercising a real edit, plus `testServer()` tests
   for proxy payloads.

Items 1–2 are small. Items 3–5 are the difference between "a grid you can render" and
"a grid an R user can trust to edit data" — they are where the package's stated mission
lives.

**Where this list stands.** Items 1–5 and 7 are done, and item 8's `testServer()` half is
done. Two things from the original list are deliberately still outstanding:

- **Vendoring the grid assets** (item 6). The dependencies are real `htmlDependency()`
  objects at a pinned version now, so the dedup and reproducibility halves are in hand,
  but the ~250KB of upstream JS/CSS still comes from the CDN — fetching and committing it
  needs network access this environment does not have. Offline and air-gapped
  installations remain unsupported.
- **A `shinytest2` smoke test** (the browser half of item 8). The node harness stubs
  `tui.Grid`, which is enough to pin down toasteR's own behaviour on both sides of the
  boundary, but nothing here has yet driven a real browser through render → edit → assert.
