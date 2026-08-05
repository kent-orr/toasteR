# A minimal stand-in for a Shiny session: the proxy functions only ever touch
# `ns()` and `sendCustomMessage()`. The `ns()` prefix lets us assert that
# messages are namespaced correctly inside modules.
fake_session <- function() {
  store <- new.env(parent = emptyenv())
  store$sent <- list()

  list(
    ns = function(id) paste0("mod-", id),
    sendCustomMessage = function(type, message) {
      store$sent[[length(store$sent) + 1L]] <- list(type = type, message = message)
      invisible(NULL)
    },
    sent = function() store$sent
  )
}

last_message <- function(session) {
  sent <- session$sent()
  sent[[length(sent)]]
}


test_that("gridAddRow() sends namespaced rows", {
  s <- fake_session()
  gridAddRow("grid", data.frame(name = c("A", "B"), score = 1:2), session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-grid-add-row")
  expect_identical(msg$message$id, "mod-grid")
  expect_length(msg$message$data, 2)
  expect_identical(msg$message$data[[1]]$name, "A")
  expect_null(msg$message$at)
})

test_that("gridAddRow() accepts a named list and an insert position", {
  s <- fake_session()
  gridAddRow("grid", list(name = "A", score = 1), at = 0, session = s)

  msg <- last_message(s)
  expect_length(msg$message$data, 1)
  expect_identical(msg$message$at, 0)
})

test_that("gridAddRow() rejects unsupported data", {
  s <- fake_session()
  expect_error(gridAddRow("grid", "nope", session = s), "data.frame or list")
})

test_that("gridRemoveRow() passes rowKeys through unchanged", {
  s <- fake_session()
  gridRemoveRow("grid", c(2, 5), session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-grid-remove-row")
  expect_identical(msg$message$rowKey, c(2, 5))
  expect_identical(msg$message$id, "mod-grid")
})

test_that("gridResetData() sends one entry per row and rejects non-data.frames", {
  s <- fake_session()
  gridResetData("grid", data.frame(a = 1:3), session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-grid-reset-data")
  expect_length(msg$message$data, 3)

  expect_error(gridResetData("grid", list(a = 1), session = s), "data.frame")
})

test_that("gridSetValue() addresses a single cell", {
  s <- fake_session()
  gridSetValue("grid", rowKey = 3, columnName = "score", value = 0, session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-grid-set-value")
  expect_identical(msg$message$rowKey, 3)
  expect_identical(msg$message$columnName, "score")
  expect_identical(msg$message$value, 0)
})

test_that("gridGetData() requests a snapshot", {
  s <- fake_session()
  gridGetData("grid", session = s)

  msg <- last_message(s)
  expect_identical(msg$type, "toaster-grid-get-data")
  expect_identical(msg$message$id, "mod-grid")
})

test_that("every proxy errors clearly when called outside a Shiny session", {
  expect_error(gridAddRow("g", data.frame(a = 1), session = NULL), "Shiny server")
  expect_error(gridRemoveRow("g", 1, session = NULL), "Shiny server")
  expect_error(gridResetData("g", data.frame(a = 1), session = NULL), "Shiny server")
  expect_error(gridSetValue("g", 1, "a", 1, session = NULL), "Shiny server")
  expect_error(gridGetData("g", session = NULL), "Shiny server")
})
