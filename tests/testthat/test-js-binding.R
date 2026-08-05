test_that("the JavaScript binding passes its node harness", {
  node <- unname(Sys.which("node"))
  skip_if(!nzchar(node), "node is not available")

  script <- testthat::test_path("..", "js", "test-binding.js")
  skip_if_not(file.exists(script), "tests/js/test-binding.js not found")

  # Pass the installed asset path so this works from a source checkout and from
  # R CMD check's copied test directory alike.
  asset <- system.file("assets", "toasteR.js", package = "toasteR")
  skip_if(!nzchar(asset), "toasteR.js not found in the installed package")

  out <- suppressWarnings(
    system2(node, c(shQuote(script), shQuote(asset)), stdout = TRUE, stderr = TRUE)
  )
  status <- attr(out, "status")
  if (is.null(status)) status <- 0L

  expect_equal(status, 0L, info = paste(out, collapse = "\n"))
})
