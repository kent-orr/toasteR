test_that("Column() returns a one-element list wrapping the config", {
  col <- Column("Name", "name", editor = "text")
  expect_type(col, "list")
  expect_length(col, 1)

  cfg <- col[[1]]
  expect_identical(cfg$header, "Name")
  expect_identical(cfg$name, "name")
  expect_identical(cfg$editor, "text")
})

test_that("editable = TRUE with no editor defaults to a text editor", {
  cfg <- Column("Name", "name", editable = TRUE)[[1]]
  expect_identical(cfg$editor, "text")
})

test_that("editable = FALSE strips a supplied editor", {
  cfg <- Column("Name", "name", editor = "text", editable = FALSE)[[1]]
  expect_false("editor" %in% names(cfg))
})

test_that("`editable` is never sent to the grid", {
  # TOAST UI Grid has no `editable` column option; editing is driven entirely by
  # the presence of `editor`, so emitting it would just be noise.
  expect_false("editable" %in% names(Column("Name", "name", editor = "text")[[1]]))
  expect_false("editable" %in% names(Column("Name", "name", editable = TRUE)[[1]]))
  expect_false("editable" %in% names(Column("Name", "name")[[1]]))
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

test_that("Column() output carries the toasteR_column marker class", {
  expect_s3_class(Column("A", "a")[[1]], "toasteR_column")
})


# Editor validation ----------------------------------------------------------

test_that("every documented editor type is accepted", {
  for (ed in known_editors) {
    expect_identical(Column("A", "a", editor = ed)[[1]]$editor, ed)
  }
})

test_that("an unknown editor is rejected in R, naming the column", {
  # Regression: `editor = "spinner"` used to serialize happily and then fail
  # silently in the browser the first time a user double-clicked the cell.
  expect_error(
    Column("Score", "score", editor = "spinner"),
    'Unknown editor "spinner" for column "score"'
  )
  expect_error(Column("A", "a", editor = "numeric"), "Available editors are")
})

test_that("list-form and js() editors bypass name validation", {
  cfg <- Column("A", "a", editor = list(type = "number", options = list(min = 0)))[[1]]
  expect_identical(cfg$editor$type, "number")

  custom <- Column("A", "a", editor = js("MyEditorClass"))[[1]]
  expect_s3_class(custom$editor, "toasteR_js")

  expect_error(
    Column("A", "a", editor = list(type = "spinner")),
    "Unknown editor"
  )
})


test_that("validation rules are surfaced as a first-class column option", {
  col <- Column("Score", "score", editor = "number",
                validation = list(dataType = "number", min = 0, max = 100))[[1]]

  expect_identical(col$validation$dataType, "number")
  expect_identical(col$validation$min, 0)
  expect_identical(col$validation$max, 100)
})

test_that("a js() validatorFn survives serialization", {
  col <- Column("Name", "name",
                validation = list(validatorFn = js("(v) => v.length > 0")))
  json <- jsonlite::toJSON(flatten_columns(col), auto_unbox = TRUE)

  expect_match(as.character(json), "<js>(v) => v.length > 0<", fixed = TRUE)
})

test_that("validation is omitted when not supplied", {
  expect_false("validation" %in% names(Column("A", "a")[[1]]))
})
