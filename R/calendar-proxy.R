# Calendar proxy functions -----------------------------------------------------
#
# These mutate a live calendar in place by sending a custom message to the
# toasteR calendar binding, so the widget is never re-rendered and its state
# (current date, view, scroll position) is preserved.
#
# Addressing note: TOAST UI Calendar identifies an event by the pair
# (`id`, `calendarId`) — not by position. Both come from your own data:
# renderCalendar() fills them in when your data.frame does not supply them, and
# forwarded events carry them back as `input$<id>$event$id` /
# `input$<id>$event$calendarId`.


#' Fail early when a proxy is called outside a Shiny session
#' @param session The session object handed to the proxy.
#' @param fn The calling function's name, for the error message.
#' @return Invisibly `NULL`.
#' @keywords internal
#' @noRd
require_session <- function(session, fn) {
  if (is.null(session)) {
    stop(fn, " must be called from within a Shiny server function", call. = FALSE)
  }
  invisible(NULL)
}


#' Coerce user-supplied events into the binding's wire format
#' @param events A data.frame or a single event as a named list.
#' @return An unnamed list of event objects.
#' @keywords internal
#' @noRd
normalize_events <- function(events) {
  if (is.data.frame(events)) return(events_to_list(events))
  if (is.list(events) && !is.null(names(events))) return(event_from_list(events))
  stop("events must be a data.frame or list", call. = FALSE)
}


#' Add event(s) to a TOAST UI Calendar
#'
#' @description
#' Draws one or more events onto an existing calendar without re-rendering the
#' widget or moving the current date. Calls TOAST UI Calendar's
#' `createEvents()`.
#'
#' Adding an event here does not change your R data — update your own
#' `data.frame` alongside the proxy call, so a later re-render agrees with what
#' is on screen.
#'
#' @param outputId The output ID of the calendar (string).
#' @param events A `data.frame` of events (see [renderCalendar()] for the
#'   recognised columns) or a single event as a named list. `Date`/`POSIXct`
#'   values are converted to ISO 8601, and `id`/`calendarId` are filled in when
#'   absent.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$cal, {
#'   ev <- input$cal
#'   if (identical(ev$action, "selectDateTime")) {
#'     calendarAddEvent("cal", list(
#'       title = "New event", start = ev$start, end = ev$end
#'     ))
#'   }
#' })
#' }
#' @seealso [calendarSetEvents()], [calendarDeleteEvent()]
#' @export
calendarAddEvent <- function(outputId, events,
                             session = shiny::getDefaultReactiveDomain()) {
  require_session(session, "calendarAddEvent")

  session$sendCustomMessage("toaster-calendar-add-event", list(
    id = session$ns(outputId),
    events = normalize_events(events)
  ))
  invisible(NULL)
}


#' Replace every event in a TOAST UI Calendar
#'
#' @description
#' Clears the calendar and draws the supplied events instead, preserving the
#' current date and view. This is the calendar counterpart of [gridResetData()]:
#' the cheapest way to push a changed R `data.frame` to the browser without
#' losing the user's place.
#'
#' @param outputId The output ID of the calendar (string).
#' @param events A `data.frame` with the new events.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(rv$events, calendarSetEvents("cal", rv$events))
#' }
#' @seealso [calendarAddEvent()]
#' @export
calendarSetEvents <- function(outputId, events,
                              session = shiny::getDefaultReactiveDomain()) {
  require_session(session, "calendarSetEvents")
  if (!is.data.frame(events)) {
    stop("events must be a data.frame", call. = FALSE)
  }

  session$sendCustomMessage("toaster-calendar-set-events", list(
    id = session$ns(outputId),
    events = events_to_list(events)
  ))
  invisible(NULL)
}


#' Update one event in a TOAST UI Calendar
#'
#' @description
#' Applies a partial change to a single event, identified by its `id` and
#' `calendarId`. Calls TOAST UI Calendar's `updateEvent()`.
#'
#' This is how you accept a drag or a resize: the browser reports the gesture as
#' a `beforeUpdateEvent` input but does not apply it, leaving your R data the
#' single source of truth. Update your `data.frame`, then call this to confirm
#' the move on screen.
#'
#' @param outputId The output ID of the calendar (string).
#' @param eventId The `id` of the event to change.
#' @param calendarId The `calendarId` of the event. Defaults to the ID
#'   [renderCalendar()] assigns when your data does not supply one.
#' @param changes A named list of event fields to change (e.g.
#'   `list(start = ..., end = ...)`). `Date`/`POSIXct` values are converted to
#'   ISO 8601.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$cal, {
#'   ev <- input$cal
#'   if (identical(ev$action, "beforeUpdateEvent")) {
#'     calendarUpdateEvent("cal", ev$event$id, ev$event$calendarId, ev$changes)
#'   }
#' })
#' }
#' @seealso [calendarAddEvent()], [calendarDeleteEvent()]
#' @export
calendarUpdateEvent <- function(outputId, eventId, calendarId = default_calendar_id,
                                changes = list(),
                                session = shiny::getDefaultReactiveDomain()) {
  require_session(session, "calendarUpdateEvent")
  if (!is.list(changes) || (length(changes) > 0 && is.null(names(changes)))) {
    stop("changes must be a named list of event fields", call. = FALSE)
  }

  session$sendCustomMessage("toaster-calendar-update-event", list(
    id = session$ns(outputId),
    eventId = eventId,
    calendarId = calendarId,
    changes = lapply(changes, iso_time)
  ))
  invisible(NULL)
}


#' Delete one event from a TOAST UI Calendar
#'
#' @description
#' Removes a single event, identified by its `id` and `calendarId`. Calls TOAST
#' UI Calendar's `deleteEvent()`.
#'
#' @param outputId The output ID of the calendar (string).
#' @param eventId The `id` of the event to remove.
#' @param calendarId The `calendarId` of the event. Defaults to the ID
#'   [renderCalendar()] assigns when your data does not supply one.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$delete, {
#'   calendarDeleteEvent("cal", rv$selected_id, rv$selected_calendar)
#' })
#' }
#' @seealso [calendarAddEvent()]
#' @export
calendarDeleteEvent <- function(outputId, eventId, calendarId = default_calendar_id,
                                session = shiny::getDefaultReactiveDomain()) {
  require_session(session, "calendarDeleteEvent")

  session$sendCustomMessage("toaster-calendar-delete-event", list(
    id = session$ns(outputId),
    eventId = eventId,
    calendarId = calendarId
  ))
  invisible(NULL)
}


#' Switch a TOAST UI Calendar between month, week and day views
#'
#' @description
#' Calls TOAST UI Calendar's `changeView()`. The new visible range is reported
#' back as `input$<outputId>_range`.
#'
#' @param outputId The output ID of the calendar (string).
#' @param view One of `"month"`, `"week"`, or `"day"`.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$view, calendarSetView("cal", input$view))
#' }
#' @seealso [calendarNavigate()], [calendarSetDate()]
#' @export
calendarSetView <- function(outputId, view,
                            session = shiny::getDefaultReactiveDomain()) {
  require_session(session, "calendarSetView")
  check_view(view)

  session$sendCustomMessage("toaster-calendar-set-view", list(
    id = session$ns(outputId),
    view = view
  ))
  invisible(NULL)
}


#' Move a TOAST UI Calendar forward, back, or to today
#'
#' @description
#' Steps the calendar by one unit of the current view — a month in month view, a
#' week in week view, a day in day view. Calls TOAST UI Calendar's `next()`,
#' `prev()` or `today()`. The new visible range is reported back as
#' `input$<outputId>_range`.
#'
#' @param outputId The output ID of the calendar (string).
#' @param to One of `"next"`, `"prev"`, or `"today"`.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$prev, calendarNavigate("cal", "prev"))
#' observeEvent(input$today, calendarNavigate("cal", "today"))
#' }
#' @seealso [calendarSetDate()], [calendarSetView()]
#' @export
calendarNavigate <- function(outputId, to = c("next", "prev", "today"),
                             session = shiny::getDefaultReactiveDomain()) {
  require_session(session, "calendarNavigate")
  to <- match.arg(to)

  session$sendCustomMessage("toaster-calendar-navigate", list(
    id = session$ns(outputId),
    to = to
  ))
  invisible(NULL)
}


#' Jump a TOAST UI Calendar to a date
#'
#' @description
#' Moves the calendar so the given date is in view, keeping the current view
#' type. Calls TOAST UI Calendar's `setDate()`. The new visible range is
#' reported back as `input$<outputId>_range`.
#'
#' @param outputId The output ID of the calendar (string).
#' @param date A `Date`, a `POSIXct`, or an ISO 8601 string.
#' @param session The Shiny session. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @return Invisibly `NULL`, called for its side effect.
#' @examples
#' \dontrun{
#' observeEvent(input$jump, calendarSetDate("cal", input$date))
#' }
#' @seealso [calendarNavigate()]
#' @export
calendarSetDate <- function(outputId, date,
                            session = shiny::getDefaultReactiveDomain()) {
  require_session(session, "calendarSetDate")

  session$sendCustomMessage("toaster-calendar-set-date", list(
    id = session$ns(outputId),
    date = iso_time(date)
  ))
  invisible(NULL)
}
