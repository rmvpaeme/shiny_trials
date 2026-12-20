# The General Statistics tab: trials per year of first registration, the
# completion rate by sponsor type and by authorization cohort, participants
# per trial and trial duration by register.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
#
# general_stats_ui(id)               the tab's content, inside tabItem(tabName = "analytics_general_stats")
# general_stats_server(id, filt, th)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$plot_general_trials_year, plot_completion_cohort,
# plot_completion_sponsor, plot_trial_duration and plot_participants_hist.
general_stats_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      dash_box("Number of Trials by Year",
        intro = "Filtered trials by year of first registration: the earliest EudraCT entry over all country records, or the first CTIS submission for trials that started in CTIS. Trials transitioned to CTIS keep their EudraCT first-entry year.",
        plot_out(ns("plot_general_trials_year")))),
    fluidRow(class = "box-row-equal",
      dash_box("Completion Rate by Sponsor Type", width = 6,
        intro = "% completed per authorization year, split by Industry, Non-commercial and Unknown sponsor type.",
        plot_out(ns("plot_completion_sponsor"), 360)),
      dash_box("Completion Rate by Authorization Cohort", width = 6,
        intro = "% of trials authorized in each year that have completed. More recent cohorts naturally show lower rates.",
        plot_out(ns("plot_completion_cohort"), 360))),
    fluidRow(class = "box-row-equal",
      dash_box("Participants per Trial", width = 6,
        intro = "Planned/enrolled participant counts from EUCTR and CTIS. The axis uses linear participant labels on a log-spaced scale because trial sizes are highly skewed.",
        plot_out(ns("plot_participants_hist"), 360)),
      dash_box("Trial Duration by Register", width = 6,
        intro = "Completed trials with both start and end-date information. Duration is measured from recruitment start to the recorded or estimated trial end date.",
        plot_out(ns("plot_trial_duration"), 360)))
  )
}

general_stats_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc                <- th$tc
    provisional_shape <- th$provisional_shape
    provisional_note  <- th$provisional_note
    plt_layout        <- th$plt_layout
    register_cols     <- th$register_cols

    output$plot_general_trials_year <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(analysis_year)) %>%
        count(analysis_year, name = "n") %>%
        arrange(analysis_year)
      if (nrow(df) == 0) return(empty_plotly("No year data for the current filters."))
      plot_ly(df, x = ~analysis_year, y = ~n, type = "bar",
              marker = list(color = tc()$frost3),
              hovertemplate = "<b>%{x}</b><br>%{y} trials<extra></extra>") %>%
        plt_layout(
          xaxis = list(title = "Year of first registration", dtick = 2, tickformat = "d"),
          yaxis = list(title = "Number of trials", rangemode = "tozero"),
          showlegend = FALSE,
          shapes = list(provisional_shape()), annotations = list(provisional_note()))
    })

    # ── Completion rate by authorization cohort ───────────────────────────────
    output$plot_completion_cohort <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(decision_date), !is.na(status)) %>%
        mutate(auth_year = year(decision_date),
               register = coalesce(analysis_register, register)) %>%
        filter(auth_year >= 2004, auth_year < year(Sys.Date())) %>%
        group_by(auth_year, register) %>%
        summarise(n_total = n(),
                  n_completed = sum(status == "Completed", na.rm = TRUE),
                  .groups = "drop") %>%
        filter(n_total >= 5) %>%
        mutate(pct_completed = round(n_completed / n_total * 100, 1))
      if (nrow(df) == 0) return(empty_plotly())
      plot_ly(df, x = ~auth_year, y = ~pct_completed,
              color = ~register, colors = register_cols(),
              type = "scatter", mode = "lines+markers",
              line = list(width = 2), marker = list(size = 7),
              text = ~paste0(register, " ", auth_year, "<br>",
                             n_completed, "/", n_total, " completed (", pct_completed, "%)"),
              hoverinfo = "text") %>%
        plt_layout(
          xaxis = list(title = "Authorization year", dtick = 1, tickformat = "d"),
          yaxis = list(title = "% completed", range = c(0, 105)))
    })

    output$plot_completion_sponsor <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(decision_date), !is.na(status)) %>%
        mutate(auth_year = year(decision_date),
               sponsor_type = factor(sponsor_type_group(sponsor_type), levels = SPONSOR_TYPE_GROUPS)) %>%
        filter(auth_year >= 2004, auth_year < year(Sys.Date())) %>%
        group_by(auth_year, sponsor_type) %>%
        summarise(n_total = n(),
                  n_completed = sum(status == "Completed", na.rm = TRUE),
                  .groups = "drop") %>%
        filter(n_total >= 5) %>%
        mutate(pct_completed = round(n_completed / n_total * 100, 1))
      if (nrow(df) == 0) return(empty_plotly())
      pal <- sponsor_group_cols(tc())
      plot_ly(df, x = ~auth_year, y = ~pct_completed,
              color = ~sponsor_type, colors = pal,
              type = "scatter", mode = "lines+markers",
              line = list(width = 2), marker = list(size = 7),
              text = ~paste0(sponsor_type, " ", auth_year, "<br>",
                             n_completed, "/", n_total, " completed (", pct_completed, "%)"),
              hoverinfo = "text") %>%
        plt_layout(
          xaxis = list(title = "Authorization year", dtick = 1, tickformat = "d"),
          yaxis = list(title = "% completed", range = c(0, 105)))
    })

    output$plot_trial_duration <- renderPlotly({
      df <- filt() %>%
        filter(status == "Completed",
               !is.na(trial_duration_days), is.finite(trial_duration_days),
               trial_duration_days >= 0, trial_duration_days < 3650) %>%
        mutate(
          duration_months = trial_duration_days / 30.4375,
          register = coalesce(analysis_register, register)
        )
      if (nrow(df) == 0) return(empty_plotly("No duration data for the current filters.", "Completed trials need both start and end-date information."))
      df <- bind_rows(df, mutate(df, register = "All")) %>%
        mutate(register = factor(register, levels = c("EUCTR", "CTIS", "All")))
      t <- tc()
      pal <- c(register_cols(), All = t$purple)
      plot_ly(df, x = ~register, y = ~duration_months,
              color = ~register, colors = pal,
              type = "box", boxpoints = "outliers",
              customdata = ~paste0(CT_number, "<br>", status_raw),
              hovertemplate = "%{customdata}<br>%{y:.1f} months<extra>%{x}</extra>") %>%
        plt_layout(
          xaxis = list(title = "Register"),
          yaxis = list(title = "Trial duration (months)"),
          showlegend = FALSE)
    })

    output$plot_participants_hist <- renderPlotly({
      bin_width <- 0.1
      df <- filt() %>%
        filter(!is.na(participants_planned), is.finite(participants_planned), participants_planned > 0) %>%
        mutate(
          participants_log10 = log10(participants_planned),
          register = coalesce(analysis_register, register),
          bin_start = floor(participants_log10 / bin_width) * bin_width,
          bin_end = bin_start + bin_width,
          bin_mid = bin_start + bin_width / 2
        ) %>%
        count(register, bin_start, bin_end, bin_mid, name = "n") %>%
        mutate(
          bin_low = pmax(1, floor(10^bin_start)),
          bin_high = ceiling(10^bin_end),
          bin_label = paste0(
            format(bin_low, big.mark = ",", scientific = FALSE),
            "-",
            format(bin_high, big.mark = ",", scientific = FALSE),
            " participants"
          )
        )
      if (nrow(df) == 0) return(empty_plotly("No participant counts for the current filters.", "Participant counts are available only where the source registry reports them."))
      tick_vals <- c(10, 100, 1000, 10000, 100000)
      plot_ly(df, x = ~bin_mid, y = ~n,
              color = ~register, colors = register_cols(),
              type = "bar", width = bin_width,
              customdata = ~bin_label,
              hovertemplate = "<b>%{customdata}</b><br>%{y} trials<extra>%{fullData.name}</extra>") %>%
        plt_layout(
          barmode = "stack",
          bargap = 0.05,
          margin = list(l = 70, r = 20, t = 10, b = 80),
          xaxis = list(
            title = "Participants per trial",
            tickmode = "array",
            tickvals = log10(tick_vals),
            ticktext = format(tick_vals, big.mark = ",", scientific = FALSE)
          ),
          yaxis = list(title = "Number of trials"))
    })
  })
}
