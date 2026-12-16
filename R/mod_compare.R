# The two comparison tabs, Sponsor Comparison (tabName "sponsor_compare") and
# Country Comparison (tabName "country_compare"): one module, two instances.
# With 2 or 3 sponsors (countries) selected in the sidebar, each shows their
# phase distribution, trial status, organ classes, PIP and orphan status,
# participant size, trial duration, trial scope, submissions per year and
# result reporting side by side, as counts or percentages; the sponsor tab
# adds the trials by country, the country tab the sponsor types. With fewer
# or more selected, a help text says what to do.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; the selection is the
# selected argument (was input$sponsor_filter / input$country_filter). The
# whole tab is one renderUI, so its ids are built with session$ns:
# sponsor_compare-compare_pct, sponsor_compare-plot_compare_phase, ...,
# country_compare-country_compare_pct, country_compare-plot_cc_phase, ...
#
# compare_ui(id, spec)                            the tab's content
# compare_server(id, filt, selected, spec, th)
#   filt      the filtered trial table, a reactive (filters_server()$filt)
#   selected  the sidebar selection compared, a reactive
#             (filters_server()$sponsor_sel or $country_sel)
#   spec      COMPARE_SPECS$sponsor or COMPARE_SPECS$country
#   th        the chart helpers, chart_helpers(tc) (R/theme.R)
# Neither tab has a download or a report of its own.
#
# In this first version the module keeps each tab's code as it was, in two
# branches chosen by spec$kind; the spec names the branch and the tab's
# renderUI output id.
COMPARE_SPECS <- list(
  sponsor = list(kind = "sponsor", ui_output = "sponsor_compare_tab_ui"),
  country = list(kind = "country", ui_output = "country_compare_tab_ui")
)

compare_ui <- function(id, spec) {
  ns <- NS(id)
  uiOutput(ns(spec$ui_output))
}

compare_server <- function(id, filt, selected, spec, th) {
  moduleServer(id, function(input, output, session) {
    tc               <- th$tc
    plt_layout       <- th$plt_layout
    plot_status_cols <- th$plot_status_cols
    plot_phase_cols  <- th$plot_phase_cols

    if (identical(spec$kind, "sponsor")) {
      # ── Sponsor Comparison tab ──────────────────────────────────────────────
      output$sponsor_compare_tab_ui <- renderUI({
        n <- length(selected())

        help_box <- function(icon_name, icon_color = "#3c8dbc", title, lines) {
          fluidRow(column(12, div(
            style = "padding:60px 20px;text-align:center;",
            tags$i(class = paste0("fa fa-", icon_name),
                   style = paste0("font-size:48px;color:", icon_color, ";margin-bottom:16px;")),
            h3(title),
            tagList(lines))))
        }

        if (n == 0) return(help_box("exchange", title = "Sponsor Comparison", lines = tagList(
          p("Use the ", tags$b("Sponsor / Company"), " filter in the sidebar to select ",
            tags$b("2 or 3 sponsors"), " and compare their trial portfolios side-by-side."),
          p(em("The comparison will show phase distribution, trial status, and top therapeutic areas."),
            style = "color:#888;"))))

        if (n == 1) return(help_box("exchange", title = "Sponsor Comparison", lines = tagList(
          p(tags$b(selected()[[1]]), " is selected."),
          p("Select ", tags$b("one or two more sponsors"), " in the sidebar to start the comparison."),
          p(em("You can compare 2 or 3 sponsors at a time."), style = "color:#888;"))))

        if (n > 3) return(help_box("exclamation-triangle", icon_color = "#e67e22",
          title = "Too many sponsors selected", lines = tagList(
            p(paste0(n, " sponsors are currently selected.")),
            p("Narrow it down to ", tags$b("2 or 3"), " to enable the comparison."))))

        ttl <- paste(selected(), collapse = " vs. ")
        tagList(
          fluidRow(column(12,
            div(
              div(style = "display:flex; align-items:center; justify-content:space-between; flex-wrap:nowrap; gap:12px;",
                h3(style = "margin:0;", icon("exchange"), " ", ttl),
                div(style = "flex-shrink:0;",
                  radioButtons(session$ns("compare_pct"), NULL,
                    choices = c("Count" = "n", "Percentage" = "pct"),
                    selected = isolate(if (!is.null(input$compare_pct)) input$compare_pct else "n"),
                    inline = TRUE)
                )
              ),
              p(em("Phase distribution, trial status, organ classes, country activity, PIP/orphan status, trial scale, active substances, yearly submissions, and result reporting for selected sponsors."),
                style = "font-size:12px;opacity:0.7;margin:4px 0 4px;"),
              p(em("Note: percentages are calculated within each sponsor's own trial portfolio."),
                style = "font-size:11px;opacity:0.6;margin:0 0 8px;font-style:italic;")
            )
          )),
          fluidRow(
            box(title = "Phase Distribution", status = "primary", solidHeader = TRUE,
                width = 6, height = 400,
                withSpinner(plotlyOutput(session$ns("plot_compare_phase"), height = "320px"), type = 6)),
            box(title = "Trial Status", status = "info", solidHeader = TRUE,
                width = 6, height = 400,
                withSpinner(plotlyOutput(session$ns("plot_compare_status"), height = "320px"), type = 6))
          ),
          fluidRow(
            box(title = "Top Organ Classes", status = "warning", solidHeader = TRUE,
                width = 12, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_compare_organ"), height = "340px"), type = 6))
          ),
          fluidRow(
            box(title = "Trials by Country", status = "primary", solidHeader = TRUE,
                width = 8, height = 460,
                withSpinner(plotlyOutput(session$ns("plot_compare_country"), height = "380px"), type = 6)),
            box(title = "PIP Status", status = "info", solidHeader = TRUE,
                width = 4, height = 460,
                withSpinner(plotlyOutput(session$ns("plot_compare_pip"), height = "380px"), type = 6))
          ),
          fluidRow(
            box(title = "Participant Size", status = "primary", solidHeader = TRUE,
                width = 6, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_compare_participants"), height = "340px"), type = 6)),
            box(title = "Trial Duration", status = "success", solidHeader = TRUE,
                width = 6, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_compare_duration"), height = "340px"), type = 6))
          ),
          fluidRow(
            box(title = "Orphan Designation", status = "warning", solidHeader = TRUE,
                width = 6, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_compare_orphan"), height = "340px"), type = 6)),
            box(title = "Trial Scope", status = "info", solidHeader = TRUE,
                width = 6, height = 445,
                withSpinner(plotlyOutput(session$ns("plot_compare_scope"), height = "320px"), type = 6),
                p(em("Trial scope = number of EEA countries in which a trial is registered. 1 = national only; 2 = two countries; 3–5, 6–9, 10+ = progressively multinational."),
                  style = "font-size:11px;opacity:0.6;margin:6px 0 0;"))
          ),
          fluidRow(
            box(title = "Submissions per Year", status = "warning", solidHeader = TRUE,
                width = 12, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_compare_year"), height = "340px"), type = 6))
          ),
          fluidRow(
            box(title = "Result Reporting (Completed Trials)", status = "success", solidHeader = TRUE,
                width = 12, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_compare_results"), height = "340px"), type = 6))
          )
        )
      })

      compare_pal <- reactive({
        sponsors <- selected()
        t <- tc()
        setNames(
          colorRampPalette(c(t$frost1, t$orange, t$green, t$purple))(length(sponsors)),
          sponsors)
      })

      output$plot_compare_phase <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$compare_pct == "pct")
        df <- sponsor_long(filt()) %>%
          filter(!is.na(phase), nzchar(str_trim(phase)),
                 sponsor_label %in% selected()) %>%
          separate_rows(phase, sep = " / ") %>%
          mutate(phase = str_trim(phase)) %>%
          filter(phase %in% c("Phase I","Phase II","Phase III","Phase IV")) %>%
          count(sponsor_label, phase) %>%
          group_by(sponsor_label) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup() %>%
          mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
        validate(need(nrow(df) > 0, "No phase data for selected sponsors."))
        if (use_pct) {
          plot_ly(df, x = ~sponsor_label, y = ~pct, color = ~phase,
                  colors = plot_phase_cols(df$phase),
                  type = "bar", hoverinfo = "x+y+name") %>%
            plt_layout(barmode = "stack",
                       xaxis = list(title = ""),
                       yaxis = list(title = "% of Trials", range = list(0, 110)),
                       legend = list(orientation = "h", y = -0.25))
        } else {
          plot_ly(df, x = ~phase, y = ~n, color = ~sponsor_label, colors = compare_pal(),
                  type = "bar", hoverinfo = "x+y+name") %>%
            plt_layout(barmode = "group",
                       xaxis = list(title = ""),
                       yaxis = list(title = "Trials"),
                       legend = list(orientation = "h", y = -0.25))
        }
      })

      output$plot_compare_status <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$compare_pct == "pct")
        df <- sponsor_long(filt()) %>%
          filter(!is.na(status), sponsor_label %in% selected()) %>%
          count(sponsor_label, status) %>%
          group_by(sponsor_label) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, "No status data for selected sponsors."))
        if (use_pct) {
          plot_ly(df, x = ~sponsor_label, y = ~pct, color = ~status,
                  colors = plot_status_cols(df$status),
                  type = "bar", hoverinfo = "x+y+name") %>%
            plt_layout(barmode = "stack",
                       xaxis = list(title = ""),
                       yaxis = list(title = "% of Trials", range = list(0, 110)),
                       legend = list(orientation = "h", y = -0.25))
        } else {
          plot_ly(df, x = ~status, y = ~n, color = ~sponsor_label, colors = compare_pal(),
                  type = "bar", hoverinfo = "x+y+name") %>%
            plt_layout(barmode = "group",
                       xaxis = list(title = ""),
                       yaxis = list(title = "Trials"),
                       legend = list(orientation = "h", y = -0.25))
        }
      })

      output$plot_compare_organ <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$compare_pct == "pct")
        df <- sponsor_long(filt()) %>%
          filter(!is.na(MEDDRA_organ_class),
                 sponsor_label %in% selected()) %>%
          separate_rows(MEDDRA_organ_class, sep = " / ") %>%
          mutate(MEDDRA_organ_class = str_trim(MEDDRA_organ_class)) %>%
          filter(nzchar(MEDDRA_organ_class)) %>%
          count(sponsor_label, MEDDRA_organ_class) %>%
          group_by(sponsor_label) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        top_oc <- df %>%
          group_by(MEDDRA_organ_class) %>%
          summarise(total = sum(n), .groups = "drop") %>%
          slice_max(total, n = 8) %>%
          pull(MEDDRA_organ_class)
        df <- df %>%
          filter(MEDDRA_organ_class %in% top_oc) %>%
          mutate(sort_val = if (use_pct) pct else n)
        validate(need(nrow(df) > 0, "No organ class data for selected sponsors."))
        x_col <- if (use_pct) ~pct else ~n
        x_lbl <- if (use_pct) "% of Trials" else "Trials"
        plot_ly(df,
                y = ~reorder(MEDDRA_organ_class, sort_val), x = x_col,
                color = ~sponsor_label, colors = compare_pal(),
                type = "bar", orientation = "h", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "group",
                     xaxis = list(title = x_lbl),
                     yaxis = list(title = ""),
                     legend = list(orientation = "h", y = -0.2),
                     margin = list(l = 240))
      })

      output$plot_compare_country <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$compare_pct == "pct")
        df <- sponsor_long(filt()) %>%
          filter(!is.na(Member_state), sponsor_label %in% selected()) %>%
          separate_rows(Member_state, sep = " / ") %>%
          mutate(Member_state = str_trim(Member_state)) %>%
          filter(nzchar(Member_state)) %>%
          count(sponsor_label, Member_state) %>%
          group_by(sponsor_label) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        top_countries <- df %>%
          group_by(Member_state) %>%
          summarise(total = sum(n), .groups = "drop") %>%
          slice_max(total, n = 10) %>%
          pull(Member_state)
        df <- df %>%
          filter(Member_state %in% top_countries) %>%
          mutate(sort_val = if (use_pct) pct else n)
        validate(need(nrow(df) > 0, "No country data for selected sponsors."))
        x_col <- if (use_pct) ~pct else ~n
        x_lbl <- if (use_pct) "% of Trials" else "Trials"
        plot_ly(df,
                y = ~reorder(Member_state, sort_val), x = x_col,
                color = ~sponsor_label, colors = compare_pal(),
                type = "bar", orientation = "h", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "group",
                     xaxis = list(title = x_lbl),
                     yaxis = list(title = ""),
                     legend = list(orientation = "h", y = -0.2),
                     margin = list(l = 140))
      })

      output$plot_compare_pip <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$compare_pct == "pct")
        df <- sponsor_long(filt()) %>%
          filter(!is.na(has_PIP), sponsor_label %in% selected()) %>%
          count(sponsor_label, has_PIP) %>%
          group_by(sponsor_label) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, "No PIP data for selected sponsors."))
        t <- tc()
        pip_pal <- c("Yes" = t$green, "No" = t$red, "Unknown" = t$yellow)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Trials" else "Trials"
        txt   <- if (use_pct) ~paste0(pct, "%") else ~as.character(n)
        plot_ly(df, x = ~sponsor_label, y = y_col,
                color = ~has_PIP, colors = pip_pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl,
                                  range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.2))
      })

      output$plot_compare_participants <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$compare_pct == "pct")
        levels_part <- c("1-9", "10-99", "100-999", "1,000-9,999", "10,000+")
        df <- sponsor_long(filt()) %>%
          filter(sponsor_label %in% selected(),
                 !is.na(participants_planned), is.finite(participants_planned), participants_planned > 0) %>%
          mutate(participant_size = case_when(
            participants_planned < 10 ~ "1-9",
            participants_planned < 100 ~ "10-99",
            participants_planned < 1000 ~ "100-999",
            participants_planned < 10000 ~ "1,000-9,999",
            TRUE ~ "10,000+"
          )) %>%
          count(sponsor_label, participant_size) %>%
          group_by(sponsor_label) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup() %>%
          mutate(participant_size = factor(participant_size, levels = levels_part))
        validate(need(nrow(df) > 0, "No participant-size data for selected sponsors."))
        t <- tc()
        pal <- setNames(colorRampPalette(c(t$frost0, t$frost3, t$orange))(length(levels_part)), levels_part)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Trials with Participant Counts" else "Trials"
        plot_ly(df, x = ~sponsor_label, y = y_col, color = ~participant_size, colors = pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.25))
      })

      output$plot_compare_duration <- renderPlotly({
        req(length(selected()) >= 2)
        df <- sponsor_long(filt()) %>%
          filter(sponsor_label %in% selected(),
                 status == "Completed",
                 !is.na(trial_duration_days), is.finite(trial_duration_days),
                 trial_duration_days >= 0, trial_duration_days < 3650) %>%
          mutate(duration_months = trial_duration_days / 30.4375)
        validate(need(nrow(df) > 0, "No trial-duration data for selected sponsors."))
        plot_ly(df, x = ~sponsor_label, y = ~duration_months,
                color = ~sponsor_label, colors = compare_pal(),
                type = "box", boxpoints = "outliers",
                customdata = ~paste0(CT_number, "<br>", status_raw),
                hovertemplate = "%{customdata}<br>%{y:.1f} months<extra>%{x}</extra>") %>%
          plt_layout(xaxis = list(title = ""),
                     yaxis = list(title = "Trial duration (months)"),
                     showlegend = FALSE) %>%
          config(responsive = TRUE)
      })

      output$plot_compare_orphan <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$compare_pct == "pct")
        df <- sponsor_long(filt()) %>%
          filter(sponsor_label %in% selected()) %>%
          mutate(orphan_status = coalesce(is_orphan, "Unknown")) %>%
          count(sponsor_label, orphan_status) %>%
          group_by(sponsor_label) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, "No orphan designation data for selected sponsors."))
        t <- tc()
        pal <- c("Yes" = t$green, "No" = t$red, "Unknown" = t$yellow)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Trials" else "Trials"
        plot_ly(df, x = ~sponsor_label, y = y_col, color = ~orphan_status, colors = pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.25))
      })

      output$plot_compare_scope <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$compare_pct == "pct")
        levels_scope <- c("1", "2", "3-5", "6-9", "10+")
        df <- sponsor_long(filt()) %>%
          filter(sponsor_label %in% selected(),
                 !is.na(n_countries), is.finite(n_countries)) %>%
          mutate(trial_scope = case_when(
            n_countries <= 1 ~ "1",
            n_countries == 2 ~ "2",
            n_countries >= 3 & n_countries <= 5 ~ "3-5",
            n_countries >= 6 & n_countries <= 9 ~ "6-9",
            n_countries >= 10 ~ "10+",
            TRUE ~ NA_character_
          )) %>%
          filter(!is.na(trial_scope)) %>%
          count(sponsor_label, trial_scope) %>%
          group_by(sponsor_label) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup() %>%
          mutate(trial_scope = factor(trial_scope, levels = levels_scope))
        validate(need(nrow(df) > 0, "No trial-scope data for selected sponsors."))
        t <- tc()
        pal <- setNames(colorRampPalette(c(t$frost0, t$frost3, t$purple))(length(levels_scope)), levels_scope)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Trials" else "Trials"
        plot_ly(df, x = ~sponsor_label, y = y_col, color = ~trial_scope, colors = pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.25, title = list(text = "# countries")))
      })

      output$plot_compare_year <- renderPlotly({
        req(length(selected()) >= 2)
        df <- sponsor_long(filt()) %>%
          filter(!is.na(analysis_year),
                 sponsor_label %in% selected()) %>%
          mutate(year = analysis_year) %>%
          count(sponsor_label, year)
        validate(need(nrow(df) > 0, "No submission date data for selected sponsors."))
        plot_ly(df, x = ~year, y = ~n,
                color = ~sponsor_label, colors = compare_pal(),
                type = "scatter", mode = "lines+markers",
                line = list(width = 2), marker = list(size = 6),
                text = ~paste0(sponsor_label, " ", year, "<br>", n, " trial(s)"),
                hoverinfo = "text") %>%
          plt_layout(
            xaxis = list(title = "Year of first registration", dtick = 1, tickformat = "d"),
            yaxis = list(title = "Trials", rangemode = "tozero"),
            legend = list(orientation = "h", y = -0.2))
      })

      output$plot_compare_results <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$compare_pct == "pct")
        df <- sponsor_long(filt()) %>%
          filter(status == "Completed", !is.na(decision_date),
                 sponsor_label %in% selected()) %>%
          { if ("has_results" %in% names(.))
              mutate(., results_status = ifelse(has_results, "Results reported", "No results reported"))
            else
              mutate(., results_status = "Unknown (rebuild cache)") } %>%
          count(sponsor_label, results_status) %>%
          group_by(sponsor_label) %>%
          mutate(total = sum(n), pct = round(n / total * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, "No completed trial data for selected sponsors."))
        t <- tc()
        pal <- c("Results reported"         = t$s_ongoing,
                 "No results reported"      = t$s_other,
                 "Unknown (rebuild cache)"  = t$yellow)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Completed Trials" else "Completed Trials"
        txt   <- if (use_pct) ~paste0(pct, "%") else ~as.character(n)
        plot_ly(df, x = ~sponsor_label, y = y_col, color = ~results_status, colors = pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl,
                                  range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.2))
      })
    } else if (identical(spec$kind, "country")) {
      # ── Country Comparison tab ──────────────────────────────────────────────
      output$country_compare_tab_ui <- renderUI({
        n <- length(selected())

        help_box <- function(icon_name, icon_color = "#3c8dbc", title, lines) {
          fluidRow(column(12, div(
            style = "padding:60px 20px;text-align:center;",
            tags$i(class = paste0("fa fa-", icon_name),
                   style = paste0("font-size:48px;color:", icon_color, ";margin-bottom:16px;")),
            h3(title),
            tagList(lines))))
        }

        if (n == 0) return(help_box("globe", title = "Country Comparison", lines = tagList(
          p("Use the ", tags$b("Country / Member State"), " filter in the sidebar to select ",
            tags$b("2 or 3 countries"), " and compare their trial activity side-by-side."),
          p(em("The comparison will show phase distribution, trial status, sponsor types, top organ classes, PIP status, and yearly submissions."),
            style = "color:#888;"))))

        if (n == 1) return(help_box("globe", title = "Country Comparison", lines = tagList(
          p(tags$b(selected()[[1]]), " is selected."),
          p("Select ", tags$b("one or two more countries"), " in the sidebar to start the comparison."),
          p(em("You can compare 2 or 3 countries at a time."), style = "color:#888;"))))

        if (n > 3) return(help_box("exclamation-triangle", icon_color = "#e67e22",
          title = "Too many countries selected", lines = tagList(
            p(paste0(n, " countries are currently selected.")),
            p("Narrow it down to ", tags$b("2 or 3"), " to enable the comparison."))))

        ttl <- paste(selected(), collapse = " vs. ")
        tagList(
          fluidRow(column(12,
            div(
              div(style = "display:flex; align-items:center; justify-content:space-between; flex-wrap:nowrap; gap:12px;",
                h3(style = "margin:0;", icon("globe"), " ", ttl),
                div(style = "flex-shrink:0;",
                  radioButtons(session$ns("country_compare_pct"), NULL,
                    choices = c("Count" = "n", "Percentage" = "pct"),
                    selected = isolate(if (!is.null(input$country_compare_pct)) input$country_compare_pct else "n"),
                    inline = TRUE)
                )
              ),
              p(em("Phase distribution, trial status, sponsor types, organ classes, PIP/orphan status, trial scale, active substances, yearly submissions, and result reporting for selected countries."),
                style = "font-size:12px;opacity:0.7;margin:4px 0 4px;"),
              p(em("Note: percentages are calculated within each country's own trial portfolio."),
                style = "font-size:11px;opacity:0.6;margin:0 0 8px;font-style:italic;")
            )
          )),
          fluidRow(
            box(title = "Phase Distribution", status = "primary", solidHeader = TRUE,
                width = 6, height = 400,
                withSpinner(plotlyOutput(session$ns("plot_cc_phase"), height = "320px"), type = 6)),
            box(title = "Trial Status", status = "info", solidHeader = TRUE,
                width = 6, height = 400,
                withSpinner(plotlyOutput(session$ns("plot_cc_status"), height = "320px"), type = 6))
          ),
          fluidRow(
            box(title = "Sponsor Type", status = "warning", solidHeader = TRUE,
                width = 6, height = 400,
                withSpinner(plotlyOutput(session$ns("plot_cc_sponsor_type"), height = "320px"), type = 6)),
            box(title = "PIP Status", status = "info", solidHeader = TRUE,
                width = 6, height = 400,
                withSpinner(plotlyOutput(session$ns("plot_cc_pip"), height = "320px"), type = 6))
          ),
          fluidRow(
            box(title = "Top Organ Classes", status = "warning", solidHeader = TRUE,
                width = 12, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_cc_organ"), height = "340px"), type = 6))
          ),
          fluidRow(
            box(title = "Participant Size", status = "primary", solidHeader = TRUE,
                width = 6, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_cc_participants"), height = "340px"), type = 6)),
            box(title = "Trial Duration", status = "success", solidHeader = TRUE,
                width = 6, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_cc_duration"), height = "340px"), type = 6))
          ),
          fluidRow(
            box(title = "Orphan Designation", status = "warning", solidHeader = TRUE,
                width = 6, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_cc_orphan"), height = "340px"), type = 6)),
            box(title = "Trial Scope", status = "info", solidHeader = TRUE,
                width = 6, height = 445,
                withSpinner(plotlyOutput(session$ns("plot_cc_scope"), height = "320px"), type = 6),
                p(em("Trial scope = number of EEA countries in which a trial is registered. 1 = national only; 2 = two countries; 3–5, 6–9, 10+ = progressively multinational."),
                  style = "font-size:11px;opacity:0.6;margin:6px 0 0;"))
          ),
          fluidRow(
            box(title = "Submissions per Year", status = "primary", solidHeader = TRUE,
                width = 12, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_cc_year"), height = "340px"), type = 6))
          ),
          fluidRow(
            box(title = "Result Reporting (Completed Trials)", status = "success", solidHeader = TRUE,
                width = 12, height = 420,
                withSpinner(plotlyOutput(session$ns("plot_cc_results"), height = "340px"), type = 6))
          )
        )
      })

      country_compare_pal <- reactive({
        countries <- selected()
        t <- tc()
        setNames(
          colorRampPalette(c(t$frost1, t$orange, t$green, t$purple))(length(countries)),
          countries)
      })

      cc_data <- reactive({
        req(length(selected()) >= 2)
        filt() %>%
          filter(!is.na(Member_state)) %>%
          separate_rows(Member_state, sep = " / ") %>%
          mutate(Member_state = str_trim(Member_state)) %>%
          filter(Member_state %in% selected())
      })

      output$plot_cc_phase <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$country_compare_pct == "pct")
        df <- cc_data() %>%
          filter(!is.na(phase), nzchar(str_trim(phase))) %>%
          separate_rows(phase, sep = " / ") %>%
          mutate(phase = str_trim(phase)) %>%
          filter(phase %in% c("Phase I","Phase II","Phase III","Phase IV")) %>%
          count(Member_state, phase) %>%
          group_by(Member_state) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup() %>%
          mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
        validate(need(nrow(df) > 0, "No phase data for selected countries."))
        if (use_pct) {
          plot_ly(df, x = ~Member_state, y = ~pct, color = ~phase,
                  colors = plot_phase_cols(df$phase),
                  type = "bar", hoverinfo = "x+y+name") %>%
            plt_layout(barmode = "stack",
                       xaxis = list(title = ""),
                       yaxis = list(title = "% of Trials", range = list(0, 110)),
                       legend = list(orientation = "h", y = -0.25))
        } else {
          plot_ly(df, x = ~phase, y = ~n, color = ~Member_state, colors = country_compare_pal(),
                  type = "bar", hoverinfo = "x+y+name") %>%
            plt_layout(barmode = "group",
                       xaxis = list(title = ""),
                       yaxis = list(title = "Trials"),
                       legend = list(orientation = "h", y = -0.25))
        }
      })

      output$plot_cc_status <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$country_compare_pct == "pct")
        df <- cc_data() %>%
          filter(!is.na(status)) %>%
          count(Member_state, status) %>%
          group_by(Member_state) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, "No status data for selected countries."))
        if (use_pct) {
          plot_ly(df, x = ~Member_state, y = ~pct, color = ~status,
                  colors = plot_status_cols(df$status),
                  type = "bar", hoverinfo = "x+y+name") %>%
            plt_layout(barmode = "stack",
                       xaxis = list(title = ""),
                       yaxis = list(title = "% of Trials", range = list(0, 110)),
                       legend = list(orientation = "h", y = -0.25))
        } else {
          plot_ly(df, x = ~status, y = ~n, color = ~Member_state, colors = country_compare_pal(),
                  type = "bar", hoverinfo = "x+y+name") %>%
            plt_layout(barmode = "group",
                       xaxis = list(title = ""),
                       yaxis = list(title = "Trials"),
                       legend = list(orientation = "h", y = -0.25))
        }
      })

      output$plot_cc_sponsor_type <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$country_compare_pct == "pct")
        df <- cc_data() %>%
          mutate(sponsor_type = factor(sponsor_type_group(sponsor_type), levels = SPONSOR_TYPE_GROUPS)) %>%
          count(Member_state, sponsor_type) %>%
          group_by(Member_state) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, "No sponsor type data for selected countries."))
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Trials" else "Trials"
        txt   <- if (use_pct) ~paste0(pct, "%") else ~as.character(n)
        stype_pal <- sponsor_group_cols(tc())
        plot_ly(df, x = ~Member_state, y = y_col, color = ~sponsor_type, colors = stype_pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = if (use_pct) "stack" else "group",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.25))
      })

      output$plot_cc_pip <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$country_compare_pct == "pct")
        df <- cc_data() %>%
          filter(!is.na(has_PIP)) %>%
          count(Member_state, has_PIP) %>%
          group_by(Member_state) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, "No PIP data for selected countries."))
        t <- tc()
        pip_pal <- c("Yes" = t$green, "No" = t$red, "Unknown" = t$yellow)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Trials" else "Trials"
        txt   <- if (use_pct) ~paste0(pct, "%") else ~as.character(n)
        plot_ly(df, x = ~Member_state, y = y_col,
                color = ~has_PIP, colors = pip_pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl,
                                  range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.2))
      })

      output$plot_cc_organ <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$country_compare_pct == "pct")
        df <- cc_data() %>%
          filter(!is.na(MEDDRA_organ_class)) %>%
          separate_rows(MEDDRA_organ_class, sep = " / ") %>%
          mutate(MEDDRA_organ_class = str_trim(MEDDRA_organ_class)) %>%
          filter(nzchar(MEDDRA_organ_class)) %>%
          count(Member_state, MEDDRA_organ_class) %>%
          group_by(Member_state) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        top_oc <- df %>%
          group_by(MEDDRA_organ_class) %>%
          summarise(total = sum(n), .groups = "drop") %>%
          slice_max(total, n = 8) %>%
          pull(MEDDRA_organ_class)
        df <- df %>%
          filter(MEDDRA_organ_class %in% top_oc) %>%
          mutate(sort_val = if (use_pct) pct else n)
        validate(need(nrow(df) > 0, "No organ class data for selected countries."))
        x_col <- if (use_pct) ~pct else ~n
        x_lbl <- if (use_pct) "% of Trials" else "Trials"
        plot_ly(df,
                y = ~reorder(MEDDRA_organ_class, sort_val), x = x_col,
                color = ~Member_state, colors = country_compare_pal(),
                type = "bar", orientation = "h", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "group",
                     xaxis = list(title = x_lbl),
                     yaxis = list(title = ""),
                     legend = list(orientation = "h", y = -0.2),
                     margin = list(l = 240))
      })

      output$plot_cc_participants <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$country_compare_pct == "pct")
        levels_part <- c("1-9", "10-99", "100-999", "1,000-9,999", "10,000+")
        df <- cc_data() %>%
          filter(!is.na(participants_planned), is.finite(participants_planned), participants_planned > 0) %>%
          mutate(participant_size = case_when(
            participants_planned < 10 ~ "1-9",
            participants_planned < 100 ~ "10-99",
            participants_planned < 1000 ~ "100-999",
            participants_planned < 10000 ~ "1,000-9,999",
            TRUE ~ "10,000+"
          )) %>%
          count(Member_state, participant_size) %>%
          group_by(Member_state) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup() %>%
          mutate(participant_size = factor(participant_size, levels = levels_part))
        validate(need(nrow(df) > 0, "No participant-size data for selected countries."))
        t <- tc()
        pal <- setNames(colorRampPalette(c(t$frost0, t$frost3, t$orange))(length(levels_part)), levels_part)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Trials with Participant Counts" else "Trials"
        plot_ly(df, x = ~Member_state, y = y_col, color = ~participant_size, colors = pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.25))
      })

      output$plot_cc_duration <- renderPlotly({
        req(length(selected()) >= 2)
        df <- cc_data() %>%
          filter(status == "Completed",
                 !is.na(trial_duration_days), is.finite(trial_duration_days),
                 trial_duration_days >= 0, trial_duration_days < 3650) %>%
          mutate(duration_months = trial_duration_days / 30.4375)
        validate(need(nrow(df) > 0, "No trial-duration data for selected countries."))
        plot_ly(df, x = ~Member_state, y = ~duration_months,
                color = ~Member_state, colors = country_compare_pal(),
                type = "box", boxpoints = "outliers",
                customdata = ~paste0(CT_number, "<br>", status_raw),
                hovertemplate = "%{customdata}<br>%{y:.1f} months<extra>%{x}</extra>") %>%
          plt_layout(xaxis = list(title = ""),
                     yaxis = list(title = "Trial duration (months)"),
                     showlegend = FALSE) %>%
          config(responsive = TRUE)
      })

      output$plot_cc_orphan <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$country_compare_pct == "pct")
        df <- cc_data() %>%
          mutate(orphan_status = coalesce(is_orphan, "Unknown")) %>%
          count(Member_state, orphan_status) %>%
          group_by(Member_state) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, "No orphan designation data for selected countries."))
        t <- tc()
        pal <- c("Yes" = t$green, "No" = t$red, "Unknown" = t$yellow)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Trials" else "Trials"
        plot_ly(df, x = ~Member_state, y = y_col, color = ~orphan_status, colors = pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.25))
      })

      output$plot_cc_scope <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$country_compare_pct == "pct")
        levels_scope <- c("1", "2", "3-5", "6-9", "10+")
        df <- cc_data() %>%
          filter(!is.na(n_countries), is.finite(n_countries)) %>%
          mutate(trial_scope = case_when(
            n_countries <= 1 ~ "1",
            n_countries == 2 ~ "2",
            n_countries >= 3 & n_countries <= 5 ~ "3-5",
            n_countries >= 6 & n_countries <= 9 ~ "6-9",
            n_countries >= 10 ~ "10+",
            TRUE ~ NA_character_
          )) %>%
          filter(!is.na(trial_scope)) %>%
          count(Member_state, trial_scope) %>%
          group_by(Member_state) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup() %>%
          mutate(trial_scope = factor(trial_scope, levels = levels_scope))
        validate(need(nrow(df) > 0, "No trial-scope data for selected countries."))
        t <- tc()
        pal <- setNames(colorRampPalette(c(t$frost0, t$frost3, t$purple))(length(levels_scope)), levels_scope)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Trials" else "Trials"
        plot_ly(df, x = ~Member_state, y = y_col, color = ~trial_scope, colors = pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.25, title = list(text = "# countries")))
      })

      output$plot_cc_year <- renderPlotly({
        req(length(selected()) >= 2)
        df <- cc_data() %>%
          filter(!is.na(analysis_year)) %>%
          mutate(year = analysis_year) %>%
          count(Member_state, year)
        validate(need(nrow(df) > 0, "No submission date data for selected countries."))
        plot_ly(df, x = ~year, y = ~n,
                color = ~Member_state, colors = country_compare_pal(),
                type = "scatter", mode = "lines+markers",
                line = list(width = 2), marker = list(size = 6),
                text = ~paste0(Member_state, " ", year, "<br>", n, " trial(s)"),
                hoverinfo = "text") %>%
          plt_layout(
            xaxis = list(title = "Year of first registration", dtick = 1, tickformat = "d"),
            yaxis = list(title = "Trials", rangemode = "tozero"),
            legend = list(orientation = "h", y = -0.2))
      })

      output$plot_cc_results <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input$country_compare_pct == "pct")
        df <- cc_data() %>%
          filter(status == "Completed", !is.na(decision_date)) %>%
          { if ("has_results" %in% names(.))
              mutate(., results_status = ifelse(has_results, "Results reported", "No results reported"))
            else
              mutate(., results_status = "Unknown (rebuild cache)") } %>%
          count(Member_state, results_status) %>%
          group_by(Member_state) %>%
          mutate(total = sum(n), pct = round(n / total * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, "No completed trial data for selected countries."))
        t <- tc()
        pal <- c("Results reported"         = t$s_ongoing,
                 "No results reported"      = t$s_other,
                 "Unknown (rebuild cache)"  = t$yellow)
        y_col <- if (use_pct) ~pct else ~n
        y_lbl <- if (use_pct) "% of Completed Trials" else "Completed Trials"
        txt   <- if (use_pct) ~paste0(pct, "%") else ~as.character(n)
        plot_ly(df, x = ~Member_state, y = y_col, color = ~results_status, colors = pal,
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = y_lbl,
                                  range = if (use_pct) list(0, 110) else NULL),
                     legend = list(orientation = "h", y = -0.2))
      })
    }
  })
}
