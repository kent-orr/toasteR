# How the function reference is organised.
#
# The single source of truth for both site/_build.R (which writes
# reference/index.qmd from it) and tests/testthat/test-site.R (which checks it
# has not drifted from NAMESPACE, man/, or the sidebar in _quarto.yml). Add an
# export and this is the one place that has to know about it.

reference_groups <- list(
  list(
    title = "Grid",
    desc  = "Put a grid on the page and describe what it holds.",
    topics = c("gridOutput", "renderGrid", "Column", "gridMode", "js", "grid_source")
  ),
  list(
    title = "Grid proxies",
    desc  = "Change a live grid from the server, without re-rendering it.",
    topics = c("gridAddRow", "gridRemoveRow", "gridSetValue", "gridResetData", "gridGetData")
  ),
  list(
    title = "Calendar",
    desc  = "Put a calendar on the page and describe what it holds.",
    topics = c("calendarOutput", "renderCalendar", "Calendar", "calendarMode", "calendar_source")
  ),
  list(
    title = "Calendar proxies",
    desc  = "Change a live calendar from the server.",
    topics = c("calendarAddEvent", "calendarUpdateEvent", "calendarDeleteEvent",
               "calendarSetEvents", "calendarSetView", "calendarNavigate", "calendarSetDate")
  ),
  list(
    title = "Event forms",
    desc  = "Turn calendar gestures into Shiny modals.",
    topics = c("calendarForm", "calendarFields", "calendarField",
               "calendarDateTimeField", "calendarTimezoneField", "calendarDateTimeInput")
  ),
  list(
    title = "Package",
    desc  = NULL,
    topics = "toasteR-package"
  )
)


#' Everything that could have drifted between the package and the site
#'
#' @param pkg_root Path to the package root (the directory holding man/).
#' @return A character vector of problems, empty when the site is in step with
#'   the package.
check_reference_groups <- function(pkg_root = "..") {
  problems <- character()
  note <- function(...) problems <<- c(problems, paste0(...))

  grouped <- unlist(lapply(reference_groups, `[[`, "topics"))
  rd_topics <- sub("\\.Rd$", "", list.files(file.path(pkg_root, "man"), pattern = "\\.Rd$"))

  if (anyDuplicated(grouped)) {
    note("listed in more than one reference group: ",
         paste(unique(grouped[duplicated(grouped)]), collapse = ", "))
  }
  if (length(setdiff(grouped, rd_topics))) {
    note("in a reference group but has no man/*.Rd file: ",
         paste(setdiff(grouped, rd_topics), collapse = ", "))
  }
  if (length(setdiff(rd_topics, grouped))) {
    note("documented but in no reference group (add it to site/_reference-groups.R): ",
         paste(setdiff(rd_topics, grouped), collapse = ", "))
  }

  # Exports must be documented, or the site quietly omits part of the API.
  ns <- readLines(file.path(pkg_root, "NAMESPACE"), warn = FALSE)
  exports <- sub("^export\\((.*)\\)$", "\\1", grep("^export\\(", ns, value = TRUE))
  aliases <- unlist(lapply(file.path(pkg_root, "man", paste0(rd_topics, ".Rd")), function(f) {
    rd <- tools::parse_Rd(f)
    keep <- vapply(rd, function(x) identical(attr(x, "Rd_tag"), "\\alias"), logical(1))
    vapply(rd[keep], function(x) trimws(paste(unlist(x), collapse = "")), character(1))
  }))
  if (length(setdiff(exports, aliases))) {
    note("exported but undocumented: ", paste(setdiff(exports, aliases), collapse = ", "))
  }

  # The navbar sidebar is hand-written, so it is the piece most likely to fall
  # behind. It has to list the same topics, in the same order.
  yml <- file.path(pkg_root, "site", "_quarto.yml")
  if (file.exists(yml)) {
    lines <- readLines(yml, warn = FALSE)
    hits <- regmatches(lines, regexpr("(?<=- reference/)[^ ]+(?=\\.qmd)", lines, perl = TRUE))
    sidebar <- unlist(hits)
    if (!identical(sidebar, unname(grouped))) {
      note("the sidebar in site/_quarto.yml does not match the reference groups; ",
           "only in sidebar: [", paste(setdiff(sidebar, grouped), collapse = ", "), "], ",
           "only in groups: [", paste(setdiff(grouped, sidebar), collapse = ", "), "]",
           if (identical(sort(sidebar), sort(unname(grouped)))) " (same topics, different order)" else "")
    }
  }

  problems
}
