# Round-trip through JSON, so the tests see exactly what the browser would.
payload_of <- function(...) {
  jsonlite::fromJSON(grid_json(grid_payload(...)), simplifyVector = FALSE)
}

test_that("grid_payload() auto-generates editable columns from the data", {
  df <- data.frame(a = 1:3, b = letters[1:3], stringsAsFactors = FALSE)
  payload <- payload_of(df, editable = TRUE)

  expect_length(payload$options$data, 3)
  expect_length(payload$options$columns, 2)

  cols <- payload$options$columns
  expect_identical(cols[[1]]$name, "a")
  expect_identical(cols[[1]]$header, "a")
  expect_identical(cols[[2]]$editor, "text")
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

test_that("events default to afterChange and theme passes through", {
  # afterChange is the event that means "a cell changed": editingFinish misses
  # clipboard paste and fires even when nothing changed.
  payload <- payload_of(data.frame(a = 1), theme = "striped")
  expect_identical(payload$events, "afterChange")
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

# Type-aware auto columns ------------------------------------------------------

test_that("auto-generated editors follow the column's R type", {
  df <- data.frame(
    n = 1.5,
    i = 1L,
    l = TRUE,
    s = "x",
    f = factor("a", levels = c("a", "b")),
    d = as.Date("2024-01-01"),
    stringsAsFactors = FALSE
  )
  cols <- payload_of(df, editable = TRUE)$options$columns
  by_name <- function(nm) Filter(function(c) c$name == nm, cols)[[1]]

  expect_identical(by_name("n")$editor, "number")
  expect_identical(by_name("i")$editor$type, "number")
  expect_identical(by_name("i")$editor$options$step, 1L)
  expect_identical(by_name("s")$editor, "text")
  expect_identical(by_name("d")$editor, "datePicker")

  # A logical offers TRUE/FALSE; a factor offers its levels.
  expect_identical(by_name("l")$editor$type, "select")
  expect_identical(by_name("l")$editor$options$listItems[[1]]$value, TRUE)

  expect_identical(by_name("f")$editor$type, "select")
  expect_identical(
    vapply(by_name("f")$editor$options$listItems, function(x) x$value, ""),
    c("a", "b")
  )
})

test_that("numeric auto columns are right-aligned", {
  cols <- payload_of(data.frame(n = 1, s = "x"))$options$columns
  expect_identical(cols[[1]]$align, "right")
  expect_null(cols[[2]]$align)
})

test_that("editable = FALSE still gets the type-aware alignment", {
  cols <- payload_of(data.frame(n = 1), editable = FALSE)$options$columns
  expect_null(cols[[1]]$editor)
  expect_identical(cols[[1]]$align, "right")
})


# Key column -------------------------------------------------------------------

test_that("the key column name is shipped with the payload", {
  payload <- payload_of(data.frame(id = 1:2, a = 3:4), key = "id")
  expect_identical(payload$key, "id")
})

test_that("an unknown key column is an error naming the available columns", {
  expect_error(
    grid_payload(data.frame(a = 1), key = "id"),
    "not in the data"
  )
  expect_error(grid_payload(data.frame(a = 1), key = c("a", "b")), "single column name")
})

test_that("an explicit column list gains a hidden key column when it lacks one", {
  cols <- payload_of(
    data.frame(id = 1:2, a = 3:4),
    columns = c(Column("A", "a")),
    key = "id"
  )$options$columns

  expect_length(cols, 2)
  expect_identical(cols[[2]]$name, "id")
  expect_true(cols[[2]]$hidden)
})

test_that("a key column the user already declared is left alone", {
  cols <- payload_of(
    data.frame(id = 1:2, a = 3:4),
    columns = c(Column("ID", "id"), Column("A", "a")),
    key = "id"
  )$options$columns

  expect_length(cols, 2)
  expect_null(cols[[1]]$hidden)
})


# Row names --------------------------------------------------------------------

test_that("character row names are surfaced as a column by default", {
  payload <- payload_of(head(mtcars, 2))
  cols <- vapply(payload$options$columns, function(c) c$name, "")

  expect_identical(cols[1], "rowname")
  expect_identical(payload$options$data[[1]]$rowname, "Mazda RX4")
})

test_that("positional row names are left alone", {
  # iris[c(3, 7), ] carries integer row names: positions, not labels.
  payload <- payload_of(iris[c(3, 7), ])
  cols <- vapply(payload$options$columns, function(c) c$name, "")
  expect_false("rowname" %in% cols)
})

test_that("rownames can be turned off or renamed", {
  no_names <- payload_of(head(mtcars, 1), rownames = FALSE)$options$columns
  expect_identical(no_names[[1]]$name, "mpg")

  renamed <- payload_of(head(mtcars, 1), rownames = "car")$options$columns
  expect_identical(renamed[[1]]$name, "car")

  # Forcing them on for a frame that has none still produces the column.
  forced <- payload_of(data.frame(a = 1:2), rownames = TRUE)$options$columns
  expect_identical(forced[[1]]$name, "rowname")
})

test_that("an explicit rownames column that collides is an error", {
  df <- data.frame(rowname = "x", a = 1, stringsAsFactors = FALSE)
  expect_error(grid_payload(df, rownames = TRUE), "already has a column")
  # In auto mode the collision is simply left alone.
  expect_silent(grid_payload(df))
})

test_that("a surfaced rowname column is typed and editable like any other", {
  payload <- payload_of(head(mtcars, 1))
  expect_identical(payload$types$rowname$type, "character")
  expect_identical(payload$options$columns[[1]]$editor, "text")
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
