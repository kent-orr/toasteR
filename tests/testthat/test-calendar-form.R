html <- function(x) as.character(htmltools::renderTags(x)$html)

# The two fields most tests need: one required, one temporal.
simple_fields <- function() {
  c(
    calendarField("title", required = TRUE),
    calendarDateTimeField("start"),
    calendarDateTimeField("end")
  )
}


# --- Dispatch -----------------------------------------------------------------

test_that("a drag over empty space is a create, carrying the dragged range", {
  got <- calendar_form_action(list(
    action = "selectDateTime",
    start = "2026-08-05T13:00:00.000Z",
    end = "2026-08-05T14:00:00.000Z",
    isAllday = FALSE
  ))

  expect_identical(got$kind, "create")
  expect_identical(got$event$start, "2026-08-05T13:00:00.000Z")
  expect_identical(got$event$isAllday, FALSE)
  # There is no event yet, so nothing that would address one.
  expect_null(got$event$id)
})

test_that("a click on an event is an update, carrying the event", {
  got <- calendar_form_action(list(
    action = "clickEvent",
    event = list(id = "a", calendarId = "work", title = "Kickoff")
  ))

  expect_identical(got$kind, "update")
  expect_identical(got$event$id, "a")
  expect_identical(got$event$calendarId, "work")
})

test_that("a drag of an existing event is a move, carrying only what changed", {
  got <- calendar_form_action(list(
    action = "beforeUpdateEvent",
    event = list(id = "a", calendarId = "1"),
    changes = list(start = "2026-08-05T15:00:00.000Z")
  ))

  expect_identical(got$kind, "move")
  expect_identical(names(got$changes), "start")
})

test_that("a delete gesture is recognised", {
  got <- calendar_form_action(list(
    action = "beforeDeleteEvent",
    event = list(id = "a")
  ))
  expect_identical(got$kind, "delete")
})

test_that("an unknown or malformed payload is ignored, not an error", {
  expect_identical(calendar_form_action(list(action = "clickMoreEvents"))$kind, "none")
  expect_identical(calendar_form_action(list())$kind, "none")
  expect_identical(calendar_form_action(NULL)$kind, "none")
  expect_identical(calendar_form_action("nonsense")$kind, "none")
})

test_that("a click with no event does not error", {
  got <- calendar_form_action(list(action = "clickEvent"))
  expect_identical(got$kind, "update")
  expect_identical(got$event, list())
})


# --- Input IDs ----------------------------------------------------------------

test_that("input IDs are namespaced by output and generation", {
  ids <- calendar_form_ids("cal", 1, simple_fields())

  expect_identical(ids$fields[["title"]], "cal_form1_title")
  expect_identical(ids$save, "cal_form1_save")
  expect_identical(ids$cancel, "cal_form1_cancel")
})

test_that("every opening gets fresh IDs", {
  # Shiny keeps the values of inputs removed from the page; reusing IDs would
  # let the second event opened inherit what was typed into the first.
  first <- calendar_form_ids("cal", 1, simple_fields())
  second <- calendar_form_ids("cal", 2, simple_fields())

  expect_false(any(first$fields %in% second$fields))
  expect_false(identical(first$save, second$save))
})


# --- The modal ----------------------------------------------------------------

test_that("the create modal shows the fields but no delete button", {
  ids <- calendar_form_ids("cal", 1, simple_fields())
  out <- html(calendar_form_modal(
    simple_fields(), ids, list(title = "Kickoff"), "create",
    c(create = "New event", update = "Edit event"),
    c(save = "Save", delete = "Delete", cancel = "Cancel")
  ))

  expect_match(out, "New event")
  expect_match(out, 'id="cal_form1_title"')
  expect_match(out, 'value="Kickoff"')
  expect_match(out, 'id="cal_form1_save"')
  expect_match(out, 'id="cal_form1_cancel"')
  expect_false(grepl('id="cal_form1_delete"', out))
})

test_that("the edit modal adds a delete button", {
  ids <- calendar_form_ids("cal", 1, simple_fields())
  out <- html(calendar_form_modal(
    simple_fields(), ids, list(), "update",
    c(create = "New event", update = "Edit event"),
    c(save = "Save", delete = "Delete", cancel = "Cancel")
  ))

  expect_match(out, "Edit event")
  expect_match(out, 'id="cal_form1_delete"')
})

test_that("the modal cannot be dismissed by clicking away", {
  # A stray dismissal would strand the drag highlight on the grid, because only
  # a button press tells the server the form is done with.
  m <- calendar_form_modal(
    simple_fields(), calendar_form_ids("cal", 1, simple_fields()),
    list(), "create",
    c(create = "New event", update = "Edit event"),
    c(save = "Save", delete = "Delete", cancel = "Cancel")
  )

  out <- html(m)
  expect_match(out, 'data-backdrop="static"')
  expect_match(out, 'data-keyboard="false"')
})


# --- Moves --------------------------------------------------------------------

test_that("a move reports its times as POSIXct in the form's zone", {
  got <- calendar_changes_values(list(start = "2026-08-05T13:00:00.000Z"), "America/New_York")

  expect_s3_class(got$start, "POSIXct")
  expect_identical(format(got$start, "%Y-%m-%dT%H:%M"), "2026-08-05T09:00")
})

test_that("non-temporal changes are passed through untouched", {
  got <- calendar_changes_values(list(title = "Renamed"), "UTC")
  expect_identical(got$title, "Renamed")
})

test_that("a move with no handler is applied", {
  s <- fake_session()
  action <- calendar_form_action(list(
    action = "beforeUpdateEvent",
    event = list(id = "a", calendarId = "work"),
    changes = list(start = "2026-08-05T15:00:00.000Z")
  ))

  calendar_apply_move("cal", action, "UTC", NULL, s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-calendar-update-event")
  expect_identical(msg$message$eventId, "a")
  expect_identical(msg$message$calendarId, "work")
  # The browser gets back exactly the instant it reported, unconverted.
  expect_identical(msg$message$changes$start, "2026-08-05T15:00:00.000Z")
})

test_that("a handler returning FALSE vetoes the move", {
  s <- fake_session()
  action <- calendar_form_action(list(
    action = "beforeUpdateEvent",
    event = list(id = "a", calendarId = "1"),
    changes = list(start = "2026-08-05T15:00:00.000Z")
  ))

  applied <- calendar_apply_move("cal", action, "UTC", function(changes, event) FALSE, s)

  expect_false(applied)
  expect_length(s$sent(), 0)
})

test_that("a handler returning anything else accepts the move", {
  for (result in list(NULL, TRUE, "ok", list())) {
    s <- fake_session()
    action <- calendar_form_action(list(
      action = "beforeUpdateEvent",
      event = list(id = "a"), changes = list(start = "2026-08-05T15:00:00.000Z")
    ))
    calendar_apply_move("cal", action, "UTC", function(...) result, s)
    expect_length(s$sent(), 1)
  }
})

test_that("a moved event with no calendarId still addresses itself", {
  s <- fake_session()
  action <- calendar_form_action(list(
    action = "beforeUpdateEvent",
    event = list(id = "a"), changes = list(start = "2026-08-05T15:00:00.000Z")
  ))

  calendar_apply_move("cal", action, "UTC", NULL, s)
  expect_identical(last_message(s)$message$calendarId, default_calendar_id)
})

test_that("the handler is given the moved times, the browser the raw ones", {
  s <- fake_session()
  seen <- NULL
  action <- calendar_form_action(list(
    action = "beforeUpdateEvent",
    event = list(id = "a"), changes = list(start = "2026-08-05T13:00:00.000Z")
  ))

  calendar_apply_move("cal", action, "America/New_York",
                      function(changes, event) seen <<- changes, s)

  expect_s3_class(seen$start, "POSIXct")
  expect_identical(last_message(s)$message$changes$start, "2026-08-05T13:00:00.000Z")
})


# --- Clearing the selection ---------------------------------------------------

test_that("clearing the selection is namespaced", {
  s <- fake_session()
  calendar_clear_selection("cal", s)

  expect_identical(last_message(s)$type, "toaster-calendar-clear-selection")
  expect_identical(last_message(s)$message$id, "mod-cal")
})


# --- Argument checking --------------------------------------------------------

test_that("calendarForm() refuses to run outside a session", {
  expect_error(calendarForm("cal", session = NULL), "Shiny server function")
})

test_that("calendarForm() rejects bad arguments before wiring anything up", {
  shiny::testServer(function(input, output, session) {
    expect_error(calendarForm("cal", fields = list()), "calendarField")
    expect_error(calendarForm("cal", fields = list("title")), "calendarField")
    expect_error(calendarForm("cal", tz = "Mars/Olympus"), "timezone")
    expect_error(calendarForm("cal", on_create = "nope"), "on_create")
    expect_error(calendarForm("cal", titles = c(create = "x")), "titles")
    expect_error(calendarForm("", ), "outputId")
  }, {})
})


# --- End to end ---------------------------------------------------------------

test_that("a drag opens a create form and Save reports the typed values", {
  seen <- NULL

  shiny::testServer(
    function(input, output, session) {
      calendarForm("cal",
        fields = simple_fields(), tz = "UTC",
        on_create = function(values) seen <<- values
      )
    },
    {
      session$setInputs(cal = list(
        action = "selectDateTime",
        start = "2026-08-05T13:00:00.000Z",
        end = "2026-08-05T14:00:00.000Z"
      ))
      session$setInputs(
        cal_form1_title = "Kickoff",
        cal_form1_start = "2026-08-05T13:00",
        cal_form1_end = "2026-08-05T14:00"
      )
      session$setInputs(cal_form1_save = 1)
    }
  )

  expect_identical(seen$title, "Kickoff")
  expect_s3_class(seen$start, "POSIXct")
  expect_identical(format(seen$start, "%Y-%m-%dT%H:%M", tz = "UTC"), "2026-08-05T13:00")
})

test_that("a required field left empty blocks the handler and keeps the form open", {
  called <- FALSE

  shiny::testServer(
    function(input, output, session) {
      calendarForm("cal",
        fields = simple_fields(), tz = "UTC",
        on_create = function(values) called <<- TRUE
      )
    },
    {
      session$setInputs(cal = list(action = "selectDateTime", start = "2026-08-05T13:00:00.000Z"))
      session$setInputs(cal_form1_title = "", cal_form1_start = "2026-08-05T13:00")
      session$setInputs(cal_form1_save = 1)

      expect_false(called)

      # The same form is still open: filling it in and saving again works,
      # without a new generation of input IDs.
      session$setInputs(cal_form1_title = "Kickoff")
      session$setInputs(cal_form1_save = 2)
      expect_true(called)
    }
  )
})

test_that("clicking an event opens an edit form that knows which event it is", {
  seen_values <- NULL
  seen_event <- NULL

  shiny::testServer(
    function(input, output, session) {
      calendarForm("cal",
        fields = simple_fields(), tz = "UTC",
        on_update = function(values, event) {
          seen_values <<- values
          seen_event <<- event
        }
      )
    },
    {
      session$setInputs(cal = list(
        action = "clickEvent",
        event = list(
          id = "a", calendarId = "work", title = "Kickoff",
          start = "2026-08-05T13:00:00.000Z"
        )
      ))
      # The form opened prefilled; the user edits the title and saves.
      session$setInputs(
        cal_form1_title = "Kickoff (moved)",
        cal_form1_start = "2026-08-05T15:00"
      )
      session$setInputs(cal_form1_save = 1)
    }
  )

  expect_identical(seen_values$title, "Kickoff (moved)")
  expect_identical(format(seen_values$start, "%H:%M", tz = "UTC"), "15:00")
  expect_identical(seen_event$id, "a")
  expect_identical(seen_event$calendarId, "work")
})

test_that("Delete reports the event and never the form's values", {
  seen <- NULL

  shiny::testServer(
    function(input, output, session) {
      calendarForm("cal", fields = simple_fields(), tz = "UTC",
                   on_delete = function(event) seen <<- event)
    },
    {
      session$setInputs(cal = list(action = "clickEvent", event = list(id = "a", calendarId = "1")))
      session$setInputs(cal_form1_delete = 1)
    }
  )

  expect_identical(seen$id, "a")
})

test_that("a second event opened does not inherit the first one's text", {
  seen <- NULL

  shiny::testServer(
    function(input, output, session) {
      calendarForm("cal", fields = simple_fields(), tz = "UTC",
                   on_create = function(values) seen <<- values)
    },
    {
      session$setInputs(cal = list(action = "selectDateTime", start = "2026-08-05T13:00:00.000Z"))
      session$setInputs(cal_form1_title = "First", cal_form1_start = "2026-08-05T13:00")
      session$setInputs(cal_form1_cancel = 1)

      # Second open: generation 2, so the stale cal_form1_* values are unreachable.
      session$setInputs(cal = list(action = "selectDateTime", start = "2026-08-06T13:00:00.000Z"))
      session$setInputs(cal_form2_title = "Second", cal_form2_start = "2026-08-06T13:00")
      session$setInputs(cal_form2_save = 1)
    }
  )

  expect_identical(seen$title, "Second")
})

test_that("cancelling reports nothing at all", {
  called <- FALSE

  shiny::testServer(
    function(input, output, session) {
      calendarForm("cal", fields = simple_fields(), tz = "UTC",
                   on_create = function(values) called <<- TRUE,
                   on_delete = function(event) called <<- TRUE)
    },
    {
      session$setInputs(cal = list(action = "selectDateTime", start = "2026-08-05T13:00:00.000Z"))
      session$setInputs(cal_form1_title = "Kickoff")
      session$setInputs(cal_form1_cancel = 1)
    }
  )

  expect_false(called)
})

test_that("a cancelled form's Save button cannot fire afterwards", {
  called <- FALSE

  shiny::testServer(
    function(input, output, session) {
      calendarForm("cal", fields = simple_fields(), tz = "UTC",
                   on_create = function(values) called <<- TRUE)
    },
    {
      session$setInputs(cal = list(action = "selectDateTime", start = "2026-08-05T13:00:00.000Z"))
      session$setInputs(cal_form1_title = "Kickoff", cal_form1_start = "2026-08-05T13:00")
      session$setInputs(cal_form1_cancel = 1)

      # The modal is gone, but Shiny still holds the input. Its observer must
      # have been torn down with it.
      session$setInputs(cal_form1_save = 1)
      expect_false(called)
    }
  )
})

test_that("the timezone field decides what the typed time means", {
  seen <- NULL

  shiny::testServer(
    function(input, output, session) {
      calendarForm("cal",
        fields = c(simple_fields(), calendarTimezoneField()),
        tz = "UTC",
        on_create = function(values) seen <<- values
      )
    },
    {
      session$setInputs(cal = list(action = "selectDateTime", start = "2026-08-05T13:00:00.000Z"))
      session$setInputs(
        cal_form1_title = "Kickoff",
        cal_form1_start = "2026-08-05T09:00",
        cal_form1_timezone = "Asia/Tokyo"
      )
      session$setInputs(cal_form1_save = 1)
    }
  )

  expect_identical(seen$timezone, "Asia/Tokyo")
  expect_identical(format(seen$start, "%Y-%m-%dT%H:%M", tz = "UTC"), "2026-08-05T00:00")
})

test_that("gestures with no handler are collected and dropped without error", {
  expect_silent(
    shiny::testServer(
      function(input, output, session) calendarForm("cal", fields = simple_fields()),
      {
        session$setInputs(cal = list(action = "selectDateTime", start = "2026-08-05T13:00:00.000Z"))
        session$setInputs(cal_form1_title = "Kickoff", cal_form1_start = "2026-08-05T13:00")
        session$setInputs(cal_form1_save = 1)
      }
    )
  )
})
