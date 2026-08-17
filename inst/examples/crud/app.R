# toasteR demo ----------------------------------------------------------------
#
# Two tabs, one per widget: the TOAST UI Grid demo, and the TOAST UI Calendar
# demo.
#
# The Grid tab is deliberately maximal — nearly every Column() argument, every
# editor, the grid-level options worth knowing about, and every event toasteR
# can forward, all on one grid. It is a tour, not a template: a real app picks
# the handful it needs.
#
# Run with:
#   toasteR:::example()
# or, during development:
#   devtools::load_all(); shiny::runApp("inst/examples/crud")

library(shiny)
library(toasteR)

`%||%` <- function(x, y) if (is.null(x)) y else x


# --- Grid tab ----------------------------------------------------------------

# Twelve rows, so client-side pagination has more than one page to move
# between, and so the summary row has something to add up.
initial_data <- function() {
  data.frame(
    id      = sprintf("E%02d", 1:12),
    name    = c("Ada", "Alan", "Grace", "Edsger", "Katherine", "Barbara",
                "Donald", "Margaret", "Tim", "Radia", "Jean", "Linus"),
    role    = c("Analyst", "Engineer", "Admiral", "Scientist", "Mathematician",
                "Compiler Lead", "Author", "Architect", "Inventor",
                "Network Engineer", "Programmer", "Kernel Lead"),
    team    = c("core", "ops", "core", "tools", "ops", "core",
                "tools", "core", "tools", "ops", "core", "ops"),
    score   = c(91, 88, 99, 95, 97, 93, 90, 96, 85, 94, 98, 87),
    salary  = c(120000, 108000, 145000, 132000, 128000, 138000,
                119000, 141000, 126000, 134000, 122000, 130000),
    active  = c("yes", "no", "yes", "yes", "no", "yes",
                "yes", "yes", "no", "yes", "yes", "no"),
    started = c("2019-04-01", "2020-01-15", "2017-09-30", "2021-06-01",
                "2018-02-19", "2016-11-07", "2022-03-14", "2015-05-22",
                "2023-08-01", "2019-10-11", "2021-01-04", "2020-07-27"),
    skills  = c("r,sql", "js", "r", "sql,js", "r,sql,js", "sql",
                "js", "r,js", "sql", "r,sql", "r", "js,sql"),
    secret  = rep("hunter2", 12),
    notes   = c("", "On loan to Ops", "", "", "Part time", "",
                "", "Mentoring", "", "", "", ""),
    stringsAsFactors = FALSE
  )
}

# Options for the list-driven editors. TOAST UI Grid matches on `value`, so the
# data holds the codes and the formatter puts the labels back on screen.
team_items   <- list(list(text = "Core",  value = "core"),
                     list(text = "Ops",   value = "ops"),
                     list(text = "Tools", value = "tools"))
active_items <- list(list(text = "Yes", value = "yes"),
                     list(text = "No",  value = "no"))
skill_items  <- list(list(text = "R",   value = "r"),
                     list(text = "SQL", value = "sql"),
                     list(text = "JS",  value = "js"))

# Every editor toasteR knows about, and most of what Column() can say about a
# column besides. Kept in a function so the tests can read it back.
grid_columns <- function() c(
  # Grouped under a complex header, and frozen (see grid_options()).
  Column("Name", "name",
         editor = "text", filter = "text",
         sortable = TRUE, width = 120, resizable = TRUE),
  Column("Role", "role",
         editor = "text", filter = "text", width = 150),

  # A select editor plus a formatter: the cell stores "core", the user sees
  # "Core", and the filter offers the same three choices.
  Column("Team", "team",
         editor = list(type = "select", options = list(listItems = team_items)),
         filter = list(type = "select"),
         align = "center", width = 100,
         formatter = js("(p) => ({core:'Core', ops:'Ops', tools:'Tools'})[p.value] || p.value")),

  # toasteR's own numeric editor, with the min/max/step it accepts. sortingType
  # says which way the first click on the header sorts.
  Column("Score", "score",
         editor = list(type = "number", options = list(min = 0, max = 100, step = 1)),
         sortable = TRUE, sortingType = "desc", filter = "number",
         align = "right", width = 90),
  Column("Salary", "salary",
         editor = "number", align = "right", width = 110,
         formatter = js("(p) => p.value == null || p.value === '' ? '' : '$' + Number(p.value).toLocaleString()")),

  # Radio for a two-way choice, checkbox for a multi-way one. Both write back
  # the `value` side of their listItems; checkbox joins them with commas.
  Column("Active", "active",
         editor = list(type = "radio", options = list(listItems = active_items)),
         align = "center", width = 80,
         formatter = js("(p) => p.value === 'yes' ? '✔' : '·'")),
  Column("Skills", "skills",
         editor = list(type = "checkbox", options = list(listItems = skill_items)),
         width = 130,
         formatter = js("(p) => String(p.value || '').split(',').filter(Boolean).map((s) => s.toUpperCase()).join(' · ')")),

  # datePicker needs the date-picker assets, which gridOutput() loads by
  # default; see the `datePicker` argument of grid_source().
  Column("Started", "started",
         editor = list(type = "datePicker", options = list(format = "yyyy-MM-dd")),
         filter = "date", align = "center", width = 110),

  # A password editor, masked in display as well as in the editor.
  Column("Secret", "secret",
         editor = "password", width = 100,
         formatter = js("() => '••••••'")),

  # `...` reaches any column option Column() has no argument for.
  Column("Notes", "notes",
         editor = "text", resizable = TRUE, width = 180,
         whiteSpace = "normal"),

  # Carried for the server's benefit and never shown. `.opts` is the same
  # escape hatch as `...`, for options assembled programmatically.
  Column("ID", "id", .opts = list(hidden = TRUE))
)

# The grid-level options, as they read in the TOAST UI Grid docs.
grid_options <- function() list(
  bodyHeight        = 280,          # overridden below, to show the precedence
  rowHeight         = 34,
  minRowHeight      = 28,
  heightResizable   = TRUE,
  showDummyRows     = TRUE,
  scrollX           = TRUE,
  scrollY           = TRUE,
  useClientSort     = TRUE,
  editingEvent      = "click",      # a single click opens the editor
  tabMode           = "moveAndEdit",
  selectionUnit     = "row",
  copyOptions       = list(useFormattedValue = TRUE),

  # A checkbox row header is what makes check/uncheck/checkAll reachable at
  # all — without it those events have nothing to fire on.
  rowHeaders = list("rowNum", "checkbox"),

  # frozenCount counts data columns from the left. It has to line up with the
  # first complex group: a frozen border through the middle of a group splits
  # a header that is meant to span.
  columnOptions = list(resizable = TRUE, minWidth = 90,
                       frozenCount = 2, frozenBorderWidth = 2),

  header = list(
    height = 56,
    complexColumns = list(
      list(header = "Person",      name = "person",
           childNames = list("name", "role")),
      list(header = "Performance", name = "performance",
           childNames = list("score", "salary"))
    )
  ),

  # Client-side paging: the browser already holds every row, so moving pages
  # is not a server round trip — but it still reports itself.
  pageOptions = list(useClient = TRUE, perPage = 5),

  # A summary row, with a JS template per column. js() is needed here for the
  # same reason it is on a formatter: it has to run in the browser.
  summary = list(
    height = 40,
    position = "bottom",
    columnContent = list(
      score  = list(template = js("(v) => 'avg ' + (v.cnt ? (v.sum / v.cnt).toFixed(1) : '-')")),
      salary = list(template = js("(v) => 'total $' + Number(v.sum).toLocaleString()"))
    )
  )
)

# Everything the grid fires that is worth watching, on top of the CRUD events
# the mode already implies. mouseover/mouseout are deliberately absent: they
# fire on every pixel of travel and would drown the log.
grid_events <- c(
  "click", "dblclick", "mousedown",
  "focusChange", "selection", "columnResize",
  "check", "uncheck", "checkAll", "uncheckAll",
  "editingStart", "beforeChange",
  "sort", "filter", "scrollEnd",
  "beforePageMove", "afterPageMove"
)

# The pointer-level events, muted from the log by default. They still reach the
# server; this only keeps the display readable.
grid_noisy <- c("click", "dblclick", "mousedown", "focusChange", "selection",
                "columnResize", "scrollEnd", "editingStart", "beforeChange")

new_person <- function() {
  data.frame(
    id = "", name = "New Person", role = "TBD", team = "core",
    score = 0, salary = 0, active = "no",
    started = format(Sys.Date()), skills = "", secret = "", notes = "",
    stringsAsFactors = FALSE
  )
}

# A forwarded row arrives as a named list of cell values, with the grid's own
# rowKey alongside them. Squash it to one line for the log.
describe_row <- function(row) {
  if (is.null(row)) return("")
  row <- row[setdiff(names(row), "rowKey")]
  paste(vapply(row, function(v) {
    if (is.null(v) || length(v) == 0) "NA" else format(v)
  }, character(1)), collapse = ", ")
}

# Event fields are whatever the browser sent, so every read has to survive a
# missing one.
fmt <- function(x, empty = "-") {
  if (is.null(x) || length(x) == 0) return(empty)
  paste(format(unlist(x)), collapse = ",")
}

describe_sort <- function(state) {
  cols <- state$columns
  if (length(cols) == 0) return("cleared")
  paste(vapply(cols, function(col) {
    sprintf("%s %s", fmt(col$columnName), if (isTRUE(col$ascending)) "asc" else "desc")
  }, character(1)), collapse = ", ")
}

describe_filter <- function(state) {
  if (length(state) == 0) return("cleared")
  paste(vapply(state, function(f) fmt(f$columnName), character(1)), collapse = ", ")
}

# One line per event, whatever it was. `action` is the only field every event
# has, so it is both the label and the switch.
describe_event <- function(ev) {
  cell <- function() sprintf("key=%s %s", fmt(ev$rowKey), fmt(ev$columnName))

  detail <- switch(
    ev$action,
    # toasteR's own three: the grid fires nothing when a row comes or goes.
    addRow    = sprintf("key=%s at %s  [%s]  by %s", fmt(ev$rowKey), fmt(ev$index),
                        describe_row(ev$row), fmt(ev$origin)),
    removeRow = sprintf("key=%s at %s  [%s]  by %s", fmt(ev$rowKey), fmt(ev$index),
                        describe_row(ev$row), fmt(ev$origin)),
    resetData = sprintf("%s rows  by %s", fmt(ev$rowCount), fmt(ev$origin)),

    editingStart  = cell(),
    editingFinish = sprintf("key=%s  %s = %s", fmt(ev$rowKey), fmt(ev$columnName),
                            fmt(ev$value)),
    beforeChange  = sprintf("%s cell(s) about to change", length(ev$changes)),
    # `origin` here is TOAST UI Grid's own field, and a different question: not
    # who asked, but how the cells changed ("cell", "paste" or "delete").
    afterChange   = sprintf("%s cell(s), origin %s", length(ev$changes), fmt(ev$origin)),

    click = , dblclick = , mousedown = sprintf("%s  %s", fmt(ev$targetType), cell()),
    focusChange = cell(),
    selection   = sprintf("range %s", fmt(ev$range)),

    check = , uncheck = sprintf("key=%s", fmt(ev$rowKey)),
    checkAll = , uncheckAll = "(the grid names no rows here)",

    columnResize   = sprintf("%s -> %spx", fmt(ev$columnName), fmt(ev$width)),
    sort           = describe_sort(ev$sortState),
    filter         = describe_filter(ev$filterState),
    scrollEnd      = "reached the end of the data",
    beforePageMove = , afterPageMove = sprintf("page %s", fmt(ev$page)),
    ""
  )

  sprintf("%-14s %s", ev$action, detail)
}

grid_tab <- tabPanel(
  "Grid",
  sidebarLayout(
    sidebarPanel(
      width = 3,

      tags$h5("Server → grid"),
      actionButton("add",         "Add row",             class = "btn-primary", width = "100%"),
      br(), br(),
      actionButton("insert_top",  "Insert at top (at = 0)", width = "100%"),
      br(), br(),
      actionButton("remove",      "Remove last touched row", width = "100%"),
      br(), br(),
      actionButton("remove_checked", "Remove checked rows", width = "100%"),
      br(), br(),
      actionButton("setval",      "Stamp notes on last row", width = "100%"),
      br(), br(),
      actionButton("reset",       "Reset data",          width = "100%"),
      br(), br(),
      actionButton("get",         "Fetch data into R",   width = "100%"),
      helpText(
        "Right-click any row to insert or delete one. The buttons do the same",
        "from the server; the ones naming a row use rowKeys learned from",
        "events — the last one touched, or the ones ticked in the checkbox",
        "column."
      ),
      helpText(
        "Either way the change reports itself. TOAST UI Grid fires nothing at",
        "all when a row is added or removed, so", tags$code("gridMode()"),
        "has toasteR synthesize the event as it makes the change — which is",
        "what puts every arm of the CRUD cycle in the log."
      ),

      tags$hr(),
      tags$h5("Re-render"),
      radioButtons("grid_theme", "Theme",
                   choices = c("default", "striped", "clean"),
                   selected = "striped", inline = TRUE),
      radioButtons("grid_preset", "gridMode() preset",
                   choices = c("crud", "edit", "readonly"),
                   selected = "crud", inline = TRUE),
      checkboxInput("grid_menu", "Right-click row menu", value = TRUE),
      helpText(
        "Changing any of these rebuilds the grid from R's copy of the data, so",
        "fetch first if you want to keep what you typed. Note that",
        tags$code("readonly"), "stops forwarding the CRUD events but not the",
        "ones asked for by name —", tags$code("events"), "adds to the mode",
        "rather than replacing it."
      ),

      tags$hr(),
      checkboxInput("grid_mute", "Mute pointer events in the log", value = TRUE)
    ),
    mainPanel(
      width = 9,
      # Both extras spelled out: the datePicker editor and pageOptions below
      # each need a script that is an external of the Grid bundle, not part of
      # it. They are the defaults; naming them is the point.
      gridOutput("grid", height = "560px", datePicker = TRUE, pagination = TRUE),
      tags$h4("Every event, as it arrives (input$grid)"),
      verbatimTextOutput("log"),
      tags$h4("Last event in full"),
      verbatimTextOutput("evt"),
      tags$h4("R's copy of the data"),
      tableOutput("grid_table")
    )
  )
)


# --- Calendar tab ------------------------------------------------------------

# Anchor the sample events on the current week so the demo always opens on
# something to look at.
initial_events <- function() {
  day <- function(offset, hour) {
    as.POSIXct(paste0(Sys.Date() + offset, " ", sprintf("%02d:00:00", hour)))
  }

  data.frame(
    id         = c("1", "2", "3"),
    calendarId = c("work", "work", "personal"),
    title      = c("Kickoff", "Design review", "Dentist"),
    start      = c(day(0, 9),  day(1, 13), day(2, 15)),
    end        = c(day(0, 10), day(1, 14), day(2, 16)),
    location   = c("Room A", "Room B", ""),
    body       = c("", "Bring the mockups", ""),
    stringsAsFactors = FALSE
  )
}

calendar_tab <- tabPanel(
  "Calendar",
  sidebarLayout(
    sidebarPanel(
      width = 3,
      radioButtons("view", "View", choices = c("month", "week", "day"),
                   selected = "week", inline = TRUE),
      div(
        actionButton("cal_prev",  "<",     width = "30%"),
        actionButton("cal_today", "Today", width = "36%"),
        actionButton("cal_next",  ">",     width = "30%")
      ),
      helpText(
        "Drag across empty space to create an event: a form opens, prefilled",
        "with the range you dragged. Click an event to edit or delete it.",
        "Drag or resize an event to move it — the gesture is the edit, so no",
        "form appears."
      ),
      helpText(
        "calendarMode(\"crud\") turns those gestures on; calendarForm() turns",
        "them into modals. Neither writes to the data.frame below — every",
        "change arrives as a handler call, and this app decides what to do",
        "with it."
      ),
      helpText(
        "Times are shown and read in", tags$code(Sys.timezone()),
        "— the server's zone — so the grid and the form agree. The form's",
        "own timezone picker overrides it per event."
      ),
      tags$h5("Events held in R"),
      tableOutput("cal_table")
    ),
    mainPanel(
      width = 9,
      calendarOutput("cal", height = "520px"),
      tags$h4("Last calendar event (input$cal)"),
      verbatimTextOutput("cal_evt"),
      tags$h4("Visible range (input$cal_range)"),
      verbatimTextOutput("cal_range_out")
    )
  )
)


ui <- fluidPage(
  navbarPage(
    "toasteR",
    grid_tab,
    calendar_tab
  )
)


server <- function(input, output, session) {

  # --- Grid ------------------------------------------------------------------

  rv <- reactiveValues(data = initial_data(), last_key = NULL,
                       checked = NULL, log = character())

  # Rendered from a snapshot, so a proxy call or a gesture never tears the grid
  # down underneath the user. The one thing that does rebuild it is a change to
  # the theme or the mode, which are constructor-level settings: they are read
  # here, not reactively, so the render has to be re-assigned to pick them up.
  observeEvent(list(input$grid_theme, input$grid_preset, input$grid_menu), {
    theme  <- input$grid_theme  %||% "striped"
    preset <- input$grid_preset %||% "crud"
    menu   <- input$grid_menu   %||% TRUE

    output$grid <- renderGrid(
      isolate(rv$data),
      # With explicit columns, `editable` and `autoColumns` have nothing left
      # to do: a column is editable exactly when it has an editor.
      columns = grid_columns(),
      options = grid_options(),
      # Added to whatever the mode already forwards, never chosen between.
      events  = grid_events,
      theme   = theme,
      mode    = gridMode(
        preset,
        menu = menu,
        labels = c(append = "Add a person", delete = "Remove this person")
      ),
      # `.opts` and `...` are the escape hatches on top of `options`, in that
      # order: ... > .opts > options. This bodyHeight is the one that wins.
      .opts      = list(rowHeight = 34),
      bodyHeight = 360
    )
  })

  # One line per event, whoever caused it, whatever it was. The whole surface
  # arrives on a single input, told apart by `action`.
  observeEvent(input$grid, {
    ev <- input$grid

    # Any event that names a row gives the row-targeting buttons something to
    # aim at — including an insert, whose key the server could not otherwise
    # guess.
    if (!is.null(ev$rowKey)) rv$last_key <- ev$rowKey

    # The checkbox row header is the only route by which the server learns
    # which rows a user picked. Grid names no rows on checkAll/uncheckAll, so
    # the set is built from the individual events and dropped wholesale on the
    # sweeping ones rather than guessed at.
    if (ev$action == "check")   rv$checked <- union(rv$checked, ev$rowKey)
    if (ev$action == "uncheck") rv$checked <- setdiff(rv$checked, ev$rowKey)
    if (ev$action %in% c("checkAll", "uncheckAll")) rv$checked <- NULL

    # Muted for display only — the reads above already happened.
    if (isTRUE(input$grid_mute %||% TRUE) && ev$action %in% grid_noisy) return()

    rv$log <- c(describe_event(ev), head(rv$log, 40L))
  })

  output$log <- renderText(paste(rv$log, collapse = "\n"))
  output$evt <- renderPrint(str(input$grid))
  output$grid_table <- renderTable(rv$data)

  observeEvent(input$add, {
    gridAddRow("grid", new_person())
  })

  # `at` is a 0-based position; 0 prepends.
  observeEvent(input$insert_top, {
    gridAddRow("grid", new_person(), at = 0)
  })

  observeEvent(input$remove, {
    if (!is.null(rv$last_key)) gridRemoveRow("grid", rv$last_key)
  })

  # One call, several keys: each removal comes back as its own removeRow event.
  observeEvent(input$remove_checked, {
    if (length(rv$checked) > 0) gridRemoveRow("grid", rv$checked)
  })

  # setValue is the odd one out: TOAST UI Grid fires its own afterChange for a
  # programmatic edit, so toasteR adds nothing and the change is reported once.
  observeEvent(input$setval, {
    if (!is.null(rv$last_key)) {
      gridSetValue("grid", rv$last_key, "notes",
                   format(Sys.time(), "touched %H:%M:%S"))
    }
  })

  observeEvent(input$reset, {
    gridResetData("grid", initial_data())
  })

  observeEvent(input$get, {
    gridGetData("grid")
  })

  # The answer lands on a separate input, `<id>_data`, so it cannot be confused
  # with an event. Folding it back into R's copy is what lets a re-render pick
  # up where the browser left off.
  observeEvent(input$grid_data, {
    rows <- input$grid_data
    if (length(rows) == 0) return()

    # getData() hands back the grid's own bookkeeping alongside the columns.
    internal <- c("rowKey", "sortKey", "uniqueKey", "rowSpanMap",
                  "_attributes", "_relationListItemMap", "_disabledPriority")

    rv$data <- do.call(rbind, lapply(rows, function(row) {
      row <- row[setdiff(names(row), internal)]
      blank <- vapply(row, function(v) is.null(v) || length(v) == 0, logical(1))
      row[blank] <- NA
      as.data.frame(row, stringsAsFactors = FALSE)
    }))
  })

  # --- Calendar --------------------------------------------------------------

  cal <- reactiveValues(events = initial_events(), next_id = 4L)

  # Which group a new event lands in, offered in the form as an ordinary
  # selectInput — the point being that any Shiny input can be a form field.
  calendar_choices <- c(Work = "work", Personal = "personal")

  # Rendered once, from an isolated snapshot: every later change is pushed with
  # a proxy call, so the user's current date and view survive.
  output$cal <- renderCalendar(
    isolate(cal$events),
    calendars = c(
      Calendar("work",     "Work",     backgroundColor = "#00a9ff"),
      Calendar("personal", "Personal", backgroundColor = "#03bd9e")
    ),
    view = "week",
    # Every editing gesture live, and TOAST UI's own popups off so the modals
    # below are the only dialogs on screen.
    mode = calendarMode("crud")
  )

  # The four behaviours, wired in one call. Nothing here touches cal$events on
  # its own: each handler is told what the user asked for and does the writing.
  calendarForm(
    "cal",
    fields = c(
      calendarFields(),
      calendarField("calendarId", "Calendar",
        ui = selectInput, choices = calendar_choices, value_arg = "selected"
      ),
      calendarField("location")
    ),

    on_create = function(values) {
      row <- data.frame(
        id         = as.character(cal$next_id),
        calendarId = values$calendarId %||% "work",
        title      = values$title,
        start      = values$start,
        # An end left blank means an hour, which is what a dragged range
        # would have given anyway.
        end        = values$end %||% (values$start + 3600),
        location   = values$location %||% "",
        body       = values$body %||% "",
        stringsAsFactors = FALSE
      )
      cal$events <- rbind(cal$events, row)
      cal$next_id <- cal$next_id + 1L
      calendarAddEvent("cal", row)
    },

    on_update = function(values, event) {
      i <- match(event$id, cal$events$id)
      if (is.na(i)) return(invisible(NULL))

      cal$events$title[i]      <- values$title
      cal$events$start[i]      <- values$start
      cal$events$end[i]        <- values$end %||% cal$events$end[i]
      cal$events$calendarId[i] <- values$calendarId %||% cal$events$calendarId[i]
      cal$events$location[i]   <- values$location %||% ""
      cal$events$body[i]       <- values$body %||% ""

      # Redrawing the whole set is the simplest way to let an event change the
      # group it belongs to, and it keeps the current date and view.
      calendarSetEvents("cal", cal$events)
    },

    on_delete = function(event) {
      i <- match(event$id, cal$events$id)
      if (is.na(i)) return(invisible(NULL))

      cal$events <- cal$events[-i, , drop = FALSE]
      calendarDeleteEvent("cal", event$id, event$calendarId)
    },

    # A drag or resize is applied on screen for us; this only has to keep the
    # data.frame in step. Returning FALSE here would reject the move instead.
    on_move = function(changes, event) {
      i <- match(event$id, cal$events$id)
      if (is.na(i)) return(FALSE)

      if (!is.null(changes$start)) cal$events$start[i] <- changes$start
      if (!is.null(changes$end))   cal$events$end[i]   <- changes$end
      TRUE
    }
  )

  observeEvent(input$view, calendarSetView("cal", input$view))
  observeEvent(input$cal_prev,  calendarNavigate("cal", "prev"))
  observeEvent(input$cal_next,  calendarNavigate("cal", "next"))
  observeEvent(input$cal_today, calendarNavigate("cal", "today"))

  output$cal_table <- renderTable({
    df <- cal$events
    df$start <- format(df$start, "%m-%d %H:%M")
    df$end   <- format(df$end,   "%m-%d %H:%M")
    df[, c("id", "title", "start", "end")]
  })

  output$cal_evt <- renderPrint(str(input$cal))
  output$cal_range_out <- renderPrint(str(input$cal_range))
}

shinyApp(ui, server)
