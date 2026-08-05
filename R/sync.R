# Server-authoritative synchronization ----------------------------------------
#
# A grid gives you two copies of the data: the browser's and R's. They drift the
# instant a user edits a cell, and re-rendering to catch up destroys the grid
# (wiping scroll, sort, filter and any unsaved edits). gridSync() removes the
# ambiguity by making the server copy authoritative: every change the browser
# reports is folded into a server-side data.frame, and that data.frame is what
# the rest of the app reads.


#' Locate the row a change refers to
#'
#' With a key column the answer is exact and survives sorting, adding and
#' removing. Without one, TOAST UI Grid's `rowKey` is the row's position at the
#' time the grid was built — correct until rows are added or removed, which is
#' precisely why `key` exists.
#'
#' @param data The current server-side data.frame.
#' @param change One normalized change (`rowKey`, `columnName`, `value`, `key`).
#' @param key The key column name, or `NULL`.
#' @return A single row index, or `NA_integer_` when the row cannot be located.
#' @keywords internal
#' @noRd
locate_row <- function(data, change, key = NULL) {
  if (!is.null(key) && !is.null(change$key) && key %in% names(data)) {
    hits <- which(as.character(data[[key]]) == as.character(change$key))
    if (length(hits) == 1) return(hits)
    return(NA_integer_)
  }

  rk <- change$rowKey
  if (is.null(rk) || length(rk) != 1 || is.na(rk)) return(NA_integer_)

  i <- as.integer(rk) + 1L  # rowKey is 0-based
  if (is.na(i) || i < 1L || i > nrow(data)) return(NA_integer_)
  i
}


#' Fold a grid event's changes into a data.frame
#'
#' @param data The current data.frame.
#' @param changes The normalized `changes` list from a forwarded event.
#' @param key The key column name, or `NULL`.
#' @return The updated data.frame.
#' @keywords internal
#' @noRd
apply_changes <- function(data, changes, key = NULL) {
  if (is.null(changes) || length(changes) == 0) return(data)

  for (change in changes) {
    col <- change$columnName
    if (is.null(col) || length(col) != 1 || !col %in% names(data)) next

    i <- locate_row(data, change, key)
    if (is.na(i)) next

    data[[col]] <- set_cell(data[[col]], i, change$value)
  }

  data
}


#' Keep a server-side data.frame in sync with an editable grid
#'
#' @description
#' Returns a reactive holding the current state of a grid's data as a
#' `data.frame`, with every edit the user makes in the browser folded in and all
#' column types preserved. Rows added, removed or reset through the proxy
#' functions are picked up too.
#'
#' This is toasteR's answer to "which copy of my data is real": the one this
#' reactive returns. Read it instead of reading `input$<outputId>` and
#' reconciling changes by hand, and never re-render the grid from it — that
#' would destroy the widget and every unsaved edit along with it.
#'
#' @param outputId The output ID of the grid, matching the `output$<id>`
#'   assignment and the [gridOutput()] container.
#' @param data The starting data: a `data.frame`, or a reactive expression
#'   returning one. When a reactive is supplied, every new value it produces
#'   *resets* the tracked state — which is the one moment it is right to
#'   re-render the grid as well (or to call [gridResetData()]).
#' @param key Optional name of the key column passed to [renderGrid()]. Strongly
#'   recommended: without it, changes are matched by TOAST UI Grid's positional
#'   `rowKey`, which stops being reliable once rows are added or removed.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @details
#' Call `gridSync()` once, at the top of your server function, next to the
#' `renderGrid()` it tracks. It sets up observers, so calling it inside another
#' observer would create a new set on every invalidation.
#'
#' The grid must be forwarding change events — it is by default (see the
#' `events` argument of [renderGrid()]). Edits arrive incrementally, so only the
#' changed cells cross the wire; the full dataset is re-read only after
#' [gridAddRow()], [gridRemoveRow()] or [gridResetData()], which change the shape
#' of the data rather than one cell of it.
#'
#' @return A [shiny::reactive()] returning the current `data.frame`, or `NULL`
#'   before any data has been supplied.
#'
#' @examples
#' \dontrun{
#' library(shiny)
#' library(toasteR)
#'
#' server <- function(input, output, session) {
#'   people <- data.frame(
#'     id    = 1:3,
#'     name  = c("Ada", "Alan", "Grace"),
#'     score = c(91, 88, 99)
#'   )
#'
#'   current <- gridSync("grid", people, key = "id")
#'
#'   output$grid <- renderGrid(people, key = "id")
#'
#'   # `current()` is a real data.frame with its original types, edits included.
#'   output$total <- renderText(sum(current()$score))
#'
#'   observeEvent(input$save, save_to_db(current()))
#' }
#' }
#'
#' @seealso [renderGrid()], [grid_to_df()], [gridAddRow()], [gridResetData()]
#' @export
gridSync <- function(outputId, data, key = NULL,
                     session = shiny::getDefaultReactiveDomain()) {
  if (is.null(session)) {
    stop("gridSync must be called from within a Shiny server function")
  }
  if (!is.null(key) && (!is.character(key) || length(key) != 1)) {
    stop("`key` must be a single column name.", call. = FALSE)
  }

  state <- shiny::reactiveVal(NULL)

  if (is.function(data)) {
    # Reset whenever the source produces a new value.
    shiny::observe({
      fresh <- data()
      if (is.null(fresh)) return(invisible(NULL))
      if (!is.data.frame(fresh)) {
        stop("gridSync(): `data` must be a data.frame (or a reactive returning one).",
             call. = FALSE)
      }
      state(fresh)
    })
  } else {
    # A plain data.frame is known now, so seed the state directly rather than
    # leaving the reactive NULL until the first flush.
    if (!is.data.frame(data)) {
      stop("gridSync(): `data` must be a data.frame (or a reactive returning one).",
           call. = FALSE)
    }
    state(data)
  }

  # Incremental: one message per edited cell.
  shiny::observeEvent(session$input[[outputId]], {
    event <- session$input[[outputId]]
    current <- shiny::isolate(state())
    if (is.null(current) || is.null(event$changes)) return(invisible(NULL))
    state(apply_changes(current, event$changes, key))
  })

  # Wholesale: the browser re-sends its data after a proxy call changed the set
  # of rows, which no per-cell event describes.
  sync_input <- paste0(outputId, "_sync")
  shiny::observeEvent(session$input[[sync_input]], {
    rows <- session$input[[sync_input]]
    current <- shiny::isolate(state())
    state(grid_to_df(rows, outputId, template = current, session = session))
  })

  # Ask the binding to send those wholesale updates. Grids nobody is syncing
  # never pay for them.
  session$sendCustomMessage("toaster-grid-sync", list(
    id = session$ns(outputId),
    enable = TRUE
  ))

  shiny::reactive(state())
}
