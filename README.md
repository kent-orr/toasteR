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

- Editable cells reported straight back to Shiny inputs
- Sorting, filtering, and formatting via the native Grid API
- In-place CRUD (`add` / `remove` / `reset` / `setValue` / `getData`) with no
  full re-render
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
(`"editingFinish"`), `rowKey`, `columnName`, and `value`.

## Custom columns

```r
output$grid <- renderGrid(
  df,
  columns = c(
    Column("Name",  "name",  editor = "text"),
    Column("Score", "score", editor = "number", sortable = TRUE),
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

## CRUD from the server

```r
observeEvent(input$add,    gridAddRow("grid", data.frame(name = "New", score = 0)))
observeEvent(input$delete, gridRemoveRow("grid", input$grid$rowKey))
observeEvent(input$reload, gridResetData("grid", fresh_data()))
observeEvent(input$save,   gridGetData("grid"))  # -> input$grid_data
```

> **rowKey vs. index.** TOAST UI Grid identifies rows by an internal `rowKey`
> (assigned automatically, stable across sorting/filtering), **not** by
> positional index. Read the `rowKey` from a forwarded event
> (`input$grid$rowKey`) and pass that same value back to `gridRemoveRow()` /
> `gridSetValue()`.

## Runnable demo

```r
shiny::runApp(system.file("examples/crud", package = "toasteR"))
```

## License

MIT © Kent Orr
