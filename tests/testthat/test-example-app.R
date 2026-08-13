example_app_path <- function() {
  path <- system.file("examples", "crud", "app.R", package = "toasteR")
  skip_if(!nzchar(path), "the example app is not installed")
  path
}

test_that("the shipped example app parses", {
  # The demo is the package's front door; a syntax error in it is a shipped bug.
  expect_silent(parse(example_app_path()))
})

test_that("a removed row is reported with the row it took away", {
  # The grid tab's reason for existing: TOAST UI Grid fires nothing when a row
  # goes, so a delete that reaches the server at all is toasteR's doing.
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    session$setInputs(grid = list(
      action = "removeRow",
      rowKey = 2,
      index  = 2,
      row    = list(rowKey = 2, name = "Grace", role = "Admiral", score = 99),
      origin = "user"
    ))

    expect_match(rv$log[1], "removeRow")
    expect_match(rv$log[1], "key=2")
    expect_match(rv$log[1], "Grace, Admiral, 99")
    expect_match(rv$log[1], "by user")
  })
})

test_that("an inserted row's rowKey becomes the removal target", {
  # rowKeys are assigned in the browser. Without the addRow event the server
  # could not address the row it had just asked for.
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    session$setInputs(grid = list(
      action = "addRow",
      rowKey = 7,
      index  = 4,
      row    = list(rowKey = 7, name = "New Person", role = "TBD", score = 0),
      origin = "server"
    ))

    expect_identical(rv$last_key, 7)
    expect_match(rv$log[1], "addRow")
    expect_match(rv$log[1], "New Person")
  })
})

test_that("every arm of the cycle lands in one log, told apart by action", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    session$setInputs(grid = list(
      action = "editingFinish", rowKey = 0, columnName = "score", value = 92
    ))
    session$setInputs(grid = list(action = "resetData", rowCount = 4, origin = "server"))

    expect_match(rv$log[1], "resetData\\s+4 rows")
    expect_match(rv$log[2], "editingFinish")
    expect_match(rv$log[2], "score = 92")
  })
})

test_that("a drag opens a form, and only saving it creates the event", {
  # The demo is the reference for the sync pattern: a gesture is a proposal,
  # the form confirms it, and only then does the R data.frame change.
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    before <- nrow(cal$events)

    session$setInputs(cal = list(
      action = "selectDateTime",
      start  = "2026-08-05T09:00:00.000Z",
      end    = "2026-08-05T10:00:00.000Z"
    ))

    expect_equal(nrow(cal$events), before, info = "the drag alone must not create anything")

    session$setInputs(
      cal_form1_title      = "From the form",
      cal_form1_start      = "2026-08-05T09:00",
      cal_form1_end        = "2026-08-05T10:00",
      cal_form1_calendarId = "personal",
      cal_form1_location   = "Room C"
    )
    session$setInputs(cal_form1_save = 1)

    expect_equal(nrow(cal$events), before + 1L)
    expect_identical(cal$events$title[before + 1L], "From the form")
    expect_identical(cal$events$calendarId[before + 1L], "personal")
    expect_identical(cal$events$location[before + 1L], "Room C")
    # Typed as wall-clock time; stored as that same wall clock in the app's zone.
    expect_identical(
      format(cal$events$start[before + 1L], "%Y-%m-%dT%H:%M"),
      "2026-08-05T09:00"
    )
  })
})

test_that("a form saved with no title creates nothing", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    before <- nrow(cal$events)

    session$setInputs(cal = list(action = "selectDateTime", start = "2026-08-05T09:00:00.000Z"))
    session$setInputs(cal_form1_title = "", cal_form1_start = "2026-08-05T09:00")
    session$setInputs(cal_form1_save = 1)

    expect_equal(nrow(cal$events), before)
  })
})

test_that("clicking an event opens a form that edits that event in place", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    before <- nrow(cal$events)
    target <- cal$events$id[1]

    session$setInputs(cal = list(
      action = "clickEvent",
      event  = list(id = target, calendarId = cal$events$calendarId[1])
    ))
    session$setInputs(
      cal_form1_title = "Renamed",
      cal_form1_start = "2026-08-05T11:00",
      cal_form1_end   = "2026-08-05T12:00"
    )
    session$setInputs(cal_form1_save = 1)

    expect_equal(nrow(cal$events), before, info = "editing must not add a row")
    expect_identical(cal$events$title[1], "Renamed")
    expect_identical(format(cal$events$start[1], "%Y-%m-%dT%H:%M"), "2026-08-05T11:00")
  })
})

test_that("dragging an existing event moves it in the app's data.frame", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    session$setInputs(cal = list(
      action  = "beforeUpdateEvent",
      event   = list(id = cal$events$id[1], calendarId = cal$events$calendarId[1]),
      changes = list(start = "2026-08-05T09:00:00.000Z", end = "2026-08-05T10:00:00.000Z")
    ))

    # No form for a drag: the gesture is the edit.
    expect_equal(
      as.numeric(cal$events$start[1]),
      as.numeric(as.POSIXct("2026-08-05 09:00:00", tz = "UTC"))
    )
  })
})

test_that("a delete gesture removes the event from the app's own data.frame", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    before <- nrow(cal$events)
    victim <- cal$events$id[1]

    session$setInputs(cal = list(
      action = "beforeDeleteEvent",
      event  = list(id = victim, calendarId = cal$events$calendarId[1])
    ))

    expect_equal(nrow(cal$events), before - 1L)
    expect_false(victim %in% cal$events$id)
  })
})

test_that("the form's Delete button removes the clicked event", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    before <- nrow(cal$events)
    victim <- cal$events$id[1]

    session$setInputs(cal = list(
      action = "clickEvent",
      event  = list(id = victim, calendarId = cal$events$calendarId[1])
    ))
    session$setInputs(cal_form1_delete = 1)

    expect_equal(nrow(cal$events), before - 1L)
    expect_false(victim %in% cal$events$id)
  })
})

test_that("the example app is multi-tab, with a grid tab and a calendar tab", {
  src <- paste(readLines(example_app_path()), collapse = "\n")

  expect_match(src, "tabsetPanel|navbarPage|navlistPanel")
  expect_match(src, 'tabPanel\\(\\s*"Grid')
  expect_match(src, 'tabPanel\\(\\s*"Calendar')
  expect_match(src, "gridOutput\\(")
  expect_match(src, "calendarOutput\\(")
  expect_match(src, "renderCalendar\\(")
})

test_that("the demo shows the mode and form layer, not a hand-rolled one", {
  src <- paste(readLines(example_app_path()), collapse = "\n")

  expect_match(src, "gridMode\\(")
  expect_match(src, "calendarMode\\(")
  expect_match(src, "calendarForm\\(")
  expect_match(src, "on_create")
  expect_match(src, "on_move")
  # A custom field alongside the defaults is the point of calendarField().
  expect_match(src, "calendarFields\\(\\)")
  expect_match(src, "calendarField\\(")
})
