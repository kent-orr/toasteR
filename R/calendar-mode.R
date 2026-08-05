# Calendar modes ---------------------------------------------------------------
#
# A mode is a named bundle of "which gestures does this calendar respond to, and
# which TOAST UI options does that imply". It exists because the interesting
# behaviours — drag to create, click to edit, drag to move — each need a listener
# and an option set together, and getting one without the other produces a
# calendar that looks interactive but silently does nothing.
#
# A mode carries no data and no callbacks. It answers "what can the user do
# here", and nothing about what happens next; that is calendarForm()'s job.


# The gesture flags a mode is built from, in the order they appear in `on`.
calendar_gestures <- c(
  create = "selectDateTime",
  edit   = "clickEvent",
  move   = "beforeUpdateEvent",
  delete = "beforeDeleteEvent"
)

# preset -> gesture flags. `isReadOnly` is derived rather than listed, so a
# preset and its overrides can never disagree about it.
calendar_presets <- list(
  crud     = c(create = TRUE,  edit = TRUE,  move = TRUE,  delete = TRUE),
  select   = c(create = FALSE, edit = TRUE,  move = FALSE, delete = FALSE),
  readonly = c(create = FALSE, edit = FALSE, move = FALSE, delete = FALSE)
)


#' Describe what a calendar's users are allowed to do
#'
#' @description
#' Bundles a set of gestures — drag empty space to create, click an event to
#' edit, drag or resize an event to move it — into the TOAST UI Calendar options
#' and Shiny listeners that implement them. Pass the result to
#' [renderCalendar()]'s `mode` argument.
#'
#' Modes exist because gestures are not a single switch. "Drag to create" needs
#' both `gridSelection` enabled *and* `selectDateTime` forwarded to Shiny; supply
#' one without the other and the calendar looks interactive but nothing reaches
#' the server. A mode keeps the pair together.
#'
#' @param preset One of:
#'   * `"crud"` (the default) — every editing gesture is live. Pair with
#'     [calendarForm()] to get create and edit modals for free.
#'   * `"select"` — events can be clicked but not changed.
#'   * `"readonly"` — a display calendar; no gesture reaches Shiny.
#' @param create,edit,move,delete Logical overrides for the individual gestures,
#'   applied on top of `preset`. `NULL` (the default) keeps the preset's value.
#'   `create` is the drag over empty space, `edit` the click on an event, `move`
#'   a drag or resize of an existing event, and `delete` TOAST UI's own delete
#'   button.
#' @param popups Logical. Whether to leave TOAST UI Calendar's built-in event
#'   form and detail popups switched on. Defaults to `FALSE`, because
#'   [calendarForm()] replaces them with Shiny modals and showing both would put
#'   two competing dialogs on screen for the same gesture. Set `TRUE` if you want
#'   the stock popups and no modal.
#' @param options A named list of additional TOAST UI Calendar options merged
#'   into the mode. Values here override the ones the mode derives.
#'
#' @return A list of class `"toasteR_calendar_mode"` with two elements:
#'   `options` (TOAST UI Calendar constructor options) and `on` (the character
#'   vector of events to forward to Shiny).
#'
#' @details
#' `isReadOnly` is derived, not configured: a calendar is read-only exactly when
#' no gesture can mutate it, i.e. when both `create` and `move` are off. Setting
#' `options = list(isReadOnly = TRUE)` still overrides that if you need it.
#'
#' @examples
#' calendarMode("crud")
#' calendarMode("select")
#'
#' # Create and edit, but do not let events be dragged around.
#' calendarMode("crud", move = FALSE)
#'
#' @seealso [renderCalendar()], [calendarForm()]
#' @export
calendarMode <- function(preset = c("crud", "select", "readonly"),
                         create = NULL,
                         edit = NULL,
                         move = NULL,
                         delete = NULL,
                         popups = FALSE,
                         options = list()) {
  preset <- match.arg(preset)
  flags <- calendar_presets[[preset]]

  overrides <- list(create = create, edit = edit, move = move, delete = delete)
  for (nm in names(overrides)) {
    if (!is.null(overrides[[nm]])) flags[[nm]] <- check_flag(overrides[[nm]], nm)
  }
  popups <- check_flag(popups, "popups")

  base <- list(
    # Read-only exactly when no gesture can change anything.
    isReadOnly = !(flags[["create"]] || flags[["move"]]),
    gridSelection = flags[["create"]],
    useFormPopup = popups,
    useDetailPopup = popups
  )

  config <- c(base, options)
  config <- config[!duplicated(names(config), fromLast = TRUE)]

  structure(
    list(
      options = config,
      on = unname(calendar_gestures[names(flags)[flags]])
    ),
    class = "toasteR_calendar_mode"
  )
}


#' Validate a length-one logical argument
#' @param x The value to check.
#' @param name The argument name, for the error message.
#' @return `x` as a bare logical.
#' @keywords internal
#' @noRd
check_flag <- function(x, name) {
  if (!is.logical(x) || length(x) != 1L || is.na(x)) {
    stop(sprintf("%s must be TRUE or FALSE", name), call. = FALSE)
  }
  as.logical(x)
}


#' Validate an IANA timezone name
#'
#' Checked in R so a typo reports itself here, rather than leaving TOAST UI
#' Calendar to fall back to the browser's zone and silently shift every event.
#'
#' @param tz A timezone name, or `NULL`.
#' @return `tz`, unchanged.
#' @keywords internal
#' @noRd
check_tz <- function(tz) {
  if (is.null(tz)) return(NULL)
  if (!is.character(tz) || length(tz) != 1L || is.na(tz) || !nzchar(tz)) {
    stop("tz must be a single timezone name, or NULL", call. = FALSE)
  }
  if (!tz %in% OlsonNames()) {
    stop(
      sprintf("'%s' is not a known timezone; see OlsonNames()", tz),
      call. = FALSE
    )
  }
  tz
}


#' The default timezone for calendars
#'
#' `Sys.timezone()` returns `NA` on a machine that cannot work out its own zone;
#' UTC is the honest fallback, and better than letting `NA` reach the browser.
#'
#' @return A single timezone name.
#' @keywords internal
#' @noRd
default_tz <- function() {
  tz <- Sys.timezone()
  if (is.null(tz) || is.na(tz) || !nzchar(tz) || !tz %in% OlsonNames()) {
    return("UTC")
  }
  tz
}


#' Build the TOAST UI Calendar `timezone` option
#' @param tz A timezone name, or `NULL`.
#' @return A named list to merge into the config, possibly empty.
#' @keywords internal
#' @noRd
tz_option <- function(tz) {
  if (is.null(tz)) return(list())
  list(timezone = list(zones = list(list(timezoneName = tz))))
}
