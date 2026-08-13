test_that("the crud preset turns on every row action", {
  mode <- gridMode("crud")
  expect_s3_class(mode, "toasteR_grid_mode")
  expect_true(mode$actions$create)
  expect_true(mode$actions$remove)
  expect_setequal(
    mode$on,
    c("editingFinish", "afterChange", "addRow", "removeRow", "resetData")
  )
})

test_that("the edit preset leaves the row set to the server", {
  mode <- gridMode("edit")
  expect_false(mode$actions$create)
  expect_false(mode$actions$remove)

  # Cell edits are reported, and so is a wholesale replacement — a proxy call
  # can still change the rows even when the user cannot.
  expect_setequal(mode$on, c("editingFinish", "afterChange", "resetData"))
})

test_that("the readonly preset forwards nothing at all", {
  mode <- gridMode("readonly")
  expect_identical(mode$on, character(0))
  expect_false(mode$actions$create)
  expect_false(mode$actions$remove)
})

test_that("each action drops the event that reports it", {
  # An affordance and its event are two halves of one feature; withdrawing one
  # must withdraw the other, or the server is left holding stale data.
  expect_false("removeRow" %in% gridMode("crud", delete = FALSE)$on)
  expect_false("addRow" %in% gridMode("crud", create = FALSE)$on)
  expect_false("afterChange" %in% gridMode("crud", edit = FALSE)$on)
})

test_that("overrides apply on top of the preset", {
  mode <- gridMode("readonly", delete = TRUE)
  expect_true(mode$actions$remove)
  expect_setequal(mode$on, c("removeRow", "resetData"))
})

test_that("menu = FALSE keeps the events but withdraws the row menu", {
  mode <- gridMode("crud", menu = FALSE)
  expect_false(mode$actions$menu)
  expect_true("removeRow" %in% mode$on)
})

test_that("an unknown preset is an error", {
  expect_error(gridMode("nope"), "arg")
})

test_that("non-logical flags are rejected by name", {
  expect_error(gridMode("crud", delete = "yes"), "delete must be TRUE or FALSE")
  expect_error(gridMode("crud", menu = NA), "menu must be TRUE or FALSE")
})


# Row menu labels ------------------------------------------------------------

test_that("labels default to English and are renamed for the binding", {
  labels <- gridMode("crud")$actions$labels
  expect_identical(labels$above, "Insert row above")
  # The R-facing word is `delete`; the binding reads it as `remove`, matching
  # the action flag it belongs to.
  expect_identical(labels$remove, "Delete row")
  expect_null(labels$delete)
})

test_that("the grid's own menu items are carried too, so they can be rebuilt", {
  # Supplying a contextMenu replaces tui.grid's default menu outright, and the
  # builder for its items is private — so the labels have to travel with ours.
  labels <- gridMode("crud")$actions$labels
  expect_identical(labels$copy, "Copy")
  expect_identical(labels$excelExport, "Excel Export")
})

test_that("the grid's own menu labels are translatable", {
  labels <- gridMode("crud", labels = c(copy = "Kopieren"))$actions$labels
  expect_identical(labels$copy, "Kopieren")
  expect_identical(labels$copyRows, "Copy Rows")
})

test_that("supplied labels override only what they name", {
  labels <- gridMode("crud", labels = c(delete = "Remove this person"))$actions$labels
  expect_identical(labels$remove, "Remove this person")
  expect_identical(labels$above, "Insert row above")
})

test_that("a misspelt label name reports itself rather than blanking a menu item", {
  expect_error(gridMode("crud", labels = c(remove = "x")), "unknown label name")
  expect_error(gridMode("crud", labels = "Delete row"), "named character vector")
})


# Options --------------------------------------------------------------------

test_that("mode options pass through as a list", {
  mode <- gridMode("crud", options = list(rowHeight = 40))
  expect_identical(mode$options, list(rowHeight = 40))
  expect_identical(gridMode("crud")$options, list())
})
