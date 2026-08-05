# Calendar form fields ----------------------------------------------------------
#
# A field says three things about one piece of an event: how to draw an input for
# it, how to turn a stored value into something that input can display, and how
# to turn what the user typed back into an R value.
#
# Timezones are the reason format/parse take a zone rather than being plain
# conversions. An `<input type="datetime-local">` has no timezone at all — it
# holds a wall clock and nothing else — so the zone has to come from outside,
# either from calendarForm()'s `tz` or from the timezone field the user picked.
# Keeping the browser out of that conversion means the value R receives is the
# instant the user meant, not the instant their laptop's clock happened to imply.


# Readable labels for the TOAST UI Calendar event fields. Anything not listed
# falls back to capitalising the name.
calendar_field_labels <- c(
  title      = "Title",
  start      = "Start",
  end        = "End",
  isAllday   = "All day",
  body       = "Description",
  location   = "Location",
  state      = "State",
  attendees  = "Attendees",
  category   = "Category",
  calendarId = "Calendar",
  timezone   = "Timezone"
)


#' Default label for an event field name
#' @param name The event field name.
#' @return A single string.
#' @keywords internal
#' @noRd
calendar_default_label <- function(name) {
  if (name %in% names(calendar_field_labels)) {
    return(unname(calendar_field_labels[[name]]))
  }
  paste0(toupper(substring(name, 1, 1)), substring(name, 2))
}


#' Define one input in a calendar event form
#'
#' @description
#' Describes a single field of the modal [calendarForm()] opens: which event
#' field it edits, what input to draw for it, and whether it must be filled in.
#' Combine several with `c()`, the same way [Calendar()] definitions combine.
#'
#' The defaults are chosen so the common case is one argument:
#' `calendarField("location")` is a labelled text box bound to the event's
#' `location` field.
#'
#' @param name The event field this input edits — one of TOAST UI Calendar's own
#'   fields (`title`, `body`, `location`, ...) or any name of your own. It is
#'   the name the value arrives under in your `on_create`/`on_update` handler.
#' @param label The label shown above the input. Defaults to a readable form of
#'   `name`.
#' @param ui The Shiny input function to draw, called as
#'   `ui(inputId, label, ...)`. Defaults to [shiny::textInput()]. Any input
#'   function with that leading signature works — [shiny::textAreaInput()],
#'   [shiny::selectInput()], [shiny::numericInput()], [shiny::checkboxInput()],
#'   or one of your own.
#' @param ... Further arguments passed to `ui`, e.g. `choices` for a
#'   `selectInput` or `rows` for a `textAreaInput`. A value supplied here acts as
#'   the default for a *new* event; an existing event's own value overrides it.
#' @param value_arg The name of the argument `ui` takes its current value in.
#'   Defaults to `"value"`; pass `"selected"` for [shiny::selectInput()] and
#'   [shiny::radioButtons()].
#' @param required Logical. Whether saving is blocked while the field is empty.
#'   Defaults to `FALSE`. `FALSE` in a checkbox counts as filled in — only
#'   absence is missing.
#' @param format A function `(value, tz)` turning the event's stored value into
#'   something `ui` can display. Defaults to showing it unchanged.
#' @param parse A function `(value, tz)` turning what the user typed into the R
#'   value handed to your handler. Defaults to passing it through unchanged.
#'
#' @return A one-element list wrapping the field definition, so several fields
#'   combined with `c()` form a proper list.
#'
#' @examples
#' calendarField("location")
#' calendarField("body", "Notes", ui = shiny::textAreaInput, rows = 4)
#' calendarField("room", "Room",
#'   ui = shiny::selectInput,
#'   choices = c("Blue", "Green"), value_arg = "selected"
#' )
#'
#' @seealso [calendarFields()], [calendarDateTimeField()], [calendarForm()]
#' @export
calendarField <- function(name,
                          label = NULL,
                          ui = shiny::textInput,
                          ...,
                          value_arg = "value",
                          required = FALSE,
                          format = NULL,
                          parse = NULL) {
  if (!is.character(name) || length(name) != 1L || !nzchar(name)) {
    stop("name must be a single non-empty string", call. = FALSE)
  }
  if (!is.function(ui)) {
    stop("ui must be a function, such as shiny::textInput", call. = FALSE)
  }

  list(structure(
    list(
      name = name,
      label = if (is.null(label)) calendar_default_label(name) else label,
      ui = ui,
      args = list(...),
      value_arg = value_arg,
      required = check_flag(required, "required"),
      format = format,
      parse = parse,
      role = NULL
    ),
    class = "toasteR_calendar_field"
  ))
}


#' Draw one field's input
#'
#' A prefilled value beats a default supplied through `...`; both are written to
#' the same argument, so the default is dropped rather than passed twice.
#'
#' @param field A `toasteR_calendar_field`.
#' @param inputId The input ID to render at.
#' @param value The value to prefill, or `NULL` to leave the input's own default.
#' @return A Shiny UI object.
#' @keywords internal
#' @noRd
calendar_field_ui <- function(field, inputId, value = NULL) {
  args <- field$args
  if (!is.null(value)) args[[field$value_arg]] <- value

  do.call(field$ui, c(list(inputId, field$label), args))
}


#' Is a collected value absent?
#'
#' `FALSE` is an answer, not an absence — an unchecked box has been filled in.
#'
#' @param x A collected value.
#' @return `TRUE` when the field should count as unfilled.
#' @keywords internal
#' @noRd
value_is_missing <- function(x) {
  if (is.null(x) || length(x) == 0L) return(TRUE)
  if (all(is.na(x))) return(TRUE)
  if (is.character(x) && !any(nzchar(trimws(x)))) return(TRUE)
  FALSE
}


#' Labels of the required fields that were left empty
#' @param fields A list of `toasteR_calendar_field`s.
#' @param values The collected values, named by field.
#' @return A character vector of labels, empty when nothing is missing.
#' @keywords internal
#' @noRd
calendar_form_missing <- function(fields, values) {
  required <- Filter(function(f) isTRUE(f$required), fields)
  missing <- Filter(function(f) value_is_missing(values[[f$name]]), required)
  vapply(missing, function(f) f$label, character(1))
}


# --- Date and time ------------------------------------------------------------

#' Coerce a stored event value to a POSIXct instant
#'
#' A value carrying an offset (`Z`, `+02:00`) names an instant, and is read as
#' one. A date-only or naive value names a wall clock, and is read in `tz` — so
#' an all-day event on the 5th stays on the 5th rather than sliding to the 4th
#' west of UTC.
#'
#' @param x A `POSIXct`, `Date`, or string.
#' @param tz The zone to read zone-less values in.
#' @return A `POSIXct`, or `NULL` when `x` cannot be read as a time.
#' @keywords internal
#' @noRd
as_posix <- function(x, tz) {
  if (inherits(x, "POSIXt")) return(as.POSIXct(x))
  if (inherits(x, "Date")) return(as.POSIXct(format(x, "%Y-%m-%d"), tz = tz))

  s <- as.character(x)[1]
  if (is.na(s) || !nzchar(s)) return(NULL)

  # Date only: a calendar day, not an instant.
  if (grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", s)) return(as.POSIXct(s, tz = tz))

  s <- sub("T", " ", s, fixed = TRUE)
  s <- sub("\\.[0-9]+", "", s) # fractional seconds; %OS is not needed here

  if (grepl("(Z|[+-][0-9]{2}:?[0-9]{2})$", s)) {
    # strptime's %z wants +0000, not the ISO 8601 +00:00.
    s <- sub("Z$", "+0000", s)
    s <- sub("([+-][0-9]{2}):([0-9]{2})$", "\\1\\2", s)
    out <- as.POSIXct(s, format = "%Y-%m-%d %H:%M:%S%z", tz = "UTC")
    if (is.na(out)) out <- as.POSIXct(s, format = "%Y-%m-%d %H:%M%z", tz = "UTC")
    return(out)
  }

  out <- as.POSIXct(s, format = "%Y-%m-%d %H:%M:%S", tz = tz)
  if (is.na(out)) out <- as.POSIXct(s, format = "%Y-%m-%d %H:%M", tz = tz)
  out
}


#' Render an instant as the wall clock a datetime-local input displays
#' @param value A `POSIXct`, `Date`, or ISO 8601 string.
#' @param tz The zone to show the wall clock in.
#' @return A `"YYYY-MM-DDTHH:MM"` string, or `NULL`.
#' @keywords internal
#' @noRd
format_datetime_local <- function(value, tz) {
  if (is.null(value) || length(value) == 0L) return(NULL)
  if (all(is.na(value))) return(NULL)

  p <- as_posix(value, tz)
  if (is.null(p) || is.na(p)) return(NULL)

  format(p, "%Y-%m-%dT%H:%M", tz = tz)
}


#' Read a typed wall clock as an instant in a given zone
#' @param value A `"YYYY-MM-DDTHH:MM"` string from the browser.
#' @param tz The zone the wall clock is in.
#' @return A `POSIXct` in `tz`, or `NULL` when nothing usable was typed.
#' @keywords internal
#' @noRd
parse_datetime_local <- function(value, tz) {
  if (is.null(value) || length(value) == 0L) return(NULL)

  s <- as.character(value)[1]
  if (is.na(s) || !nzchar(s)) return(NULL)
  s <- sub("T", " ", s, fixed = TRUE)

  out <- as.POSIXct(s, format = "%Y-%m-%d %H:%M:%S", tz = tz)
  if (is.na(out)) out <- as.POSIXct(s, format = "%Y-%m-%d %H:%M", tz = tz)
  if (is.na(out)) return(NULL)
  out
}


#' A date and time input for a calendar event form
#'
#' @description
#' A plain `<input type="datetime-local">` wired to Shiny. Unlike a
#' [shiny::dateInput()] it carries a time, and unlike TOAST UI's own date picker
#' it needs no extra CDN assets.
#'
#' The value is a wall clock and carries no timezone: the browser reports
#' `"2026-08-05T09:00"` and nothing more. [calendarForm()] combines that with its
#' `tz` (or with whatever the form's timezone field is set to) to get the instant
#' the user meant. That is deliberate — reading the zone off the viewer's machine
#' would make the same booking mean different things to different people.
#'
#' @param inputId The input slot.
#' @param label The label shown above the input.
#' @param value Initial value as `"YYYY-MM-DDTHH:MM"`. Use
#'   [calendarDateTimeField()] to have this filled in from an event for you.
#' @param width CSS width of the input, e.g. `"200px"`.
#'
#' @return A Shiny UI element. `input$<inputId>` is the typed wall clock as a
#'   string, or `NULL` while the input is empty.
#'
#' @examples
#' calendarDateTimeInput("start", "Start", "2026-08-05T09:00")
#'
#' @seealso [calendarDateTimeField()], [calendarForm()]
#' @export
calendarDateTimeInput <- function(inputId, label, value = NULL, width = NULL) {
  htmltools::tags$div(
    class = "form-group shiny-input-container",
    style = if (!is.null(width)) sprintf("width:%s;", htmltools::validateCssUnit(width)),
    htmltools::tags$label(label, class = "control-label", `for` = inputId),
    htmltools::tags$input(
      id = inputId,
      type = "datetime-local",
      class = "form-control toaster-datetime",
      value = value
    )
  )
}


#' Define a date and time field
#'
#' @description
#' A [calendarField()] preconfigured with [calendarDateTimeInput()] and the
#' conversions that keep a wall clock and an instant straight: the event's stored
#' time is shown in the form's timezone, and what the user types is read back in
#' whichever zone the form is set to.
#'
#' @param name The event field, typically `"start"` or `"end"`.
#' @param label The label shown above the input. Defaults to a readable form of
#'   `name`.
#' @param required Logical. Whether saving is blocked while the field is empty.
#'
#' @return A one-element list wrapping the field definition.
#'
#' @examples
#' calendarDateTimeField("start", required = TRUE)
#'
#' @seealso [calendarField()], [calendarFields()]
#' @export
calendarDateTimeField <- function(name, label = NULL, required = FALSE) {
  calendarField(
    name,
    label = label,
    ui = calendarDateTimeInput,
    required = required,
    format = format_datetime_local,
    parse = parse_datetime_local
  )
}


#' Define a timezone field
#'
#' @description
#' A picker for the zone the form's date and time fields are read in. It is the
#' only field that changes how the *other* fields are interpreted: whatever it is
#' set to when the form is saved decides what `09:00` means.
#'
#' It defaults to [calendarForm()]'s own `tz`, so leaving it alone gives the
#' behaviour you would get without it.
#'
#' @param name The event field the chosen zone is reported under. Defaults to
#'   `"timezone"`.
#' @param label The label shown above the input.
#' @param choices Zones to offer. Defaults to every zone R knows
#'   ([OlsonNames()]); pass a shortlist for a form whose users only ever work in
#'   two or three of them.
#'
#' @return A one-element list wrapping the field definition.
#'
#' @examples
#' calendarTimezoneField()
#' calendarTimezoneField(choices = c("UTC", "America/New_York", "Europe/Berlin"))
#'
#' @seealso [calendarFields()], [calendarForm()]
#' @export
calendarTimezoneField <- function(name = "timezone",
                                  label = NULL,
                                  choices = NULL) {
  if (is.null(choices)) choices <- OlsonNames()

  field <- calendarField(
    name,
    label = label,
    ui = shiny::selectInput,
    choices = choices,
    value_arg = "selected",
    # An event with no zone of its own is shown in the form's zone.
    format = function(value, tz) if (value_is_missing(value)) tz else as.character(value)[1]
  )
  field[[1]]$role <- "timezone"
  field
}


#' The default set of calendar form fields
#'
#' @description
#' Title, start, end, an all-day switch, a timezone picker and a description —
#' what [calendarForm()] uses when you do not say otherwise. Extend it with
#' `c()` rather than rebuilding it:
#'
#' ```r
#' c(calendarFields(), calendarField("location"))
#' ```
#'
#' @param timezone Logical. Whether to include the timezone picker. Defaults to
#'   `TRUE`. Set `FALSE` for an app whose users all work in one zone; the form's
#'   `tz` still applies, they just cannot change it per event.
#'
#' @return A list of field definitions.
#'
#' @examples
#' length(calendarFields())
#' length(calendarFields(timezone = FALSE))
#'
#' @seealso [calendarField()], [calendarForm()]
#' @export
calendarFields <- function(timezone = TRUE) {
  fields <- c(
    calendarField("title", required = TRUE),
    calendarDateTimeField("start", required = TRUE),
    calendarDateTimeField("end"),
    calendarField("isAllday", ui = shiny::checkboxInput, value = FALSE),
    if (check_flag(timezone, "timezone")) calendarTimezoneField(),
    calendarField("body", ui = shiny::textAreaInput, rows = 3)
  )
  fields
}


# --- Prefill and collection ---------------------------------------------------

#' Which zone should this form's times be read in?
#'
#' The timezone field, when there is one and it holds a zone R recognises;
#' otherwise the form's own.
#'
#' @param fields A list of fields.
#' @param ids Named character vector mapping field name to input ID.
#' @param input The Shiny `input` object (or a plain list, in tests).
#' @param tz The form's zone.
#' @return A single timezone name.
#' @keywords internal
#' @noRd
resolve_form_tz <- function(fields, ids, input, tz) {
  field <- Find(function(f) identical(f$role, "timezone"), fields)
  if (is.null(field)) return(tz)

  picked <- input[[ids[[field$name]]]]
  if (is.character(picked) && length(picked) == 1L &&
      !is.na(picked) && picked %in% OlsonNames()) {
    return(picked)
  }
  tz
}


#' Turn an event into the values its form's inputs should start at
#' @param fields A list of fields.
#' @param event A named list of the event's stored values.
#' @param tz The form's zone.
#' @return A named list, one entry per field, `NULL` where there is nothing.
#' @keywords internal
#' @noRd
calendar_form_prefill <- function(fields, event, tz) {
  out <- lapply(fields, function(f) {
    raw <- event[[f$name]]
    if (is.null(f$format)) raw else f$format(raw, tz)
  })
  names(out) <- vapply(fields, function(f) f$name, character(1))
  out
}


#' Read a form's inputs back into event values
#'
#' The timezone is resolved first, because it decides how every date and time
#' field after it is read.
#'
#' @param fields A list of fields.
#' @param ids Named character vector mapping field name to input ID.
#' @param input The Shiny `input` object (or a plain list, in tests).
#' @param tz The form's zone.
#' @return A named list of parsed values.
#' @keywords internal
#' @noRd
calendar_form_values <- function(fields, ids, input, tz) {
  tz <- resolve_form_tz(fields, ids, input, tz)

  out <- lapply(fields, function(f) {
    raw <- input[[ids[[f$name]]]]
    if (is.null(f$parse)) raw else f$parse(raw, tz)
  })
  names(out) <- vapply(fields, function(f) f$name, character(1))
  out
}
