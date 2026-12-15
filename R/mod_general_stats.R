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
      box(title="Number of Trials by Year",status="primary",solidHeader=TRUE,width=12,height=430,
          p(em("Filtered trials by year of first registration: the earliest EudraCT entry over all country records, or the first CTIS submission for trials that started in CTIS. Trials transitioned to CTIS keep their EudraCT first-entry year."),
            style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
          withSpinner(plotlyOutput(ns("plot_general_trials_year"),height="340px"),type=6))),
    fluidRow(class = "general-stat-split-row",
      box(title="Completion Rate by Sponsor Type",status="warning",solidHeader=TRUE,width=6,height=460,
          p(em("% completed per authorization year, split by Industry, Non-commercial and Unknown sponsor type."),
            style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
          withSpinner(plotlyOutput(ns("plot_completion_sponsor"),height="370px"),type=6)),
      box(title="Completion Rate by Authorization Cohort",status="info",solidHeader=TRUE,width=6,height=460,
          p(em("% of trials authorized in each year that have completed. More recent cohorts naturally show lower rates."),
            style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
          withSpinner(plotlyOutput(ns("plot_completion_cohort"),height="370px"),type=6))),
    fluidRow(class = "general-stat-split-row",
      box(title="Trial Participants per Trial",status="primary",solidHeader=TRUE,width=6,height=500,
          p(em("Planned/enrolled participant counts from EUCTR and CTIS. The axis uses linear participant labels on a log-spaced scale because trial sizes are highly skewed."),
            style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
          withSpinner(plotlyOutput(ns("plot_participants_hist"),height="410px"),type=6)),
      box(title="Trial Duration by Register",status="success",solidHeader=TRUE,width=6,height=500,
          p(em("Completed trials with both start and end-date information. Duration is measured from recruitment start to the recorded or estimated trial end date."),
            style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
          withSpinner(plotlyOutput(ns("plot_trial_duration"),height="410px"),type=6)))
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
      validate(need(nrow(df) > 0, "No year data for current filters."))
      plot_ly(df, x = ~analysis_year, y = ~n, type = "bar",
              marker = list(color = tc()$frost3),
              hovertemplate = "%{x}<br>%{y} trials<extra></extra>") %>%
        plt_layout(
          xaxis = list(title = "Year of first registration", dtick = 2, tickformat = "d"),
          yaxis = list(title = "Number of Trials", rangemode = "tozero"),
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
      if (nrow(df) == 0) return(plotly_empty() %>% layout(
        title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
        annotations = list(text = "Adjust the sidebar filters to see data here.",
                           showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
      plot_ly(df, x = ~auth_year, y = ~pct_completed,
              color = ~register, colors = register_cols(),
              type = "scatter", mode = "lines+markers",
              line = list(width = 2), marker = list(size = 7),
              text = ~paste0(register, " ", auth_year, "<br>",
                             n_completed, "/", n_total, " completed (", pct_completed, "%)"),
              hoverinfo = "text") %>%
        plt_layout(
          xaxis = list(title = "Authorization Year", dtick = 1, tickformat = "d"),
          yaxis = list(title = "% Completed", range = c(0, 105)),
          legend = list(orientation = "h", y = -0.2)) %>%
        config(responsive = TRUE)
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
      if (nrow(df) == 0) return(plotly_empty() %>% layout(
        title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
        annotations = list(text = "Adjust the sidebar filters to see data here.",
                           showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
      pal <- sponsor_group_cols(tc())
      plot_ly(df, x = ~auth_year, y = ~pct_completed,
              color = ~sponsor_type, colors = pal,
              type = "scatter", mode = "lines+markers",
              line = list(width = 2), marker = list(size = 7),
              text = ~paste0(sponsor_type, " ", auth_year, "<br>",
                             n_completed, "/", n_total, " completed (", pct_completed, "%)"),
              hoverinfo = "text") %>%
        plt_layout(
          xaxis = list(title = "Authorization Year", dtick = 1, tickformat = "d"),
          yaxis = list(title = "% Completed", range = c(0, 105)),
          legend = list(orientation = "h", y = -0.2)) %>%
        config(responsive = TRUE)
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
      if (nrow(df) == 0) return(plotly_empty() %>% layout(
        title = list(text = "No duration data for current filters", font = list(size = 14, color = "#888")),
        annotations = list(text = "Completed trials need both start and end-date information.",
                           showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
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
          showlegend = FALSE) %>%
        config(responsive = TRUE)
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
      if (nrow(df) == 0) return(plotly_empty() %>% layout(
        title = list(text = "No participant count data for current filters",
                     font = list(size = 14, color = "#888")),
        annotations = list(text = "Participant counts are available only where the source registry reports them.",
                           showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
      tick_vals <- c(10, 100, 1000, 10000, 100000)
      plot_ly(df, x = ~bin_mid, y = ~n,
              color = ~register, colors = register_cols(),
              type = "bar", width = bin_width,
              customdata = ~bin_label,
              hovertemplate = "%{customdata}<br>Trials: %{y}<extra>%{fullData.name}</extra>") %>%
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
          yaxis = list(title = "Number of Trials"),
          legend = list(orientation = "h", y = -0.18)) %>%
        config(responsive = TRUE)
    })
  })
}
