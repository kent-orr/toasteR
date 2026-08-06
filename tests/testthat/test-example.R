# toasteR:::example() is the demo's front door: one call, no path juggling.
# These tests never actually start a server — shiny::runApp() is mocked, so what
# is under test is which directory we hand it and what we pass along.

fake_run <- function(record) {
  function(appDir, ...) {
    record$appDir <- appDir
    record$args <- list(...)
    invisible("ran")
  }
}

test_that("example() launches the installed app directory", {
  record <- new.env(parent = emptyenv())
  local_mocked_bindings(runApp = fake_run(record), .package = "shiny")

  example()

  expect_true(dir.exists(record$appDir))
  expect_true(file.exists(file.path(record$appDir, "app.R")))
  # The same directory the app-behaviour tests drive with testServer().
  expect_equal(
    normalizePath(record$appDir),
    normalizePath(dirname(system.file("examples", "crud", "app.R", package = "toasteR")))
  )
})

test_that("example() defaults to the crud demo and accepts it by name", {
  record <- new.env(parent = emptyenv())
  local_mocked_bindings(runApp = fake_run(record), .package = "shiny")

  example()
  default <- record$appDir
  example("crud")

  expect_equal(record$appDir, default)
  expect_equal(basename(default), "crud")
})

test_that("example() passes its extra arguments through to runApp()", {
  # The point of ... is that the caller keeps runApp's whole surface: a fixed
  # port, no browser, showcase mode.
  record <- new.env(parent = emptyenv())
  local_mocked_bindings(runApp = fake_run(record), .package = "shiny")

  example(port = 4321L, launch.browser = FALSE)

  expect_equal(record$args$port, 4321L)
  expect_false(record$args$launch.browser)
})

test_that("an unknown example errors, and says what there is instead", {
  record <- new.env(parent = emptyenv())
  local_mocked_bindings(runApp = fake_run(record), .package = "shiny")

  expect_error(example("nope"), "nope")
  expect_error(example("nope"), "crud")
  # Nothing was launched.
  expect_null(record$appDir)
})

test_that("example() rejects anything that is not a single name", {
  expect_error(example(c("crud", "crud")))
  expect_error(example(1))
  expect_error(example(NA_character_))
})

test_that("example_names() lists the shipped examples", {
  expect_true("crud" %in% example_names())
  expect_type(example_names(), "character")
})

test_that("example() stays internal, so it never masks utils::example()", {
  # utils::example() is a function people actually use; shadowing it on
  # library(toasteR) would be a nasty surprise. Reachable by ::: only.
  skip_if_not(isNamespaceLoaded("toasteR"), "toasteR is not loaded as a namespace")
  expect_false("example" %in% getNamespaceExports("toasteR"))
})
