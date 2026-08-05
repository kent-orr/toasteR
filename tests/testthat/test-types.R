# Column type capture ---------------------------------------------------------

test_that("column_types() describes every R type the payload can carry", {
  df <- data.frame(
    dbl = 1.5,
    int = 1L,
    lgl = TRUE,
    chr = "a",
    fct = factor("b", levels = c("a", "b")),
    day = as.Date("2024-01-15"),
    at  = as.POSIXct("2024-01-15 10:30:00", tz = "UTC"),
    stringsAsFactors = FALSE
  )

  types <- column_types(df)

  expect_identical(types$dbl$type, "double")
  expect_identical(types$int$type, "integer")
  expect_identical(types$lgl$type, "logical")
  expect_identical(types$chr$type, "character")
  expect_identical(types$fct$type, "factor")
  expect_identical(types$fct$levels, c("a", "b"))
  expect_identical(types$day$type, "Date")
  expect_identical(types$at$type, "POSIXct")
})

test_that("the type map is shipped alongside the config, not inside it", {
  payload <- grid_payload(data.frame(score = 1.5))

  expect_identical(payload$types$score$type, "double")
  expect_null(payload$options$types)
})


# grid_to_df ------------------------------------------------------------------

test_that("grid_to_df() restores types from a template", {
  template <- data.frame(
    n = 1, i = 1L, l = TRUE, s = "x",
    stringsAsFactors = FALSE
  )
  # What the browser sends after a text editor has been through every cell.
  rows <- list(
    list(n = "92", i = "3", l = "TRUE", s = "y"),
    list(n = "1.5", i = "4", l = "false", s = "z")
  )

  df <- grid_to_df(rows, template = template)

  expect_identical(df$n, c(92, 1.5))
  expect_identical(df$i, c(3L, 4L))
  expect_identical(df$l, c(TRUE, FALSE))
  expect_identical(df$s, c("y", "z"))
})

test_that("grid_to_df() rebuilds Date, POSIXct and factor columns", {
  template <- data.frame(
    day = as.Date("2024-01-01"),
    at  = as.POSIXct("2024-01-01 00:00:00", tz = "UTC"),
    f   = factor("a", levels = c("a", "b")),
    stringsAsFactors = FALSE
  )
  rows <- list(list(day = "2024-03-09", at = "2024-03-09 08:15:00", f = "b"))

  df <- grid_to_df(rows, template = template)

  expect_s3_class(df$day, "Date")
  expect_identical(df$day, as.Date("2024-03-09"))
  expect_s3_class(df$at, "POSIXct")
  expect_s3_class(df$f, "factor")
  expect_identical(as.character(df$f), "b")
})

test_that("a factor value the user typed is kept as a new level, not dropped", {
  template <- data.frame(f = factor("a", levels = c("a", "b")))
  df <- grid_to_df(list(list(f = "c")), template = template)

  expect_s3_class(df$f, "factor")
  expect_identical(as.character(df$f), "c")
  expect_true("c" %in% levels(df$f))
})

test_that("grid_to_df() turns missing cells into NA instead of failing", {
  # The documented rbind/as.data.frame pattern errors outright on a NULL cell.
  template <- data.frame(a = 1, b = "x", stringsAsFactors = FALSE)
  rows <- list(list(a = 1, b = "x"), list(a = NULL, b = NULL))

  df <- grid_to_df(rows, template = template)

  expect_identical(nrow(df), 2L)
  expect_identical(df$a, c(1, NA))
  expect_identical(df$b, c("x", NA))
})

test_that("grid_to_df() drops the grid's internal bookkeeping fields", {
  rows <- list(list(rowKey = 0, sortKey = 0, uniqueKey = "1", a = 1))

  expect_identical(
    names(grid_to_df(rows, template = data.frame(a = 1))),
    "a"
  )
  # Without types, only the grid's own fields are stripped.
  expect_identical(names(grid_to_df(rows)), "a")
})

test_that("grid_to_df() returns a typed zero-row frame for no rows", {
  df <- grid_to_df(NULL, template = data.frame(a = 1, b = "x"))

  expect_identical(nrow(df), 0L)
  expect_identical(names(df), c("a", "b"))
  expect_type(df$a, "double")
})

test_that("without types, grid_to_df() still simplifies sensibly", {
  df <- grid_to_df(list(list(a = 1, b = "x"), list(a = 2, b = "y")))

  expect_identical(df$a, c(1, 2))
  expect_identical(df$b, c("x", "y"))
})

test_that("renderGrid() registers types so grid_to_df() can name the grid", {
  server <- function(input, output, session) {
    output$grid <- renderGrid(data.frame(score = c(1.5, 2.5)))
  }

  shiny::testServer(server, {
    output$grid  # force the render

    df <- grid_to_df(list(list(score = "92")), "grid")
    expect_identical(df$score, 92)
  })
})


# Cell assignment -------------------------------------------------------------

test_that("set_cell() coerces to the column's type", {
  expect_identical(set_cell(c(1, 2, 3), 2, "9.5"), c(1, 9.5, 3))
  expect_identical(set_cell(c(1L, 2L), 1, "4"), c(4L, 2L))
  expect_identical(set_cell(c(TRUE, FALSE), 2, "true"), c(TRUE, TRUE))
  expect_identical(set_cell(c("a", "b"), 1, 3), c("3", "b"))
})

test_that("set_cell() widens a factor rather than producing NA", {
  out <- set_cell(factor(c("a", "b")), 1, "c")
  expect_identical(as.character(out), c("c", "b"))
})

test_that("set_cell() ignores an out-of-range index", {
  expect_identical(set_cell(c(1, 2), 5, 9), c(1, 2))
})

test_that("an unparseable value becomes NA rather than erroring", {
  expect_identical(set_cell(c(1, 2), 1, "abc"), c(NA, 2))
})
