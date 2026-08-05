# Calendar event forms ----------------------------------------------------------
#
# calendarForm() turns the gestures a calendarMode() forwards into modal dialogs:
# a drag over empty space opens a create form prefilled with the dragged range, a
# click on an event opens the same form filled in for editing, and a drag of an
# existing event applies straight away.
#
# It does not touch your data. Every path ends in one of your handlers, and it is
# still your job to update the data.frame and push the result back with a proxy
# call. That is the same rule the rest of the calendar follows: R owns the truth,
# and nothing writes to it behind your back.
#
# Two details are load-bearing:
#
#   * Modal UI is inserted at the top of the page, not inside the module that
#     created it, so every input ID here is namespaced with session$ns() on the
#     way out and read back unnamespaced from session$input.
#
#   * Every open gets a fresh generation number in its input IDs. Shiny keeps the
#     values of inputs that have been removed from the page, so reusing IDs would
#     let the second event you open inherit whatever you typed into the first.


`%||%` <- function(x, y) if (is.null(x)) y else x


#' Decide what a forwarded calendar gesture means
#'
#' Split out from the observer so the mapping from a browser gesture to a form
#' action can be checked without a session.
#'
#' @param payload The value of `input$<outputId>`.
#' @return A list with `kind` (`"create"`, `"update"`, `"move"`, `"delete"` or
#'   `"none"`), `event` (the event's own fields) and `changes`.
#' @keywords internal
#' @noRd
calendar_form_action <- function(payload) {
  none <- list(kind = "none", event = list(), changes = list())
  if (!is.list(payload) || is.null(payload$action)) return(none)

  switch(payload$action,
    # A drag over empty space: there is no event yet, only the range drawn.
    selectDateTime = list(
      kind = "create",
      event = payload[intersect(names(payload), c("start", "end", "isAllday"))],
      changes = list()
    ),
    clickEvent = list(
      kind = "update",
      event = payload$event %||% list(),
      changes = list()
    ),
    beforeUpdateEvent = list(
      kind = "move",
      event = payload$event %||% list(),
      changes = payload$changes %||% list()
    ),
    beforeDeleteEvent = list(
      kind = "delete",
      event = payload$event %||% list(),
      changes = list()
    ),
    none
  )
}


#' Input IDs for one opening of the form
#'
#' Generation-numbered so a reopened form never reads a value left behind by the
#' previous one.
#'
#' @param outputId The calendar's output ID.
#' @param n The generation number.
#' @param fields The form's fields.
#' @return A list of `fields` (named character vector), `save`, `delete`,
#'   `cancel`.
#' @keywords internal
#' @noRd
calendar_form_ids <- function(outputId, n, fields) {
  prefix <- sprintf("%s_form%d_", outputId, n)
  names <- vapply(fields, function(f) f$name, character(1))

  list(
    fields = stats::setNames(paste0(prefix, names), names),
    save = paste0(prefix, "save"),
    delete = paste0(prefix, "delete"),
    cancel = paste0(prefix, "cancel")
  )
}


#' Build the modal for one opening of the form
#'
#' @param fields The form's fields.
#' @param ids Namespaced input IDs, as returned by `calendar_form_ids()` and put
#'   through `session$ns()`.
#' @param prefill Named list of starting values, one per field.
#' @param kind `"create"` or `"update"`.
#' @param titles,labels Named character vectors of dialog text.
#' @return A [shiny::modalDialog()].
#' @keywords internal
#' @noRd
calendar_form_modal <- function(fields, ids, prefill, kind, titles, labels) {
  inputs <- lapply(fields, function(f) {
    calendar_field_ui(f, ids$fields[[f$name]], prefill[[f$name]])
  })

  footer <- htmltools::tagList(
    shiny::actionButton(ids$cancel, labels[["cancel"]]),
    # Deleting is only meaningful for an event that already exists.
    if (identical(kind, "update")) {
      shiny::actionButton(ids$delete, labels[["delete"]], class = "btn-danger")
    },
    shiny::actionButton(ids$save, labels[["save"]], class = "btn-primary")
  )

  shiny::modalDialog(
    title = titles[[kind]],
    do.call(htmltools::tagList, inputs),
    footer = footer,
    # Dismissing with Esc or a backdrop click would leave the drag highlight
    # stranded on the grid, so every exit goes through a button.
    easyClose = FALSE
  )
}


#' Read the temporal fields of a drag's `changes` back into R times
#'
#' TOAST UI reports a drag as ISO 8601 instants; only `start` and `end` are ever
#' temporal. Everything else is passed through untouched.
#'
#' @param changes The `changes` element of a `beforeUpdateEvent` payload.
#' @param tz The zone to report the times in.
#' @return `changes`, with any `start`/`end` as `POSIXct`.
#' @keywords internal
#' @noRd
calendar_changes_values <- function(changes, tz) {
  for (nm in intersect(names(changes), c("start", "end"))) {
    when <- as_posix(changes[[nm]], tz)
    if (!is.null(when) && !is.na(when)) {
      changes[[nm]] <- as.POSIXct(when, tz = tz)
    }
  }
  changes
}


#' Should a reported drag be applied on screen?
#'
#' A handler returning `FALSE` is a veto — the event snaps back. Anything else,
#' including the `NULL` a handler that just saved to a database returns, means
#' "go ahead".
#'
#' @param result A handler's return value.
#' @return `TRUE` when the move should be applied.
#' @keywords internal
#' @noRd
calendar_move_accepted <- function(result) {
  !identical(result, FALSE)
}


#' Offer a reported drag to the handler, and apply it unless vetoed
#'
#' The handler is told the moved times as `POSIXct`; the browser is sent the ISO
#' strings it reported, so applying a move cannot round-trip through a
#' conversion and land somewhere else.
#'
#' @param outputId The calendar's output ID.
#' @param action A `calendar_form_action()` result of kind `"move"`.
#' @param tz The zone to report the moved times in.
#' @param on_move The handler, or `NULL`.
#' @param session The Shiny session.
#' @return Invisibly `TRUE` when the move was applied.
#' @keywords internal
#' @noRd
calendar_apply_move <- function(outputId, action, tz, on_move, session) {
  result <- if (is.null(on_move)) {
    NULL
  } else {
    on_move(calendar_changes_values(action$changes, tz), action$event)
  }

  if (!calendar_move_accepted(result)) return(invisible(FALSE))

  calendarUpdateEvent(
    outputId,
    action$event$id,
    action$event$calendarId %||% default_calendar_id,
    action$changes,
    session = session
  )
  invisible(TRUE)
}


#' Clear a dragged-but-unused grid selection
#' @keywords internal
#' @noRd
calendar_clear_selection <- function(outputId, session) {
  session$sendCustomMessage("toaster-calendar-clear-selection", list(
    id = session$ns(outputId)
  ))
  invisible(NULL)
}


#' Validate a handler argument
#' @keywords internal
#' @noRd
check_handler <- function(f, name) {
  if (!is.null(f) && !is.function(f)) {
    stop(sprintf("%s must be a function, or NULL", name), call. = FALSE)
  }
  f
}


#' Open create and edit modals for a calendar's gestures
#'
#' @description
#' Wires a [calendarMode()]-enabled calendar to Shiny modal dialogs:
#'
#' * dragging over empty space opens a **create** form, prefilled with the range
#'   that was dragged;
#' * clicking an event opens the same form filled in for **editing**, with a
#'   Delete button alongside Save;
#' * dragging or resizing an existing event is applied directly — the gesture
#'   *is* the edit, so interrupting it with a dialog would only be in the way.
#'
#' Call it once, from your server function, next to the [renderCalendar()] it
#' belongs to. It needs nothing in your UI: the modal is built and shown from the
#' server.
#'
#' @param outputId The output ID of the calendar, matching [calendarOutput()].
#' @param fields The inputs the form shows, built with [calendarField()] and
#'   friends. Defaults to [calendarFields()] — title, start, end, an all-day
#'   switch, a timezone picker and a description. Extend rather than replace:
#'   `c(calendarFields(), calendarField("location"))`.
#' @param tz The IANA timezone the form's times are shown and read in. Defaults
#'   to the server's own zone; match it to [renderCalendar()]'s `tz` so the modal
#'   and the grid agree about what `09:00` means. A timezone field in `fields`
#'   overrides this per event.
#' @param titles Named character vector of dialog titles, with entries `create`
#'   and `update`.
#' @param labels Named character vector of button labels, with entries `save`,
#'   `delete` and `cancel`.
#' @param on_create Called as `on_create(values)` when a create form is saved.
#'   `values` is a named list, one entry per field, with times as `POSIXct` in
#'   the form's zone.
#' @param on_update Called as `on_update(values, event)` when an edit form is
#'   saved. `event` is the clicked event as the browser reported it, carrying the
#'   `id` and `calendarId` you need to address it.
#' @param on_delete Called as `on_delete(event)` when Delete is pressed.
#' @param on_move Called as `on_move(changes, event)` when an event is dragged or
#'   resized, with `changes` holding only the fields that moved. Return `FALSE`
#'   to reject the move and snap the event back; any other value accepts it and
#'   the change is applied on screen with [calendarUpdateEvent()]. Defaults to
#'   `NULL`, which accepts every move — set it if a move needs to be persisted or
#'   validated.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#'
#' @details
#' Nothing here writes to your data. Each handler is told what the user asked
#' for; updating the `data.frame` and pushing the result back with
#' [calendarAddEvent()], [calendarUpdateEvent()], [calendarDeleteEvent()] or
#' [calendarSetEvents()] stays with you. A handler left as `NULL` means the
#' gesture is collected and then dropped, which is useful while building a form
#' but is not what you want in a finished app.
#'
#' Saving is blocked while a `required` field is empty; the missing fields are
#' named in a notification and the form stays open.
#'
#' @examples
#' \dontrun{
#' library(shiny)
#' library(toasteR)
#'
#' ui <- fluidPage(calendarOutput("cal"))
#'
#' server <- function(input, output, session) {
#'   events <- reactiveVal(data.frame(
#'     id = character(), title = character(),
#'     start = as.POSIXct(character()), end = as.POSIXct(character())
#'   ))
#'
#'   output$cal <- renderCalendar(events(), view = "week", mode = calendarMode("crud"))
#'
#'   calendarForm(
#'     "cal",
#'     fields = c(calendarFields(), calendarField("location")),
#'     on_create = function(values) {
#'       row <- data.frame(
#'         id = as.character(nrow(events()) + 1), title = values$title,
#'         start = values$start, end = values$end
#'       )
#'       events(rbind(events(), row))
#'       calendarAddEvent("cal", row)
#'     },
#'     on_delete = function(event) {
#'       events(events()[events()$id != event$id, ])
#'       calendarDeleteEvent("cal", event$id, event$calendarId)
#'     }
#'   )
#' }
#'
#' shinyApp(ui, server)
#' }
#'
#' @seealso [calendarMode()], [calendarField()], [calendarFields()],
#'   [renderCalendar()]
#' @export
calendarForm <- function(outputId,
                         fields = calendarFields(),
                         tz = default_tz(),
                         titles = c(create = "New event", update = "Edit event"),
                         labels = c(save = "Save", delete = "Delete", cancel = "Cancel"),
                         on_create = NULL,
                         on_update = NULL,
                         on_delete = NULL,
                         on_move = NULL,
                         session = shiny::getDefaultReactiveDomain()) {
  require_session(session, "calendarForm")

  if (!is.character(outputId) || length(outputId) != 1L || !nzchar(outputId)) {
    stop("outputId must be a single non-empty string", call. = FALSE)
  }
  if (!is.list(fields) || length(fields) == 0L ||
      !all(vapply(fields, inherits, logical(1), "toasteR_calendar_field"))) {
    stop("fields must be a non-empty list built with calendarField()", call. = FALSE)
  }
  check_tz(tz)
  titles <- check_text(titles, c("create", "update"), "titles")
  labels <- check_text(labels, c("save", "delete", "cancel"), "labels")

  on_create <- check_handler(on_create, "on_create")
  on_update <- check_handler(on_update, "on_update")
  on_delete <- check_handler(on_delete, "on_delete")
  on_move <- check_handler(on_move, "on_move")

  # One open form at a time; this is what the save/delete observers read.
  state <- new.env(parent = emptyenv())
  state$n <- 0L
  state$kind <- NULL
  state$event <- list()
  state$ids <- NULL
  state$observers <- list()

  release_observers <- function() {
    for (obs in state$observers) obs$destroy()
    state$observers <- list()
  }

  close_form <- function() {
    release_observers()
    shiny::removeModal(session)
    calendar_clear_selection(outputId, session)
    state$kind <- NULL
  }

  open_form <- function(kind, event) {
    state$n <- state$n + 1L
    state$kind <- kind
    state$event <- event

    ids <- calendar_form_ids(outputId, state$n, fields)
    state$ids <- ids$fields

    # Read unnamespaced from session$input, but drawn namespaced, because a
    # modal is inserted outside the module that built it.
    ui_ids <- list(
      fields = stats::setNames(
        vapply(ids$fields, session$ns, character(1)), names(ids$fields)
      ),
      save = session$ns(ids$save),
      delete = session$ns(ids$delete),
      cancel = session$ns(ids$cancel)
    )

    release_observers()
    state$observers <- list(
      shiny::observeEvent(session$input[[ids$save]], save_form(),
        domain = session
      ),
      shiny::observeEvent(session$input[[ids$delete]], delete_from_form(),
        domain = session
      ),
      shiny::observeEvent(session$input[[ids$cancel]], close_form(),
        domain = session
      )
    )

    shiny::showModal(
      calendar_form_modal(
        fields, ui_ids,
        calendar_form_prefill(fields, event, tz),
        kind, titles, labels
      ),
      session = session
    )
  }

  save_form <- function() {
    values <- calendar_form_values(fields, state$ids, session$input, tz)

    missing <- calendar_form_missing(fields, values)
    if (length(missing) > 0) {
      shiny::showNotification(
        paste0("Please fill in: ", paste(missing, collapse = ", ")),
        type = "error", session = session
      )
      return(invisible(NULL))
    }

    kind <- state$kind
    event <- state$event
    close_form()

    if (identical(kind, "create")) {
      if (!is.null(on_create)) on_create(values)
    } else if (!is.null(on_update)) {
      on_update(values, event)
    }
    invisible(NULL)
  }

  delete_from_form <- function() {
    event <- state$event
    close_form()
    if (!is.null(on_delete)) on_delete(event)
    invisible(NULL)
  }

  shiny::observeEvent(session$input[[outputId]], {
      action <- calendar_form_action(session$input[[outputId]])

      switch(action$kind,
        create = open_form("create", action$event),
        update = open_form("update", action$event),
        move = calendar_apply_move(outputId, action, tz, on_move, session),
        delete = if (!is.null(on_delete)) on_delete(action$event),
        NULL
      )
    },
    domain = session
  )

  invisible(NULL)
}


#' Validate a named character vector of dialog text
#' @keywords internal
#' @noRd
check_text <- function(x, required, name) {
  if (!is.character(x) || is.null(names(x)) || !all(required %in% names(x))) {
    stop(
      sprintf(
        "%s must be a named character vector with entries %s",
        name, paste0("\"", required, "\"", collapse = ", ")
      ),
      call. = FALSE
    )
  }
  x
}
