# The Therapeutic Areas tab: the top MedDRA organ classes and the top
# conditions / MedDRA terms of the filtered trials, each with its own Top N
# slider.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
#
# therapeutic_ui(id)               the tab's content, inside tabItem(tabName = "analytics_therapeutic")
# therapeutic_server(id, filt, th)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$plot_organ and output$plot_term; inputs top_n_organ, top_n_term.
therapeutic_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      box(title="Top MedDRA Organ Classes",status="primary",solidHeader=TRUE,width=12,
          sliderInput(ns("top_n_organ"),"Top N:",min=5,max=30,value=15),
          withSpinner(plotlyOutput(ns("plot_organ"),height="420px"),type=6))),
    fluidRow(
      box(title="Top Conditions / MedDRA Terms",status="info",solidHeader=TRUE,width=12,
          sliderInput(ns("top_n_term"),"Top N:",min=5,max=30,value=15),
          withSpinner(plotlyOutput(ns("plot_term"),height="420px"),type=6)))
  )
}

therapeutic_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc         <- th$tc
    plt_layout <- th$plt_layout

    output$plot_organ <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(MEDDRA_organ_class)) %>%
        separate_rows(MEDDRA_organ_class, sep = " / ") %>%
        mutate(MEDDRA_organ_class = str_trim(MEDDRA_organ_class)) %>%
        filter(MEDDRA_organ_class != "") %>%
        count(MEDDRA_organ_class, sort = TRUE) %>%
        head(input$top_n_organ)
      if (nrow(df) == 0) return(plotly_empty() %>%
        layout(title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
               annotations = list(text = "Adjust the sidebar filters to see data here.",
                                  showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
      plot_ly(df, y = ~reorder(MEDDRA_organ_class, n), x = ~n,
              type = "bar", orientation = "h",
              marker = list(color = tc()$frost2)) %>%
        plt_layout(margin = list(l = 220))
    })

    output$plot_term <- renderPlotly({
      df<-filt()%>%filter(!is.na(MEDDRA_term))%>%
        separate_rows(MEDDRA_term,sep=" / ")%>%
        mutate(MEDDRA_term=str_trim(MEDDRA_term))%>%
        filter(MEDDRA_term!="")%>%count(MEDDRA_term,sort=TRUE)%>%head(input$top_n_term)
      if(nrow(df)==0) return(plotly_empty()%>%layout(title=list(text="No data for current filters",font=list(size=14,color="#888")),annotations=list(text="Adjust the sidebar filters to see data here.",showarrow=FALSE,font=list(size=12,color="#aaa"))))
      plot_ly(df,y=~reorder(MEDDRA_term,n),x=~n,type="bar",orientation="h",
              marker=list(color=tc()$green))%>%plt_layout(margin=list(l=260))
    })
  })
}
