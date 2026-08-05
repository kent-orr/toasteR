test_that("js() wraps input in a sentinel with the right classes", {
  x <- js("x => x")
  expect_s3_class(x, "toasteR_js")
  expect_s3_class(x, "json")
  expect_identical(unclass(x), "<js>x => x</js>")
})

test_that("js() round-trips as an ordinary string through JSON", {
  # The sentinel travels as a normal JSON string; JSON parsing restores the
  # exact `<js>...</js>` marker the browser binding looks for.
  json <- jsonlite::toJSON(list(formatter = js("(p) => p.value")), auto_unbox = TRUE)
  round <- jsonlite::fromJSON(json, simplifyVector = FALSE)
  expect_identical(round$formatter, "<js>(p) => p.value</js>")
})
