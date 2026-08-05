test_that("renderGrid() auto-generates editable columns from the data", {
  df <- data.frame(a = 1:3, b = letters[1:3], stringsAsFactors = FALSE)
  render <- renderGrid(df, editable = TRUE)
  payload <- jsonlite::fromJSON(render(), simplifyVector = FALSE)

  expect_length(payload$options$data, 3)
  expect_length(payload$options$columns, 2)

  cols <- payload$options$columns
  expect_identical(cols[[1]]$name, "a")
  expect_identical(cols[[1]]$header, "a")
  expect_identical(cols[[1]]$editor, "text")
})

test_that("editable = FALSE omits editors on auto-generated columns", {
  df <- data.frame(a = 1:2)
  payload <- jsonlite::fromJSON(
    renderGrid(df, editable = FALSE)(),
    simplifyVector = FALSE
  )
  expect_null(payload$options$columns[[1]]$editor)
})

test_that("explicit Column() definitions are flattened into an array", {
  df <- data.frame(a = 1, b = 2)
  render <- renderGrid(
    df,
    columns = c(
      Column("A", "a", editor = "text"),
      Column("B", "b", editor = "number")
    )
  )
  payload <- jsonlite::fromJSON(render(), simplifyVector = FALSE)

  expect_length(payload$options$columns, 2)
  expect_identical(payload$options$columns[[2]]$editor, "number")
})

test_that("events default to editingFinish and theme passes through", {
  df <- data.frame(a = 1)
  payload <- jsonlite::fromJSON(
    renderGrid(df, theme = "striped")(),
    simplifyVector = FALSE
  )
  expect_identical(payload$events, "editingFinish")
  expect_identical(payload$theme, "striped")
})

test_that("js() sentinels survive serialization inside a column formatter", {
  df <- data.frame(a = 1)
  render <- renderGrid(
    df,
    columns = c(Column("A", "a", formatter = js("(p) => p.value")))
  )
  payload <- jsonlite::fromJSON(render(), simplifyVector = FALSE)
  expect_identical(payload$options$columns[[1]]$formatter, "<js>(p) => p.value</js>")
})

test_that("options and ... are merged into the grid config", {
  df <- data.frame(a = 1)
  payload <- jsonlite::fromJSON(
    renderGrid(df, options = list(bodyHeight = 200), rowHeight = 40)(),
    simplifyVector = FALSE
  )
  expect_identical(payload$options$bodyHeight, 200L)
  expect_identical(payload$options$rowHeight, 40L)
})

test_that("renderGrid() errors when the expression is not a data.frame", {
  render <- renderGrid(list(a = 1))
  expect_error(render(), "data.frame")
})
