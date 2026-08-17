test_that("versioned CDN paths get the `v` prefix the CDN requires", {
  # Regression: the documented `version = "4.21.22"` used to build
  # .../grid/4.21.22/tui-grid.js, which 404s — the CDN serves tagged builds
  # under v<version>/.
  expect_identical(
    tui_cdn_base("grid", "4.21.22"),
    "https://uicdn.toast.com/grid/v4.21.22"
  )
  expect_identical(
    tui_cdn_base("grid", "v4.21.22"),
    "https://uicdn.toast.com/grid/v4.21.22"
  )
  expect_identical(
    tui_cdn_base("grid", "latest"),
    "https://uicdn.toast.com/grid/latest"
  )
})

test_that("the default grid version is pinned, not 'latest'", {
  expect_false(identical(grid_version_default, "latest"))
  expect_match(grid_version_default, "^[0-9]+\\.[0-9]+\\.[0-9]+$")
})

test_that("grid_source() returns html dependencies", {
  deps <- grid_source()
  expect_true(all(vapply(deps, inherits, logical(1), "html_dependency")))

  names <- vapply(deps, function(d) d$name, character(1))
  expect_true(all(c("tui-grid", "toasteR") %in% names))
})

test_that("the date picker is opt-out", {
  has_dp <- function(x) {
    "tui-date-picker" %in% vapply(x, function(d) d$name, character(1))
  }
  expect_true(has_dp(grid_source()))
  expect_false(has_dp(grid_source(datePicker = FALSE)))
})

test_that("the date picker ships its JavaScript, ahead of the grid bundle", {
  # Regression: only the stylesheet was loaded, so `editor = "datePicker"` was
  # dead on arrival. tui-grid's UMD factory is handed `root.tui.DatePicker` at
  # load time, and the date picker is in turn handed `root.tui.TimePicker`, so
  # both scripts must be present *and* must come first.
  deps <- grid_source()
  names <- vapply(deps, function(d) d$name, character(1))

  dp <- deps[[match("tui-date-picker", names)]]
  expect_match(dp$script, "\\.js$")
  expect_match(dp$stylesheet, "\\.css$")

  expect_true(match("tui-time-picker", names) < match("tui-date-picker", names))
  expect_true(match("tui-date-picker", names) < match("tui-grid", names))
})

test_that("the pagination bundle is loaded, ahead of the grid bundle", {
  # Regression: tui-grid's UMD factory is handed `root.tui.Pagination` at load
  # time — pagination is an *external*, not part of the bundle. Without it,
  # `pageOptions` made the Grid constructor throw partway through mounting,
  # which left an orphaned half-grid in the DOM and no entry in the binding's
  # registry: the next render stacked a second grid on top of the wreckage and
  # every proxy call reported "no grid found".
  deps <- grid_source()
  names <- vapply(deps, function(d) d$name, character(1))

  expect_true("tui-pagination" %in% names)
  pg <- deps[[match("tui-pagination", names)]]
  expect_match(pg$script, "\\.js$")
  expect_match(pg$stylesheet, "\\.css$")

  expect_true(match("tui-pagination", names) < match("tui-grid", names))
})

test_that("pagination is opt-out, like the date picker", {
  has_pg <- function(x) {
    "tui-pagination" %in% vapply(x, function(d) d$name, character(1))
  }
  expect_true(has_pg(grid_source()))
  expect_false(has_pg(grid_source(pagination = FALSE)))
})

test_that("the pinned upstream versions are versions, not 'latest'", {
  for (v in c(grid_version_default, date_picker_version, time_picker_version,
              pagination_version)) {
    expect_match(v, "^[0-9]+\\.[0-9]+\\.[0-9]+$")
  }
})

test_that("two grids on one page load the Grid bundle once", {
  # Regression: raw <script>/<link> tags were emitted per gridOutput() call, so
  # a page with two grids re-executed the whole bundle.
  tags <- htmltools::tagList(gridOutput("a"), gridOutput("b"))
  deps <- htmltools::resolveDependencies(
    htmltools::renderTags(tags)$dependencies
  )

  names <- vapply(deps, function(d) d$name, character(1))
  expect_equal(sum(names == "tui-grid"), 1)
  expect_equal(sum(names == "toasteR"), 1)
})

test_that("the toasteR dependency serves only its own asset directory", {
  # Regression: src pointed at the package root, exposing DESCRIPTION and the R
  # sources over HTTP.
  dep <- Filter(function(d) d$name == "toasteR", grid_source())[[1]]
  expect_false(isTRUE(dep$all_files))
  expect_identical(basename(dep$src$file), "assets")
})

test_that("gridOutput() emits a container the binding can find", {
  html <- as.character(htmltools::renderTags(gridOutput("grid"))$html)
  expect_match(html, 'id="grid"')
  expect_match(html, 'class="toaster-grid"')
})
