people <- function() {
  data.frame(
    id    = c("u1", "u2", "u3"),
    name  = c("Ada", "Alan", "Grace"),
    score = c(91, 88, 99),
    stringsAsFactors = FALSE
  )
}

change <- function(...) list(changes = list(list(...)))


# Folding changes into a data.frame -------------------------------------------

test_that("apply_changes() writes the cell and keeps the column's type", {
  out <- apply_changes(
    people(),
    list(list(rowKey = 1, columnName = "score", value = "92")),
    key = NULL
  )

  expect_identical(out$score, c(91, 92, 99))
  expect_type(out$score, "double")
})

test_that("a key matches the right row regardless of position", {
  out <- apply_changes(
    people(),
    list(list(rowKey = 99, columnName = "name", value = "Grace H.", key = "u3")),
    key = "id"
  )

  expect_identical(out$name, c("Ada", "Alan", "Grace H."))
})

test_that("changes that cannot be located are ignored", {
  df <- people()

  expect_identical(apply_changes(df, NULL, NULL), df)
  expect_identical(
    apply_changes(df, list(list(rowKey = 42, columnName = "score", value = 1)), NULL),
    df
  )
  expect_identical(
    apply_changes(df, list(list(rowKey = 0, columnName = "nope", value = 1)), NULL),
    df
  )
  expect_identical(
    apply_changes(df, list(list(columnName = "score", value = 1, key = "gone")), "id"),
    df
  )
})

test_that("locate_row() reads rowKey as a 0-based position", {
  expect_identical(locate_row(people(), list(rowKey = 0)), 1L)
  expect_identical(locate_row(people(), list(rowKey = 2)), 3L)
  expect_true(is.na(locate_row(people(), list(rowKey = 3))))
  expect_true(is.na(locate_row(people(), list())))
})


# gridSync() ------------------------------------------------------------------

test_that("gridSync() folds edits into the server copy", {
  server <- function(input, output, session) {
    current <- gridSync("grid", people(), key = "id")
  }

  shiny::testServer(server, {
    expect_identical(nrow(current()), 3L)

    session$setInputs(grid = change(
      rowKey = 0, columnName = "score", value = 92, key = "u1"
    ))
    expect_identical(current()$score, c(92, 88, 99))

    session$setInputs(grid = change(
      rowKey = 2, columnName = "name", value = "Grace H.", key = "u3"
    ))
    expect_identical(current()$name, c("Ada", "Alan", "Grace H."))
    # The earlier edit is still there: changes accumulate.
    expect_identical(current()$score, c(92, 88, 99))
  })
})

test_that("gridSync() keeps types through a string-valued edit", {
  server <- function(input, output, session) {
    current <- gridSync("grid", people(), key = "id")
  }

  shiny::testServer(server, {
    session$setInputs(grid = change(
      rowKey = 0, columnName = "score", value = "92", key = "u1"
    ))
    # The classic failure this closes: a text editor turning the whole column
    # into character.
    expect_type(current()$score, "double")
    expect_identical(current()$score, c(92, 88, 99))
  })
})

test_that("a multi-cell paste is applied in one go", {
  server <- function(input, output, session) {
    current <- gridSync("grid", people(), key = "id")
  }

  shiny::testServer(server, {
    session$setInputs(grid = list(changes = list(
      list(rowKey = 0, columnName = "score", value = "1", key = "u1"),
      list(rowKey = 1, columnName = "score", value = "2", key = "u2")
    )))

    expect_identical(current()$score, c(1, 2, 99))
  })
})

test_that("gridSync() picks up wholesale pushes after a proxy mutation", {
  server <- function(input, output, session) {
    current <- gridSync("grid", people(), key = "id")
  }

  shiny::testServer(server, {
    session$setInputs(grid_sync = list(
      list(rowKey = 0, id = "u1", name = "Ada", score = 91),
      list(rowKey = 3, id = "u4", name = "Edsger", score = "95")
    ))

    current <- current()
    expect_identical(nrow(current), 2L)
    expect_identical(current$id, c("u1", "u4"))
    expect_type(current$score, "double")
    # The grid's own rowKey is bookkeeping, not a column of the user's data.
    expect_identical(names(current), c("id", "name", "score"))
  })
})

test_that("gridSync() enables wholesale pushes for its grid", {
  server <- function(input, output, session) {
    current <- gridSync("grid", people())
  }

  shiny::testServer(server, {
    # session$sendCustomMessage() is a no-op stub in testServer, so assert on
    # the observable consequence instead: the sync input is being listened to.
    session$setInputs(grid_sync = list(list(id = "u9", name = "N", score = 1)))
    expect_identical(current()$id, "u9")
  })
})

test_that("a reactive source resets the tracked state", {
  server <- function(input, output, session) {
    base <- shiny::reactive({
      df <- people()
      if (isTRUE(input$reload)) df$score <- c(1, 2, 3)
      df
    })
    current <- gridSync("grid", base, key = "id")
  }

  shiny::testServer(server, {
    session$setInputs(reload = FALSE)
    session$setInputs(grid = change(
      rowKey = 0, columnName = "score", value = 92, key = "u1"
    ))
    expect_identical(current()$score, c(92, 88, 99))

    session$setInputs(reload = TRUE)
    expect_identical(current()$score, c(1, 2, 3))
  })
})

test_that("gridSync() validates its arguments", {
  expect_error(gridSync("grid", data.frame(a = 1), session = NULL), "Shiny server")
  expect_error(
    gridSync("grid", data.frame(a = 1), key = c("a", "b"), session = list()),
    "single column name"
  )
})
