#' Flatten nested column lists into a flat list of column objects
#'
#' @param columns A list or vector that may contain nested column definitions,
#'   e.g. the output of one or more [Column()] calls combined with `c()`.
#' @return A flat, unnamed list of column definition objects.
#' @keywords internal
#' @noRd
flatten_columns <- function(columns) {
  if (length(columns) == 0) {
    return(structure(list(), names = NULL))
  }

  result <- list()

  for (i in seq_along(columns)) {
    item <- columns[[i]]

    # Unwrap single-element lists that contain the actual column definition.
    # This handles Column() output: list(list(header = ..., name = ...)).
    while (is.list(item) && length(item) == 1 && is.list(item[[1]])) {
      item <- item[[1]]
    }

    result[[length(result) + 1]] <- item
  }

  # Return an unnamed list so it serializes as a JSON array.
  structure(result, names = NULL)
}


#' Render a TOAST UI Grid in Shiny
#'
#' @description
#' Creates a reactive TOAST UI Grid for use in Shiny applications. Returns a
#' function that produces the JSON payload consumed by the toasteR JavaScript
#' output binding.
#'
#' This is a thin wrapper around TOAST UI Grid. For the complete list of options
#' and features, see the
#' \href{https://nhn.github.io/tui.grid/latest/}{official TOAST UI Grid documentation}.
#'
#' @param expr A reactive expression that returns a `data.frame`.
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
#' @param events A character vector of TOAST UI Grid event names to forward to
#'   Shiny as input values (e.g. `"editingFinish"`, `"afterChange"`, `"click"`,
#'   `"check"`). Each fired event sets `input$<outputId>` to a list containing an
#'   `action` field (the event name) plus the event's own fields. Defaults to
#'   `"editingFinish"` so cell edits are reported out of the box. Pass `NULL` to
#'   forward nothing.
#' @param theme Optional TOAST UI Grid preset theme name applied via
#'   `Grid.applyTheme()`: one of `"default"`, `"striped"`, or `"clean"`.
#' @param ... Additional named elements merged into the grid config. Later
#'   arguments override matching keys from `options`/`.opts`.
#' @param .opts A named list of additional grid config entries, useful for
#'   programmatic inclusion. Elements in `...` override matching keys in `.opts`.
#' @param env The environment in which to evaluate `expr`.
#' @param quoted Logical. Is `expr` already quoted? If not, it will be quoted.
#'
#' @details
#' JavaScript callbacks (such as a column `formatter`) must be wrapped using
#' [js()] so they are interpreted as executable functions in the browser.
#'
#' @return A function that returns a JSON string to be passed to the toasteR
#'   output binding.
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
#'   output$evt <- renderPrint(str(input$grid))
#' }
#'
#' shinyApp(ui, server)
#' }
#'
#' @seealso [gridOutput()], [Column()], [js()], [gridAddRow()]
#' @export
renderGrid <- function(
    expr,
    columns = c(),
    editable = TRUE,
    autoColumns = TRUE,
    options = list(),
    events = "editingFinish",
    theme = NULL,
    ...,
    .opts = list(),
    env = parent.frame(),
    quoted = FALSE) {

  func <- shiny::exprToFunction(expr, env, quoted)

  function() {
    data <- func()
    if (!is.data.frame(data)) stop("Reactive must return a data.frame")

    # Convert to a list of rows (each row a named list, not a data.frame).
    data_list <- lapply(seq_len(nrow(data)), function(i) {
      as.list(data[i, , drop = FALSE])
    })

    config <- list(data = data_list)

    if (length(columns) > 0) {
      cols <- flatten_columns(columns)
      config$columns <- unname(cols)
    } else if (autoColumns) {
      config$columns <- unname(lapply(names(data), function(col) {
        col_def <- list(header = col, name = col)
        if (isTRUE(editable)) {
          col_def$editor <- "text"
        }
        col_def
      }))
    }

    # Merge with precedence ... > .opts > options > base config. Drop earlier
    # duplicate names so the highest-precedence value wins (and no duplicate JSON
    # keys are emitted).
    config <- c(config, options, .opts, list(...))
    config <- config[!duplicated(names(config), fromLast = TRUE)]

    payload <- list(
      options = config,
      events = events,
      theme = theme
    )

    jsonlite::toJSON(payload, auto_unbox = TRUE, null = "null")
  }
}
