# The Phase Analytics tab: trial phase by register, by status and by sponsor
# type (Industry / Non-commercial / Unknown), and the completion rate per phase.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
#
# phase_ui(id)               the tab's content, inside tabItem(tabName = "phase")
# phase_server(id, filt, th)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$plot_phase, plot_phase_status, plot_phase_sponsor and
# plot_completion_phase.
phase_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      box(title="Trial Phase by Register",status="primary",solidHeader=TRUE,width=6,height=420,
          withSpinner(plotlyOutput(ns("plot_phase"),height="360px"),type=6)),
      box(title="Trial Phase by Status",status="info",solidHeader=TRUE,width=6,height=420,
          withSpinner(plotlyOutput(ns("plot_phase_status"),height="360px"),type=6))),
    fluidRow(
      box(title="Trial Phase by Sponsor Type",status="warning",solidHeader=TRUE,width=12,height=420,
          withSpinner(plotlyOutput(ns("plot_phase_sponsor"),height="360px"),type=6))),
    fluidRow(column(12, h4(icon("chart-area"), " Phase Completion", class="analytics-section-header"))),
    fluidRow(
      box(title="Completion Rate by Phase",status="primary",solidHeader=TRUE,width=12,height=460,
          p(em("% of trials in each phase that have completed, based on current filters."),
            style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
          withSpinner(plotlyOutput(ns("plot_completion_phase"),height="370px"),type=6)))
  )
}

phase_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc               <- th$tc
    plt_layout       <- th$plt_layout
    register_cols    <- th$register_cols
    plot_status_cols <- th$plot_status_cols

    output$plot_phase <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(phase) & nzchar(str_trim(phase))) %>%
        separate_rows(phase, sep = " / ") %>%
        mutate(phase = str_trim(phase)) %>%
        filter(nzchar(phase)) %>%
        count(phase, register) %>%
        mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
      if(nrow(df)==0) return(plotly_empty()%>%layout(title=list(text="No data for current filters",font=list(size=14,color="#888")),annotations=list(text="Adjust the sidebar filters to see data here.",showarrow=FALSE,font=list(size=12,color="#aaa"))))
      plot_ly(df, x = ~phase, y = ~n, color = ~register, colors = register_cols(), type = "bar",
              hovertemplate = "%{x}<br>%{y} trials<extra>%{fullData.name}</extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = "Trial Phase"),
                   yaxis = list(title = "Number of Trials"),
                   legend = list(orientation = "h", y = -0.2))
    })

    output$plot_phase_status <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(phase) & nzchar(str_trim(phase)), !is.na(status)) %>%
        separate_rows(phase, sep = " / ") %>%
        mutate(phase = str_trim(phase)) %>%
        filter(nzchar(phase)) %>%
        count(phase, status) %>%
        mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
      validate(need(nrow(df) > 0, "No phase data available."))
      pal <- plot_status_cols(df$status)
      plot_ly(df, x = ~phase, y = ~n, color = ~status, colors = pal, type = "bar",
              hovertemplate = "%{x}<br>%{y} trials<extra>%{fullData.name}</extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = "Trial Phase"),
                   yaxis = list(title = "Number of Trials"),
                   legend = list(orientation = "h", y = -0.2))
    })

    output$plot_phase_sponsor <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(phase) & nzchar(str_trim(phase))) %>%
        mutate(sponsor_type = factor(sponsor_type_group(sponsor_type), levels = SPONSOR_TYPE_GROUPS)) %>%
        separate_rows(phase, sep = " / ") %>%
        mutate(phase = str_trim(phase)) %>%
        filter(nzchar(phase)) %>%
        count(phase, sponsor_type) %>%
        mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
      validate(need(nrow(df) > 0, "No phase / sponsor type data available."))
      pal <- sponsor_group_cols(tc())
      plot_ly(df, x = ~phase, y = ~n, color = ~sponsor_type, colors = pal, type = "bar",
              customdata = ~as.character(sponsor_type),
              hovertemplate = "%{customdata}: %{y} trials<extra></extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = "Trial Phase"),
                   yaxis = list(title = "Number of Trials"),
                   legend = list(orientation = "h", y = -0.2))
    })

    output$plot_completion_phase <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(status), !is.na(phase), nzchar(str_trim(phase))) %>%
        separate_rows(phase, sep = " / ") %>%
        mutate(phase = str_trim(phase)) %>%
        filter(phase %in% c("Phase I","Phase II","Phase III","Phase IV")) %>%
        group_by(phase) %>%
        summarise(n_total = n(),
                  n_completed = sum(status == "Completed", na.rm = TRUE),
                  .groups = "drop") %>%
        mutate(pct_completed = round(n_completed / n_total * 100, 1),
               phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
      if (nrow(df) == 0) return(plotly_empty() %>% layout(
        title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
        annotations = list(text = "Adjust the sidebar filters to see data here.",
                           showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
      t <- tc()
      pal <- colorRampPalette(c(t$frost1, t$frost3, t$orange, t$yellow))(nrow(df))
      plot_ly(df, x = ~phase, y = ~pct_completed,
              type = "bar",
              marker = list(color = pal),
              customdata = ~paste0(n_completed, " / ", n_total, " completed"),
              hovertemplate = "%{x}<br>%{customdata}<br>%{y:.1f}%<extra></extra>") %>%
        plt_layout(
          xaxis = list(title = "Trial Phase"),
          yaxis = list(title = "% Completed", range = c(0, 105)))
    })
  })
}
