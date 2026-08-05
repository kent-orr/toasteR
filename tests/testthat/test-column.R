test_that("Column() returns a one-element list wrapping the config", {
  col <- Column("Name", "name", editor = "text")
  expect_type(col, "list")
  expect_length(col, 1)

  cfg <- col[[1]]
  expect_identical(cfg$header, "Name")
  expect_identical(cfg$name, "name")
  expect_identical(cfg$editor, "text")
})

test_that("supplying an editor implicitly enables editing", {
  cfg <- Column("Name", "name", editor = "text")[[1]]
  expect_true(cfg$editable)
})

test_that("editable = TRUE with no editor defaults to a text editor", {
  cfg <- Column("Name", "name", editable = TRUE)[[1]]
  expect_identical(cfg$editor, "text")
  expect_true(cfg$editable)
})

test_that("NULL options are dropped from the config", {
  cfg <- Column("Name", "name")[[1]]
  expect_false("formatter" %in% names(cfg))
  expect_false("width" %in% names(cfg))
})

test_that("... overrides matching keys in .opts", {
  cfg <- Column(
    "Name", "name",
    .opts = list(align = "left"),
    align = "right"
  )[[1]]
  expect_identical(cfg$align, "right")
})
