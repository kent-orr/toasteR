#' Mark a string as raw JavaScript for TOAST UI Grid
#'
#' @description
#' TOAST UI Grid accepts JavaScript functions in many places (editors,
#' formatters, event handlers, etc.). Because R has no way to send a live
#' function to the browser, `js()` wraps a string in a sentinel (`<js>...</js>`)
#' that the toasteR JavaScript binding revives into an executable function when
#' the grid is rendered.
#'
#' @param x A string containing JavaScript. This may be a function expression
#'   (e.g. `"function(props) { return props.value; }"` or an arrow function),
#'   or any other JavaScript to be evaluated in the browser.
#'
#' @details
#' The returned object carries the S3 classes `"toasteR_js"` and `"json"`. The
#' `"json"` class gives [jsonlite::toJSON()] a serialization method so the object
#' can be embedded in a payload; it is emitted as an ordinary JSON string. The
#' toasteR output binding then parses the whole payload and walks it, replacing
#' any string of the form `<js>...</js>` with the evaluated JavaScript value.
#'
#' @return A length-one character vector of class `c("toasteR_js", "json")`.
#'
#' @examples
#' # A formatter that renders the cell value in bold
#' js("function(props) { return '<b>' + props.value + '</b>'; }")
#'
#' # Use inside a column definition
#' Column("Name", "name", formatter = js("(props) => props.value.toUpperCase()"))
#'
#' @seealso [Column()], [renderGrid()]
#' @export
js <- function(x) {
  structure(
    paste0("<js>", x, "</js>"),
    class = c("toasteR_js", "json")
  )
}
