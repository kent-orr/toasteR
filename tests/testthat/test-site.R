# The Quarto site under site/ is generated from man/, but two pieces of it are
# hand-maintained: the reference grouping and the sidebar that mirrors it. Both
# fall silently out of step when an export is added or renamed, and the failure
# is a function missing from the published docs rather than a broken build.
#
# These run against the source tree, so they are skipped whenever site/ is not
# alongside tests/ — an installed package, or R CMD check on the built tarball.

pkg_root <- function() testthat::test_path("..", "..")
site_file <- function(...) file.path(pkg_root(), "site", ...)

skip_without_site <- function() {
  skip_if_not(file.exists(site_file("_reference-groups.R")), "site/ is not in this tree")
}

reference_spec <- function() {
  env <- new.env(parent = globalenv())
  sys.source(site_file("_reference-groups.R"), envir = env)
  env
}

# A throwaway copy of man/ and NAMESPACE, for checking that the checker fails
# when it should. `edit` is called with the copy's path.
fake_pkg <- function(env, edit) {
  dir <- file.path(tempfile("toaster-site-"))
  dir.create(file.path(dir, "man"), recursive = TRUE)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)

  file.copy(list.files(file.path(pkg_root(), "man"), full.names = TRUE), file.path(dir, "man"))
  file.copy(file.path(pkg_root(), "NAMESPACE"), file.path(dir, "NAMESPACE"))
  edit(dir)

  paste(env$check_reference_groups(dir), collapse = "\n")
}

test_that("every export is documented, grouped, and in the sidebar", {
  skip_without_site()
  env <- reference_spec()
  expect_equal(env$check_reference_groups(pkg_root()), character())
})

test_that("an export with no documentation is reported", {
  skip_without_site()
  env <- reference_spec()
  problems <- fake_pkg(env, function(dir) {
    writeLines(c(readLines(file.path(dir, "NAMESPACE")), "export(gridExplode)"),
               file.path(dir, "NAMESPACE"))
  })
  expect_match(problems, "exported but undocumented: gridExplode")
})

test_that("a documented topic in no reference group is reported", {
  skip_without_site()
  env <- reference_spec()
  problems <- fake_pkg(env, function(dir) {
    file.copy(file.path(dir, "man", "js.Rd"), file.path(dir, "man", "gridToast.Rd"))
  })
  expect_match(problems, "in no reference group.*gridToast")
})

test_that("a group naming a topic that does not exist is reported", {
  skip_without_site()
  env <- reference_spec()
  problems <- fake_pkg(env, function(dir) unlink(file.path(dir, "man", "js.Rd")))
  expect_match(problems, "no man/\\*\\.Rd file: js")
})

test_that("the reference groups name every topic exactly once", {
  skip_without_site()
  env <- reference_spec()
  grouped <- unlist(lapply(env$reference_groups, `[[`, "topics"))
  expect_equal(anyDuplicated(grouped), 0L)
  expect_true(all(nzchar(vapply(env$reference_groups, `[[`, character(1), "title"))))
})
