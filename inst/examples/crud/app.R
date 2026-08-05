# toasteR CRUD demo -----------------------------------------------------------
#
# Run with:
#   shiny::runApp(system.file("examples/crud", package = "toasteR"))
# or, during development:
#   devtools::load_all(); shiny::runApp("inst/examples/crud")

library(shiny)
library(toasteR)

initial_data <- function() {
  data.frame(
    name  = c("Ada", "Alan", "Grace", "Edsger"),
    role  = c("Analyst", "Engineer", "Admiral", "Scientist"),
    score = c(91, 88, 99, 95),
    stringsAsFactors = FALSE
  )
}

ui <- fluidPage(
  titlePanel("toasteR — TOAST UI Grid CRUD demo"),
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

server <- function(input, output, session) {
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
}

shinyApp(ui, server)
