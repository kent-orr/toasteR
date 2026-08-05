# toasteR CRUD demo -----------------------------------------------------------
#
# Run with:
#   shiny::runApp(system.file("examples/crud", package = "toasteR"))
# or, during development:
#   devtools::load_all(); shiny::runApp("inst/examples/crud")
#
# The point of this app is the answer to "which copy of my data is real": the
# one gridSync() hands back. The grid is rendered once from `initial_data()` and
# never re-rendered — re-rendering would destroy the widget along with the
# user's scroll position, sort order, and any edit in progress. Every change the
# browser makes is folded back into the server-side data.frame instead, so
# `current()` is always a real R data.frame with its original column types.

library(shiny)
library(toasteR)

initial_data <- function() {
  data.frame(
    id     = c("p1", "p2", "p3", "p4"),
    name   = c("Ada", "Alan", "Grace", "Edsger"),
    role   = factor(
      c("Analyst", "Engineer", "Admiral", "Scientist"),
      levels = c("Analyst", "Engineer", "Admiral", "Scientist")
    ),
    score  = c(91, 88, 99, 95),
    active = c(TRUE, TRUE, FALSE, TRUE),
    joined = as.Date(c("2021-03-01", "2019-11-15", "2018-06-30", "2022-01-10")),
    stringsAsFactors = FALSE
  )
}

ui <- fluidPage(
  titlePanel("toasteR — TOAST UI Grid CRUD demo"),
  sidebarLayout(
    sidebarPanel(
      width = 3,
      actionButton("add",    "Add row",       class = "btn-primary", width = "100%"),
      br(), br(),
      actionButton("remove", "Remove last edited row", width = "100%"),
      br(), br(),
      actionButton("reset",  "Reset data",    width = "100%"),
      br(), br(),
      actionButton("save",   "Validate & save", class = "btn-success", width = "100%"),
      helpText(
        "Edit any cell — including by pasting a block from a spreadsheet — and",
        "watch the server-side data.frame below keep up. Scores must be between",
        "0 and 100; anything else is flagged in the grid and blocks the save."
      )
    ),
    mainPanel(
      width = 9,
      gridOutput("grid", height = "320px"),
      tags$h4("Server-side data.frame (gridSync)"),
      verbatimTextOutput("synced"),
      tags$h4("Last grid event (input$grid)"),
      verbatimTextOutput("evt")
    )
  )
)

server <- function(input, output, session) {
  # `reset` is the one legitimate reason to replace the data wholesale, so the
  # source is a reactive: each new value resets both copies.
  source_data <- eventReactive(input$reset, initial_data(), ignoreNULL = FALSE)

  # The single source of truth. Every edit, paste, add and remove lands here.
  current <- gridSync("grid", source_data, key = "id")

  # Rendered once. Note it reads source_data(), not current() — rendering from
  # current() would tear the grid down on every keystroke.
  output$grid <- renderGrid(
    source_data(),
    key = "id",
    columns = c(
      Column("Name",   "name", editor = "text",
             validation = list(required = TRUE)),
      Column("Role",   "role", editor = list(
        type = "select",
        options = list(listItems = lapply(
          levels(initial_data()$role),
          function(l) list(text = l, value = l)
        ))
      )),
      Column("Score",  "score", editor = "number", sortable = TRUE,
             align = "right",
             validation = list(dataType = "number", min = 0, max = 100)),
      Column("Active", "active", editor = list(
        type = "select",
        options = list(listItems = list(
          list(text = "yes", value = TRUE),
          list(text = "no",  value = FALSE)
        ))
      )),
      Column("Joined", "joined", editor = "datePicker")
    )
  )

  # str() of a real data.frame: score stays numeric, active stays logical,
  # joined stays a Date, no matter how many cells have been edited.
  output$synced <- renderPrint(str(current()))
  output$evt <- renderPrint(str(input$grid))

  # Track the last edited row so "remove" has a target. The key is our own id,
  # not the grid's internal rowKey.
  last_key <- reactiveVal(NULL)
  observeEvent(input$grid, {
    if (!is.null(input$grid$key)) last_key(input$grid$key)
  })

  observeEvent(input$add, {
    df <- current()
    gridAddRow("grid", data.frame(
      id     = paste0("p", nrow(df) + 1L),
      name   = "New Person",
      role   = "Analyst",
      score  = 0,
      active = TRUE,
      joined = Sys.Date(),
      stringsAsFactors = FALSE
    ))
  })

  observeEvent(input$remove, {
    # Addressed by our own id, not the grid's internal rowKey.
    if (!is.null(last_key())) gridRemoveRow("grid", key = last_key())
  })

  observeEvent(input$save, gridValidate("grid"))

  observeEvent(input$grid_validation, {
    problems <- input$grid_validation
    if (length(problems) > 0) {
      showNotification(
        sprintf("%d row(s) have invalid cells — fix them first.", length(problems)),
        type = "error"
      )
      return()
    }
    # In a real app this is where current() would go to the database.
    showNotification(
      sprintf("Saved %d rows.", nrow(current())),
      type = "message"
    )
  })
}

shinyApp(ui, server)
