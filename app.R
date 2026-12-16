# ============================================================================
# app.R  (v0.22.7 — hidden Not Authorised trials are announced at the count and as a chip)
# ============================================================================

suppressPackageStartupMessages({
  library(shiny)
  library(shinydashboard)
  library(fresh)
  library(shinycssloaders)
  library(ctrdata)
  library(dplyr)
  library(tidyr)
  library(ggplot2)
  library(stringr)
  library(lubridate)
  library(DT)
  library(plotly)
  library(leaflet)
})


# ══════════════════════════════════════════════════════════════════════════════
# 1. CONFIGURATION
# ══════════════════════════════════════════════════════════════════════════════
try(setwd("/shiny_trials/shiny_trials"), silent = TRUE)

# The data layer in R/, loaded in the order R/load_all.R lists it: path settings
# and constants (R/config.R, which also sources the shared field spec), derived
# columns, MedDRA and PIP cleaning, countries, sponsor labels and overrides,
# filter choices and aliases, the filter state (apply, report, ?f= encoding),
# the cache build and load, and the startup load.
# Everything lands in globalenv, so nothing there can read what this file
# assigns (see R/load_all.R). rebuild_cache.R loads the same files.
source("R/load_all.R")
source_files(DATA_LAYER_FILES)

# The app layer, after it (app.R only): the theme, palettes and chart helpers,
# the trial-detail modal, the page's inline CSS/JS, the sidebar (its UI, the
# filters' server side, navigation), the PDF reports and one Shiny module per
# tab (R/mod_<tab>.R: <tab>_ui(id) and <tab>_server(id, ...)).
# The same scoping rule holds: what these files need is passed as arguments.
source_files(APP_LAYER_FILES)

# The startup load (R/startup.R): the trial table, the review queue and the two
# alias tables. app.R reads them from here; R/ functions get them as arguments.
APP_STATE <- load_app_state()
trials_data          <- APP_STATE$trials_data
sponsor_review_queue <- APP_STATE$sponsor_review_queue
SUBSTANCE_ALIASES    <- APP_STATE$substance_aliases
SPONSOR_ALIASES      <- APP_STATE$sponsor_aliases


# ══════════════════════════════════════════════════════════════════════════════
# 8. UI
# ══════════════════════════════════════════════════════════════════════════════

ui <- tagList(
  tags$head(tags$style(HTML(PRE_THEME_CSS))),
  dashboardPage(skin = "blue",
                    title = "EU Paediatric Trial Monitor",
                    dashboardHeader(title = tagList(
                      tags$head(
                        tags$title("EU Paediatric Trial Monitor"),
                        tags$link(rel = "icon", type = "image/svg+xml", href = "favicon.svg"),
                        tags$style(HTML(KPI_PRESET_CSS)),
                        tags$script(HTML(CLICK_HANDLERS_JS))
                      ),
                      icon("child"), " EU Paediatric Trial Monitor"
                    ), titleWidth = 300,
                    tags$li(class = "dropdown", id = "testing_banner_li",
                      tags$div(
                        style = "display:flex;align-items:center;gap:6px;font-size:12px;font-weight:600;color:#9A6400;background:#FCEEC6;border:1px solid #EBCB8B;border-radius:4px;padding:6px 10px;margin:9px 0;white-space:nowrap;",
                        icon("flask"),
                        tags$span("Testing phase — verify conclusions independently."),
                        tags$a(href = "mailto:ruben.vanpaemel@uzgent.be",
                               style = "color:#9A6400;text-decoration:underline;margin-left:2px;",
                               "Feedback")
                      )
                    ),
                    tags$li(class = "dropdown",
                      tags$a(id = "nav_subtitle", style = "cursor:default;font-size:13px;opacity:0.65;padding:15px 20px;pointer-events:none;",
                             "Browse and analyse clinical trials in EUCTR and CTIS with a focus on the pediatric population")
                    )),
                    sidebar_ui(),

                    dashboardBody(
                      # ── Loading overlay ──────────────────────────────────────
                      # Shown immediately (pure CSS) before Shiny/theme loads;
                      # hidden once Shiny is connected or the first render cycle is idle.
                      tags$head(tags$style(HTML(LOADING_OVERLAY_CSS))),
                      tags$div(id = "app-loading-overlay",
                        tags$div(class = "loading-title", "EU Paediatric Trial Monitor"),
                        tags$div(class = "loading-sub",
                          "Browse and analyse authorized paediatric clinical trials"),
                        tags$div(class = "loading-spinner")
                      ),
                      tags$script(HTML(LOADING_OVERLAY_JS)),
                      # ── End loading overlay ──────────────────────────────────
                      tags$head(tags$style(HTML(FILTER_SIDEBAR_CSS))),
                      uiOutput("active_theme"),
                      uiOutput("active_filters_row"),
                      tabItems(
                        tabItem(tabName="overview",
                                overview_ui("overview")
                        ),
                        tabItem(tabName="chartbuilder",
                                chartbuilder_ui("chartbuilder", trials_data)
                        ),
                        tabItem(tabName="data",
                                data_explorer_ui("data_explorer")
                        ),
                        tabItem(tabName="analytics_therapeutic",
                                therapeutic_ui("therapeutic")
                        ),
                        tabItem(tabName="analytics_geography",
                                geography_ui("geography")
                        ),
	                        tabItem(tabName="analytics_pip",
                                pip_ui("pip")
                        ),
                        tabItem(tabName="analytics_substances",
                                substances_ui("substances")
                        ),
	                        tabItem(tabName="migration",
                                migration_ui("migration")
	                        ),
	                        tabItem(tabName="analytics_sponsors",
                                sponsors_ui("sponsors")
                        ),
                        tabItem(tabName="analytics_general_stats",
                                general_stats_ui("general_stats")
                        ),
                        tabItem(tabName="phase",
                                phase_ui("phase")
                        ),
                        tabItem(tabName="map",
                                map_ui("map")
                        ),
                        tabItem(tabName="sponsor_compare",
                                uiOutput("sponsor_compare_tab_ui")
                        ),
                        tabItem(tabName="country_compare",
                                uiOutput("country_compare_tab_ui")
                        ),
                        tabItem(tabName="compliance",
                                compliance_ui("compliance")
                        ),
                        tabItem(tabName="about",
                                about_ui("about")
                        )
                      )
                    )
))

# ══════════════════════════════════════════════════════════════════════════════
# 9. SERVER
# ══════════════════════════════════════════════════════════════════════════════

server <- function(input, output, session) {
  rv <- reactiveValues(data = trials_data)
  # The trial table as a reactive, for the R/ server functions.
  data <- reactive(rv$data)

  tc <- reactive(THEMES[[input$theme_select]])
  output$active_theme <- renderUI({
    active_theme_ui(input$theme_select)
  })
  
  # The chart helpers built from the theme (R/theme.R).
  th <- chart_helpers(tc)
  provisional_shape <- th$provisional_shape
  provisional_note  <- th$provisional_note
  plt_layout        <- th$plt_layout
  register_cols     <- th$register_cols
  plot_status_cols  <- th$plot_status_cols
  plot_phase_cols   <- th$plot_phase_cols

  # The sidebar filters (R/sidebar.R): the filtered table, the filter state,
  # the ?f= link, badges, chips and reset. Their outputs and observers
  # register here in their old order; only the single-country toggle's
  # output and observer, which came just before the theme output, now follow it.
  filters <- filters_server(input, output, session, data = data,
                            sponsor_aliases = SPONSOR_ALIASES,
                            substance_aliases = SUBSTANCE_ALIASES)
  filt             <- filters$filt
  filter_state_raw <- filters$filter_state_raw

  # KPI cards, quick-start cards and presets (R/sidebar.R).
  nav_server(input, session, filters)

  # The Overview tab (R/mod_overview.R). Called after nav_server(), where the
  # tab's example questions were defined, so its row-click observer still
  # registers after the KPI/preset observers; the banner and KPI strip,
  # which came before nav_server(), now register here (outputs only).
  overview_server("overview", data = data, filt = filt, th = th)

  general_stats_server("general_stats", filt = filt, th = th)

  migration_server("migration", filt = filt, th = th)

  data_explorer_server("data_explorer", filt = filt)

  # The filter file handlers stay here, in their place among the server's
  # observers, rather than in filters_server(): registered there they would
  # move ahead of the KPI/preset and table-row observers.
  output$dl_filters<-downloadHandler(
    filename=function()paste0("filters_",Sys.Date(),".json"),
    content=function(f){
      settings <- isolate(filter_state_raw())
      jsonlite::write_json(settings,f,auto_unbox=TRUE)
    })

  # The PDF reports (R/reports.R), with the Chart Builder's data and chart
  # type. `chartbuilder` is assigned further down (chartbuilder_server());
  # these arguments are promises that reports_server() only evaluates when a
  # report is downloaded, long after the server function has run.
  reports_server(output, data = data, filters = filters,
                 explore_data = chartbuilder$explore_data,
                 chart_type = chartbuilder$chart_type)

  observeEvent(input$ul_filters,{
    req(input$ul_filters)
    tryCatch({
      s<-jsonlite::read_json(input$ul_filters$datapath,simplifyVector=TRUE)
      filters$restore(s)
    },error=function(e)showNotification(paste("Could not load filters:",e$message),type="error"))
  })
  
  therapeutic_server("therapeutic", filt = filt, th = th)
  
  geography_server("geography", filt = filt, th = th)


  pip_server("pip", data = data, filt = filt, th = th)

  # ── Active Substances tab ─────────────────────────────────────────────────
  substances_server("substances", filt = filt, th = th)

  phase_server("phase", filt = filt, th = th)

  # The Sponsors tab (R/mod_sponsors.R); the open tab and the sponsor
  # selection are passed in.
  sponsors_server("sponsors", filt = filt, sponsor_sel = filters$sponsor_sel,
                  active_tab = reactive(input$tabs), th = th)

  # ── Sponsor Comparison tab ────────────────────────────────────────────────
  output$sponsor_compare_tab_ui <- renderUI({
    n <- length(input$sponsor_filter)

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
      p(tags$b(input$sponsor_filter[[1]]), " is selected."),
      p("Select ", tags$b("one or two more sponsors"), " in the sidebar to start the comparison."),
      p(em("You can compare 2 or 3 sponsors at a time."), style = "color:#888;"))))

    if (n > 3) return(help_box("exclamation-triangle", icon_color = "#e67e22",
      title = "Too many sponsors selected", lines = tagList(
        p(paste0(n, " sponsors are currently selected.")),
        p("Narrow it down to ", tags$b("2 or 3"), " to enable the comparison."))))

    ttl <- paste(input$sponsor_filter, collapse = " vs. ")
    tagList(
      fluidRow(column(12,
        div(
          div(style = "display:flex; align-items:center; justify-content:space-between; flex-wrap:nowrap; gap:12px;",
            h3(style = "margin:0;", icon("exchange"), " ", ttl),
            div(style = "flex-shrink:0;",
              radioButtons("compare_pct", NULL,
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
            withSpinner(plotlyOutput("plot_compare_phase", height = "320px"), type = 6)),
        box(title = "Trial Status", status = "info", solidHeader = TRUE,
            width = 6, height = 400,
            withSpinner(plotlyOutput("plot_compare_status", height = "320px"), type = 6))
      ),
      fluidRow(
        box(title = "Top Organ Classes", status = "warning", solidHeader = TRUE,
            width = 12, height = 420,
            withSpinner(plotlyOutput("plot_compare_organ", height = "340px"), type = 6))
      ),
      fluidRow(
        box(title = "Trials by Country", status = "primary", solidHeader = TRUE,
            width = 8, height = 460,
            withSpinner(plotlyOutput("plot_compare_country", height = "380px"), type = 6)),
        box(title = "PIP Status", status = "info", solidHeader = TRUE,
            width = 4, height = 460,
            withSpinner(plotlyOutput("plot_compare_pip", height = "380px"), type = 6))
      ),
      fluidRow(
        box(title = "Participant Size", status = "primary", solidHeader = TRUE,
            width = 6, height = 420,
            withSpinner(plotlyOutput("plot_compare_participants", height = "340px"), type = 6)),
        box(title = "Trial Duration", status = "success", solidHeader = TRUE,
            width = 6, height = 420,
            withSpinner(plotlyOutput("plot_compare_duration", height = "340px"), type = 6))
      ),
      fluidRow(
        box(title = "Orphan Designation", status = "warning", solidHeader = TRUE,
            width = 6, height = 420,
            withSpinner(plotlyOutput("plot_compare_orphan", height = "340px"), type = 6)),
        box(title = "Trial Scope", status = "info", solidHeader = TRUE,
            width = 6, height = 445,
            withSpinner(plotlyOutput("plot_compare_scope", height = "320px"), type = 6),
            p(em("Trial scope = number of EEA countries in which a trial is registered. 1 = national only; 2 = two countries; 3–5, 6–9, 10+ = progressively multinational."),
              style = "font-size:11px;opacity:0.6;margin:6px 0 0;"))
      ),
      fluidRow(
        box(title = "Submissions per Year", status = "warning", solidHeader = TRUE,
            width = 12, height = 420,
            withSpinner(plotlyOutput("plot_compare_year", height = "340px"), type = 6))
      ),
      fluidRow(
        box(title = "Result Reporting (Completed Trials)", status = "success", solidHeader = TRUE,
            width = 12, height = 420,
            withSpinner(plotlyOutput("plot_compare_results", height = "340px"), type = 6))
      )
    )
  })

  compare_pal <- reactive({
    sponsors <- input$sponsor_filter
    t <- tc()
    setNames(
      colorRampPalette(c(t$frost1, t$orange, t$green, t$purple))(length(sponsors)),
      sponsors)
  })

  output$plot_compare_phase <- renderPlotly({
    req(length(input$sponsor_filter) >= 2)
    use_pct <- isTRUE(input$compare_pct == "pct")
    df <- sponsor_long(filt()) %>%
      filter(!is.na(phase), nzchar(str_trim(phase)),
             sponsor_label %in% input$sponsor_filter) %>%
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
    req(length(input$sponsor_filter) >= 2)
    use_pct <- isTRUE(input$compare_pct == "pct")
    df <- sponsor_long(filt()) %>%
      filter(!is.na(status), sponsor_label %in% input$sponsor_filter) %>%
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
    req(length(input$sponsor_filter) >= 2)
    use_pct <- isTRUE(input$compare_pct == "pct")
    df <- sponsor_long(filt()) %>%
      filter(!is.na(MEDDRA_organ_class),
             sponsor_label %in% input$sponsor_filter) %>%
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
    req(length(input$sponsor_filter) >= 2)
    use_pct <- isTRUE(input$compare_pct == "pct")
    df <- sponsor_long(filt()) %>%
      filter(!is.na(Member_state), sponsor_label %in% input$sponsor_filter) %>%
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
    req(length(input$sponsor_filter) >= 2)
    use_pct <- isTRUE(input$compare_pct == "pct")
    df <- sponsor_long(filt()) %>%
      filter(!is.na(has_PIP), sponsor_label %in% input$sponsor_filter) %>%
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
    req(length(input$sponsor_filter) >= 2)
    use_pct <- isTRUE(input$compare_pct == "pct")
    levels_part <- c("1-9", "10-99", "100-999", "1,000-9,999", "10,000+")
    df <- sponsor_long(filt()) %>%
      filter(sponsor_label %in% input$sponsor_filter,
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
    req(length(input$sponsor_filter) >= 2)
    df <- sponsor_long(filt()) %>%
      filter(sponsor_label %in% input$sponsor_filter,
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
    req(length(input$sponsor_filter) >= 2)
    use_pct <- isTRUE(input$compare_pct == "pct")
    df <- sponsor_long(filt()) %>%
      filter(sponsor_label %in% input$sponsor_filter) %>%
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
    req(length(input$sponsor_filter) >= 2)
    use_pct <- isTRUE(input$compare_pct == "pct")
    levels_scope <- c("1", "2", "3-5", "6-9", "10+")
    df <- sponsor_long(filt()) %>%
      filter(sponsor_label %in% input$sponsor_filter,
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
    req(length(input$sponsor_filter) >= 2)
    df <- sponsor_long(filt()) %>%
      filter(!is.na(analysis_year),
             sponsor_label %in% input$sponsor_filter) %>%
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
    req(length(input$sponsor_filter) >= 2)
    use_pct <- isTRUE(input$compare_pct == "pct")
    df <- sponsor_long(filt()) %>%
      filter(status == "Completed", !is.na(decision_date),
             sponsor_label %in% input$sponsor_filter) %>%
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

  # ── Country Comparison tab ─────────────────────────────────────────────────
  output$country_compare_tab_ui <- renderUI({
    n <- length(input$country_filter)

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
      p(tags$b(input$country_filter[[1]]), " is selected."),
      p("Select ", tags$b("one or two more countries"), " in the sidebar to start the comparison."),
      p(em("You can compare 2 or 3 countries at a time."), style = "color:#888;"))))

    if (n > 3) return(help_box("exclamation-triangle", icon_color = "#e67e22",
      title = "Too many countries selected", lines = tagList(
        p(paste0(n, " countries are currently selected.")),
        p("Narrow it down to ", tags$b("2 or 3"), " to enable the comparison."))))

    ttl <- paste(input$country_filter, collapse = " vs. ")
    tagList(
      fluidRow(column(12,
        div(
          div(style = "display:flex; align-items:center; justify-content:space-between; flex-wrap:nowrap; gap:12px;",
            h3(style = "margin:0;", icon("globe"), " ", ttl),
            div(style = "flex-shrink:0;",
              radioButtons("country_compare_pct", NULL,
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
            withSpinner(plotlyOutput("plot_cc_phase", height = "320px"), type = 6)),
        box(title = "Trial Status", status = "info", solidHeader = TRUE,
            width = 6, height = 400,
            withSpinner(plotlyOutput("plot_cc_status", height = "320px"), type = 6))
      ),
      fluidRow(
        box(title = "Sponsor Type", status = "warning", solidHeader = TRUE,
            width = 6, height = 400,
            withSpinner(plotlyOutput("plot_cc_sponsor_type", height = "320px"), type = 6)),
        box(title = "PIP Status", status = "info", solidHeader = TRUE,
            width = 6, height = 400,
            withSpinner(plotlyOutput("plot_cc_pip", height = "320px"), type = 6))
      ),
      fluidRow(
        box(title = "Top Organ Classes", status = "warning", solidHeader = TRUE,
            width = 12, height = 420,
            withSpinner(plotlyOutput("plot_cc_organ", height = "340px"), type = 6))
      ),
      fluidRow(
        box(title = "Participant Size", status = "primary", solidHeader = TRUE,
            width = 6, height = 420,
            withSpinner(plotlyOutput("plot_cc_participants", height = "340px"), type = 6)),
        box(title = "Trial Duration", status = "success", solidHeader = TRUE,
            width = 6, height = 420,
            withSpinner(plotlyOutput("plot_cc_duration", height = "340px"), type = 6))
      ),
      fluidRow(
        box(title = "Orphan Designation", status = "warning", solidHeader = TRUE,
            width = 6, height = 420,
            withSpinner(plotlyOutput("plot_cc_orphan", height = "340px"), type = 6)),
        box(title = "Trial Scope", status = "info", solidHeader = TRUE,
            width = 6, height = 445,
            withSpinner(plotlyOutput("plot_cc_scope", height = "320px"), type = 6),
            p(em("Trial scope = number of EEA countries in which a trial is registered. 1 = national only; 2 = two countries; 3–5, 6–9, 10+ = progressively multinational."),
              style = "font-size:11px;opacity:0.6;margin:6px 0 0;"))
      ),
      fluidRow(
        box(title = "Submissions per Year", status = "primary", solidHeader = TRUE,
            width = 12, height = 420,
            withSpinner(plotlyOutput("plot_cc_year", height = "340px"), type = 6))
      ),
      fluidRow(
        box(title = "Result Reporting (Completed Trials)", status = "success", solidHeader = TRUE,
            width = 12, height = 420,
            withSpinner(plotlyOutput("plot_cc_results", height = "340px"), type = 6))
      )
    )
  })

  country_compare_pal <- reactive({
    countries <- input$country_filter
    t <- tc()
    setNames(
      colorRampPalette(c(t$frost1, t$orange, t$green, t$purple))(length(countries)),
      countries)
  })

  cc_data <- reactive({
    req(length(input$country_filter) >= 2)
    filt() %>%
      filter(!is.na(Member_state)) %>%
      separate_rows(Member_state, sep = " / ") %>%
      mutate(Member_state = str_trim(Member_state)) %>%
      filter(Member_state %in% input$country_filter)
  })

  output$plot_cc_phase <- renderPlotly({
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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
    req(length(input$country_filter) >= 2)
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

  about_server("about")

  # The Map tab (R/mod_map.R). Its trial table, which came after the
  # Compliance tab, now registers with the rest of the tab (outputs only).
  map_server("map", filt = filt, age_group = filters$age_group, th = th)

  # The Chart Builder tab (R/mod_chartbuilder.R), with the update of its two
  # axis menus that the sidebar's choices observer used to send. Its chart
  # data and chart type go to the PDF report (reports_server() above).
  chartbuilder <- chartbuilder_server("chartbuilder", data = data, filt = filt,
                                      age_group = filters$age_group, th = th)

  # ── Compliance tab ────────────────────────────────────────────────────────
  compliance_server("compliance", filt = filt, th = th)
}

shinyApp(ui, server)
