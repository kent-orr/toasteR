# toasteR demo ----------------------------------------------------------------
#
# Two tabs, one per widget: the TOAST UI Grid CRUD demo, and the TOAST UI
# Calendar demo.
#
# Run with:
#   shiny::runApp(system.file("examples/crud", package = "toasteR"))
# or, during development:
#   devtools::load_all(); shiny::runApp("inst/examples/crud")

library(shiny)
library(toasteR)


# --- Grid tab ----------------------------------------------------------------

initial_data <- function() {
  data.frame(
    name  = c("Ada", "Alan", "Grace", "Edsger"),
    role  = c("Analyst", "Engineer", "Admiral", "Scientist"),
    score = c(91, 88, 99, 95),
    stringsAsFactors = FALSE
  )
}

grid_tab <- tabPanel(
  "Grid",
  sidebarLayout(
    sidebarPanel(
      width = 3,
      actionButton("add",    "Add row",     class = "btn-primary", width = "100%"),
      br(), br(),
      actionButton("remove", "Remove last edited row", width = "100%"),
      br(), br(),
      actionButton("reset",  "Reset data",  width = "100%"),
      br(), br(),
      actionButton("get",    "Get data",    width = "100%"),
      helpText("Edit a cell to see the event below. Remove uses the rowKey",
               "from the most recent edit event.")
    ),
    mainPanel(
      width = 9,
      gridOutput("grid", height = "320px"),
      tags$h4("Last grid event (input$grid)"),
      verbatimTextOutput("evt"),
      tags$h4("Fetched data (input$grid_data)"),
      verbatimTextOutput("fetched")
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

`%||%` <- function(x, y) if (is.null(x)) y else x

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

  rv <- reactiveValues(data = initial_data(), last_key = NULL)

  output$grid <- renderGrid(
    rv$data,
    columns = c(
      Column("Name",  "name",  editor = "text"),
      Column("Role",  "role",  editor = "text"),
      Column("Score", "score", editor = "number", sortable = TRUE)
    )
  )

  # Track the rowKey of the most recent edit so "remove" has a target.
  observeEvent(input$grid, {
    if (!is.null(input$grid$rowKey)) rv$last_key <- input$grid$rowKey
  })

  output$evt <- renderPrint(str(input$grid))
  output$fetched <- renderPrint(str(input$grid_data))

  observeEvent(input$add, {
    gridAddRow("grid", data.frame(
      name = "New Person", role = "TBD", score = 0,
      stringsAsFactors = FALSE
    ))
  })

  observeEvent(input$remove, {
    if (!is.null(rv$last_key)) gridRemoveRow("grid", rv$last_key)
  })

  observeEvent(input$reset, {
    gridResetData("grid", initial_data())
  })

  observeEvent(input$get, {
    gridGetData("grid")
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
