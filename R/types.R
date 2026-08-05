# Type round-tripping ---------------------------------------------------------
#
# JSON has three scalar types; R has many. Everything a text editor produces in
# the browser is a string, so without help an edit turns a numeric column into a
# character one and Date/factor classes disappear entirely.
#
# toasteR closes the loop by capturing each column's R type at render time,
# shipping the map to the browser (where the binding coerces event values back
# to numbers/booleans before they reach Shiny), and using the same map on the
# way home in grid_to_df().


#' Describe one column's R type for the browser
#'
#' @param x A column vector.
#' @return A list with a `type` string and, for factors, their `levels`.
#' @keywords internal
#' @noRd
r_type_of <- function(x) {
  if (inherits(x, "Date")) return(list(type = "Date"))
  if (inherits(x, "POSIXct")) return(list(type = "POSIXct"))
  if (is.factor(x)) {
    return(list(type = "factor", levels = as.character(levels(x))))
  }
  if (is.logical(x)) return(list(type = "logical"))
  if (is.integer(x)) return(list(type = "integer"))
  if (is.numeric(x)) return(list(type = "double"))
  list(type = "character")
}


#' Build the column-type map shipped with a grid payload
#'
#' @param data A data.frame.
#' @return A named list of type descriptors, one per column.
#' @keywords internal
#' @noRd
column_types <- function(data) {
  types <- lapply(data, r_type_of)
  names(types) <- names(data)
  types
}


#' Column-type map derived from an existing data.frame
#'
#' The same shape as [column_types()], used when a template data.frame stands in
#' for a registered grid.
#' @keywords internal
#' @noRd
types_from_template <- function(template) {
  if (!is.data.frame(template)) {
    stop("`template` must be a data.frame", call. = FALSE)
  }
  column_types(template)
}


# Session-side registry -------------------------------------------------------
#
# renderGrid() records the types it sent so grid_to_df() can restore them
# without the browser having to be trusted to report them back.

types_registry <- function(session) {
  if (is.null(session) || is.null(session$userData)) return(NULL)
  if (is.null(session$userData$toasteR_types)) {
    session$userData$toasteR_types <- list()
  }
  session$userData$toasteR_types
}

register_grid_types <- function(session, outputId, types) {
  if (is.null(session) || is.null(session$userData)) return(invisible(NULL))
  reg <- types_registry(session)
  reg[[session$ns(outputId)]] <- types
  session$userData$toasteR_types <- reg
  invisible(NULL)
}

lookup_grid_types <- function(session, outputId) {
  reg <- types_registry(session)
  if (is.null(reg)) return(NULL)
  reg[[session$ns(outputId)]]
}


# Coercion --------------------------------------------------------------------

# Row objects arrive as lists of scalars, with missing cells as NULL. Pull one
# cell out as a length-one value, or NA when it is absent.
cell_value <- function(v) {
  if (is.null(v) || length(v) == 0) return(NA)
  if (length(v) > 1) v <- v[[1]]
  if (is.list(v)) return(if (length(v) == 0) NA else v[[1]])
  v
}

as_character_cells <- function(values) {
  vapply(values, function(v) {
    v <- cell_value(v)
    if (length(v) != 1 || is.na(v)) NA_character_ else as.character(v)
  }, character(1))
}

as_numeric_cells <- function(values) {
  suppressWarnings(vapply(values, function(v) {
    v <- cell_value(v)
    if (length(v) != 1 || is.na(v)) return(NA_real_)
    if (is.logical(v)) return(as.numeric(v))
    as.numeric(v)
  }, numeric(1)))
}

as_logical_cells <- function(values) {
  vapply(values, function(v) {
    v <- cell_value(v)
    if (length(v) != 1 || is.na(v)) return(NA)
    if (is.logical(v)) return(v)
    if (is.numeric(v)) return(v != 0)
    switch(tolower(as.character(v)),
      "true" = TRUE, "t" = TRUE, "yes" = TRUE, "1" = TRUE,
      "false" = FALSE, "f" = FALSE, "no" = FALSE, "0" = FALSE,
      NA
    )
  }, logical(1))
}


#' Coerce a list of JSON scalars back to a typed R vector
#'
#' @param values A list of scalars, one per row (`NULL` for a missing cell).
#' @param info A type descriptor from [column_types()], or `NULL` to guess.
#' @param tz Time zone to use when rebuilding a `POSIXct` column.
#' @return An atomic vector (or factor / Date / POSIXct).
#' @keywords internal
#' @noRd
coerce_values <- function(values, info = NULL, tz = "") {
  if (length(values) == 0) values <- list()

  if (is.null(info)) {
    # No type on record: let R simplify, which keeps all-numeric columns
    # numeric and falls back to character when the values are mixed.
    if (length(values) == 0) return(logical(0))
    flat <- lapply(values, function(v) {
      v <- cell_value(v)
      if (length(v) == 1) v else NA
    })
    return(unlist(flat, use.names = FALSE))
  }

  switch(info$type,
    double = as_numeric_cells(values),
    integer = {
      n <- as_numeric_cells(values)
      # Round rather than truncate: an integer column edited to "3.6" should
      # become 4, not 3.
      out <- suppressWarnings(as.integer(round(n)))
      out[is.na(n)] <- NA_integer_
      out
    },
    logical = as_logical_cells(values),
    Date = as_date_cells(as_character_cells(values)),
    POSIXct = as_time_cells(as_character_cells(values), tz),
    factor = {
      chr <- as_character_cells(values)
      lv <- as.character(info$levels)
      # Keep values the user typed that are not among the original levels,
      # rather than silently turning them into NA.
      extra <- setdiff(unique(chr[!is.na(chr)]), lv)
      factor(chr, levels = c(lv, extra))
    },
    as_character_cells(values)
  )
}

as_date_cells <- function(chr) {
  out <- suppressWarnings(as.Date(chr, format = "%Y-%m-%d"))
  # Fall back to R's own parsing for anything an editor formatted differently.
  unparsed <- is.na(out) & !is.na(chr)
  if (any(unparsed)) {
    out[unparsed] <- suppressWarnings(as.Date(chr[unparsed]))
  }
  out
}

as_time_cells <- function(chr, tz = "") {
  suppressWarnings(as.POSIXct(chr, tz = tz))
}


#' Assign a single cell, coercing the value to the column's type
#'
#' Returns the modified column, because setting a factor cell may need to widen
#' the column's levels.
#' @keywords internal
#' @noRd
set_cell <- function(column, i, value) {
  if (i < 1 || i > length(column)) return(column)

  if (is.factor(column)) {
    v <- as_character_cells(list(value))
    if (!is.na(v) && !v %in% levels(column)) {
      levels(column) <- c(levels(column), v)
    }
    column[i] <- v
    return(column)
  }

  column[i] <- coerce_values(
    list(value),
    r_type_of(column),
    tz = tz_of(column)
  )
  column
}

tz_of <- function(x) {
  tz <- attr(x, "tzone")
  if (is.null(tz) || !nzchar(tz[1])) "" else tz[1]
}


# grid_to_df ------------------------------------------------------------------

# TOAST UI Grid tags each row with bookkeeping fields of its own. They are not
# user data, so they are dropped unless the caller asked for a column by that
# name.
grid_internal_fields <- c("sortKey", "uniqueKey", "rowSpanMap", "rowKey")


#' Convert grid rows back into a typed data.frame
#'
#' @description
#' Turns the list of row objects delivered by [gridGetData()] (as
#' `input$<outputId>_data`) into a `data.frame` with its original column types
#' restored — numeric columns numeric, logicals logical, factors factors, and
#' `Date`/`POSIXct` columns parsed back into date-times.
#'
#' This is the counterpart to [renderGrid()]: without it, every cell that has
#' been through a text editor comes back as a string, and the obvious
#' `do.call(rbind, lapply(rows, as.data.frame))` both drops those classes and
#' fails outright on rows containing missing values.
#'
#' @param rows The value of `input$<outputId>_data`: an unnamed list of named
#'   lists, one per row. `NULL` or an empty list returns a zero-row data.frame.
#' @param outputId The output ID of the grid the rows came from. [renderGrid()]
#'   records the column types it sent for each grid, so naming the grid is
#'   enough to restore them. Optional if `template` is supplied.
#' @param template A `data.frame` whose column classes should be used instead of
#'   the recorded ones. Handy outside a Shiny session, or when the target shape
#'   differs from what was rendered.
#' @param session The Shiny session used to look up `outputId`. Defaults to
#'   [shiny::getDefaultReactiveDomain()].
#'
#' @details
#' When neither `outputId` nor `template` identifies the types, columns are
#' simplified the way R would do it anyway: all-numeric columns come back
#' numeric, mixed ones come back character. Naming the grid is always better.
#'
#' Columns are returned in the order given by the recorded types (that is, the
#' order of the rendered data.frame). The grid's internal bookkeeping fields
#' (`rowKey`, `sortKey`, `uniqueKey`, `rowSpanMap`) are dropped unless the types
#' explicitly include a column of that name.
#'
#' @return A `data.frame`.
#'
#' @examples
#' \dontrun{
#' observeEvent(input$save, gridGetData("grid"))
#'
#' observeEvent(input$grid_data, {
#'   df <- grid_to_df(input$grid_data, "grid")
#'   str(df)  # score is numeric again, even after being edited
#' })
#' }
#'
#' @seealso [gridGetData()], [gridSync()], [renderGrid()]
#' @export
grid_to_df <- function(rows,
                       outputId = NULL,
                       template = NULL,
                       session = shiny::getDefaultReactiveDomain()) {
  types <- if (!is.null(template)) {
    types_from_template(template)
  } else if (!is.null(outputId) && !is.null(session)) {
    lookup_grid_types(session, outputId)
  } else {
    NULL
  }

  if (is.null(rows) || length(rows) == 0) {
    return(empty_df(types))
  }

  cols <- if (!is.null(types)) {
    names(types)
  } else {
    observed <- unique(unlist(lapply(rows, names), use.names = FALSE))
    setdiff(observed, grid_internal_fields)
  }

  if (length(cols) == 0) return(empty_df(types))

  out <- lapply(cols, function(nm) {
    values <- lapply(rows, function(row) if (is.null(row)) NULL else row[[nm]])
    coerce_values(values, types[[nm]], tz = template_tz(template, nm))
  })
  names(out) <- cols

  as.data.frame(out, stringsAsFactors = FALSE, optional = TRUE)
}

template_tz <- function(template, nm) {
  if (is.null(template) || is.null(template[[nm]])) return("")
  tz_of(template[[nm]])
}

empty_df <- function(types) {
  if (is.null(types) || length(types) == 0) {
    return(data.frame())
  }
  out <- lapply(types, function(info) coerce_values(list(), info))
  names(out) <- names(types)
  as.data.frame(out, stringsAsFactors = FALSE, optional = TRUE)
}
