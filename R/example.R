#' The names of the demo apps shipped with toasteR
#'
#' Read from the installed `inst/examples` directory rather than hard-coded, so
#' adding a demo is a matter of adding a folder.
#'
#' @return A sorted character vector of example names, possibly empty.
#' @keywords internal
#' @noRd
example_names <- function() {
  root <- system.file("examples", package = "toasteR")
  if (!nzchar(root)) return(character())
  sort(basename(list.dirs(root, recursive = FALSE)))
}


#' Run a toasteR demo app
#'
#' @description
#' Launches one of the demo apps that ship with the package, saving the caller
#' from `system.file()` gymnastics:
#'
#' ```r
#' toasteR:::example()
#' ```
#'
#' The `"crud"` demo is a two-tab tour of the package. The Grid tab is
#' deliberately maximal — every editor, most of the [Column()] surface, complex
#' headers, frozen columns, filters, client-side paging, a summary row, and
#' every event toasteR can forward, all on one grid, with the proxy API on
#' buttons beside it. The Calendar tab covers [calendarMode()] and
#' [calendarForm()] driving a `data.frame` held in R.
#'
#' Deliberately *not* exported. The name is the good one for this job, but
#' [utils::example()] already owns it in every attached session, and masking a
#' function people use to read documentation would be a poor trade for saving
#' two colons.
#'
#' @param name Name of the example to run, matching a directory under
#'   `inst/examples`. See `example_names()`. Defaults to `"crud"`.
#' @param ... Passed on to [shiny::runApp()] — `port`, `launch.browser`,
#'   `display.mode = "showcase"` to read the source alongside the app, and so
#'   on.
#'
#' @return Whatever [shiny::runApp()] returns; called for the running app.
#' @keywords internal
#' @noRd
example <- function(name = "crud", ...) {
  available <- example_names()

  if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(name)) {
    stop(
      "`name` must be a single example name. Available: ",
      paste(available, collapse = ", "),
      call. = FALSE
    )
  }

  path <- system.file("examples", name, package = "toasteR")

  if (!nzchar(path) || !dir.exists(path)) {
    stop(
      sprintf("There is no toasteR example called \"%s\". Available: %s", name,
              paste(available, collapse = ", ")),
      call. = FALSE
    )
  }

  shiny::runApp(path, ...)
}
