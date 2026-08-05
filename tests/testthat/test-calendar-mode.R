test_that("the crud preset listens for every editing gesture", {
  m <- calendarMode("crud")

  expect_s3_class(m, "toasteR_calendar_mode")
  expect_setequal(
    m$on,
    c("selectDateTime", "clickEvent", "beforeUpdateEvent", "beforeDeleteEvent")
  )
})

test_that("the crud preset turns off TOAST UI's own popups", {
  # calendarForm() replaces them with Shiny modals; leaving both on would show
  # two competing dialogs for the same gesture.
  m <- calendarMode("crud")

  expect_false(m$options$useFormPopup)
  expect_false(m$options$useDetailPopup)
  expect_false(m$options$isReadOnly)
  expect_true(m$options$gridSelection)
})

test_that("the select preset clicks but never mutates", {
  m <- calendarMode("select")

  expect_identical(m$on, "clickEvent")
  expect_true(m$options$isReadOnly)
  expect_false(m$options$gridSelection)
})

test_that("the readonly preset forwards nothing", {
  m <- calendarMode("readonly")

  expect_length(m$on, 0)
  expect_true(m$options$isReadOnly)
})

test_that("individual flags override the preset", {
  m <- calendarMode("crud", create = FALSE, delete = FALSE)

  expect_setequal(m$on, c("clickEvent", "beforeUpdateEvent"))
  expect_false(m$options$gridSelection)
  # Still editable: a drag of an existing event is a mutation.
  expect_false(m$options$isReadOnly)
})

test_that("isReadOnly is derived from whether any gesture can mutate", {
  expect_true(calendarMode("crud", create = FALSE, move = FALSE)$options$isReadOnly)
  expect_false(calendarMode("readonly", move = TRUE)$options$isReadOnly)
})

test_that("popups = TRUE hands the dialogs back to TOAST UI", {
  m <- calendarMode("crud", popups = TRUE)

  expect_true(m$options$useFormPopup)
  expect_true(m$options$useDetailPopup)
})

test_that("options are merged in, overriding the preset's own", {
  m <- calendarMode("crud", options = list(isReadOnly = TRUE, week = list(startDayOfWeek = 1)))

  expect_true(m$options$isReadOnly)
  expect_identical(m$options$week$startDayOfWeek, 1)
})

test_that("an unknown preset is rejected by name", {
  expect_error(calendarMode("kanban"), "crud")
})


# --- Integration with the render payload -------------------------------------

test_that("a mode supplies both options and listeners to the payload", {
  json <- calendar_payload(one_event(), mode = calendarMode("crud"))
  p <- jsonlite::fromJSON(json, simplifyVector = FALSE)

  expect_false(p$options$isReadOnly)
  expect_setequal(
    unlist(p$listen),
    c("selectDateTime", "clickEvent", "beforeUpdateEvent", "beforeDeleteEvent")
  )
})

test_that("an explicit `on` beats the mode's listener set", {
  json <- calendar_payload(
    one_event(),
    mode = calendarMode("crud"),
    on = "clickEvent",
    on_given = TRUE
  )
  p <- jsonlite::fromJSON(json, simplifyVector = FALSE)

  expect_identical(unlist(p$listen), "clickEvent")
  # The mode's options still apply — only the listeners were overridden.
  expect_false(p$options$useDetailPopup)
})

test_that("explicit options beat the mode's options", {
  json <- calendar_payload(
    one_event(),
    mode = calendarMode("crud"),
    options = list(useDetailPopup = TRUE)
  )
  p <- jsonlite::fromJSON(json, simplifyVector = FALSE)

  expect_true(p$options$useDetailPopup)
})

test_that("no mode leaves the payload exactly as it was", {
  json <- calendar_payload(one_event())
  p <- jsonlite::fromJSON(json, simplifyVector = FALSE)

  expect_null(p$options$isReadOnly)
  expect_setequal(unlist(p$listen), c("clickEvent", "selectDateTime"))
})


# --- Timezone ----------------------------------------------------------------

test_that("tz pins the calendar's display zone", {
  json <- calendar_payload(one_event(), tz = "America/New_York")
  p <- jsonlite::fromJSON(json, simplifyVector = FALSE)

  expect_identical(p$options$timezone$zones[[1]]$timezoneName, "America/New_York")
})

test_that("tz = NULL leaves the browser's zone alone", {
  json <- calendar_payload(one_event(), tz = NULL)
  p <- jsonlite::fromJSON(json, simplifyVector = FALSE)

  expect_null(p$options$timezone)
})

test_that("an explicit timezone option beats tz", {
  json <- calendar_payload(
    one_event(),
    tz = "America/New_York",
    options = list(timezone = list(zones = list(list(timezoneName = "UTC"))))
  )
  p <- jsonlite::fromJSON(json, simplifyVector = FALSE)

  expect_identical(p$options$timezone$zones[[1]]$timezoneName, "UTC")
})

test_that("an unknown timezone is rejected in R, not silently in the browser", {
  expect_error(calendar_payload(one_event(), tz = "Mars/Olympus"), "timezone")
})
