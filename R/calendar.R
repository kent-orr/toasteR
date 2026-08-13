# TOAST UI Calendar ------------------------------------------------------------
#
# The calendar half of toasteR mirrors the grid half: `calendarOutput()` places a
# container, `renderCalendar()` builds a JSON payload for the binding, and the
# `calendar*()` proxy functions mutate a live calendar in place.
#
# One deliberate difference in philosophy: the calendar treats *R* as the owner
# of the data. TOAST UI Calendar has no "give me every event" API, so events are
# never read back out of the browser. User gestures (create/move/resize/delete)
# arrive as Shiny inputs, the app decides what they mean, and the app pushes the
# result back with a proxy call. There is exactly one copy of the truth and it
# lives in R.

# Pinned upstream version, bumped deliberately rather than tracking "latest".
calendar_version_default <- "2.1.3"

# The three views TOAST UI Calendar renders.
calendar_views <- c("month", "week", "day")

# TOAST UI Calendar addresses every event by the pair (id, calendarId). Events
# that arrive without a calendarId get this one, so update/delete still work.
default_calendar_id <- "1"

# Defaults for the `week` option, which governs both the week and the day view.
# Upstream opens both with a Milestone/Task panel above the time grid; it is
# empty for any calendar whose events carry no `category`, and an empty panel
# costs vertical space the time grid needs. An app that does use those
# categories asks for the panel back with
# `options = list(week = list(taskView = TRUE))`.
calendar_week_defaults <- list(taskView = FALSE)


#' Validate a calendar view name
#'
#' Catches typos in R, where the error can say what the valid views are, rather
#' than leaving a silently blank calendar in the browser.
#'
#' @param view The view name to check.
#' @return `view`, unchanged.
#' @keywords internal
#' @noRd
check_view <- function(view) {
  if (!is.character(view) || length(view) != 1L || !view %in% calendar_views) {
    stop(
      sprintf(
        "view must be one of %s",
        paste0("\"", calendar_views, "\"", collapse = ", ")
      ),
      call. = FALSE
    )
  }
  view
}


#' Format R date/time values the way JavaScript can read them
#'
#' `new Date("2026-08-05 09:00:00")` is not portable across browsers, and R's
#' `%z` offset (`+0000`) is not valid ISO 8601 for the JavaScript date parser —
#' the colon in `+00:00` matters. Dates without a time become plain calendar days
#' so an all-day event is not shifted by the browser's timezone.
#'
#' Non-temporal values pass through untouched.
#'
#' @param x Any vector.
#' @return `x`, or a character vector of ISO 8601 strings.
#' @keywords internal
#' @noRd
iso_time <- function(x) {
  if (inherits(x, "POSIXt")) {
    out <- format(x, "%Y-%m-%dT%H:%M:%S%z")
    return(sub("([+-][0-9]{2})([0-9]{2})$", "\\1:\\2", out))
  }
  if (inherits(x, "Date")) {
    return(format(x, "%Y-%m-%d"))
  }
  x
}


#' Convert an events data.frame into the list of objects the calendar expects
#'
#' Formats temporal columns as ISO 8601 and fills in the `id`/`calendarId` pair
#' TOAST UI Calendar needs in order to address an event later.
#'
#' @param events A data.frame of events.
#' @return An unnamed list of named lists, one per event.
#' @keywords internal
#' @noRd
events_to_list <- function(events) {
  events[] <- lapply(events, iso_time)

  n <- nrow(events)
  if (!"id" %in% names(events)) {
    events$id <- as.character(seq_len(n))
  }
  if (!"calendarId" %in% names(events)) {
    events$calendarId <- rep(default_calendar_id, n)
  }

  rows_to_list(events)
}


#' Normalise one event supplied as a named list
#'
#' The proxy functions accept a single event as a plain named list, which is how
#' an R user writes "add this one thing".
#'
#' @param event A named list.
#' @return A one-element list containing the normalised event.
#' @keywords internal
#' @noRd
event_from_list <- function(event) {
  out <- lapply(event, iso_time)
  if (!"id" %in% names(out)) out$id <- "1"
  if (!"calendarId" %in% names(out)) out$calendarId <- default_calendar_id
  list(out)
}


#' TOAST UI Calendar HTML dependencies
#'
#' @description
#' Builds the set of HTML dependencies required to render a TOAST UI Calendar:
#' the Calendar CSS and JavaScript from the CDN, plus the toasteR calendar
#' binding shipped with this package. [calendarOutput()] calls this for you.
#'
#' The calendar binding is a separate asset from the grid binding, so a page with
#' only a grid never downloads calendar code, and vice versa.
#'
#' @param version The TOAST UI Calendar version to load from the CDN. Defaults to
#'   a version pinned and tested against this release of toasteR. `"latest"` is
#'   accepted but not recommended for production, since an upstream release can
#'   then change your app's behaviour without any change on your side.
#' @param datePicker Logical. Whether to load the TOAST UI date picker (and the
#'   time picker beneath it). The Calendar bundle expects `tui.DatePicker` to
#'   already exist, and uses it for the date fields of the event form and detail
#'   popups. Defaults to `TRUE`; set `FALSE` only for a read-only calendar with
#'   both popups disabled.
#'
#' @return An [htmltools::tagList()] of HTML dependencies.
#' @seealso [calendarOutput()], [grid_source()]
#' @export
calendar_source <- function(version = calendar_version_default, datePicker = TRUE) {
  # The pickers come first: the Calendar bundle reads tui.DatePicker as it loads.
  deps <- if (isTRUE(datePicker)) date_picker_deps() else list()

  deps <- c(deps, list(
    htmltools::htmlDependency(
      name = "tui-calendar",
      version = dep_version(version),
      src = c(href = tui_cdn_base("calendar", version)),
      script = "toastui-calendar.min.js",
      stylesheet = "toastui-calendar.min.css"
    ),
    htmltools::htmlDependency(
      name = "toasteR-calendar",
      version = toaster_pkg_version(),
      src = system.file("assets", package = "toasteR"),
      script = "toasteR-calendar.js",
      all_files = FALSE
    )
  ))

  do.call(htmltools::tagList, deps)
}


#' Create a TOAST UI Calendar output container
#'
#' @description
#' Creates the `<div>` element that a TOAST UI Calendar renders into, wired up so
#' the toasteR calendar binding can find it, together with the required CDN
#' assets. Pair with [renderCalendar()] on the server.
#'
#' @param id The output ID. Match this to the `output$<id>` assignment in your
#'   server function.
#' @param width CSS width of the calendar container. Defaults to `"100%"`.
#' @param height CSS height of the calendar container. Defaults to `"600px"`.
#'   The calendar fills its container, so this is what controls its size.
#' @param ... Additional arguments passed to [calendar_source()] (e.g.
#'   `version`).
#'
#' @return An [htmltools::tagList()] containing the container `div` and the
#'   TOAST UI Calendar HTML dependencies.
#'
#' @examples
#' calendarOutput("cal")
#' calendarOutput("cal", height = "800px")
#'
#' @seealso [renderCalendar()], [calendar_source()]
#' @export
calendarOutput <- function(id, width = "100%", height = "600px", ...) {
  htmltools::tagList(
    htmltools::tags$div(
      id = id,
      class = "toaster-calendar",
      style = sprintf("width:%s;height:%s;", width, height)
    ),
    calendar_source(...)
  )
}


#' Define a calendar group
#'
#' @description
#' Constructs one entry for the `calendars` argument of [renderCalendar()]. A
#' calendar group is the calendar-side equivalent of a category: it gives a set
#' of events a shared name and colour, and it is half of the `(id, calendarId)`
#' pair used to address an event.
#'
#' @param id The calendar ID. Events carry this in their `calendarId` field.
#' @param name Display name, shown in the detail popup.
#' @param backgroundColor Background colour of the event blocks.
#' @param borderColor Colour of the bar down the left of an event block.
#' @param dragBackgroundColor Background colour while an event is being dragged.
#' @param color Text colour of the event blocks.
#' @param ... Additional named TOAST UI Calendar options for this group.
#' @param .opts A named list of options that can be reused programmatically.
#'   Values in `...` override matching keys in `.opts`.
#'
#' @return A one-element list wrapping a named list. The wrapping lets
#'   [renderCalendar()] flatten several `Calendar()` calls combined with `c()`
#'   into a proper JSON array.
#'
#' @examples
#' Calendar("work", "Work", backgroundColor = "#00a9ff")
#' c(Calendar("work", "Work"), Calendar("home", "Home", backgroundColor = "#03bd9e"))
#'
#' @seealso [renderCalendar()]
#' @export
Calendar <- function(
    id,
    name,
    backgroundColor = NULL,
    borderColor = NULL,
    dragBackgroundColor = NULL,
    color = NULL,
    ...,
    .opts = list()) {
  args <- list(
    id = id,
    name = name,
    backgroundColor = backgroundColor,
    borderColor = borderColor,
    dragBackgroundColor = dragBackgroundColor,
    color = color
  )

  # Merge with precedence ... > args > .opts, keeping the last value per key.
  config <- c(.opts, Filter(Negate(is.null), args), list(...))
  config <- config[!duplicated(names(config), fromLast = TRUE)]

  list(structure(config, class = "toasteR_calendar"))
}


#' Build the JSON payload consumed by the toasteR calendar binding
#'
#' Split out from [renderCalendar()] so the config-building logic can be
#' exercised directly, without standing up a Shiny session.
#'
#' @inheritParams renderCalendar
#' @param events A `data.frame` of events.
#' @param extra A list of additional config entries (the `...` of
#'   `renderCalendar()`).
#' @return A JSON string.
#' @keywords internal
#' @noRd
calendar_payload <- function(events,
                             calendars = list(),
                             view = "month",
                             mode = NULL,
                             tz = NULL,
                             options = list(),
                             on = c("clickEvent", "selectDateTime"),
                             on_given = FALSE,
                             extra = list(),
                             .opts = list()) {
  if (!is.data.frame(events)) {
    stop("renderCalendar() expression must return a data.frame", call. = FALSE)
  }
  check_view(view)
  check_tz(tz)

  if (!is.null(mode)) {
    if (!inherits(mode, "toasteR_calendar_mode")) {
      stop("mode must come from calendarMode()", call. = FALSE)
    }
    # An `on` the caller actually typed wins; otherwise the mode decides.
    if (!isTRUE(on_given)) on <- mode$on
  }

  config <- list(
    defaultView = view,
    # TOAST UI Calendar reports usage to Google Analytics unless told not to. A
    # Shiny app should not do that behind its author's back.
    usageStatistics = FALSE
  )

  if (length(calendars) > 0) {
    config$calendars <- flatten_defs(calendars, "toasteR_calendar")
  }

  # Merge with precedence ... > .opts > options > mode > tz > base config. Drop
  # earlier duplicate names so the highest-precedence value wins.
  config <- c(config, tz_option(tz), mode$options, options, .opts, extra)
  config <- config[!duplicated(names(config), fromLast = TRUE)]

  # `week` is merged one level deeper than the rest of the config: setting an
  # unrelated week option such as `hourStart` should not silently bring the
  # Milestone/Task panel back.
  week <- c(calendar_week_defaults, config$week)
  config$week <- week[!duplicated(names(week), fromLast = TRUE)]

  payload <- list(
    options = config,
    events = events_to_list(events),
    listen = on
  )

  jsonlite::toJSON(payload, auto_unbox = TRUE, null = "null")
}


#' Render a TOAST UI Calendar in Shiny
#'
#' @description
#' Creates a reactive TOAST UI Calendar for use in Shiny applications. Assign the
#' result to an `output$<id>` slot whose UI counterpart is [calendarOutput()].
#'
#' This is a thin wrapper around TOAST UI Calendar. For the complete list of
#' options, see the
#' \href{https://nhn.github.io/tui.calendar/latest/}{official TOAST UI Calendar documentation}.
#'
#' @param expr A reactive expression that returns a `data.frame` of events, one
#'   row per event. Returning `NULL` renders nothing and leaves any existing
#'   calendar in place, so an expression gated on [shiny::req()] behaves the way
#'   it does elsewhere in Shiny.
#'
#'   Recognised columns are TOAST UI Calendar's own event fields: `id`,
#'   `calendarId`, `title`, `start`, `end`, `isAllday`, `category`, `location`,
#'   `state`, `attendees`, `body`. `start`/`end` may be `Date` or `POSIXct` —
#'   they are converted to ISO 8601 for you, with `Date` staying a plain calendar
#'   day so an all-day event is not shifted by the viewer's timezone. `id` and
#'   `calendarId` are filled in when absent, because TOAST UI Calendar addresses
#'   every event by that pair.
#' @param calendars A vector (`c(...)`) or list of calendar-group definitions.
#'   Build them with [Calendar()], or pass raw named lists. Groups give events a
#'   shared name and colour.
#' @param view The initial view: `"month"` (the default), `"week"`, or `"day"`.
#'   Change it later with [calendarSetView()].
#' @param mode A [calendarMode()] describing which gestures the calendar responds
#'   to. Supplying one sets the matching TOAST UI options *and* the matching
#'   Shiny listeners together, so `mode = calendarMode("crud")` is all that is
#'   needed to make a calendar draggable and clickable. Anything you pass in
#'   `options` or `on` still wins. Defaults to `NULL`, leaving the calendar as
#'   TOAST UI Calendar ships it.
#' @param tz The IANA timezone the calendar renders in, e.g.
#'   `"America/New_York"`. Defaults to the server's own zone, so a time is the
#'   same time for every viewer and matches what [calendarForm()] shows in its
#'   modal. Pass `NULL` to render in each viewer's local zone instead — correct
#'   for a personal calendar, wrong for a shared booking system.
#' @param options A named list of additional TOAST UI Calendar constructor
#'   options (e.g. `isReadOnly`, `useDetailPopup`, `week`, `month`, `theme`,
#'   `template`).
#'
#'   toasteR changes one upstream default: the Milestone and Task panel above
#'   the time grid of the week and day views starts hidden, since it is empty
#'   unless events carry those categories. Ask for it back with
#'   `options = list(week = list(taskView = TRUE))`, or for one row only with
#'   `taskView = "milestone"`. Other `week` options are merged with that
#'   default rather than replacing it.
#' @param on A character vector of TOAST UI Calendar event names to forward to
#'   Shiny as input values. Each fired event sets `input$<outputId>` to a list
#'   containing an `action` field (the event name) plus the event's own fields,
#'   with every date rendered as a UTC ISO 8601 string. Useful names are
#'   `"clickEvent"`, `"selectDateTime"` (a drag over empty space — the natural
#'   "create" gesture), `"beforeUpdateEvent"` (a drag or resize of an existing
#'   event), and `"beforeDeleteEvent"`. Defaults to
#'   `c("clickEvent", "selectDateTime")`. Pass `NULL` to forward nothing.
#'
#'   Named `on` rather than `events` because for a calendar the rendered *data*
#'   are events too; this argument is about which browser gestures reach Shiny.
#'   When `mode` is supplied and `on` is not, the mode chooses the listeners.
#' @param ... Additional named elements merged into the calendar config. Later
#'   arguments override matching keys from `options`/`.opts`.
#' @param .opts A named list of additional config entries, useful for
#'   programmatic inclusion. Elements in `...` override matching keys in `.opts`.
#' @param env The environment in which to evaluate `expr`.
#' @param quoted Logical. Is `expr` already quoted? If not, it will be quoted.
#' @param outputArgs A list of arguments passed to [calendarOutput()] when the
#'   render function is used in an interactive R Markdown document.
#'
#' @details
#' The calendar's visible range is reported to Shiny as `input$<outputId>_range`
#' — a list of `start`, `end` and `view` — after the first render and after every
#' view change or navigation. Use it to load only the events currently on screen.
#'
#' TOAST UI Calendar's `beforeUpdateEvent` and `beforeDeleteEvent` are
#' *proposals*: the browser reports the gesture but does not apply it. toasteR
#' leaves it that way on purpose, so the R data.frame stays the single source of
#' truth. Handle the input, update your data, then push the change back with
#' [calendarUpdateEvent()] or [calendarDeleteEvent()].
#'
#' JavaScript callbacks (such as a `template` function) must be wrapped using
#' [js()]. Event *data* is never evaluated as JavaScript.
#'
#' @return A Shiny render function, suitable for assigning to an output slot.
#'
#' @examples
#' \dontrun{
#' library(shiny)
#' library(toasteR)
#'
#' events <- data.frame(
#'   id    = "1",
#'   title = "Kickoff",
#'   start = as.POSIXct("2026-08-05 09:00:00"),
#'   end   = as.POSIXct("2026-08-05 10:00:00")
#' )
#'
#' ui <- fluidPage(calendarOutput("cal"), verbatimTextOutput("evt"))
#'
#' server <- function(input, output, session) {
#'   output$cal <- renderCalendar(events, view = "week")
#'   output$evt <- renderPrint(str(input$cal))
#' }
#'
#' shinyApp(ui, server)
#' }
#'
#' @seealso [calendarOutput()], [Calendar()], [calendarAddEvent()],
#'   [calendarSetView()]
#' @export
renderCalendar <- function(
    expr,
    calendars = c(),
    view = "month",
    mode = NULL,
    tz = default_tz(),
    options = list(),
    on = c("clickEvent", "selectDateTime"),
    ...,
    .opts = list(),
    env = parent.frame(),
    quoted = FALSE,
    outputArgs = list()) {

  func <- shiny::exprToFunction(expr, env, quoted)
  extra <- list(...)

  # `on = NULL` already means "forward nothing", so a mode may only supply the
  # listeners when the caller did not type `on` at all.
  on_given <- !missing(on)

  shiny::createRenderFunction(
    func,
    transform = function(data, session, name, ...) {
      # NULL means "nothing to show yet"; the binding leaves the calendar alone.
      if (is.null(data)) return(NULL)

      calendar_payload(
        data,
        calendars = calendars,
        view = view,
        mode = mode,
        tz = tz,
        options = options,
        on = on,
        on_given = on_given,
        extra = extra,
        .opts = .opts
      )
    },
    outputFunc = calendarOutput,
    outputArgs = outputArgs
  )
}
