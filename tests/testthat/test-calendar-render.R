cal_payload_of <- function(...) {
  jsonlite::fromJSON(calendar_payload(...), simplifyVector = FALSE)
}

events_df <- function() {
  data.frame(
    id    = c("a", "b"),
    title = c("Kickoff", "Review"),
    start = as.POSIXct(c("2026-08-05 09:00:00", "2026-08-06 13:30:00"), tz = "UTC"),
    end   = as.POSIXct(c("2026-08-05 10:00:00", "2026-08-06 14:00:00"), tz = "UTC"),
    stringsAsFactors = FALSE
  )
}


# Event data -----------------------------------------------------------------

test_that("calendar_payload() sends one entry per event", {
  payload <- cal_payload_of(events_df())

  expect_length(payload$events, 2)
  expect_identical(payload$events[[1]]$title, "Kickoff")
  expect_identical(payload$events[[2]]$id, "b")
})

test_that("POSIXct columns are formatted as ISO 8601 with a JS-parsable offset", {
  # `new Date("2026-08-05 09:00:00")` is not portable across browsers, and a
  # "+0000" offset (R's %z) is not valid ISO 8601 for the JS Date parser — the
  # colon matters.
  payload <- cal_payload_of(events_df())

  expect_identical(payload$events[[1]]$start, "2026-08-05T09:00:00+00:00")
  expect_identical(payload$events[[1]]$end, "2026-08-05T10:00:00+00:00")
})

test_that("Date columns are formatted as plain calendar days", {
  df <- data.frame(
    title = "Holiday",
    start = as.Date("2026-08-05"),
    end   = as.Date("2026-08-05"),
    isAllday = TRUE,
    stringsAsFactors = FALSE
  )
  payload <- cal_payload_of(df)

  expect_identical(payload$events[[1]]$start, "2026-08-05")
  expect_true(payload$events[[1]]$isAllday)
})

test_that("missing id and calendarId are filled in", {
  # TOAST UI Calendar addresses every event by (id, calendarId); an event
  # without them cannot be updated or deleted later.
  df <- data.frame(title = c("One", "Two"), stringsAsFactors = FALSE)
  payload <- cal_payload_of(df)

  ids <- vapply(payload$events, function(e) e$id, character(1))
  expect_identical(ids, c("1", "2"))
  expect_identical(payload$events[[1]]$calendarId, default_calendar_id)
})

test_that("supplied ids and calendarIds are left untouched", {
  df <- data.frame(
    id = c("x", "y"),
    calendarId = c("work", "home"),
    title = c("One", "Two"),
    stringsAsFactors = FALSE
  )
  payload <- cal_payload_of(df)

  expect_identical(payload$events[[1]]$id, "x")
  expect_identical(payload$events[[2]]$calendarId, "home")
})

test_that("an empty data.frame serializes as an empty event array", {
  payload <- calendar_payload(events_df()[0, ])
  expect_match(payload, '"events":\\[\\]')
})

test_that("calendar_payload() errors when the expression is not a data.frame", {
  expect_error(calendar_payload(list(title = "x")), "data.frame")
})


# Constructor options --------------------------------------------------------

test_that("view is sent as the calendar's defaultView", {
  payload <- cal_payload_of(events_df(), view = "week")
  expect_identical(payload$options$defaultView, "week")
})

test_that("an unknown view is rejected in R, naming the valid ones", {
  expect_error(calendar_payload(events_df(), view = "year"), "month")
})

test_that("usage statistics are off by default but can be turned back on", {
  # TOAST UI Calendar phones home to Google Analytics unless told not to; a
  # Shiny app should not do that behind its author's back.
  expect_false(cal_payload_of(events_df())$options$usageStatistics)
  expect_true(
    cal_payload_of(events_df(), options = list(usageStatistics = TRUE))$options$usageStatistics
  )
})

test_that("the milestone and task panels are hidden by default", {
  # The panel sits above the time grid in the week and day views, and is empty
  # for a calendar that has no milestone or task events.
  expect_false(cal_payload_of(events_df())$options$week$taskView)
})

test_that("the task panel can be turned back on", {
  payload <- cal_payload_of(events_df(), options = list(week = list(taskView = TRUE)))
  expect_true(payload$options$week$taskView)
})

test_that("an unrelated week option does not bring the task panel back", {
  # `week` is merged a level deeper than the rest of the config, so setting
  # hourStart does not silently discard the taskView default.
  payload <- cal_payload_of(events_df(), options = list(week = list(hourStart = 8)))

  expect_false(payload$options$week$taskView)
  expect_identical(payload$options$week$hourStart, 8L)
})

test_that("Calendar() definitions are flattened into an array", {
  payload <- cal_payload_of(
    events_df(),
    calendars = c(
      Calendar("work", "Work", backgroundColor = "#00a9ff"),
      Calendar("home", "Home")
    )
  )

  expect_length(payload$options$calendars, 2)
  expect_identical(payload$options$calendars[[1]]$id, "work")
  expect_identical(payload$options$calendars[[1]]$name, "Work")
  expect_identical(payload$options$calendars[[1]]$backgroundColor, "#00a9ff")
  expect_identical(payload$options$calendars[[2]]$id, "home")
})

test_that("Calendar() drops the marker class and accepts extra options", {
  out <- flatten_defs(Calendar("work", "Work", customField = 1), "toasteR_calendar")
  expect_false(inherits(out[[1]], "toasteR_calendar"))
  expect_identical(out[[1]]$customField, 1)
})

test_that("no calendars means no calendars key", {
  expect_null(cal_payload_of(events_df())$options$calendars)
})

test_that("options and ... are merged into the calendar config", {
  payload <- cal_payload_of(
    events_df(),
    options = list(isReadOnly = TRUE, useDetailPopup = FALSE),
    extra = list(useDetailPopup = TRUE)
  )
  expect_true(payload$options$isReadOnly)
  expect_true(payload$options$useDetailPopup)
})

test_that("js() sentinels survive serialization inside the calendar options", {
  payload <- cal_payload_of(
    events_df(),
    options = list(template = list(time = js("(e) => e.title")))
  )
  expect_identical(payload$options$template$time, "<js>(e) => e.title</js>")
})


# Forwarded events -----------------------------------------------------------

test_that("the events forwarded to Shiny default to click and select", {
  payload <- cal_payload_of(events_df())
  expect_identical(unlist(payload$listen), c("clickEvent", "selectDateTime"))
})

test_that("forwarding can be turned off entirely", {
  payload <- cal_payload_of(events_df(), on = NULL)
  expect_null(payload$listen)
})


# renderCalendar() as a Shiny render function --------------------------------

test_that("renderCalendar() returns a Shiny render function", {
  expect_s3_class(renderCalendar(events_df()), "shiny.render.function")
})

test_that("renderCalendar() renders the payload through a Shiny session", {
  server <- function(input, output, session) {
    output$cal <- renderCalendar(events_df(), view = "week")
  }

  shiny::testServer(server, {
    payload <- jsonlite::fromJSON(output$cal, simplifyVector = FALSE)
    expect_length(payload$events, 2)
    expect_identical(payload$options$defaultView, "week")
  })
})

test_that("a NULL expression renders nothing instead of erroring", {
  server <- function(input, output, session) {
    output$cal <- renderCalendar(NULL)
  }

  shiny::testServer(server, {
    expect_null(output$cal)
  })
})
