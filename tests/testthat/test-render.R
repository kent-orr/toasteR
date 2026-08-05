payload_of <- function(...) {
  jsonlite::fromJSON(grid_payload(...), simplifyVector = FALSE)
}

test_that("grid_payload() auto-generates editable columns from the data", {
  df <- data.frame(a = 1:3, b = letters[1:3], stringsAsFactors = FALSE)
  payload <- payload_of(df, editable = TRUE)

  expect_length(payload$options$data, 3)
  expect_length(payload$options$columns, 2)

  cols <- payload$options$columns
  expect_identical(cols[[1]]$name, "a")
  expect_identical(cols[[1]]$header, "a")
  expect_identical(cols[[1]]$editor, "text")
})

test_that("editable = FALSE omits editors on auto-generated columns", {
  payload <- payload_of(data.frame(a = 1:2), editable = FALSE)
  expect_null(payload$options$columns[[1]]$editor)
})

test_that("explicit Column() definitions are flattened into an array", {
  payload <- payload_of(
    data.frame(a = 1, b = 2),
    columns = c(
      Column("A", "a", editor = "text"),
      Column("B", "b", editor = "number")
    )
  )

  expect_length(payload$options$columns, 2)
  expect_identical(payload$options$columns[[2]]$editor, "number")
})

test_that("events default to editingFinish and theme passes through", {
  payload <- payload_of(data.frame(a = 1), theme = "striped")
  expect_identical(payload$events, "editingFinish")
  expect_identical(payload$theme, "striped")
})

test_that("js() sentinels survive serialization inside a column formatter", {
  payload <- payload_of(
    data.frame(a = 1),
    columns = c(Column("A", "a", formatter = js("(p) => p.value")))
  )
  expect_identical(
    payload$options$columns[[1]]$formatter,
    "<js>(p) => p.value</js>"
  )
})

test_that("options and ... are merged into the grid config", {
  payload <- payload_of(
    data.frame(a = 1),
    options = list(bodyHeight = 200),
    extra = list(rowHeight = 40)
  )
  expect_identical(payload$options$bodyHeight, 200L)
  expect_identical(payload$options$rowHeight, 40L)
})

test_that("grid_payload() errors when the expression is not a data.frame", {
  expect_error(grid_payload(list(a = 1)), "data.frame")
})


# flatten_columns ------------------------------------------------------------

test_that("raw column definitions are passed through untouched", {
  # Regression: a raw definition whose only entry is itself a list used to be
  # mistaken for a Column() wrapper and unwrapped into its inner value.
  raw <- list(list(name = "a", filter = list(type = "select")))
  payload <- payload_of(data.frame(a = 1), columns = raw)

  col <- payload$options$columns[[1]]
  expect_identical(col$name, "a")
  expect_identical(col$filter$type, "select")
})

test_that("a lone raw definition with a single list-valued key survives", {
  raw <- list(list(filter = list(type = "select"), name = "a"))
  expect_identical(flatten_columns(raw)[[1]]$name, "a")
})

test_that("flatten_columns() handles empty input and nested Column() lists", {
  expect_length(flatten_columns(list()), 0)
  expect_length(flatten_columns(c(Column("A", "a"), Column("B", "b"))), 2)
})

test_that("flatten_columns() strips the toasteR_column marker class", {
  out <- flatten_columns(Column("A", "a"))
  expect_false(inherits(out[[1]], "toasteR_column"))
})


# renderGrid() as a Shiny render function ------------------------------------

test_that("renderGrid() returns a Shiny render function", {
  expect_s3_class(renderGrid(data.frame(a = 1)), "shiny.render.function")
})

test_that("renderGrid() renders the payload through a Shiny session", {
  server <- function(input, output, session) {
    output$grid <- renderGrid(data.frame(a = 1:2))
  }

  shiny::testServer(server, {
    payload <- jsonlite::fromJSON(output$grid, simplifyVector = FALSE)
    expect_length(payload$options$data, 2)
  })
})

test_that("a NULL expression renders nothing instead of erroring", {
  # An expression still waiting on req() must not paint an error into the UI.
  server <- function(input, output, session) {
    output$grid <- renderGrid(NULL)
  }

  shiny::testServer(server, {
    expect_null(output$grid)
  })
})
