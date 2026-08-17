example_app_path <- function() {
  path <- system.file("examples", "crud", "app.R", package = "toasteR")
  skip_if(!nzchar(path), "the example app is not installed")
  path
}

# The app's top-level definitions live in the app environment, which is a parent
# of the server function and so out of reach of testServer()'s data mask.
# Sourcing the file gives the tests the column and option builders directly.
example_app_env <- function() {
  env <- new.env(parent = globalenv())
  sys.source(example_app_path(), envir = env, keep.source = FALSE)
  env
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


# --- The grid tab is the package's feature tour -------------------------------
#
# The demo doubles as the reference for "what can this thing do", so these tests
# guard its breadth: an editor, an option or an event that quietly falls out of
# the demo stops being discoverable, whatever the reference pages say.

test_that("the demo has a column for every editor toasteR offers", {
  cols <- example_app_env()$grid_columns()

  editors <- vapply(cols, function(col) {
    editor <- col$editor
    if (is.null(editor)) "" else if (is.character(editor)) editor else as.character(editor$type)
  }, character(1))

  for (want in c("text", "number", "select", "radio", "checkbox",
                 "datePicker", "password")) {
    expect_true(want %in% editors, info = want)
  }
})

test_that("the demo exercises the rest of the Column() surface", {
  cols <- example_app_env()$grid_columns()
  used <- unique(unlist(lapply(cols, names)))

  for (want in c("sortable", "sortingType", "filter", "formatter", "align",
                 "width", "hidden", "resizable")) {
    expect_true(want %in% used, info = want)
  }

  # A formatter is only a formatter once js() has marked it executable.
  formatters <- Filter(Negate(is.null), lapply(cols, `[[`, "formatter"))
  expect_gt(length(formatters), 0)
  expect_true(all(vapply(formatters, inherits, logical(1), "toasteR_js")))
})

test_that("the demo turns on the grid-level options worth seeing", {
  env  <- example_app_env()
  opts <- env$grid_options()

  for (want in c("rowHeaders", "columnOptions", "header", "pageOptions",
                 "summary", "copyOptions", "selectionUnit", "editingEvent")) {
    expect_true(want %in% names(opts), info = want)
  }

  # A checkbox row header is what makes check/uncheck reachable at all.
  expect_true("checkbox" %in% unlist(opts$rowHeaders))
  # A frozen border must not split a complex header group.
  expect_length(opts$header$complexColumns, 2L)
  expect_equal(
    opts$columnOptions$frozenCount,
    length(opts$header$complexColumns[[1]]$childNames)
  )
  # Pagination is only visible with more rows than fit on a page.
  expect_true(opts$pageOptions$perPage < nrow(env$initial_data()))
})

test_that("the demo forwards Grid's own events on top of the mode's", {
  events <- example_app_env()$grid_events

  for (want in c("click", "dblclick", "focusChange", "selection",
                 "check", "uncheck", "checkAll", "uncheckAll",
                 "sort", "filter", "beforePageMove", "afterPageMove")) {
    expect_true(want %in% events, info = want)
  }
  # mouseover/mouseout would fire on every pixel of travel; a demo that floods
  # the log teaches the wrong lesson.
  expect_false(any(c("mouseover", "mouseout") %in% events))
})

test_that("a non-CRUD event still reaches the log, told apart by action", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    session$setInputs(grid = list(
      action = "sort",
      sortState = list(columns = list(list(columnName = "score", ascending = FALSE)))
    ))
    expect_match(rv$log[1], "sort")
    expect_match(rv$log[1], "score desc")

    session$setInputs(grid = list(action = "afterPageMove", page = 3))
    expect_match(rv$log[1], "page 3")
  })
})

test_that("muting pointer noise keeps it out of the log, not out of the app", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    session$setInputs(grid_mute = TRUE)
    session$setInputs(grid = list(
      action = "click", rowKey = 1, columnName = "name", targetType = "cell"
    ))

    expect_length(rv$log, 0L)
    # Muted for display only: the click still told the server where the user is.
    expect_identical(rv$last_key, 1)

    session$setInputs(grid_mute = FALSE)
    session$setInputs(grid = list(
      action = "click", rowKey = 2, columnName = "role", targetType = "cell"
    ))
    expect_match(rv$log[1], "click")
  })
})

test_that("checked rows accumulate into a removal target", {
  # Grid names no rows on checkAll/uncheckAll, so the set can only be built
  # from the individual events — and has to be dropped wholesale on the others.
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    session$setInputs(grid = list(action = "check", rowKey = 3))
    session$setInputs(grid = list(action = "check", rowKey = 5))
    expect_setequal(rv$checked, c(3, 5))

    session$setInputs(grid = list(action = "uncheck", rowKey = 3))
    expect_equal(rv$checked, 5)

    session$setInputs(grid = list(action = "uncheckAll"))
    expect_length(rv$checked, 0L)
  })
})

test_that("fetched data becomes the R-side copy a re-render draws from", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    session$setInputs(grid_data = list(
      list(rowKey = 0, name = "Ada",  role = "Analyst",  score = 91),
      list(rowKey = 1, name = "Alan", role = "Engineer", score = 88)
    ))

    expect_equal(nrow(rv$data), 2L)
    expect_identical(rv$data$name, c("Ada", "Alan"))
    # rowKey is the grid's bookkeeping, not a column of the data.
    expect_false("rowKey" %in% names(rv$data))
  })
})

test_that("switching theme or mode re-renders the grid with the new settings", {
  app <- dirname(example_app_path())

  shiny::testServer(app, {
    session$setInputs(grid_theme = "clean", grid_preset = "readonly",
                      grid_menu = FALSE)

    payload <- jsonlite::fromJSON(output$grid, simplifyVector = FALSE)

    expect_identical(payload$theme, "clean")
    expect_false(payload$actions$create)
    expect_false(payload$actions$remove)
    expect_false(payload$actions$menu)
    # readonly forwards nothing of its own, but the events asked for by name
    # are added on top of the mode rather than chosen between.
    expect_true("click" %in% unlist(payload$events))
  })
})

test_that("the grid demo calls every proxy in the API", {
  src <- paste(readLines(example_app_path()), collapse = "\n")

  for (fn in c("gridAddRow", "gridRemoveRow", "gridResetData",
               "gridSetValue", "gridGetData")) {
    expect_match(src, paste0(fn, "\\("), info = fn)
  }
  # Inserting at a position, not just appending.
  expect_match(src, "at\\s*=\\s*0")
})
