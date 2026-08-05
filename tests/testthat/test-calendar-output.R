test_that("the default calendar version is pinned, not 'latest'", {
  expect_false(identical(calendar_version_default, "latest"))
  expect_match(calendar_version_default, "^[0-9]+\\.[0-9]+\\.[0-9]+$")
})

test_that("calendar CDN paths get the `v` prefix the CDN requires", {
  expect_identical(
    tui_cdn_base("calendar", calendar_version_default),
    paste0("https://uicdn.toast.com/calendar/v", calendar_version_default)
  )
})

test_that("calendar_source() returns html dependencies", {
  deps <- calendar_source()
  expect_true(all(vapply(deps, inherits, logical(1), "html_dependency")))

  names <- vapply(deps, function(d) d$name, character(1))
  expect_true(all(c("tui-calendar", "toasteR-calendar") %in% names))
})

test_that("the calendar loads its picker dependencies, in the right order", {
  # The Calendar UMD bundle is handed `root.tui.DatePicker` at load time, and
  # the date picker is handed `root.tui.TimePicker`, so both scripts must be
  # present and must come before the calendar bundle.
  names <- vapply(calendar_source(), function(d) d$name, character(1))

  expect_true(all(c("tui-time-picker", "tui-date-picker") %in% names))
  expect_true(match("tui-time-picker", names) < match("tui-date-picker", names))
  expect_true(match("tui-date-picker", names) < match("tui-calendar", names))
})

test_that("the calendar's pickers are opt-out", {
  names <- vapply(calendar_source(datePicker = FALSE), function(d) d$name, character(1))
  expect_false("tui-date-picker" %in% names)
  expect_true("tui-calendar" %in% names)
})

test_that("a grid and a calendar share one copy of the date picker", {
  # Both widgets need the same global; two definitions under one name would let
  # whichever loads first win, and a stylesheet-only one would break the other.
  tags <- htmltools::tagList(gridOutput("g"), calendarOutput("c"))
  deps <- htmltools::resolveDependencies(
    htmltools::renderTags(tags)$dependencies
  )

  names <- vapply(deps, function(d) d$name, character(1))
  expect_equal(sum(names == "tui-date-picker"), 1)
  expect_match(deps[[match("tui-date-picker", names)]]$script, "\\.js$")
})

test_that("the calendar binding is a separate asset from the grid binding", {
  # A grid-only page should not have to download the calendar binding, and a
  # calendar-only page should not have to download the grid binding.
  grid_names <- vapply(grid_source(), function(d) d$name, character(1))
  cal_names <- vapply(calendar_source(), function(d) d$name, character(1))

  expect_false("toasteR-calendar" %in% grid_names)
  expect_false("tui-grid" %in% cal_names)
})

test_that("the calendar dependency serves only its own asset directory", {
  dep <- Filter(function(d) d$name == "toasteR-calendar", calendar_source())[[1]]
  expect_false(isTRUE(dep$all_files))
  expect_identical(basename(dep$src$file), "assets")
  expect_identical(dep$script, "toasteR-calendar.js")
})

test_that("the calendar binding asset ships with the package", {
  expect_true(
    file.exists(system.file("assets", "toasteR-calendar.js", package = "toasteR"))
  )
})

test_that("two calendars on one page load the Calendar bundle once", {
  tags <- htmltools::tagList(calendarOutput("a"), calendarOutput("b"))
  deps <- htmltools::resolveDependencies(
    htmltools::renderTags(tags)$dependencies
  )

  names <- vapply(deps, function(d) d$name, character(1))
  expect_equal(sum(names == "tui-calendar"), 1)
  expect_equal(sum(names == "toasteR-calendar"), 1)
})

test_that("a grid and a calendar coexist on one page", {
  tags <- htmltools::tagList(gridOutput("g"), calendarOutput("c"))
  deps <- htmltools::resolveDependencies(
    htmltools::renderTags(tags)$dependencies
  )

  names <- vapply(deps, function(d) d$name, character(1))
  expect_true(all(c("tui-grid", "toasteR", "tui-calendar", "toasteR-calendar") %in% names))
  expect_equal(sum(names == "toasteR"), 1)
})

test_that("calendarOutput() emits a container the binding can find", {
  html <- as.character(htmltools::renderTags(calendarOutput("cal"))$html)
  expect_match(html, 'id="cal"')
  expect_match(html, 'class="toaster-calendar"')
  expect_match(html, "height:600px")
})

test_that("calendarOutput() honours width and height", {
  html <- as.character(
    htmltools::renderTags(calendarOutput("cal", width = "50%", height = "300px"))$html
  )
  expect_match(html, "width:50%")
  expect_match(html, "height:300px")
})
