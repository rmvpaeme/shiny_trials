# The two comparison tabs, Sponsor Comparison (tabName "sponsor_compare") and
# Country Comparison (tabName "country_compare"): one module, two instances.
# With 2 or 3 sponsors (countries) selected in the sidebar, each shows their
# phase distribution, trial status, organ classes, PIP and orphan status,
# participant size, trial duration, trial scope, submissions per year and
# result reporting side by side, as counts or percentages; the sponsor tab
# adds the trials by country, the country tab the sponsor types. With fewer
# or more selected, a help text says what to do.
#
# App layer (APP_LAYER_FILES). The two tabs' code, moved from app.R, ran the
# same steps on different data; it is now one code path, and what differs is
# in COMPARE_SPECS (below). The selection is the selected argument (was
# input$sponsor_filter / input$country_filter). Where the selection is applied
# moved: the sponsor tab filtered sponsor_label inside each plot's filter(),
# the country tab in a shared reactive; both now filter once in cmp_data(),
# which keeps the same rows in the same order. The whole tab is one renderUI,
# so its ids are built with session$ns: sponsor_compare-compare_pct,
# sponsor_compare-plot_compare_phase, ..., country_compare-country_compare_pct,
# country_compare-plot_cc_phase, ... (the spec keeps each tab's old ids).
#
# compare_ui(id, spec)                            the tab's content
# compare_server(id, filt, selected, spec, th)
#   filt      the filtered trial table, a reactive (filters_server()$filt)
#   selected  the sidebar selection compared, a reactive
#             (filters_server()$sponsor_sel or $country_sel)
#   spec      COMPARE_SPECS$sponsor or COMPARE_SPECS$country
#   th        the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output[[spec$ui_output]], the plots <spec$plot_prefix><plot> and
# the extra plot (plot_compare_country or plot_cc_sponsor_type).

# What the two instances differ in. Everything else is one code path.
#
#   ui_output    the output id of the tab's renderUI
#   pct_input    the Count / Percentage radio buttons' input id
#   plot_prefix  the plots' output ids: <plot_prefix>phase, ...status, ...
#   group        the column the selection is matched in, and the plots group by
#   data         function(trials, selected): the trials of the selected
#                sponsors (countries), one row per trial and selected value.
#                Sponsors: sponsor_long() (a joint trial counts for each of its
#                sponsors); countries: Member_state split on " / ".
#   noun, plural, title, icon, filter_label, compare_what, help_shows,
#   summary      the tab's texts and icon
#   extra        the one plot only this tab has: "country" (trials by country,
#                sponsor tab) or "sponsor_type" (sponsor-type groups, country tab)
#   rows         the boxes, row by row (compare_box()); the two tabs place the
#                extra plot and size the PIP box differently, and colour the
#                Submissions per Year box differently
# Neither tab has a download or a report of its own, so there is no report
# hook to carry.
compare_box <- function(plot, title, status, width, height, plot_height, note = NULL)
  list(plot = plot, title = title, status = status, width = width, height = height,
       plot_height = plot_height, note = note)

COMPARE_BOXES <- list(
  phase        = compare_box("phase", "Phase Distribution", "primary", 6, 400, "320px"),
  status       = compare_box("status", "Trial Status", "info", 6, 400, "320px"),
  organ        = compare_box("organ", "Top Organ Classes", "warning", 12, 420, "340px"),
  participants = compare_box("participants", "Participant Size", "primary", 6, 420, "340px"),
  duration     = compare_box("duration", "Trial Duration", "success", 6, 420, "340px"),
  orphan       = compare_box("orphan", "Orphan Designation", "warning", 6, 420, "340px"),
  scope        = compare_box("scope", "Trial Scope", "info", 6, 445, "320px",
                   note = p(em("Trial scope = number of EEA countries in which a trial is registered. 1 = national only; 2 = two countries; 3–5, 6–9, 10+ = progressively multinational."),
                            style = "font-size:11px;opacity:0.6;margin:6px 0 0;")),
  results      = compare_box("results", "Result Reporting (Completed Trials)", "success", 12, 420, "340px")
)

COMPARE_SPECS <- list(
  sponsor = list(
    ui_output = "sponsor_compare_tab_ui", pct_input = "compare_pct", plot_prefix = "plot_compare_",
    group = "sponsor_label",
    data = function(trials, selected)
      sponsor_long(trials) %>%
        filter(sponsor_label %in% selected),
    noun = "sponsor", plural = "sponsors", title = "Sponsor Comparison", icon = "exchange",
    filter_label = "Sponsor / Company", compare_what = "trial portfolios",
    help_shows = "The comparison will show phase distribution, trial status, and top therapeutic areas.",
    summary = "Phase distribution, trial status, organ classes, country activity, PIP/orphan status, trial scale, active substances, yearly submissions, and result reporting for selected sponsors.",
    extra = "country",
    rows = list(
      list(COMPARE_BOXES$phase, COMPARE_BOXES$status),
      list(COMPARE_BOXES$organ),
      list(compare_box("country", "Trials by Country", "primary", 8, 460, "380px"),
           compare_box("pip", "PIP Status", "info", 4, 460, "380px")),
      list(COMPARE_BOXES$participants, COMPARE_BOXES$duration),
      list(COMPARE_BOXES$orphan, COMPARE_BOXES$scope),
      list(compare_box("year", "Submissions per Year", "warning", 12, 420, "340px")),
      list(COMPARE_BOXES$results))),
  country = list(
    ui_output = "country_compare_tab_ui", pct_input = "country_compare_pct", plot_prefix = "plot_cc_",
    group = "Member_state",
    data = function(trials, selected)
      trials %>%
        filter(!is.na(Member_state)) %>%
        separate_rows(Member_state, sep = " / ") %>%
        mutate(Member_state = str_trim(Member_state)) %>%
        filter(Member_state %in% selected),
    noun = "country", plural = "countries", title = "Country Comparison", icon = "globe",
    filter_label = "Country / Member State", compare_what = "trial activity",
    help_shows = "The comparison will show phase distribution, trial status, sponsor types, top organ classes, PIP status, and yearly submissions.",
    summary = "Phase distribution, trial status, sponsor types, organ classes, PIP/orphan status, trial scale, active substances, yearly submissions, and result reporting for selected countries.",
    extra = "sponsor_type",
    rows = list(
      list(COMPARE_BOXES$phase, COMPARE_BOXES$status),
      list(compare_box("sponsor_type", "Sponsor Type", "warning", 6, 400, "320px"),
           compare_box("pip", "PIP Status", "info", 6, 400, "320px")),
      list(COMPARE_BOXES$organ),
      list(COMPARE_BOXES$participants, COMPARE_BOXES$duration),
      list(COMPARE_BOXES$orphan, COMPARE_BOXES$scope),
      list(compare_box("year", "Submissions per Year", "primary", 12, 420, "340px")),
      list(COMPARE_BOXES$results)))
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

    grp  <- rlang::sym(spec$group)          # count(!!grp, ...), group_by(!!grp)
    by   <- rlang::new_formula(NULL, grp)   # ~sponsor_label / ~Member_state
    pid  <- function(plot) paste0(spec$plot_prefix, plot)
    no_data <- function(what) sprintf("No %s data for selected %s.", what, spec$plural)

    output[[spec$ui_output]] <- renderUI({
      n <- length(selected())

      help_box <- function(icon_name, icon_color = "#3c8dbc", title, lines) {
        fluidRow(column(12, div(
          style = "padding:60px 20px;text-align:center;",
          tags$i(class = paste0("fa fa-", icon_name),
                 style = paste0("font-size:48px;color:", icon_color, ";margin-bottom:16px;")),
          h3(title),
          tagList(lines))))
      }

      if (n == 0) return(help_box(spec$icon, title = spec$title, lines = tagList(
        p("Use the ", tags$b(spec$filter_label), " filter in the sidebar to select ",
          tags$b(paste0("2 or 3 ", spec$plural)), paste0(" and compare their ", spec$compare_what, " side-by-side.")),
        p(em(spec$help_shows),
          style = "color:#888;"))))

      if (n == 1) return(help_box(spec$icon, title = spec$title, lines = tagList(
        p(tags$b(selected()[[1]]), " is selected."),
        p("Select ", tags$b(paste0("one or two more ", spec$plural)), " in the sidebar to start the comparison."),
        p(em(paste0("You can compare 2 or 3 ", spec$plural, " at a time.")), style = "color:#888;"))))

      if (n > 3) return(help_box("exclamation-triangle", icon_color = "#e67e22",
        title = paste0("Too many ", spec$plural, " selected"), lines = tagList(
          p(paste0(n, " ", spec$plural, " are currently selected.")),
          p("Narrow it down to ", tags$b("2 or 3"), " to enable the comparison."))))

      plot_box <- function(b)
        box(title = b$title, status = b$status, solidHeader = TRUE,
            width = b$width, height = b$height,
            withSpinner(plotlyOutput(session$ns(pid(b$plot)), height = b$plot_height), type = 6),
            b$note)

      ttl <- paste(selected(), collapse = " vs. ")
      do.call(tagList, c(list(
        fluidRow(column(12,
          div(
            div(style = "display:flex; align-items:center; justify-content:space-between; flex-wrap:nowrap; gap:12px;",
              h3(style = "margin:0;", icon(spec$icon), " ", ttl),
              div(style = "flex-shrink:0;",
                radioButtons(session$ns(spec$pct_input), NULL,
                  choices = c("Count" = "n", "Percentage" = "pct"),
                  selected = isolate(if (!is.null(input[[spec$pct_input]])) input[[spec$pct_input]] else "n"),
                  inline = TRUE)
              )
            ),
            p(em(spec$summary),
              style = "font-size:12px;opacity:0.7;margin:4px 0 4px;"),
            p(em(paste0("Note: percentages are calculated within each ", spec$noun, "'s own trial portfolio.")),
              style = "font-size:11px;opacity:0.6;margin:0 0 8px;font-style:italic;")
          )
        ))),
        lapply(spec$rows, function(row) do.call(fluidRow, lapply(row, plot_box)))))
    })

    compare_pal <- reactive({
      sel <- selected()
      t <- tc()
      setNames(
        colorRampPalette(c(t$frost1, t$orange, t$green, t$purple))(length(sel)),
        sel)
    })

    cmp_data <- reactive({
      req(length(selected()) >= 2)
      spec$data(filt(), selected())
    })

    output[[pid("phase")]] <- renderPlotly({
      req(length(selected()) >= 2)
      use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
      df <- cmp_data() %>%
        filter(!is.na(phase), nzchar(str_trim(phase))) %>%
        separate_rows(phase, sep = " / ") %>%
        mutate(phase = str_trim(phase)) %>%
        filter(phase %in% c("Phase I","Phase II","Phase III","Phase IV")) %>%
        count(!!grp, phase) %>%
        group_by(!!grp) %>%
        mutate(pct = round(n / sum(n) * 100, 1)) %>%
        ungroup() %>%
        mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
      validate(need(nrow(df) > 0, no_data("phase")))
      if (use_pct) {
        plot_ly(df, x = by, y = ~pct, color = ~phase,
                colors = plot_phase_cols(df$phase),
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = "% of Trials", range = list(0, 110)),
                     legend = list(orientation = "h", y = -0.25))
      } else {
        plot_ly(df, x = ~phase, y = ~n, color = by, colors = compare_pal(),
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "group",
                     xaxis = list(title = ""),
                     yaxis = list(title = "Trials"),
                     legend = list(orientation = "h", y = -0.25))
      }
    })

    output[[pid("status")]] <- renderPlotly({
      req(length(selected()) >= 2)
      use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
      df <- cmp_data() %>%
        filter(!is.na(status)) %>%
        count(!!grp, status) %>%
        group_by(!!grp) %>%
        mutate(pct = round(n / sum(n) * 100, 1)) %>%
        ungroup()
      validate(need(nrow(df) > 0, no_data("status")))
      if (use_pct) {
        plot_ly(df, x = by, y = ~pct, color = ~status,
                colors = plot_status_cols(df$status),
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "stack",
                     xaxis = list(title = ""),
                     yaxis = list(title = "% of Trials", range = list(0, 110)),
                     legend = list(orientation = "h", y = -0.25))
      } else {
        plot_ly(df, x = ~status, y = ~n, color = by, colors = compare_pal(),
                type = "bar", hoverinfo = "x+y+name") %>%
          plt_layout(barmode = "group",
                     xaxis = list(title = ""),
                     yaxis = list(title = "Trials"),
                     legend = list(orientation = "h", y = -0.25))
      }
    })

    # The plot only the country tab has: sponsor-type groups per country.
    if (identical(spec$extra, "sponsor_type")) {
      output$plot_cc_sponsor_type <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
        df <- cmp_data() %>%
          mutate(sponsor_type = factor(sponsor_type_group(sponsor_type), levels = SPONSOR_TYPE_GROUPS)) %>%
          count(Member_state, sponsor_type) %>%
          group_by(Member_state) %>%
          mutate(pct = round(n / sum(n) * 100, 1)) %>%
          ungroup()
        validate(need(nrow(df) > 0, no_data("sponsor type")))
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
    }

    output[[pid("organ")]] <- renderPlotly({
      req(length(selected()) >= 2)
      use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
      df <- cmp_data() %>%
        filter(!is.na(MEDDRA_organ_class)) %>%
        separate_rows(MEDDRA_organ_class, sep = " / ") %>%
        mutate(MEDDRA_organ_class = str_trim(MEDDRA_organ_class)) %>%
        filter(nzchar(MEDDRA_organ_class)) %>%
        count(!!grp, MEDDRA_organ_class) %>%
        group_by(!!grp) %>%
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
      validate(need(nrow(df) > 0, no_data("organ class")))
      x_col <- if (use_pct) ~pct else ~n
      x_lbl <- if (use_pct) "% of Trials" else "Trials"
      plot_ly(df,
              y = ~reorder(MEDDRA_organ_class, sort_val), x = x_col,
              color = by, colors = compare_pal(),
              type = "bar", orientation = "h", hoverinfo = "x+y+name") %>%
        plt_layout(barmode = "group",
                   xaxis = list(title = x_lbl),
                   yaxis = list(title = ""),
                   legend = list(orientation = "h", y = -0.2),
                   margin = list(l = 240))
    })

    # The plot only the sponsor tab has: the top 10 countries per sponsor.
    if (identical(spec$extra, "country")) {
      output$plot_compare_country <- renderPlotly({
        req(length(selected()) >= 2)
        use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
        df <- cmp_data() %>%
          filter(!is.na(Member_state)) %>%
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
        validate(need(nrow(df) > 0, no_data("country")))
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
    }

    output[[pid("pip")]] <- renderPlotly({
      req(length(selected()) >= 2)
      use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
      df <- cmp_data() %>%
        filter(!is.na(has_PIP)) %>%
        count(!!grp, has_PIP) %>%
        group_by(!!grp) %>%
        mutate(pct = round(n / sum(n) * 100, 1)) %>%
        ungroup()
      validate(need(nrow(df) > 0, no_data("PIP")))
      t <- tc()
      pip_pal <- c("Yes" = t$green, "No" = t$red, "Unknown" = t$yellow)
      y_col <- if (use_pct) ~pct else ~n
      y_lbl <- if (use_pct) "% of Trials" else "Trials"
      txt   <- if (use_pct) ~paste0(pct, "%") else ~as.character(n)
      plot_ly(df, x = by, y = y_col,
              color = ~has_PIP, colors = pip_pal,
              type = "bar", hoverinfo = "x+y+name") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = ""),
                   yaxis = list(title = y_lbl,
                                range = if (use_pct) list(0, 110) else NULL),
                   legend = list(orientation = "h", y = -0.2))
    })

    output[[pid("participants")]] <- renderPlotly({
      req(length(selected()) >= 2)
      use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
      levels_part <- c("1-9", "10-99", "100-999", "1,000-9,999", "10,000+")
      df <- cmp_data() %>%
        filter(!is.na(participants_planned), is.finite(participants_planned), participants_planned > 0) %>%
        mutate(participant_size = case_when(
          participants_planned < 10 ~ "1-9",
          participants_planned < 100 ~ "10-99",
          participants_planned < 1000 ~ "100-999",
          participants_planned < 10000 ~ "1,000-9,999",
          TRUE ~ "10,000+"
        )) %>%
        count(!!grp, participant_size) %>%
        group_by(!!grp) %>%
        mutate(pct = round(n / sum(n) * 100, 1)) %>%
        ungroup() %>%
        mutate(participant_size = factor(participant_size, levels = levels_part))
      validate(need(nrow(df) > 0, no_data("participant-size")))
      t <- tc()
      pal <- setNames(colorRampPalette(c(t$frost0, t$frost3, t$orange))(length(levels_part)), levels_part)
      y_col <- if (use_pct) ~pct else ~n
      y_lbl <- if (use_pct) "% of Trials with Participant Counts" else "Trials"
      plot_ly(df, x = by, y = y_col, color = ~participant_size, colors = pal,
              type = "bar", hoverinfo = "x+y+name") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = ""),
                   yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                   legend = list(orientation = "h", y = -0.25))
    })

    output[[pid("duration")]] <- renderPlotly({
      req(length(selected()) >= 2)
      df <- cmp_data() %>%
        filter(status == "Completed",
               !is.na(trial_duration_days), is.finite(trial_duration_days),
               trial_duration_days >= 0, trial_duration_days < 3650) %>%
        mutate(duration_months = trial_duration_days / 30.4375)
      validate(need(nrow(df) > 0, no_data("trial-duration")))
      plot_ly(df, x = by, y = ~duration_months,
              color = by, colors = compare_pal(),
              type = "box", boxpoints = "outliers",
              customdata = ~paste0(CT_number, "<br>", status_raw),
              hovertemplate = "%{customdata}<br>%{y:.1f} months<extra>%{x}</extra>") %>%
        plt_layout(xaxis = list(title = ""),
                   yaxis = list(title = "Trial duration (months)"),
                   showlegend = FALSE) %>%
        config(responsive = TRUE)
    })

    output[[pid("orphan")]] <- renderPlotly({
      req(length(selected()) >= 2)
      use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
      df <- cmp_data() %>%
        mutate(orphan_status = coalesce(is_orphan, "Unknown")) %>%
        count(!!grp, orphan_status) %>%
        group_by(!!grp) %>%
        mutate(pct = round(n / sum(n) * 100, 1)) %>%
        ungroup()
      validate(need(nrow(df) > 0, no_data("orphan designation")))
      t <- tc()
      pal <- c("Yes" = t$green, "No" = t$red, "Unknown" = t$yellow)
      y_col <- if (use_pct) ~pct else ~n
      y_lbl <- if (use_pct) "% of Trials" else "Trials"
      plot_ly(df, x = by, y = y_col, color = ~orphan_status, colors = pal,
              type = "bar", hoverinfo = "x+y+name") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = ""),
                   yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                   legend = list(orientation = "h", y = -0.25))
    })

    output[[pid("scope")]] <- renderPlotly({
      req(length(selected()) >= 2)
      use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
      levels_scope <- c("1", "2", "3-5", "6-9", "10+")
      df <- cmp_data() %>%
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
        count(!!grp, trial_scope) %>%
        group_by(!!grp) %>%
        mutate(pct = round(n / sum(n) * 100, 1)) %>%
        ungroup() %>%
        mutate(trial_scope = factor(trial_scope, levels = levels_scope))
      validate(need(nrow(df) > 0, no_data("trial-scope")))
      t <- tc()
      pal <- setNames(colorRampPalette(c(t$frost0, t$frost3, t$purple))(length(levels_scope)), levels_scope)
      y_col <- if (use_pct) ~pct else ~n
      y_lbl <- if (use_pct) "% of Trials" else "Trials"
      plot_ly(df, x = by, y = y_col, color = ~trial_scope, colors = pal,
              type = "bar", hoverinfo = "x+y+name") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = ""),
                   yaxis = list(title = y_lbl, range = if (use_pct) list(0, 110) else NULL),
                   legend = list(orientation = "h", y = -0.25, title = list(text = "# countries")))
    })

    output[[pid("year")]] <- renderPlotly({
      req(length(selected()) >= 2)
      df <- cmp_data() %>%
        filter(!is.na(analysis_year)) %>%
        mutate(year = analysis_year) %>%
        count(!!grp, year)
      validate(need(nrow(df) > 0, no_data("submission date")))
      plot_ly(df, x = ~year, y = ~n,
              color = by, colors = compare_pal(),
              type = "scatter", mode = "lines+markers",
              line = list(width = 2), marker = list(size = 6),
              text = rlang::new_formula(NULL, rlang::expr(paste0(!!grp, " ", year, "<br>", n, " trial(s)"))),
              hoverinfo = "text") %>%
        plt_layout(
          xaxis = list(title = "Year of first registration", dtick = 1, tickformat = "d"),
          yaxis = list(title = "Trials", rangemode = "tozero"),
          legend = list(orientation = "h", y = -0.2))
    })

    output[[pid("results")]] <- renderPlotly({
      req(length(selected()) >= 2)
      use_pct <- isTRUE(input[[spec$pct_input]] == "pct")
      df <- cmp_data() %>%
        filter(status == "Completed", !is.na(decision_date)) %>%
        { if ("has_results" %in% names(.))
            mutate(., results_status = ifelse(has_results, "Results reported", "No results reported"))
          else
            mutate(., results_status = "Unknown (rebuild cache)") } %>%
        count(!!grp, results_status) %>%
        group_by(!!grp) %>%
        mutate(total = sum(n), pct = round(n / total * 100, 1)) %>%
        ungroup()
      validate(need(nrow(df) > 0, no_data("completed trial")))
      t <- tc()
      pal <- c("Results reported"         = t$s_ongoing,
               "No results reported"      = t$s_other,
               "Unknown (rebuild cache)"  = t$yellow)
      y_col <- if (use_pct) ~pct else ~n
      y_lbl <- if (use_pct) "% of Completed Trials" else "Completed Trials"
      txt   <- if (use_pct) ~paste0(pct, "%") else ~as.character(n)
      plot_ly(df, x = by, y = y_col, color = ~results_status, colors = pal,
              type = "bar", hoverinfo = "x+y+name") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = ""),
                   yaxis = list(title = y_lbl,
                                range = if (use_pct) list(0, 110) else NULL),
                   legend = list(orientation = "h", y = -0.2))
    })
  })
}
