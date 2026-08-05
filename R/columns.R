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
#' Supplying `editor` implicitly enables editing. If `editable = TRUE` and no
#' `editor` is provided, a plain text editor (`editor = "text"`) is used.
#'
#' @param header The column header text to display.
#' @param name The field name in the data corresponding to this column. This is
#'   the key TOAST UI Grid uses to look up each row's value, so it must match a
#'   column name in your `data.frame`.
#' @param editor Editor type (`"text"`, `"number"`, `"checkbox"`, `"radio"`,
#'   `"select"`, `"datePicker"`), a list of the form
#'   `list(type = ..., options = ...)`, or a JS function via [js()]. Supplying
#'   this parameter implicitly enables editing.
#' @param sortable Logical. Whether the column can be sorted by clicking its
#'   header.
#' @param sortingType Sort direction to start with, `"asc"` or `"desc"`. Only
#'   meaningful when `sortable = TRUE`.
#' @param filter A filter type (e.g. `"text"`, `"number"`, `"select"`,
#'   `"date"`) or a filter option list. See the TOAST UI Grid filter docs.
#' @param formatter Formatter name or a JS function (use [js()]) that returns the
#'   HTML/text to display for each cell.
#' @param align Horizontal cell alignment: `"left"`, `"center"`, or `"right"`.
#' @param width Fixed column width in pixels (numeric) .
#' @param hidden Logical. Whether the column is hidden.
#' @param resizable Logical. Whether the user can resize this column.
#' @param editable Logical. If `TRUE`, cells are editable. When `TRUE` and
#'   `editor` is `NULL`, a text editor is used.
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
#' @seealso [renderGrid()], [js()]
#' @export
Column <- function(
    header,
    name,
    editor = NULL,
    sortable = NULL,
    sortingType = NULL,
    filter = NULL,
    formatter = NULL,
    align = NULL,
    width = NULL,
    hidden = NULL,
    resizable = NULL,
    editable = FALSE,
    ...,
    .opts = list()
) {
  editable_missing <- missing(editable)
  editor_missing <- missing(editor)

  if (!editor_missing && editable_missing) {
    editable <- TRUE
  }

  if (isTRUE(editable) && editor_missing) {
    editor <- "text"
  }

  args <- list(
    header = header,
    name = name,
    editor = editor,
    sortable = sortable,
    sortingType = sortingType,
    filter = filter,
    formatter = formatter,
    align = align,
    width = width,
    hidden = hidden,
    resizable = resizable,
    editable = editable
  )

  # Merge with precedence ... > args > .opts. c() keeps duplicate names, so drop
  # earlier duplicates to keep the last (highest-precedence) value for each key.
  config <- c(.opts, Filter(Negate(is.null), args), list(...))
  config <- config[!duplicated(names(config), fromLast = TRUE)]
  return(list(config))
}
