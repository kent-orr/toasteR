#' Flatten nested definition lists into a flat list of objects
#'
#' Accepts the shapes users actually write: the output of one or more [Column()]
#' (or [Calendar()]) calls combined with `c()`, raw named lists, and lists of
#' either.
#'
#' Definitions produced by the constructors carry a marker class, so they are
#' recognised outright. Only genuinely unnamed containers are recursed into, so a
#' raw definition whose sole entry happens to be a list (e.g.
#' `list(filter = list(type = "select"))`) is not mistaken for a wrapper and
#' unwrapped into nonsense.
#'
#' @param items A list or vector that may contain nested definitions.
#' @param class The marker class applied by the constructor.
#' @return A flat, unnamed list of definition objects.
#' @keywords internal
#' @noRd
flatten_defs <- function(items, class) {
  result <- list()

  add <- function(item) {
    if (inherits(item, class)) {
      # Drop the marker class so jsonlite serializes a plain object.
      result[[length(result) + 1L]] <<- unclass(item)
      return(invisible(NULL))
    }

    if (is.list(item) && is.null(names(item))) {
      # An unnamed container: recurse into it.
      for (sub in item) add(sub)
      return(invisible(NULL))
    }

    result[[length(result) + 1L]] <<- item
    invisible(NULL)
  }

  for (i in seq_along(items)) add(items[[i]])

  # Return an unnamed list so it serializes as a JSON array.
  structure(result, names = NULL)
}


#' Flatten nested column lists into a flat list of column objects
#'
#' @param columns A list or vector that may contain nested column definitions.
#' @return A flat, unnamed list of column definition objects.
#' @keywords internal
#' @noRd
flatten_columns <- function(columns) {
  flatten_defs(columns, "toasteR_column")
}


#' Build the JSON payload consumed by the toasteR output binding
#'
#' Split out from [renderGrid()] so the config-building logic can be exercised
#' directly, without standing up a Shiny session.
#'
#' @inheritParams renderGrid
#' @param data A `data.frame`.
#' @param extra A list of additional config entries (the `...` of `renderGrid()`).
#' @return A JSON string.
#' @keywords internal
#' @noRd
grid_payload <- function(data,
                         columns = list(),
                         editable = TRUE,
                         autoColumns = TRUE,
                         options = list(),
                         events = NULL,
                         theme = NULL,
                         mode = gridMode("crud"),
                         extra = list(),
                         .opts = list()) {
  if (!is.data.frame(data)) {
    stop("renderGrid() expression must return a data.frame", call. = FALSE)
  }
  if (!is.null(mode) && !inherits(mode, "toasteR_grid_mode")) {
    stop("mode must be a gridMode() object, or NULL", call. = FALSE)
  }

  config <- list(data = rows_to_list(data))

  if (length(columns) > 0) {
    config$columns <- flatten_columns(columns)
  } else if (autoColumns) {
    config$columns <- unname(lapply(names(data), function(col) {
      col_def <- list(header = col, name = col)
      if (isTRUE(editable)) {
        col_def$editor <- "text"
      }
      col_def
    }))
  }

  # Merge with precedence ... > .opts > options > mode > base config. Drop
  # earlier duplicate names so the highest-precedence value wins (and no
  # duplicate JSON keys are emitted).
  config <- c(config, mode$options, options, .opts, extra)
  config <- config[!duplicated(names(config), fromLast = TRUE)]

  # The mode's events are the ones its affordances depend on, so they are added
  # rather than chosen between: a grid that offers a delete item always reports
  # the delete. `events` asks for anything extra on top.
  forwarded <- unique(c(mode$on, events))
  if (length(forwarded) == 0) forwarded <- NULL

  payload <- list(
    options = config,
    events = forwarded,
    theme = theme,
    actions = mode$actions
  )

  jsonlite::toJSON(payload, auto_unbox = TRUE, null = "null")
}


#' Render a TOAST UI Grid in Shiny
#'
#' @description
#' Creates a reactive TOAST UI Grid for use in Shiny applications. Assign the
#' result to an `output$<id>` slot whose UI counterpart is [gridOutput()].
#'
#' This is a thin wrapper around TOAST UI Grid. For the complete list of options
#' and features, see the
#' \href{https://nhn.github.io/tui.grid/latest/}{official TOAST UI Grid documentation}.
#'
#' @param expr A reactive expression that returns a `data.frame`. Returning
#'   `NULL` renders nothing and leaves any existing grid in place, so an
#'   expression gated on [shiny::req()] behaves the way it does elsewhere in
#'   Shiny rather than painting an error into the UI.
#' @param columns A vector (`c(...)`) or list of column definitions. Build them
#'   with [Column()], or pass raw named lists. Each element must be a list
#'   representing one column config (e.g. `list(name = "name", editor = "text")`).
#'   When omitted, columns are generated automatically (see `autoColumns`).
#' @param editable Logical. If `TRUE` (the default) and columns are
#'   auto-generated, every column gets a text editor. Ignored when explicit
#'   `columns` are supplied.
#' @param autoColumns Logical. If `TRUE` (the default) and no `columns` are
#'   supplied, columns are generated from the data frame's names. TOAST UI Grid
#'   requires a column definition, so this is generally left `TRUE` unless you
#'   pass explicit `columns`.
#' @param options A named list of additional TOAST UI Grid options (e.g.
#'   `bodyHeight`, `rowHeaders`, `pageOptions`, `columnOptions`). Merged into the
#'   grid constructor config. See
#'   \url{https://nhn.github.io/tui.grid/latest/Grid}.
#' @param events A character vector of event names to forward to Shiny *in
#'   addition* to the ones `mode` already implies (e.g. `"click"`, `"check"`,
#'   `"sort"`, `"selection"`). Each fired event sets `input$<outputId>` to a list
#'   containing an `action` field (the event name) plus the event's own fields.
#'   Defaults to `NULL`, i.e. exactly what the mode forwards. To forward nothing
#'   at all, use `mode = gridMode("readonly")`.
#' @param theme Optional TOAST UI Grid preset theme name applied via
#'   `Grid.applyTheme()`: one of `"default"`, `"striped"`, or `"clean"`.
#' @param mode A [gridMode()] object saying what the grid's users may do —
#'   insert rows, delete rows, edit cells — and, as a consequence, which events
#'   reach Shiny. Defaults to `gridMode("crud")`: the full cycle, with a
#'   right-click row menu and every change reported. Pass `NULL` to opt out of
#'   modes entirely and drive `events` by hand.
#' @param ... Additional named elements merged into the grid config. Later
#'   arguments override matching keys from `options`/`.opts`.
#' @param .opts A named list of additional grid config entries, useful for
#'   programmatic inclusion. Elements in `...` override matching keys in `.opts`.
#' @param env The environment in which to evaluate `expr`.
#' @param quoted Logical. Is `expr` already quoted? If not, it will be quoted.
#' @param outputArgs A list of arguments passed to [gridOutput()] when the render
#'   function is used in an interactive R Markdown document.
#'
#' @details
#' JavaScript callbacks (such as a column `formatter`) must be wrapped using
#' [js()] so they are interpreted as executable functions in the browser. Cell
#' *data* is never evaluated as JavaScript, so a value that happens to look like
#' a `js()` sentinel is rendered as ordinary text.
#'
#' **The full CRUD cycle is observable.** TOAST UI Grid itself fires no event
#' when a row is added or removed, so toasteR synthesizes `addRow`, `removeRow`
#' and `resetData` at the moment it makes the change — whether the user asked
#' for it from the row menu or [gridAddRow()] / [gridRemoveRow()] /
#' [gridResetData()] did. A removal reports the row as it was, and an insertion
#' reports the `rowKey` the browser assigned, which is otherwise unknowable from
#' R. See [gridMode()] for the full list of events and their fields.
#'
#' @return A Shiny render function, suitable for assigning to an output slot.
#'
#' @examples
#' \dontrun{
#' library(shiny)
#' library(toasteR)
#'
#' ui <- fluidPage(
#'   gridOutput("grid"),
#'   verbatimTextOutput("evt")
#' )
#'
#' server <- function(input, output, session) {
#'   output$grid <- renderGrid(head(mtcars), editable = TRUE)
#'
#'   # Right-click a row to insert or delete one; every change — including the
#'   # ones this server makes itself — arrives here.
#'   output$evt <- renderPrint(str(input$grid))
#' }
#'
#' shinyApp(ui, server)
#' }
#'
#' @seealso [gridOutput()], [gridMode()], [Column()], [js()], [gridAddRow()]
#' @export
renderGrid <- function(
    expr,
    columns = c(),
    editable = TRUE,
    autoColumns = TRUE,
    options = list(),
    events = NULL,
    theme = NULL,
    mode = gridMode("crud"),
    ...,
    .opts = list(),
    env = parent.frame(),
    quoted = FALSE,
    outputArgs = list()) {

  func <- shiny::exprToFunction(expr, env, quoted)
  extra <- list(...)

  shiny::createRenderFunction(
    func,
    transform = function(data, session, name, ...) {
      # NULL means "nothing to show yet"; the binding leaves the grid alone.
      if (is.null(data)) return(NULL)

      grid_payload(
        data,
        columns = columns,
        editable = editable,
        autoColumns = autoColumns,
        options = options,
        events = events,
        theme = theme,
        mode = mode,
        extra = extra,
        .opts = .opts
      )
    },
    outputFunc = gridOutput,
    outputArgs = outputArgs
  )
}
