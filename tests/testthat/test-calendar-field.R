html <- function(x) as.character(htmltools::renderTags(x)$html)


# --- calendarField() ----------------------------------------------------------

test_that("a field is wrapped so c() combines several into one list", {
  fs <- c(calendarField("title"), calendarField("body"))

  expect_length(fs, 2)
  expect_s3_class(fs[[1]], "toasteR_calendar_field")
  expect_identical(vapply(fs, function(f) f$name, ""), c("title", "body"))
})

test_that("labels default to a readable form of the event field name", {
  expect_identical(calendarField("title")[[1]]$label, "Title")
  expect_identical(calendarField("isAllday")[[1]]$label, "All day")
  expect_identical(calendarField("body")[[1]]$label, "Description")
  expect_identical(calendarField("room")[[1]]$label, "Room")
  expect_identical(calendarField("room", "Which room")[[1]]$label, "Which room")
})

test_that("a field renders its input at the id it is given", {
  f <- calendarField("title")[[1]]
  out <- html(calendar_field_ui(f, "cal_form1_title", "Kickoff"))

  expect_match(out, 'id="cal_form1_title"')
  expect_match(out, 'value="Kickoff"')
})

test_that("extra arguments reach the underlying Shiny input", {
  f <- calendarField("body", ui = shiny::textAreaInput, rows = 5)[[1]]
  out <- html(calendar_field_ui(f, "x", "notes"))

  expect_match(out, "<textarea")
  expect_match(out, 'rows="5"')
})

test_that("value_arg supports inputs that call it something other than value", {
  f <- calendarField(
    "room", "Room",
    ui = shiny::selectInput, choices = c("A", "B"), value_arg = "selected"
  )[[1]]
  out <- html(calendar_field_ui(f, "x", "B"))

  expect_match(out, "<select")
  expect_match(out, '<option value="B" selected>B</option>')
})

test_that("a NULL prefill leaves the input at its own default", {
  # Rather than forcing an empty value into an input whose default is not empty.
  f <- calendarField("done", ui = shiny::checkboxInput, value = TRUE)[[1]]
  expect_match(html(calendar_field_ui(f, "x", NULL)), "checked")
})

test_that("a field rejects a ui that is not a function", {
  expect_error(calendarField("title", ui = "textInput"), "function")
})


# --- Required fields ----------------------------------------------------------

test_that("missing required values are reported by label", {
  fs <- c(calendarField("title", required = TRUE), calendarField("body"))

  expect_identical(
    calendar_form_missing(fs, list(title = "", body = "")),
    "Title"
  )
  expect_length(calendar_form_missing(fs, list(title = "Kickoff", body = "")), 0)
})

test_that("NULL, NA and whitespace all count as missing", {
  fs <- calendarField("title", required = TRUE)

  expect_length(calendar_form_missing(fs, list(title = NULL)), 1)
  expect_length(calendar_form_missing(fs, list(title = NA)), 1)
  expect_length(calendar_form_missing(fs, list(title = "   ")), 1)
  expect_length(calendar_form_missing(fs, list(title = "x")), 0)
})

test_that("a required FALSE checkbox is present, not missing", {
  # FALSE is a real answer; only absence is missing.
  fs <- calendarField("ok", ui = shiny::checkboxInput, required = TRUE)
  expect_length(calendar_form_missing(fs, list(ok = FALSE)), 0)
})


# --- Date/time round trip -----------------------------------------------------

test_that("an ISO instant is shown as wall-clock time in the form's zone", {
  # 13:00 UTC is 09:00 in New York; the modal must show what the grid shows.
  expect_identical(
    format_datetime_local("2026-08-05T13:00:00.000Z", "America/New_York"),
    "2026-08-05T09:00"
  )
  expect_identical(
    format_datetime_local("2026-08-05T13:00:00.000Z", "UTC"),
    "2026-08-05T13:00"
  )
})

test_that("a POSIXct prefill is converted to the form's zone too", {
  t <- as.POSIXct("2026-08-05 13:00:00", tz = "UTC")
  expect_identical(format_datetime_local(t, "America/New_York"), "2026-08-05T09:00")
})

test_that("a date-only value stays on its own day in any zone", {
  # An all-day event on the 5th is on the 5th everywhere; shifting it by an
  # offset would move it to the 4th west of UTC.
  expect_identical(format_datetime_local("2026-08-05", "America/New_York"), "2026-08-05T00:00")
  expect_identical(
    format_datetime_local(as.Date("2026-08-05"), "Asia/Tokyo"),
    "2026-08-05T00:00"
  )
})

test_that("a typed wall-clock time is read back in the chosen zone", {
  got <- parse_datetime_local("2026-08-05T09:00", "America/New_York")

  expect_s3_class(got, "POSIXct")
  expect_identical(format(got, "%Y-%m-%dT%H:%M:%S", tz = "UTC"), "2026-08-05T13:00:00")
  expect_identical(attr(got, "tzone"), "America/New_York")
})

test_that("the same wall clock in two zones is two different instants", {
  ny <- parse_datetime_local("2026-08-05T09:00", "America/New_York")
  tokyo <- parse_datetime_local("2026-08-05T09:00", "Asia/Tokyo")

  expect_false(isTRUE(all.equal(as.numeric(ny), as.numeric(tokyo))))
})

test_that("format and parse round-trip through the browser's wire format", {
  t <- as.POSIXct("2026-08-05 09:00:00", tz = "America/New_York")
  wire <- format_datetime_local(t, "America/New_York")

  expect_equal(as.numeric(parse_datetime_local(wire, "America/New_York")), as.numeric(t))
})

test_that("blank and unparseable date/time values become NULL, not NA", {
  expect_null(parse_datetime_local("", "UTC"))
  expect_null(parse_datetime_local(NULL, "UTC"))
  expect_null(parse_datetime_local("not a time", "UTC"))
  expect_null(format_datetime_local(NULL, "UTC"))
  expect_null(format_datetime_local(NA, "UTC"))
})

test_that("seconds in an incoming value are accepted and dropped", {
  expect_identical(format_datetime_local("2026-08-05T09:30:45+00:00", "UTC"), "2026-08-05T09:30")
})


# --- calendarDateTimeInput() --------------------------------------------------

test_that("the datetime input carries the class the binding looks for", {
  out <- html(calendarDateTimeInput("start", "Start", "2026-08-05T09:00"))

  expect_match(out, 'type="datetime-local"')
  expect_match(out, "toaster-datetime")
  expect_match(out, 'id="start"')
  expect_match(out, 'value="2026-08-05T09:00"')
})


# --- Timezone field -----------------------------------------------------------

test_that("the timezone field offers real zones and defaults to the form's", {
  f <- calendarTimezoneField()[[1]]

  expect_identical(f$role, "timezone")
  out <- html(calendar_field_ui(f, "tz", "America/New_York"))
  expect_match(out, '<option value="America/New_York" selected>')
})

test_that("the timezone field can be narrowed to a shortlist", {
  f <- calendarTimezoneField(choices = c("UTC", "America/New_York"))[[1]]
  out <- html(calendar_field_ui(f, "tz", "UTC"))

  expect_match(out, '<option value="UTC" selected>')
  expect_false(grepl("Asia/Tokyo", out))
})


# --- The default field set ----------------------------------------------------

test_that("calendarFields() covers title, times and description", {
  names <- vapply(calendarFields(), function(f) f$name, "")

  expect_true(all(c("title", "start", "end", "body") %in% names))
  expect_true("timezone" %in% names)
})

test_that("title is required by default and description is not", {
  fs <- calendarFields()
  req <- vapply(fs, function(f) f$required, logical(1))
  names(req) <- vapply(fs, function(f) f$name, "")

  expect_true(req[["title"]])
  expect_true(req[["start"]])
  expect_false(req[["body"]])
})

test_that("the default fields can be extended with custom ones", {
  fs <- c(calendarFields(), calendarField("room", "Room", ui = shiny::selectInput,
                                          choices = c("A"), value_arg = "selected"))

  expect_identical(fs[[length(fs)]]$name, "room")
})


# --- Prefill and collection ---------------------------------------------------

test_that("prefill formats each field's stored value for its input", {
  fs <- c(calendarField("title"), calendarDateTimeField("start"))
  got <- calendar_form_prefill(fs, list(title = "Kickoff", start = "2026-08-05T13:00:00Z"), "UTC")

  expect_identical(got$title, "Kickoff")
  expect_identical(got$start, "2026-08-05T13:00")
})

test_that("prefill leaves a field the event has nothing for as NULL", {
  fs <- c(calendarField("title"), calendarField("room"))
  got <- calendar_form_prefill(fs, list(title = "Kickoff"), "UTC")

  expect_null(got$room)
})

test_that("the timezone field prefills with the form's zone", {
  got <- calendar_form_prefill(calendarTimezoneField(), list(), "Asia/Tokyo")
  expect_identical(got$timezone, "Asia/Tokyo")
})

test_that("collected values are parsed with the field's own rule", {
  fs <- c(calendarField("title"), calendarDateTimeField("start"))
  ids <- c(title = "f_title", start = "f_start")
  input <- list(f_title = "Kickoff", f_start = "2026-08-05T09:00")

  got <- calendar_form_values(fs, ids, input, "UTC")

  expect_identical(got$title, "Kickoff")
  expect_s3_class(got$start, "POSIXct")
  expect_identical(format(got$start, "%H:%M", tz = "UTC"), "09:00")
})

test_that("a picked timezone overrides the form's when parsing the times", {
  # This is the whole point of the timezone field: 09:00 means 09:00 there.
  fs <- c(calendarDateTimeField("start"), calendarTimezoneField())
  ids <- c(start = "f_start", timezone = "f_tz")
  input <- list(f_start = "2026-08-05T09:00", f_tz = "Asia/Tokyo")

  got <- calendar_form_values(fs, ids, input, "UTC")

  expect_identical(format(got$start, "%Y-%m-%dT%H:%M:%S", tz = "UTC"), "2026-08-05T00:00:00")
  expect_identical(got$timezone, "Asia/Tokyo")
})

test_that("a bogus picked timezone falls back to the form's zone", {
  fs <- c(calendarDateTimeField("start"), calendarTimezoneField())
  ids <- c(start = "f_start", timezone = "f_tz")
  input <- list(f_start = "2026-08-05T09:00", f_tz = "Mars/Olympus")

  got <- calendar_form_values(fs, ids, input, "UTC")
  expect_identical(format(got$start, "%H:%M", tz = "UTC"), "09:00")
})
