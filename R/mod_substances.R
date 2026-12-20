# The Active Substances tab: the top N substances by trial count, the
# evolution of the top 8 over time and the year each first appeared.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
# The req(rv$data) guard of active_substance_rows is dropped: filt() already
# requires the data (filters_server()), so it changes nothing.
#
# substances_ui(id)               the tab's content, inside tabItem(tabName = "analytics_substances")
# substances_server(id, filt, th)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$plot_top_substances(_ui), plot_substance_timeline and
# plot_substance_debut(_ui); input sub_top_n. The two charts with one bar or
# point per substance are as tall as that needs (bar_height()), so their
# plotlyOutputs are created in a renderUI.
substances_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      dash_box("Top Active Substances by Trial Count",
        sliderInput(ns("sub_top_n"), "Number shown", min = 5, max = 50, value = 20, step = 1),
        uiOutput(ns("plot_top_substances_ui")))),
    fluidRow(
      dash_box("Active Substance Evolution Over Time",
        intro = "The eight most frequent substances of the list above, by year of first registration.",
        plot_out(ns("plot_substance_timeline")))),
    fluidRow(
      dash_box("First Year Each Active Substance Appeared",
        intro = "The substances shown in the first chart (set by its \u201cNumber shown\u201d slider), by the first year a filtered trial used them.",
        uiOutput(ns("plot_substance_debut_ui"))))
  )
}

substances_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc            <- th$tc
    plt_layout    <- th$plt_layout
    register_cols <- th$register_cols

    active_substance_rows <- reactive({
      filt() %>%
        filter(!is.na(substance_label), nchar(trimws(substance_label)) > 0) %>%
        select(`_id`, register, year = analysis_year, age_group, substance_label) %>%
        separate_rows(substance_label, sep = " / ") %>%
        filter(nchar(trimws(substance_label)) > 0) %>%
        rename(active_substance = substance_label)
    })

    top_active_substances <- reactive({
      n <- max(5L, min(50L, as.integer(input$sub_top_n %||% 20L)))
      active_substance_rows() %>%
        count(active_substance, name = "total", sort = TRUE) %>%
        slice_head(n = n) %>%
        pull(active_substance)
    })

    output$plot_top_substances_ui  <- renderUI(plot_out(session$ns("plot_top_substances"),  bar_height(input$sub_top_n)))
    output$plot_substance_debut_ui <- renderUI(plot_out(session$ns("plot_substance_debut"), bar_height(input$sub_top_n)))

    output$plot_top_substances <- renderPlotly({
      topN <- top_active_substances()
      df <- active_substance_rows() %>%
        filter(active_substance %in% topN) %>%
        count(active_substance, register) %>%
        group_by(active_substance) %>%
        mutate(total = sum(n)) %>%
        ungroup() %>%
        mutate(active_substance = factor(active_substance, levels = rev(topN)))
      if (nrow(df) == 0) return(empty_plotly("No active substance data for the current filters."))
      plot_ly(df, x = ~n, y = ~active_substance, color = ~register,
              colors = register_cols(), type = "bar", orientation = "h",
              hovertemplate = "<b>%{y}</b><br>%{x} trials<extra>%{fullData.name}</extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = "Number of trials"),
                   yaxis = list(title = "", automargin = TRUE))
    })

    output$plot_substance_timeline <- renderPlotly({
      n <- min(8L, length(top_active_substances()))
      top_n <- head(top_active_substances(), n)
      df <- active_substance_rows() %>%
        filter(active_substance %in% top_n, !is.na(year)) %>%
        count(year, active_substance) %>%
        mutate(active_substance = factor(active_substance, levels = top_n))
      if (nrow(df) == 0) return(empty_plotly("No active substance timeline for the current filters."))
      pal <- colorRampPalette(c(tc()$frost1, tc()$green, tc()$purple, tc()$orange))(length(top_n))
      plot_ly(df, x = ~year, y = ~n, color = ~active_substance,
              colors = setNames(pal, top_n), type = "scatter", mode = "lines+markers",
              hovertemplate = "<b>%{x}</b><br>%{y} trials<extra>%{fullData.name}</extra>") %>%
        plt_layout(xaxis = list(title = "Year of first registration", dtick = 2, tickformat = "d"),
                   yaxis = list(title = "Number of trials"),
                   legend = list(y = -0.25))
    })

    output$plot_substance_debut <- renderPlotly({
      topN <- top_active_substances()
      df <- active_substance_rows() %>%
        filter(active_substance %in% topN, !is.na(year)) %>%
        group_by(active_substance) %>%
        summarise(debut = min(year, na.rm = TRUE),
                  total = n_distinct(`_id`),
                  .groups = "drop") %>%
        arrange(debut, desc(total)) %>%
        mutate(active_substance = factor(active_substance, levels = rev(active_substance)))
      if (nrow(df) == 0) return(empty_plotly("No first-year data for the current filters."))
      plot_ly(df, x = ~debut, y = ~active_substance, type = "scatter", mode = "markers",
              marker = list(color = tc()$frost1, size = 10, opacity = 0.85),
              customdata = ~total,
              hovertemplate = "<b>%{y}</b><br>First appeared: %{x}<br>%{customdata} trials<extra></extra>") %>%
        plt_layout(xaxis = list(title = "First year appeared", tickformat = "d"),
                   yaxis = list(title = "", automargin = TRUE))
    })
  })
}
