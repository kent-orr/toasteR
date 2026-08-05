# CRUD proxy functions --------------------------------------------------------
#
# These mutate an existing grid in place by sending a custom message to the
# toasteR JavaScript binding, so the widget is never re-rendered and its state
# (scroll position, sort, selection) is preserved.
#
# rowKey note: TOAST UI Grid identifies each row by a `rowKey` that it assigns
# automatically. It is NOT a positional index and it does not change when the
# grid is sorted or filtered. The natural source of a rowKey is a forwarded
# event, e.g. `input$<id>$rowKey`. These functions pass `rowKey` through to
# TOAST UI Grid unchanged.
#
# If you would rather address rows by your own identifier, give renderGrid() a
# `key` column: every forwarded change then also carries `key`, and gridSync()
# uses it to match changes to rows exactly.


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
#' @param outputId The output ID of the grid (string).
#' @param rowKey A rowKey, or a vector of rowKeys, identifying the row(s) to
#'   remove. See the rowKey note in the package docs: these are TOAST UI Grid's
#'   own keys (typically obtained from a forwarded event), not positional
#'   indices.
#' @param key Your own row identifier(s) instead of `rowKey`, for a grid
#'   rendered with `renderGrid(..., key = ...)`. The browser resolves them
#'   against the key column, so you never have to track TOAST UI Grid's internal
#'   numbering. Values with no matching row are ignored.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' # By the grid's own key, straight from the event that reported it
#' observeEvent(input$delete, gridRemoveRow("grid", input$grid$rowKey))
#'
#' # Or by your own identifier, for a grid rendered with key = "id"
#' observeEvent(input$delete, gridRemoveRow("grid", key = input$grid$key))
#' }
#' @seealso [gridAddRow()], [renderGrid()]
#' @export
gridRemoveRow <- function(outputId, rowKey = NULL, key = NULL,
                          session = shiny::getDefaultReactiveDomain()) {
  if (is.null(session)) {
    stop("gridRemoveRow must be called from within a Shiny server function")
  }
  if (is.null(rowKey) && is.null(key)) {
    stop("Supply either `rowKey` or `key` to identify the row(s) to remove.",
         call. = FALSE)
  }

  session$sendCustomMessage("toaster-grid-remove-row", list(
    id = session$ns(outputId),
    rowKey = rowKey,
    key = key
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
#' @param outputId The output ID of the grid (string).
#' @param rowKey The TOAST UI Grid rowKey of the target cell (typically obtained
#'   from a forwarded event, e.g. `input$<id>$rowKey`).
#' @param columnName The column `name` of the target cell.
#' @param value The new value.
#' @param key Your own row identifier instead of `rowKey`, for a grid rendered
#'   with `renderGrid(..., key = ...)`.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$grid, {
#'   ev <- input$grid
#'   if (!is.null(ev$value) && ev$columnName == "score" && ev$value < 0) {
#'     gridSetValue("grid", ev$rowKey, ev$columnName, 0)  # clamp negatives
#'   }
#' })
#' }
#' @seealso [Column()] for rejecting bad values as they are typed, rather than
#'   correcting them afterwards.
#' @export
gridSetValue <- function(outputId, rowKey = NULL, columnName, value, key = NULL,
                         session = shiny::getDefaultReactiveDomain()) {
  if (is.null(session)) {
    stop("gridSetValue must be called from within a Shiny server function")
  }
  if (is.null(rowKey) && is.null(key)) {
    stop("Supply either `rowKey` or `key` to identify the cell.", call. = FALSE)
  }

  session$sendCustomMessage("toaster-grid-set-value", list(
    id = session$ns(outputId),
    rowKey = rowKey,
    columnName = columnName,
    value = value,
    key = key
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
#' Pass the result through [grid_to_df()] to get a `data.frame` with your
#' original column types intact. If you want the server copy kept current
#' without asking, use [gridSync()] instead.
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
#'   df <- grid_to_df(input$grid_data, "grid")
#'   str(df)
#' })
#' }
#' @seealso [grid_to_df()], [gridSync()]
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


#' Ask a TOAST UI Grid which cells fail validation
#'
#' @description
#' Runs the column `validation` rules (see [Column()]) against the grid's
#' current data and delivers the violations to Shiny as
#' `input$<outputId>_validation`. Calls TOAST UI Grid's `validate()`.
#'
#' The grid already marks invalid cells as they are edited; this is how you
#' check before committing — refuse to save while anything is invalid, and tell
#' the user which cell is at fault.
#'
#' @param outputId The output ID of the grid (string).
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#'
#' @details
#' `input$<outputId>_validation` is a list with one entry per offending row,
#' each holding that row's `rowKey` and an `errors` list of
#' `columnName`/`errorCode` pairs. An empty list means everything is valid.
#'
#' @examples
#' \dontrun{
#' observeEvent(input$save, gridValidate("grid"))
#'
#' observeEvent(input$grid_validation, {
#'   if (length(input$grid_validation) > 0) {
#'     showNotification("Fix the highlighted cells first.", type = "error")
#'   } else {
#'     save_to_db(current())
#'   }
#' })
#' }
#' @seealso [Column()], [gridSync()]
#' @export
gridValidate <- function(outputId,
                         session = shiny::getDefaultReactiveDomain()) {
  if (is.null(session)) {
    stop("gridValidate must be called from within a Shiny server function")
  }

  session$sendCustomMessage("toaster-grid-validate", list(
    id = session$ns(outputId)
  ))
  invisible(NULL)
}
