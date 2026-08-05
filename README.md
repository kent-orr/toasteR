# toasteR

<!-- badges: start -->
<!-- badges: end -->

**toasteR** makes it easy to embed [TOAST UI Grid](https://ui.toast.com/tui-grid)
tables in [Shiny](https://shiny.posit.co) applications, with first-class support
for editing and CRUD workflows.

It is a sibling of [tabulatoR](https://github.com/kent-orr/tabulatoR): the same
low-barrier, high-ceiling philosophy — start simple with defaults, then reach for
the full TOAST UI Grid API whenever you need it, without fighting the wrapper.

## Features

- Editable cells reported straight back to Shiny inputs, **with their R types
  intact** — a numeric column stays numeric after an edit
- One server-side `data.frame` that stays in sync with the grid (`gridSync()`),
  so there is never a question of which copy of your data is real
- Type-aware columns out of the box: numeric editors for numerics, a picker for
  `Date`, a `select` of the levels for factors
- Address rows by *your* primary key, not the grid's internal `rowKey`
- Per-column `validation` checked as the user types
- In-place CRUD (`add` / `remove` / `reset` / `setValue` / `getData`) with no
  full re-render
- Sorting, filtering, and formatting via the native Grid API
- Raw JavaScript callbacks from R with [`js()`]
- No build step — TOAST UI Grid is loaded from CDN at a pinned, tested version
  (override with `gridOutput("grid", version = "4.21.22")`)

## Installation

```r
# install.packages("remotes")
remotes::install_github("kent-orr/toasteR")
```

## Quick start

```r
library(shiny)
library(toasteR)

ui <- fluidPage(
  gridOutput("grid"),
  verbatimTextOutput("evt")
)

server <- function(input, output, session) {
  output$grid <- renderGrid(head(mtcars), editable = TRUE)
  output$evt  <- renderPrint(str(input$grid))
}

shinyApp(ui, server)
```

Edit a cell and the change arrives in `input$grid` as a list with `action`
(`"afterChange"`), `rowKey`, `columnName`, and `value` — plus a `changes` list,
which is what a clipboard paste of several cells arrives as. The same value is
also set on `input$grid_afterChange`, so an observer can watch one event without
filtering on `action`.

Columns are generated from the data frame's types: `mpg` and `cyl` get the
numeric editor and right alignment, a logical column gets a TRUE/FALSE picker, a
factor gets a `select` of its levels, and a `Date` gets a date picker. The car
names in `row.names(mtcars)` are surfaced as a `rowname` column rather than
quietly dropped (`renderGrid(df, rownames = FALSE)` to opt out).

## Editing: one copy of the data

A grid gives you two copies of your data — the browser's and R's — and they
drift the moment a user edits a cell. Re-rendering to catch up destroys the
widget, taking the scroll position, sort order, and any unsaved edit with it.

`gridSync()` settles it. Render once, and read the reactive it returns:

```r
server <- function(input, output, session) {
  people <- data.frame(
    id     = c("p1", "p2", "p3"),
    name   = c("Ada", "Alan", "Grace"),
    score  = c(91, 88, 99),
    active = c(TRUE, TRUE, FALSE)
  )

  # The single source of truth.
  current <- gridSync("grid", people, key = "id")

  # Rendered once — never from current().
  output$grid <- renderGrid(people, key = "id")

  output$mean <- renderText(mean(current()$score))   # numeric, always
  observeEvent(input$save, write_to_db(current()))
}
```

`current()` is a real `data.frame` with its original column classes. Edits,
pastes, and rows added or removed through the proxy functions are all folded in;
only the changed cells cross the wire.

If you would rather pull a snapshot on demand, `gridGetData()` still works — put
the result through `grid_to_df()` to get the types back:

```r
observeEvent(input$save, gridGetData("grid"))
observeEvent(input$grid_data, {
  df <- grid_to_df(input$grid_data, "grid")   # typed, NAs where cells are empty
})
```

## Custom columns

```r
output$grid <- renderGrid(
  df,
  key = "id",
  columns = c(
    Column("Name",  "name",  editor = "text",
           validation = list(required = TRUE)),
    Column("Score", "score", editor = "number", sortable = TRUE,
           validation = list(dataType = "number", min = 0, max = 100)),
    Column("Active", "active",
           formatter = js("(p) => p.value ? 'Yes' : 'No'"))
  )
)
```

Available editors are `"text"`, `"password"`, `"checkbox"`, `"radio"`,
`"select"`, `"datePicker"`, and `"number"`. An unrecognised name is an error in
R, rather than a cell that silently refuses to open in the browser.

> **`"number"` is toasteR's own.** TOAST UI Grid has no numeric editor, so
> toasteR supplies one. It renders an `input[type=number]` (accepting `min`,
> `max`, and `step` via `list(type = "number", options = ...)`) and returns a
> **numeric** value, so editing a numeric column doesn't quietly turn it into
> text. Every other editor is the grid's own.

Invalid cells are flagged in the grid as they are typed. Call `gridValidate()`
before saving to find out whether anything is still wrong:

```r
observeEvent(input$save, gridValidate("grid"))
observeEvent(input$grid_validation, {
  if (length(input$grid_validation) > 0) {
    showNotification("Fix the highlighted cells first.", type = "error")
  } else {
    write_to_db(current())
  }
})
```

## CRUD from the server

```r
observeEvent(input$add,    gridAddRow("grid", data.frame(id = "p4", name = "New", score = 0)))
observeEvent(input$delete, gridRemoveRow("grid", key = input$grid$key))
observeEvent(input$reload, gridResetData("grid", fresh_data()))
observeEvent(input$save,   gridGetData("grid"))  # -> input$grid_data
```

> **rowKey vs. your key.** TOAST UI Grid identifies rows by an internal `rowKey`
> that means nothing in R. Render with `key = "id"` and every reported change
> also carries `key` — the value of that column for the changed row — and
> `gridRemoveRow()` / `gridSetValue()` accept `key = ` in place of `rowKey`. You
> never have to track the grid's numbering. Without a key column, `rowKey` is
> still there and still works; it just stops lining up with your rows once rows
> are added or removed.

## Runnable demo

```r
shiny::runApp(system.file("examples/crud", package = "toasteR"))
```

## License

MIT © Kent Orr
