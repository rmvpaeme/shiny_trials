# The Therapeutic Areas tab: the top MedDRA organ classes and the top
# conditions / MedDRA terms of the filtered trials, each with its own
# "Number shown" slider. Each chart is as tall as its bars need (bar_height(),
# R/ui_helpers.R), so its plotlyOutput is created in a renderUI.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
#
# therapeutic_ui(id)               the tab's content, inside tabItem(tabName = "analytics_therapeutic")
# therapeutic_server(id, filt, th)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$plot_organ_ui, plot_organ, plot_term_ui and plot_term; inputs
# top_n_organ, top_n_term.
therapeutic_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      dash_box("Top MedDRA Organ Classes",
        sliderInput(ns("top_n_organ"), "Number shown", min = 5, max = 27, value = 15, step = 1),
        uiOutput(ns("plot_organ_ui")))),
    fluidRow(
      dash_box("Top Conditions / MedDRA Terms",
        sliderInput(ns("top_n_term"), "Number shown", min = 5, max = 50, value = 20, step = 1),
        uiOutput(ns("plot_term_ui"))))
  )
}

therapeutic_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc         <- th$tc
    plt_layout <- th$plt_layout

    output$plot_organ_ui <- renderUI(plot_out(session$ns("plot_organ"), bar_height(input$top_n_organ)))
    output$plot_term_ui  <- renderUI(plot_out(session$ns("plot_term"),  bar_height(input$top_n_term)))

    hbar <- function(df, label_col, colour) {
      df <- dplyr::rename(df, label = dplyr::all_of(label_col))
      plot_ly(df, y = ~reorder(label, n), x = ~n,
              type = "bar", orientation = "h", marker = list(color = colour),
              hovertemplate = "<b>%{y}</b><br>%{x} trials<extra></extra>") %>%
        plt_layout(xaxis = list(title = "Number of trials"),
                   yaxis = list(title = "", automargin = TRUE))
    }

    output$plot_organ <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(MEDDRA_organ_class)) %>%
        separate_rows(MEDDRA_organ_class, sep = " / ") %>%
        mutate(MEDDRA_organ_class = str_trim(MEDDRA_organ_class)) %>%
        filter(MEDDRA_organ_class != "") %>%
        count(MEDDRA_organ_class, sort = TRUE) %>%
        head(input$top_n_organ %||% 15L)
      if (nrow(df) == 0) return(empty_plotly("No organ class data for the current filters."))
      hbar(df, "MEDDRA_organ_class", tc()$frost2)
    })

    output$plot_term <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(MEDDRA_term)) %>%
        separate_rows(MEDDRA_term, sep = " / ") %>%
        mutate(MEDDRA_term = str_trim(MEDDRA_term)) %>%
        filter(MEDDRA_term != "") %>%
        count(MEDDRA_term, sort = TRUE) %>%
        head(input$top_n_term %||% 20L)
      if (nrow(df) == 0) return(empty_plotly("No condition data for the current filters."))
      hbar(df, "MEDDRA_term", tc()$green)
    })
  })
}
