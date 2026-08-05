#' TOAST UI Grid HTML dependencies
#'
#' @description
#' Builds the set of HTML dependencies required to render a TOAST UI Grid: the
#' TOAST UI Grid CSS and JavaScript from the CDN, plus the toasteR output binding
#' shipped with this package. [gridOutput()] calls this for you; you only need it
#' directly if you are assembling output manually.
#'
#' @param version The TOAST UI Grid version to load from the CDN. Defaults to
#'   `"latest"`. Pin a specific version (e.g. `"4.21.21"`) for reproducibility.
#'   Available versions are listed at
#'   \url{https://ui.toast.com/tui-grid}.
#' @param theme Reserved for future use. TOAST UI Grid themes are applied in
#'   JavaScript via `Grid.applyTheme()` (see the `theme` argument of
#'   [renderGrid()]), not by swapping a CSS file, so this argument currently has
#'   no effect and is kept for signature symmetry.
#'
#' @return An [htmltools::tagList()] of HTML dependencies and asset tags.
#' @seealso [gridOutput()]
#' @export
grid_source <- function(version = "latest", theme = NULL) {
  base <- sprintf("https://uicdn.toast.com/grid/%s", version)

  htmltools::tagList(
    htmltools::tags$link(
      rel = "stylesheet",
      href = paste0(base, "/tui-grid.css")
    ),
    htmltools::tags$script(src = paste0(base, "/tui-grid.js")),
    htmltools::htmlDependency(
      name = "toasteR",
      version = toaster_pkg_version(),
      src = system.file(package = "toasteR"),
      script = "toasteR.js"
    )
  )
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
#' @param ... Additional arguments passed to [grid_source()] (e.g. `version`).
#'
#' @return An [htmltools::tagList()] containing the container `div` and the
#'   TOAST UI Grid HTML dependencies.
#'
#' @examples
#' gridOutput("grid")
#' gridOutput("grid", height = "600px", version = "4.21.21")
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
