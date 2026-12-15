# The Register Migration tab: EUCTR-era trials that moved to CTIS, by year of
# first registration and as a monthly / cumulative timeline.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
#
# migration_ui(id)               the tab's content, inside tabItem(tabName = "migration")
# migration_server(id, filt, th)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$plot_migration_signal and output$plot_migration_timeline.
migration_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      box(title="EUCTR to CTIS Migration Signal", status="primary",
          solidHeader=TRUE, width=12, height=420,
          p(em("CTIS records carrying a transition EudraCT number are shown at their EudraCT first-entry year. Trials without a transition number are native CTIS-era registrations."),
            style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
          withSpinner(plotlyOutput(ns("plot_migration_signal"), height="340px"), type=6))),
    fluidRow(
      box(title="Migration Timeline", status="primary",
          solidHeader=TRUE, width=12, height=380,
          p(em("CTIS authorization date of migrated trials — bars show new migrations per month; line shows cumulative total."),
            style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
          withSpinner(plotlyOutput(ns("plot_migration_timeline"), height="290px"), type=6)))
  )
}

migration_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc                <- th$tc
    provisional_shape <- th$provisional_shape
    provisional_note  <- th$provisional_note
    plt_layout        <- th$plt_layout

    output$plot_migration_signal <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(analysis_year)) %>%
        mutate(
          source_type = case_when(
            register == "CTIS" & coalesce(analysis_register, register) == "EUCTR" ~
              "CTIS source, EUCTR-era migrated",
            register == "CTIS" ~ "CTIS source, native CTIS-era",
            register == "EUCTR" ~ "EUCTR source",
            TRUE ~ "Other"
          ),
          source_type = factor(source_type, levels = c(
            "EUCTR source",
            "CTIS source, EUCTR-era migrated",
            "CTIS source, native CTIS-era",
            "Other"
          ))
        ) %>%
        count(analysis_year, source_type, name = "n")
      validate(need(nrow(df) > 0, "No submission-year data for the current filters."))
      t <- tc()
      pal <- c(
        "EUCTR source" = t$r_euctr,
        "CTIS source, EUCTR-era migrated" = t$orange,
        "CTIS source, native CTIS-era" = t$r_ctis,
        "Other" = t$bg3
      )
      max_y <- max(rowsum(df$n, df$analysis_year), na.rm = TRUE)
      plot_ly(
        df, x = ~analysis_year, y = ~n, color = ~source_type, colors = pal,
        type = "bar",
        hovertemplate = paste(
          "%{fullData.name}",
          "<br>Year of first registration: %{x}",
          "<br>Trials: %{y}<extra></extra>"
        )
      ) %>%
        plt_layout(
          barmode = "stack",
          xaxis = list(title = "Year of first registration", dtick = 2, tickformat = "d"),
          yaxis = list(title = "Trials"),
          legend = list(orientation = "h", y = -0.25),
          shapes = list(provisional_shape(), list(
            type = "line", x0 = 2023, x1 = 2023, y0 = 0, y1 = max_y,
            line = list(color = t$fg0, dash = "dot", width = 1)
          )),
          annotations = list(provisional_note(), list(
            x = 2023, y = max_y, xref = "x", yref = "y",
            text = "CTIS launch", showarrow = FALSE,
            xanchor = "left", yanchor = "bottom",
            font = list(size = 11, color = t$chart_fg)
          ))
        )
    })

    output$plot_migration_timeline <- renderPlotly({
      df <- filt() %>%
        filter(register == "CTIS", !is.na(transition_eudract_number), !is.na(decision_date)) %>%
        mutate(month = floor_date(as.Date(decision_date), "month")) %>%
        count(month, name = "n") %>%
        arrange(month) %>%
        mutate(cumulative = cumsum(n))
      validate(need(nrow(df) > 0, "No migration timeline data for current filters."))
      t <- tc()
      plot_ly(df) %>%
        add_bars(x = ~month, y = ~n, name = "New per month",
                 marker = list(color = t$orange),
                 hovertemplate = "%{x|%b %Y}: %{y} trials<extra></extra>") %>%
        add_lines(x = ~month, y = ~cumulative, name = "Cumulative",
                  yaxis = "y2", line = list(color = t$r_ctis, width = 2),
                  hovertemplate = "%{x|%b %Y}: %{y} total<extra></extra>") %>%
        plt_layout(
          xaxis = list(title = "CTIS Authorization Month"),
          yaxis = list(title = "New migrations / month"),
          yaxis2 = list(
            title = "Cumulative",
            overlaying = "y", side = "right",
            showgrid = FALSE,
            tickfont = list(color = t$chart_fg),
            titlefont = list(color = t$chart_fg)
          ),
          # Room for the right-hand axis now that the legend sits below.
          margin = list(r = 60),
          legend = list(orientation = "h", y = -0.25)
        )
    })
  })
}
