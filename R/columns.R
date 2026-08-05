# Editor types toasteR accepts. TOAST UI Grid itself provides text, password,
# checkbox, radio and select, plus datePicker (whose JavaScript ships inside the
# Grid bundle). "number" is implemented by toasteR's own editor class in
# inst/assets/toasteR.js, because the Grid has no numeric editor of its own.
known_editors <- c(
  "text", "password", "checkbox", "radio", "select", "datePicker", "number"
)


#' Validate an `editor` argument
#'
#' Catches typos and non-existent editor names in R, where the error can name the
#' offending column, rather than letting the grid fail silently in the browser
#' the first time a user double-clicks a cell.
#'
#' @param editor The `editor` value supplied to [Column()].
#' @param name The column name, used in the error message.
#' @return `editor`, unchanged.
#' @keywords internal
#' @noRd
check_editor <- function(editor, name = NULL) {
  if (is.null(editor)) return(NULL)

  # js() values and custom editor classes are passed straight through.
  if (inherits(editor, "toasteR_js")) return(editor)

  type <- if (is.character(editor)) {
    editor
  } else if (is.list(editor)) {
    editor$type
  } else {
    NULL
  }

  # Only validate plain string types; anything else (a js() class, a list with a
  # non-character type) is the user reaching for the full Grid API.
  if (is.character(type) && length(type) == 1 && !inherits(type, "toasteR_js")) {
    if (!type %in% known_editors) {
      stop(
        sprintf(
          "Unknown editor \"%s\"%s. Available editors are: %s. For anything else, supply a custom editor class with js().",
          type,
          if (is.null(name)) "" else sprintf(" for column \"%s\"", name),
          paste0("\"", known_editors, "\"", collapse = ", ")
        ),
        call. = FALSE
      )
    }
  }

  editor
}


#' Define a TOAST UI Grid Column
#'
#' @description
#' Constructs a single TOAST UI Grid column definition suitable for use in
#' [renderGrid()]. It surfaces the most useful column options for Shiny
#' applications while allowing full access to the TOAST UI Grid column API via
#' `...` or `.opts`.
#'
#' @details
#' For the full list of column options, see the
#' \href{https://nhn.github.io/tui.grid/latest/tutorial-example01-basic}{TOAST UI Grid documentation}.
#' JavaScript callbacks (such as a `formatter`) must be wrapped using [js()] so
#' they are interpreted as executable functions in the browser.
#'
#' Editing is controlled entirely by `editor`: a column with an editor is
#' editable, a column without one is not. `editable` is convenience sugar on top
#' of that — `editable = TRUE` selects a text editor, `editable = FALSE` removes
#' whatever editor was supplied. It is never sent to the grid.
#'
#' @param header The column header text to display.
#' @param name The field name in the data corresponding to this column. This is
#'   the key TOAST UI Grid uses to look up each row's value, so it must match a
#'   column name in your `data.frame`.
#' @param editor Editor type, a list of the form `list(type = ..., options =
#'   ...)`, or a custom editor class via [js()]. Supplying this parameter
#'   implicitly enables editing. Valid types are `"text"`, `"password"`,
#'   `"checkbox"`, `"radio"`, `"select"`, `"datePicker"`, and `"number"`.
#'
#'   `"number"` is supplied by toasteR rather than by TOAST UI Grid: it renders
#'   an `input[type=number]` and returns a *numeric* value, so editing a numeric
#'   column does not turn it into text. It accepts `min`, `max` and `step` via
#'   `list(type = "number", options = list(min = 0, max = 10))`.
#'
#'   `"datePicker"` needs the date-picker stylesheet, which [gridOutput()] loads
#'   by default (see the `datePicker` argument of [grid_source()]).
#' @param sortable Logical. Whether the column can be sorted by clicking its
#'   header.
#' @param sortingType Sort direction to start with, `"asc"` or `"desc"`. Only
#'   meaningful when `sortable = TRUE`.
#' @param filter A filter type (e.g. `"text"`, `"number"`, `"select"`,
#'   `"date"`) or a filter option list. See the TOAST UI Grid filter docs.
#' @param formatter Formatter name or a JS function (use [js()]) that returns the
#'   HTML/text to display for each cell.
#' @param validation A named list of TOAST UI Grid validation rules applied to
#'   this column, checked as the user edits. Supported rules are:
#'
#'   - `required` — logical; the cell may not be left empty.
#'   - `dataType` — `"string"` or `"number"`.
#'   - `min`, `max` — numeric bounds (with `dataType = "number"`).
#'   - `regExp` — a pattern the value must match, supplied with [js()] as a
#'     JavaScript regular expression literal.
#'   - `unique` — logical; the value may not repeat within the column.
#'   - `validatorFn` — a [js()] function receiving `(value, row, columnName)`
#'     and returning `TRUE` (or `{valid, meta}`) when the value is acceptable.
#'
#'   Invalid cells are marked in the grid immediately. Call [gridValidate()] to
#'   read the current violations back into R before saving.
#' @param align Horizontal cell alignment: `"left"`, `"center"`, or `"right"`.
#' @param width Fixed column width in pixels (numeric) .
#' @param hidden Logical. Whether the column is hidden.
#' @param resizable Logical. Whether the user can resize this column.
#' @param editable Logical convenience switch. `TRUE` gives the column a text
#'   editor when no `editor` is supplied; `FALSE` strips any editor, making the
#'   column read-only. `NULL` (the default) leaves `editor` as given.
#' @param ... Additional named TOAST UI Grid column options.
#' @param .opts A named list of column options that can be reused
#'   programmatically. Values in `...` override matching keys in `.opts`.
#'
#' @return A one-element list wrapping a named list column definition. The
#'   wrapping lets [renderGrid()] flatten several `Column()` calls combined with
#'   `c()` into a proper JSON array.
#'
#' @examples
#' Column("Name", "name", editor = "text")
#' Column("Score", "score", editor = "number", sortable = TRUE)
#' Column("Active", "active", align = "center",
#'        formatter = js("(p) => p.value ? 'Yes' : 'No'"))
#'
#' # Reject empty names and scores outside 0-100 as they are typed
#' Column("Name",  "name",  editor = "text",
#'        validation = list(required = TRUE))
#' Column("Score", "score", editor = "number",
#'        validation = list(dataType = "number", min = 0, max = 100))
#'
#' @seealso [renderGrid()], [gridValidate()], [js()]
#' @export
Column <- function(
    header,
    name,
    editor = NULL,
    sortable = NULL,
    sortingType = NULL,
    filter = NULL,
    formatter = NULL,
    validation = NULL,
    align = NULL,
    width = NULL,
    hidden = NULL,
    resizable = NULL,
    editable = NULL,
    ...,
    .opts = list()
) {
  if (isTRUE(editable) && is.null(editor)) {
    editor <- "text"
  } else if (identical(editable, FALSE)) {
    # An explicit editable = FALSE wins over a supplied editor.
    editor <- NULL
  }

  editor <- check_editor(editor, name)

  # Note: `editable` is deliberately absent. TOAST UI Grid has no such column
  # option — editing is driven by the presence of `editor` — so emitting it
  # would just be noise in every payload.
  args <- list(
    header = header,
    name = name,
    editor = editor,
    sortable = sortable,
    sortingType = sortingType,
    filter = filter,
    formatter = formatter,
    validation = validation,
    align = align,
    width = width,
    hidden = hidden,
    resizable = resizable
  )

  # Merge with precedence ... > args > .opts. c() keeps duplicate names, so drop
  # earlier duplicates to keep the last (highest-precedence) value for each key.
  config <- c(.opts, Filter(Negate(is.null), args), list(...))
  config <- config[!duplicated(names(config), fromLast = TRUE)]

  # Tag the definition so flatten_columns() can recognise it without guessing
  # from its shape.
  list(structure(config, class = "toasteR_column"))
}
