# CRUD proxy functions --------------------------------------------------------
#
# These mutate an existing grid in place by sending a custom message to the
# toasteR JavaScript binding, so the widget is never re-rendered and its state
# (scroll position, sort, selection) is preserved.
#
# rowKey note: TOAST UI Grid identifies each row by a `rowKey` that it assigns
# automatically. It is NOT a positional index and it does not change when the
# grid is sorted or filtered. The natural source of a rowKey is a forwarded
# event, e.g. `input$<id>$rowKey` from an `editingFinish` or `addRow` event.
# These functions pass `rowKey` through to TOAST UI Grid unchanged.
#
# Every mutation here reports itself back as an event on `input$<id>` (with
# `origin = "server"`), for the same reason a user's own row menu does: the
# server should be able to see the grid's whole history in one place regardless
# of who caused each change. See gridMode() for the event fields.


#' Convert a data.frame to a list of row objects
#' @param data A data.frame.
#' @return An unnamed list of named lists (one per row).
#' @keywords internal
#' @noRd
rows_to_list <- function(data) {
  lapply(seq_len(nrow(data)), function(i) as.list(data[i, , drop = FALSE]))
}


#' Add row(s) to a TOAST UI Grid
#'
#' @description
#' Appends one or more rows to an existing grid without re-rendering the widget
#' or modifying the underlying R data. Calls TOAST UI Grid's `appendRow()`
#' (or `prependRow()` when `at = 0`).
#'
#' Each added row comes back as an `addRow` event on `input$<outputId>`,
#' carrying the `rowKey` the browser assigned. That is the only way to learn it:
#' rowKeys are generated in the grid, so without the event a row you just
#' created is one you cannot address.
#'
#' @param outputId The output ID of the grid (string).
#' @param data A `data.frame` (single- or multi-row) or a named list representing
#'   the row(s) to add.
#' @param at Optional 0-based position to insert at. `NULL` (default) appends to
#'   the end.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$add, {
#'   gridAddRow("grid", data.frame(name = "New", score = 0))
#' })
#' }
#' @seealso [gridRemoveRow()], [gridResetData()]
#' @export
gridAddRow <- function(outputId, data, at = NULL,
                       session = shiny::getDefaultReactiveDomain()) {
  if (is.null(session)) {
    stop("gridAddRow must be called from within a Shiny server function")
  }

  if (is.data.frame(data)) {
    data_list <- rows_to_list(data)
  } else if (is.list(data)) {
    data_list <- list(data)
  } else {
    stop("data must be a data.frame or list")
  }

  session$sendCustomMessage("toaster-grid-add-row", list(
    id = session$ns(outputId),
    data = data_list,
    at = at
  ))
  invisible(NULL)
}


#' Remove row(s) from a TOAST UI Grid
#'
#' @description
#' Removes one or more rows by their TOAST UI Grid `rowKey`. Calls TOAST UI
#' Grid's `removeRow()`.
#'
#' Each removal comes back as a `removeRow` event on `input$<outputId>`, with
#' the row's data as it was immediately before it went — captured first, because
#' afterwards there is nothing left to read and the server may never have held a
#' copy. A `rowKey` matching no row removes nothing and reports nothing.
#'
#' @param outputId The output ID of the grid (string).
#' @param rowKey A rowKey, or a vector of rowKeys, identifying the row(s) to
#'   remove. See the rowKey note in the package docs: these are TOAST UI Grid's
#'   own keys (typically obtained from a forwarded event), not positional
#'   indices.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$delete, {
#'   gridRemoveRow("grid", input$grid$rowKey)
#' })
#' }
#' @seealso [gridAddRow()]
#' @export
gridRemoveRow <- function(outputId, rowKey,
                          session = shiny::getDefaultReactiveDomain()) {
  if (is.null(session)) {
    stop("gridRemoveRow must be called from within a Shiny server function")
  }

  session$sendCustomMessage("toaster-grid-remove-row", list(
    id = session$ns(outputId),
    rowKey = rowKey
  ))
  invisible(NULL)
}


#' Replace all data in a TOAST UI Grid
#'
#' @description
#' Replaces the grid's entire dataset while preserving its configuration. More
#' efficient than re-rendering the widget when only the data changes. Calls
#' TOAST UI Grid's `resetData()`.
#'
#' Reported afterwards as a `resetData` event on `input$<outputId>` carrying the
#' new `rowCount`, so an observer folding row events into a server-side copy
#' knows to start again rather than keep applying deltas to a dataset that no
#' longer exists.
#'
#' Note that the grid assigns fresh rowKeys, so any key held from before this
#' call is stale.
#'
#' @param outputId The output ID of the grid (string).
#' @param data A `data.frame` with the new data.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$refresh, {
#'   gridResetData("grid", fetch_updated_data())
#' })
#' }
#' @seealso [gridAddRow()], [gridRemoveRow()]
#' @export
gridResetData <- function(outputId, data,
                          session = shiny::getDefaultReactiveDomain()) {
  if (is.null(session)) {
    stop("gridResetData must be called from within a Shiny server function")
  }
  if (!is.data.frame(data)) {
    stop("data must be a data.frame")
  }

  session$sendCustomMessage("toaster-grid-reset-data", list(
    id = session$ns(outputId),
    data = rows_to_list(data)
  ))
  invisible(NULL)
}


#' Set a single cell value in a TOAST UI Grid
#'
#' @description
#' Sets the value of one cell, identified by its `rowKey` and column `name`.
#' Useful for correcting or reverting a value after validating an edit. Calls
#' TOAST UI Grid's `setValue()`.
#'
#' This one needs no synthetic event: TOAST UI Grid fires its own `afterChange`
#' for a programmatic `setValue`, with its `origin` field set to `"cell"`. Guard
#' on that if a validating observer would otherwise react to its own correction
#' and loop.
#'
#' @param outputId The output ID of the grid (string).
#' @param rowKey The TOAST UI Grid rowKey of the target cell (typically obtained
#'   from a forwarded event, e.g. `input$<id>$rowKey`).
#' @param columnName The column `name` of the target cell.
#' @param value The new value.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$grid, {
#'   ev <- input$grid
#'   if (ev$action == "editingFinish" && ev$value < 0) {
#'     gridSetValue("grid", ev$rowKey, ev$columnName, 0)  # clamp negatives
#'   }
#' })
#' }
#' @export
gridSetValue <- function(outputId, rowKey, columnName, value,
                         session = shiny::getDefaultReactiveDomain()) {
  if (is.null(session)) {
    stop("gridSetValue must be called from within a Shiny server function")
  }

  session$sendCustomMessage("toaster-grid-set-value", list(
    id = session$ns(outputId),
    rowKey = rowKey,
    columnName = columnName,
    value = value
  ))
  invisible(NULL)
}


#' Request the current data from a TOAST UI Grid
#'
#' @description
#' Asks the grid for its current data. The result is delivered asynchronously to
#' Shiny as `input$<outputId>_data`, a list of row objects. Calls TOAST UI
#' Grid's `getData()`.
#'
#' @param outputId The output ID of the grid (string).
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$save, gridGetData("grid"))
#'
#' observeEvent(input$grid_data, {
#'   df <- do.call(rbind, lapply(input$grid_data, as.data.frame))
#'   print(df)
#' })
#' }
#' @export
gridGetData <- function(outputId,
                        session = shiny::getDefaultReactiveDomain()) {
  if (is.null(session)) {
    stop("gridGetData must be called from within a Shiny server function")
  }

  session$sendCustomMessage("toaster-grid-get-data", list(
    id = session$ns(outputId)
  ))
  invisible(NULL)
}
