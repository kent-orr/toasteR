#' Flatten nested column lists into a flat list of column objects
#'
#' Accepts the shapes users actually write: the output of one or more [Column()]
#' calls combined with `c()`, raw named lists, and lists of either.
#'
#' Column definitions produced by [Column()] carry a `"toasteR_column"` class, so
#' they are recognised outright. Raw definitions are identified by having a
#' `name` element — the one field TOAST UI Grid requires of every column. Only
#' genuinely unnamed containers are recursed into, so a raw definition whose sole
#' entry happens to be a list (e.g. `list(filter = list(type = "select"))`) is no
#' longer mistaken for a wrapper and unwrapped into nonsense.
#'
#' @param columns A list or vector that may contain nested column definitions.
#' @return A flat, unnamed list of column definition objects.
#' @keywords internal
#' @noRd
flatten_columns <- function(columns) {
  result <- list()

  add <- function(item) {
    if (inherits(item, "toasteR_column")) {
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

  for (i in seq_along(columns)) add(columns[[i]])

  # Return an unnamed list so it serializes as a JSON array.
  structure(result, names = NULL)
}


#' Surface a data.frame's row names as an ordinary column
#'
#' `head(mtcars)` carries the car names in `row.names()`, and JSON has nowhere to
#' put them — so by default they vanished, taking the most interesting column of
#' the example with them.
#'
#' Row names are only worth surfacing when they are genuinely character labels.
#' A subset like `iris[c(3, 7), ]` carries integer row names, which are just the
#' original positions and would show up as a spurious column.
#'
#' @param data A data.frame.
#' @param rownames `NULL` (auto: include character row names), `FALSE`, `TRUE`
#'   (include as `"rowname"`), or the column name to use.
#' @return `data`, possibly with a row-name column prepended.
#' @keywords internal
#' @noRd
with_rownames <- function(data, rownames = NULL) {
  auto <- is.null(rownames)
  if (identical(rownames, FALSE)) return(data)

  labels <- attr(data, "row.names")
  if (auto && !is.character(labels)) return(data)

  name <- if (is.character(rownames) && nzchar(rownames)) rownames else "rowname"

  if (name %in% names(data)) {
    if (auto) return(data)
    stop(
      sprintf("Cannot add row names as \"%s\": the data already has a column of that name.", name),
      call. = FALSE
    )
  }

  first <- data.frame(as.character(labels), stringsAsFactors = FALSE)
  names(first) <- name

  out <- cbind(first, data)
  row.names(out) <- NULL
  out
}


#' Build an auto-generated column definition from an R column type
#'
#' An R user thinks in typed columns, and the type is free at render time: a
#' logical column should offer TRUE/FALSE, a factor should offer its levels, a
#' numeric column should get the numeric editor (and right alignment), and a
#' Date should get a date picker. Handing every column a text editor throws all
#' of that away.
#'
#' @param name The column name.
#' @param info A type descriptor from [column_types()].
#' @param editable Logical, whether to attach an editor.
#' @return A column definition list.
#' @keywords internal
#' @noRd
auto_column <- function(name, info, editable = TRUE) {
  col <- list(header = name, name = name)
  type <- if (is.null(info)) "character" else info$type

  if (type %in% c("double", "integer")) col$align <- "right"

  if (!isTRUE(editable)) return(col)

  col$editor <- switch(type,
    double = "number",
    integer = list(type = "number", options = list(step = 1)),
    logical = list(
      type = "select",
      options = list(listItems = list(
        list(text = "TRUE", value = TRUE),
        list(text = "FALSE", value = FALSE)
      ))
    ),
    factor = if (length(info$levels) > 0) {
      list(
        type = "select",
        options = list(listItems = unname(lapply(info$levels, function(l) {
          list(text = l, value = l)
        })))
      )
    } else {
      "text"
    },
    Date = "datePicker",
    POSIXct = list(
      type = "datePicker",
      options = list(format = "yyyy-MM-dd HH:mm", timePicker = TRUE)
    ),
    "text"
  )

  col
}


#' Build the payload consumed by the toasteR output binding
#'
#' Split out from [renderGrid()] so the config-building logic can be exercised
#' directly, without standing up a Shiny session.
#'
#' @inheritParams renderGrid
#' @param data A `data.frame`.
#' @param extra A list of additional config entries (the `...` of `renderGrid()`).
#' @return A list with `options`, `events`, `theme`, `types` and `key` entries.
#' @keywords internal
#' @noRd
grid_payload <- function(data,
                         columns = list(),
                         editable = TRUE,
                         autoColumns = TRUE,
                         options = list(),
                         events = "afterChange",
                         theme = NULL,
                         key = NULL,
                         rownames = NULL,
                         extra = list(),
                         .opts = list()) {
  if (!is.data.frame(data)) {
    stop("renderGrid() expression must return a data.frame", call. = FALSE)
  }

  data <- with_rownames(data, rownames)

  if (!is.null(key)) {
    if (!is.character(key) || length(key) != 1) {
      stop("`key` must be a single column name.", call. = FALSE)
    }
    if (!key %in% names(data)) {
      stop(
        sprintf(
          "`key` column \"%s\" is not in the data. Available columns: %s.",
          key, paste(names(data), collapse = ", ")
        ),
        call. = FALSE
      )
    }
  }

  types <- column_types(data)
  config <- list(data = rows_to_list(data))

  if (length(columns) > 0) {
    config$columns <- flatten_columns(columns)
    config$columns <- ensure_key_column(config$columns, key)
  } else if (autoColumns) {
    config$columns <- unname(lapply(names(data), function(col) {
      auto_column(col, types[[col]], editable)
    }))
  }

  # Merge with precedence ... > .opts > options > base config. Drop earlier
  # duplicate names so the highest-precedence value wins (and no duplicate JSON
  # keys are emitted).
  config <- c(config, options, .opts, extra)
  config <- config[!duplicated(names(config), fromLast = TRUE)]

  list(
    options = config,
    events = events,
    theme = theme,
    # Shipped alongside the config rather than inside it: the binding uses these
    # to coerce edited values back to their R types and to report the key value
    # of every edited row. They are never handed to the Grid constructor.
    types = types,
    key = key
  )
}


#' Make sure the key column reaches the browser
#'
#' The binding reads a row's key straight out of the grid, so the key must be a
#' column the grid actually knows about. When the user supplied explicit columns
#' and left the key out, add it hidden rather than failing.
#' @keywords internal
#' @noRd
ensure_key_column <- function(cols, key) {
  if (is.null(key)) return(cols)
  has_key <- any(vapply(cols, function(col) {
    identical(col[["name"]], key)
  }, logical(1)))
  if (has_key) return(cols)
  c(cols, list(list(header = key, name = key, hidden = TRUE)))
}


#' Serialize a grid payload
#' @keywords internal
#' @noRd
grid_json <- function(payload) {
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
#' @param events A character vector of TOAST UI Grid event names to forward to
#'   Shiny as input values (e.g. `"afterChange"`, `"editingFinish"`, `"click"`,
#'   `"check"`). Each fired event sets `input$<outputId>` — and also
#'   `input$<outputId>_<eventName>`, so observers can listen for one event
#'   without filtering on `action`.
#'
#'   Defaults to `"afterChange"`, which is the event that actually means "a cell
#'   changed": it covers typed edits, clipboard paste, and deletion, and it does
#'   *not* fire when an edit ends without changing anything.
#'   `"editingFinish"` — the previous default — misses paste entirely. Pass
#'   `NULL` to forward nothing.
#' @param theme Optional TOAST UI Grid preset theme name applied via
#'   `Grid.applyTheme()`: one of `"default"`, `"striped"`, or `"clean"`.
#' @param key Optional name of a column holding your own row identifier (a
#'   primary key). TOAST UI Grid addresses rows by an internal `rowKey` that
#'   means nothing in R; when `key` is set, every forwarded change also carries
#'   `key`, the value of that column for the changed row, so edits can be joined
#'   back to your data without bookkeeping. If explicit `columns` are supplied
#'   and none of them is the key column, a hidden one is added.
#' @param rownames Controls whether `row.names(data)` are surfaced as a column.
#'   `NULL` (the default) includes them when they are real character labels (as
#'   in `mtcars`) and ignores them when they are just positions. `FALSE` never
#'   includes them, `TRUE` includes them as `"rowname"`, and a string uses that
#'   column name.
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
#' # Types survive the round trip
#'
#' `renderGrid()` records each column's R class and ships it with the payload.
#' Numeric and logical values therefore arrive back in `input$<outputId>` as
#' numbers and booleans rather than as the strings a text editor produces, and
#' [grid_to_df()] uses the same record to rebuild a fully typed `data.frame`
#' from [gridGetData()]. Auto-generated columns use the type too: numeric
#' columns get the numeric editor and right alignment, logicals and factors get
#' a `select` of their possible values, and `Date`/`POSIXct` columns get a date
#' picker.
#'
#' # Which copy of the data is real
#'
#' Rendering a grid and mutating it with the proxy functions gives you two
#' copies of the data — the browser's and R's — which drift apart the moment a
#' user edits a cell. [gridSync()] is the answer: it folds every change back
#' into a server-side `data.frame` and hands you a reactive holding the current
#' state, so there is one copy that is real.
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
#'   output$evt <- renderPrint(str(input$grid))
#' }
#'
#' shinyApp(ui, server)
#' }
#'
#' @seealso [gridOutput()], [Column()], [js()], [gridSync()], [grid_to_df()],
#'   [gridAddRow()]
#' @export
renderGrid <- function(
    expr,
    columns = c(),
    editable = TRUE,
    autoColumns = TRUE,
    options = list(),
    events = "afterChange",
    theme = NULL,
    key = NULL,
    rownames = NULL,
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

      payload <- grid_payload(
        data,
        columns = columns,
        editable = editable,
        autoColumns = autoColumns,
        options = options,
        events = events,
        theme = theme,
        key = key,
        rownames = rownames,
        extra = extra,
        .opts = .opts
      )

      # Remember the types so grid_to_df() can restore them from the rows the
      # browser sends back, without having to trust the browser to report them.
      register_grid_types(session, name, payload$types)

      grid_json(payload)
    },
    outputFunc = gridOutput,
    outputArgs = outputArgs
  )
}
