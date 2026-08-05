an_event <- function() {
  data.frame(
    id    = "a",
    title = "Kickoff",
    start = as.POSIXct("2026-08-05 09:00:00", tz = "UTC"),
    end   = as.POSIXct("2026-08-05 10:00:00", tz = "UTC"),
    stringsAsFactors = FALSE
  )
}


test_that("calendarAddEvent() sends namespaced, normalized events", {
  s <- fake_session()
  calendarAddEvent("cal", an_event(), session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-calendar-add-event")
  expect_identical(msg$message$id, "mod-cal")
  expect_length(msg$message$events, 1)
  expect_identical(msg$message$events[[1]]$start, "2026-08-05T09:00:00+00:00")
  expect_identical(msg$message$events[[1]]$calendarId, default_calendar_id)
})

test_that("calendarAddEvent() accepts a named list for a single event", {
  s <- fake_session()
  calendarAddEvent(
    "cal",
    list(title = "Ad hoc", start = as.Date("2026-08-05"), isAllday = TRUE),
    session = s
  )

  msg <- last_message(s)
  expect_length(msg$message$events, 1)
  expect_identical(msg$message$events[[1]]$start, "2026-08-05")
  expect_identical(msg$message$events[[1]]$id, "1")
})

test_that("calendarAddEvent() rejects unsupported data", {
  s <- fake_session()
  expect_error(calendarAddEvent("cal", "nope", session = s), "data.frame or list")
})

test_that("calendarSetEvents() replaces the whole set", {
  s <- fake_session()
  calendarSetEvents("cal", rbind(an_event(), an_event()), session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-calendar-set-events")
  expect_length(msg$message$events, 2)

  expect_error(calendarSetEvents("cal", list(a = 1), session = s), "data.frame")
})

test_that("calendarUpdateEvent() addresses one event and converts its changes", {
  s <- fake_session()
  calendarUpdateEvent(
    "cal", "a", "work",
    changes = list(start = as.POSIXct("2026-08-05 11:00:00", tz = "UTC")),
    session = s
  )

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-calendar-update-event")
  expect_identical(msg$message$eventId, "a")
  expect_identical(msg$message$calendarId, "work")
  expect_identical(msg$message$changes$start, "2026-08-05T11:00:00+00:00")
})

test_that("calendarUpdateEvent() defaults to the default calendar", {
  s <- fake_session()
  calendarUpdateEvent("cal", "a", changes = list(title = "New"), session = s)
  expect_identical(last_message(s)$message$calendarId, default_calendar_id)
})

test_that("calendarUpdateEvent() insists on a named list of changes", {
  s <- fake_session()
  expect_error(
    calendarUpdateEvent("cal", "a", changes = "title", session = s),
    "named list"
  )
})

test_that("calendarDeleteEvent() addresses one event", {
  s <- fake_session()
  calendarDeleteEvent("cal", "a", "work", session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-calendar-delete-event")
  expect_identical(msg$message$eventId, "a")
  expect_identical(msg$message$calendarId, "work")
})

test_that("calendarSetView() validates the view name", {
  s <- fake_session()
  calendarSetView("cal", "week", session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-calendar-set-view")
  expect_identical(msg$message$view, "week")

  expect_error(calendarSetView("cal", "year", session = s), "month")
})

test_that("calendarNavigate() moves relative to the current date", {
  s <- fake_session()
  calendarNavigate("cal", "next", session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-calendar-navigate")
  expect_identical(msg$message$to, "next")

  expect_error(calendarNavigate("cal", "sideways", session = s), "'arg'")
})

test_that("calendarNavigate() defaults to stepping forward", {
  s <- fake_session()
  calendarNavigate("cal", session = s)
  expect_identical(last_message(s)$message$to, "next")
})

test_that("calendarSetDate() jumps to a date", {
  s <- fake_session()
  calendarSetDate("cal", as.Date("2026-12-01"), session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-calendar-set-date")
  expect_identical(msg$message$date, "2026-12-01")
})

test_that("every calendar proxy errors clearly when called outside Shiny", {
  expect_error(calendarAddEvent("c", an_event(), session = NULL), "Shiny server")
  expect_error(calendarSetEvents("c", an_event(), session = NULL), "Shiny server")
  expect_error(calendarUpdateEvent("c", "a", changes = list(title = "x"), session = NULL), "Shiny server")
  expect_error(calendarDeleteEvent("c", "a", session = NULL), "Shiny server")
  expect_error(calendarSetView("c", "week", session = NULL), "Shiny server")
  expect_error(calendarNavigate("c", "next", session = NULL), "Shiny server")
  expect_error(calendarSetDate("c", as.Date("2026-12-01"), session = NULL), "Shiny server")
})
