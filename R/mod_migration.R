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
      dash_box("EUCTR to CTIS Migration Signal",
        intro = "CTIS records carrying a transition EudraCT number are shown at their EudraCT first-entry year. Trials without a transition number are native CTIS-era registrations.",
        plot_out(ns("plot_migration_signal")))),
    fluidRow(
      dash_box("Migration Timeline",
        intro = "CTIS authorization date of migrated trials: bars show new migrations per month, the line the cumulative total.",
        plot_out(ns("plot_migration_timeline"))))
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
      if (nrow(df) == 0) return(empty_plotly("No registration-year data for the current filters."))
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
        hovertemplate = "<b>%{x}</b><br>%{y} trials<extra>%{fullData.name}</extra>"
      ) %>%
        plt_layout(
          barmode = "stack",
          xaxis = list(title = "Year of first registration", dtick = 2, tickformat = "d"),
          yaxis = list(title = "Number of trials"),
          legend = list(y = -0.25),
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
      if (nrow(df) == 0) return(empty_plotly("No migrated trials for the current filters."))
      t <- tc()
      plot_ly(df) %>%
        add_bars(x = ~month, y = ~n, name = "New per month",
                 marker = list(color = t$orange),
                 hovertemplate = "<b>%{x|%b %Y}</b><br>%{y} trials<extra></extra>") %>%
        add_lines(x = ~month, y = ~cumulative, name = "Cumulative",
                  yaxis = "y2", line = list(color = t$r_ctis, width = 2),
                  hovertemplate = "<b>%{x|%b %Y}</b><br>%{y} in total<extra></extra>") %>%
        plt_layout(
          xaxis = list(title = "CTIS authorization month"),
          yaxis = list(title = "New migrations per month"),
          yaxis2 = list(
            title = "Cumulative",
            overlaying = "y", side = "right",
            showgrid = FALSE,
            tickfont = list(color = t$chart_fg),
            titlefont = list(color = t$chart_fg)
          ),
          # Room for the right-hand axis now that the legend sits below.
          margin = list(r = 60)
        )
    })
  })
}
