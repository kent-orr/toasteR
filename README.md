# toasteR

<!-- badges: start -->
<!-- badges: end -->

**toasteR** makes it easy to embed [TOAST UI Grid](https://ui.toast.com/tui-grid)
tables and [TOAST UI Calendar](https://ui.toast.com/tui-calendar) calendars in
[Shiny](https://shiny.posit.co) applications, with first-class support for
editing and CRUD workflows.

It is a sibling of [tabulatoR](https://github.com/kent-orr/tabulatoR): the same
low-barrier, high-ceiling philosophy — start simple with defaults, then reach for
the full TOAST UI Grid API whenever you need it, without fighting the wrapper.

## Features

- Editable cells reported straight back to Shiny inputs
- Sorting, filtering, and formatting via the native Grid API
- In-place CRUD (`add` / `remove` / `reset` / `setValue` / `getData`) with no
  full re-render
- Raw JavaScript callbacks from R with [`js()`]
- Editing modes and modal event forms: `calendarMode()`, `calendarForm()`,
  `calendarField()`
- A calendar with the same shape: `calendarOutput()` / `renderCalendar()`, R
  `Date`/`POSIXct` columns handled for you, and in-place event CRUD
- No build step — TOAST UI assets are loaded from CDN at pinned, tested versions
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

## Calendar

The same wrapper approach applied to [TOAST UI Calendar](https://ui.toast.com/tui-calendar):
a data.frame of events in, gestures back out as Shiny inputs.

```r
events <- data.frame(
  id    = c("1", "2"),
  title = c("Kickoff", "Design review"),
  start = as.POSIXct(c("2026-08-05 09:00", "2026-08-06 13:00")),
  end   = as.POSIXct(c("2026-08-05 10:00", "2026-08-06 14:00"))
)

ui <- fluidPage(calendarOutput("cal"))

server <- function(input, output, session) {
  output$cal <- renderCalendar(
    isolate(events),
    view = "week",
    on = c("clickEvent", "selectDateTime", "beforeUpdateEvent")
  )

  observeEvent(input$next_week, calendarNavigate("cal", "next"))
}
```

`Date`/`POSIXct` columns are converted to ISO 8601 for you, and dates come back
as UTC ISO strings. Move around with `calendarSetView()`, `calendarNavigate()`
and `calendarSetDate()`; change what is drawn with `calendarAddEvent()`,
`calendarUpdateEvent()`, `calendarDeleteEvent()` and `calendarSetEvents()`. The
visible range is reported as `input$cal_range`, so you can load only the events
currently on screen.

> **R owns the data.** A drag, resize or delete in the browser is *reported*
> (`input$cal`) but not applied — TOAST UI Calendar asks permission first, and
> toasteR leaves it that way. Update your data.frame, then confirm the change
> with a proxy call. There is one copy of the truth and it lives in R.

### Editing modes and forms

Handling `input$cal` by hand is fine, but the common case — drag to create,
click to edit — is two calls. `calendarMode()` says what the user may do;
`calendarForm()` turns those gestures into Shiny modals.

```r
server <- function(input, output, session) {
  output$cal <- renderCalendar(isolate(events), view = "week",
                               mode = calendarMode("crud"))

  calendarForm(
    "cal",
    fields = c(calendarFields(), calendarField("location")),
    on_create = function(values) { ... },            # form saved on a new event
    on_update = function(values, event) { ... },     # form saved on an existing one
    on_delete = function(event) { ... },             # Delete pressed
    on_move   = function(changes, event) { ... }     # dragged or resized
  )
}
```

- **Drag over empty space** opens a create form, prefilled with the range dragged.
- **Click an event** opens the same form filled in, with Delete alongside Save.
- **Drag or resize an event** is applied directly — the gesture *is* the edit.
  Return `FALSE` from `on_move` to reject it and snap the event back.

`calendarFields()` gives you title, start, end, an all-day switch, a timezone
picker and a description. Add your own with `calendarField()`, which wraps any
Shiny input:

```r
calendarField("room", "Room", ui = selectInput,
              choices = rooms, value_arg = "selected")
```

`calendarForm()` needs nothing in your UI — the modal is built and shown from
the server — and it never writes to your data. Every path ends in one of your
handlers, and pushing the result back with `calendarAddEvent()` and friends
stays with you.

> **Timezones are explicit.** `renderCalendar()` and `calendarForm()` both
> default `tz` to the server's own zone, so the grid and the form agree about
> what `09:00` means and every viewer sees the same time. The date inputs report
> a wall clock and nothing else; the zone is applied in R, never read off the
> viewer's machine. Pass `tz = NULL` to `renderCalendar()` for a personal
> calendar that should render in each viewer's local zone instead.

## Runnable demo

Two tabs: the grid CRUD demo and the calendar demo.

```r
toasteR:::example()
```

Internal, and reachable by `:::` only — `example` is [`utils::example()`](https://rdrr.io/r/utils/example.html)
in every attached session, and masking it would be a poor trade for two colons.
Arguments go through to `shiny::runApp()`, so `toasteR:::example(display.mode = "showcase")`
puts the source beside the running app.

## License

MIT © Kent Orr
