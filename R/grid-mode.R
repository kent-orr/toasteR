# Grid modes ------------------------------------------------------------------
#
# A mode is a named bundle of "which row actions does this grid offer its users,
# and which events does that imply". It is the grid's counterpart to
# calendarMode(), and exists for the same reason: an affordance and the event it
# produces are useless apart. A delete item on a context menu that reports
# nothing back leaves the server holding stale data; a `removeRow` event nobody
# can trigger is dead weight. A mode keeps the pair together.
#
# TOAST UI Grid fires no event when a row is added or removed — its event bus
# covers cells, selection and paging only — so `addRow`, `removeRow` and
# `resetData` are toasteR's own, synthesized by the binding at the moment it
# performs the change. They arrive whether the change came from the browser or
# from a proxy call; `origin` says which.
#
# A mode carries no data and no callbacks. It answers "what can the user do
# here", and nothing about what happens next; that stays with the app's
# observers.


# preset -> action flags.
grid_presets <- list(
  crud     = c(create = TRUE,  edit = TRUE,  delete = TRUE),
  edit     = c(create = FALSE, edit = TRUE,  delete = FALSE),
  readonly = c(create = FALSE, edit = FALSE, delete = FALSE)
)

# Default row-menu labels, overridable per grid so a non-English app is not
# stuck with these.
#
# The last seven are TOAST UI Grid's own menu items, which the binding has to
# rebuild: supplying a `contextMenu` replaces the grid's default menu outright,
# and there is no public way to ask for those items back. Rebuilding them keeps
# Copy and Export where users expect them — at the cost of their labels no
# longer following Grid.setLanguage(), which is why they are listed here.
grid_menu_labels <- c(
  above       = "Insert row above",
  below       = "Insert row below",
  append      = "Add row",
  delete      = "Delete row",
  copy        = "Copy",
  copyColumns = "Copy Columns",
  copyRows    = "Copy Rows",
  export      = "Export",
  txtExport   = "Text Export",
  csvExport   = "CSV Export",
  excelExport = "Excel Export"
)


#' Which events a set of grid action flags implies
#'
#' Kept separate from [gridMode()] so the pairing between an action and the
#' event that reports it is stated once.
#'
#' @param flags A named logical vector with `create`, `edit` and `delete`.
#' @return A character vector of event names, possibly empty.
#' @keywords internal
#' @noRd
grid_mode_events <- function(flags) {
  on <- character(0)

  # `editingFinish` reports the end of a cell edit; `afterChange` is the only
  # one that also catches a clipboard paste or a Delete-key clear. An editing
  # grid wants both, and they are told apart by `action`.
  if (flags[["edit"]])   on <- c(on, "editingFinish", "afterChange")
  if (flags[["create"]]) on <- c(on, "addRow")
  if (flags[["delete"]]) on <- c(on, "removeRow")

  # A wholesale replacement is worth reporting wherever the row set is not
  # fixed, whichever gesture is responsible for changing it.
  if (any(flags)) on <- c(on, "resetData")

  on
}


#' Describe what a grid's users are allowed to do
#'
#' @description
#' Bundles a set of row actions — insert a row, delete a row, edit a cell — into
#' the browser affordances that offer them and the Shiny events that report
#' them. Pass the result to [renderGrid()]'s `mode` argument.
#'
#' Modes exist because an affordance and its event are two halves of one
#' feature. TOAST UI Grid fires nothing at all when a row is added or removed,
#' so `"addRow"` and `"removeRow"` are events toasteR synthesizes as it performs
#' the change. Turn on a delete item without forwarding `removeRow` and the row
#' vanishes from the browser while the server keeps serving the old data. A mode
#' keeps the pair together.
#'
#' @param preset One of:
#'   * `"crud"` (the default) — rows can be inserted and deleted from the grid,
#'     cells can be edited, and every change is reported to Shiny.
#'   * `"edit"` — cells can be edited, but the set of rows is the server's to
#'     change. Row events still arrive from [gridAddRow()] and
#'     [gridRemoveRow()].
#'   * `"readonly"` — a display grid; nothing is forwarded.
#' @param create,edit,delete Logical overrides for the individual actions,
#'   applied on top of `preset`. `NULL` (the default) keeps the preset's value.
#'   `create` is inserting a blank row, `delete` is removing one, and `edit`
#'   covers cell edits including clipboard paste.
#' @param menu Logical. Whether to offer `create` and `delete` as a right-click
#'   row menu, built with TOAST UI Grid's `contextMenu`. Defaults to `TRUE`. Set
#'   `FALSE` to keep the events but drive the changes yourself — from your own
#'   buttons via [gridAddRow()] / [gridRemoveRow()], or from a `contextMenu` of
#'   your own.
#' @param labels A named character vector overriding the row-menu labels. Names
#'   are `"above"`, `"below"`, `"append"` (used when the click landed on no row,
#'   e.g. an empty grid) and `"delete"`, plus `"copy"`, `"copyColumns"`,
#'   `"copyRows"`, `"export"`, `"txtExport"`, `"csvExport"` and `"excelExport"`
#'   for TOAST UI Grid's own items (see Details). Anything omitted keeps its
#'   default.
#' @param options A named list of additional TOAST UI Grid options merged into
#'   the mode. Values here override the ones the mode derives — including
#'   `contextMenu`, which replaces the row menu outright.
#'
#' @return A list of class `"toasteR_grid_mode"` with three elements: `actions`
#'   (the row actions, as the JavaScript binding consumes them), `on` (the
#'   character vector of events to forward to Shiny), and `options` (TOAST UI
#'   Grid constructor options).
#'
#' @details
#' The events a mode forwards, and the fields they carry beyond `action`:
#'
#' \describe{
#'   \item{`addRow`}{A row was added. `rowKey`, `index`, `row` (the new row),
#'     `origin`. The `rowKey` is assigned in the browser, so this is the only
#'     way the server can learn how to address a row it just created.}
#'   \item{`removeRow`}{A row was removed. `rowKey`, `index`, `row` (the row as
#'     it was, captured before the removal), `origin`.}
#'   \item{`resetData`}{The whole dataset was replaced. `rowCount`, `origin`.}
#'   \item{`editingFinish`}{A cell edit ended. `rowKey`, `columnName`, `value`.}
#'   \item{`afterChange`}{One or more cells changed, including by paste.
#'     `changes`, and TOAST UI Grid's own `origin` (`"cell"`, `"paste"` or
#'     `"delete"`) — a different field from the one described below.}
#' }
#'
#' On the three row events, `origin` is `"user"` when the change came from the
#' browser and `"server"` when a proxy call caused it. Both are reported, so the
#' server sees the full picture; guard on `origin` if an observer would
#' otherwise answer its own proxy call and loop.
#'
#' The row menu is TOAST UI Grid's `contextMenu`, and supplying one replaces the
#' grid's default menu outright — there is no way to ask for its Copy and Export
#' items back, because the function that builds them is private. toasteR
#' therefore rebuilds them beneath the row actions, so turning on a row menu
#' does not quietly cost users those items. The one visible consequence is that
#' their labels no longer follow `Grid.setLanguage()`; override them through
#' `labels` if the app is not in English.
#'
#' @examples
#' gridMode("crud")
#' gridMode("readonly")
#'
#' # Rows may be added but never deleted.
#' gridMode("crud", delete = FALSE)
#'
#' # Keep the events, drop the right-click menu: the app's own buttons call
#' # gridAddRow() / gridRemoveRow() instead.
#' gridMode("crud", menu = FALSE)
#'
#' gridMode("crud", labels = c(delete = "Remove this person"))
#'
#' @seealso [renderGrid()], [gridAddRow()], [gridRemoveRow()]
#' @export
gridMode <- function(preset = c("crud", "edit", "readonly"),
                     create = NULL,
                     edit = NULL,
                     delete = NULL,
                     menu = TRUE,
                     labels = NULL,
                     options = list()) {
  preset <- match.arg(preset)
  flags <- grid_presets[[preset]]

  overrides <- list(create = create, edit = edit, delete = delete)
  for (nm in names(overrides)) {
    if (!is.null(overrides[[nm]])) flags[[nm]] <- check_flag(overrides[[nm]], nm)
  }
  menu <- check_flag(menu, "menu")

  structure(
    list(
      actions = list(
        create = flags[["create"]],
        # `remove` in the payload: `delete` is the R-facing word, but the
        # binding reads this as a property name.
        remove = flags[["delete"]],
        menu = menu,
        labels = as.list(check_menu_labels(labels))
      ),
      on = grid_mode_events(flags),
      options = as.list(options)
    ),
    class = "toasteR_grid_mode"
  )
}


#' Merge user-supplied row-menu labels over the defaults
#'
#' Checked in R so a misspelt name reports itself here, rather than leaving a
#' menu item silently blank in the browser.
#'
#' @param labels A named character vector, or `NULL`.
#' @return A named character vector with all four label slots filled, using the
#'   payload's own names.
#' @keywords internal
#' @noRd
check_menu_labels <- function(labels) {
  out <- grid_menu_labels

  if (!is.null(labels)) {
    if (!is.character(labels) || is.null(names(labels)) || anyNA(labels)) {
      stop("labels must be a named character vector", call. = FALSE)
    }
    unknown <- setdiff(names(labels), names(grid_menu_labels))
    if (length(unknown) > 0) {
      stop(
        sprintf(
          "unknown label name(s): %s; expected %s",
          paste(sQuote(unknown), collapse = ", "),
          paste(sQuote(names(grid_menu_labels)), collapse = ", ")
        ),
        call. = FALSE
      )
    }
    out[names(labels)] <- labels
  }

  # The binding reads the delete label as `labels.remove`, matching the action
  # flag it belongs to.
  names(out)[names(out) == "delete"] <- "remove"
  out
}
