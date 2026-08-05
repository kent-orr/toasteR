# Pinned upstream asset versions. Bump these deliberately (and re-test) rather
# than tracking "latest", so an upstream release can never change the behaviour
# of an app that has not been touched.
grid_version_default <- "4.21.22"
date_picker_version <- "4.3.3"


#' Build the CDN base URL for a TOAST UI asset
#'
#' The TOAST CDN serves the newest build under `latest/` and tagged builds under
#' `v<version>/`. A bare version number without the `v` prefix 404s, so callers
#' may pass either `"4.21.22"` or `"v4.21.22"`.
#'
#' @param component CDN path component, e.g. `"grid"` or `"tui.date-picker"`.
#' @param version A version string, or `"latest"`.
#' @return A URL string with no trailing slash.
#' @keywords internal
#' @noRd
tui_cdn_base <- function(component, version) {
  tag <- if (identical(version, "latest")) "latest" else paste0("v", sub("^v", "", version))
  sprintf("https://uicdn.toast.com/%s/%s", component, tag)
}


#' Version string safe for use in an htmlDependency
#'
#' [htmltools::htmlDependency()] compares versions when de-duplicating, which
#' requires something numeric-ish. `"latest"` is not, so map it to a sentinel
#' that sorts above any real release.
#' @keywords internal
#' @noRd
dep_version <- function(version) {
  if (identical(version, "latest")) "9999.0.0" else sub("^v", "", version)
}


#' TOAST UI Grid HTML dependencies
#'
#' @description
#' Builds the set of HTML dependencies required to render a TOAST UI Grid: the
#' TOAST UI Grid CSS and JavaScript from the CDN, plus the toasteR output binding
#' shipped with this package. [gridOutput()] calls this for you; you only need it
#' directly if you are assembling output manually.
#'
#' These are real [htmltools::htmlDependency()] objects, so loading two grids on
#' one page pulls the Grid bundle in exactly once.
#'
#' @param version The TOAST UI Grid version to load from the CDN. Defaults to a
#'   version pinned and tested against this release of toasteR. `"latest"` is
#'   accepted but not recommended for production, since an upstream release can
#'   then change your app's behaviour without any change on your side.
#'   Available versions are listed at \url{https://ui.toast.com/tui-grid}.
#' @param theme Reserved for future use. TOAST UI Grid themes are applied in
#'   JavaScript via `Grid.applyTheme()` (see the `theme` argument of
#'   [renderGrid()]), not by swapping a CSS file, so this argument currently has
#'   no effect and is kept for signature symmetry.
#' @param datePicker Logical. Whether to load the `tui-date-picker` stylesheet,
#'   which `editor = "datePicker"` needs in order to render a styled calendar.
#'   The date picker's *JavaScript* is bundled inside the Grid distribution, so
#'   this only controls the CSS. Defaults to `TRUE`; set `FALSE` to skip the
#'   extra request if you never use a date editor.
#'
#' @return An [htmltools::tagList()] of HTML dependencies.
#' @seealso [gridOutput()]
#' @export
grid_source <- function(version = grid_version_default, theme = NULL,
                        datePicker = TRUE) {
  deps <- list(
    htmltools::htmlDependency(
      name = "tui-grid",
      version = dep_version(version),
      src = c(href = tui_cdn_base("grid", version)),
      script = "tui-grid.js",
      stylesheet = "tui-grid.css"
    )
  )

  if (isTRUE(datePicker)) {
    deps <- c(deps, list(
      htmltools::htmlDependency(
        name = "tui-date-picker",
        version = dep_version(date_picker_version),
        src = c(href = tui_cdn_base("tui.date-picker", date_picker_version)),
        stylesheet = "tui-date-picker.css"
      )
    ))
  }

  deps <- c(deps, list(
    htmltools::htmlDependency(
      name = "toasteR",
      version = toaster_pkg_version(),
      src = system.file("assets", package = "toasteR"),
      script = "toasteR.js",
      all_files = FALSE
    )
  ))

  # Splice, so each dependency is a top-level element rather than one nested
  # list that htmltools would not recognise as a dependency.
  do.call(htmltools::tagList, deps)
}


#' Create a TOAST UI Grid output container
#'
#' @description
#' Creates the `<div>` element that a TOAST UI Grid renders into, wired up so the
#' toasteR output binding can find it, together with the required CDN assets.
#' Pair with [renderGrid()] on the server.
#'
#' @param id The output ID. Match this to the `output$<id>` assignment in your
#'   server function.
#' @param width CSS width of the grid container. Defaults to `"100%"`.
#' @param height CSS height of the grid container. Defaults to `"400px"`.
#' @param ... Additional arguments passed to [grid_source()] (e.g. `version`,
#'   `datePicker`).
#'
#' @return An [htmltools::tagList()] containing the container `div` and the
#'   TOAST UI Grid HTML dependencies.
#'
#' @examples
#' gridOutput("grid")
#' gridOutput("grid", height = "600px", version = "4.21.22")
#'
#' @seealso [renderGrid()], [grid_source()]
#' @export
gridOutput <- function(id, width = "100%", height = "400px", ...) {
  htmltools::tagList(
    htmltools::tags$div(
      id = id,
      class = "toaster-grid",
      style = sprintf("width:%s;height:%s;", width, height)
    ),
    grid_source(...)
  )
}


#' Resolve the installed toasteR version, with a dev fallback
#' @return A character version string.
#' @keywords internal
#' @noRd
toaster_pkg_version <- function() {
  v <- tryCatch(
    as.character(utils::packageVersion("toasteR")),
    error = function(e) NA_character_
  )
  if (is.na(v)) "0.0.0" else v
}
