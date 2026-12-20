# The Trial Phases tab: trial phase by register, by status and by sponsor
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
    fluidRow(class = "box-row-equal",
      dash_box("Trial Phase by Register", width = 6,
        plot_out(ns("plot_phase"), 360)),
      dash_box("Trial Phase by Status", width = 6,
        plot_out(ns("plot_phase_status"), 360))),
    fluidRow(
      dash_box("Trial Phase by Sponsor Type",
        plot_out(ns("plot_phase_sponsor")))),
    fluidRow(column(12, section_header("chart-area", "Phase Completion"))),
    fluidRow(
      dash_box("Completion Rate by Phase",
        intro = "% of trials in each phase that have completed, under the current filters.",
        plot_out(ns("plot_completion_phase"))))
  )
}

phase_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc               <- th$tc
    plt_layout       <- th$plt_layout
    register_cols    <- th$register_cols
    plot_status_cols <- th$plot_status_cols
    plot_phase_cols  <- th$plot_phase_cols

    output$plot_phase <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(phase) & nzchar(str_trim(phase))) %>%
        separate_rows(phase, sep = " / ") %>%
        mutate(phase = str_trim(phase)) %>%
        filter(nzchar(phase)) %>%
        count(phase, register) %>%
        mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
      if (nrow(df) == 0) return(empty_plotly("No phase data for the current filters."))
      plot_ly(df, x = ~phase, y = ~n, color = ~register, colors = register_cols(), type = "bar",
              hovertemplate = "<b>%{x}</b><br>%{y} trials<extra>%{fullData.name}</extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = "Trial phase"),
                   yaxis = list(title = "Number of trials"))
    })

    output$plot_phase_status <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(phase) & nzchar(str_trim(phase)), !is.na(status)) %>%
        separate_rows(phase, sep = " / ") %>%
        mutate(phase = str_trim(phase)) %>%
        filter(nzchar(phase)) %>%
        count(phase, status) %>%
        mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
      if (nrow(df) == 0) return(empty_plotly("No phase data for the current filters."))
      pal <- plot_status_cols(df$status)
      plot_ly(df, x = ~phase, y = ~n, color = ~status, colors = pal, type = "bar",
              hovertemplate = "<b>%{x}</b><br>%{y} trials<extra>%{fullData.name}</extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = "Trial phase"),
                   yaxis = list(title = "Number of trials"))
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
      if (nrow(df) == 0) return(empty_plotly("No phase data for the current filters."))
      pal <- sponsor_group_cols(tc())
      plot_ly(df, x = ~phase, y = ~n, color = ~sponsor_type, colors = pal, type = "bar",
              hovertemplate = "<b>%{x}</b><br>%{y} trials<extra>%{fullData.name}</extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = "Trial phase"),
                   yaxis = list(title = "Number of trials"))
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
      if (nrow(df) == 0) return(empty_plotly("No phase data for the current filters."))
      # The phase colours every other phase chart uses, matched per bar so a
      # subset (only Phase III, say) keeps its own colour.
      pal <- unname(plot_phase_cols(df$phase)[as.character(df$phase)])
      plot_ly(df, x = ~phase, y = ~pct_completed,
              type = "bar",
              marker = list(color = pal),
              customdata = ~paste0(n_completed, " / ", n_total, " completed"),
              hovertemplate = "<b>%{x}</b><br>%{customdata}<br>%{y:.1f}%<extra></extra>") %>%
        plt_layout(
          xaxis = list(title = "Trial phase"),
          yaxis = list(title = "% completed", range = c(0, 105)))
    })
  })
}
