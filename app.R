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
                                fluidRow(
                                  box(title="Top Sponsors / Companies",status="primary",solidHeader=TRUE,width=12,
                                      sliderInput("top_n_sponsor","Top N:",min=5,max=30,value=20),
                                      uiOutput("plot_top_sponsors_ui"))),
                                uiOutput("sponsor_portfolio_ui"),
                                fluidRow(
                                  box(title="Time from Submission to Decision (days)",status="info",solidHeader=TRUE,width=12,height=460,
                                      withSpinner(plotlyOutput("plot_decision_time",height="400px"),type=6))),
                                fluidRow(
                                  box(title="Days to Decision by Sponsor Type",status="warning",solidHeader=TRUE,width=6,height=460,
                                      withSpinner(plotlyOutput("plot_decision_time_sponsor",height="400px"),type=6)),
                                  box(title="Days Between First and Last Member State Decision in CTIS Multinational Trials",status="info",solidHeader=TRUE,width=6,
                                      withSpinner(plotlyOutput("plot_ctis_date_spread",height="400px"),type=6)))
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

  output$plot_decision_time <- renderPlotly({
    base <- filt() %>%
      filter(!is.na(days_to_decision), is.finite(days_to_decision),
             days_to_decision >= 0, days_to_decision < 3650)
    if (nrow(base) == 0) return(plotly_empty() %>% layout(
      title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
      annotations = list(text = "Adjust the sidebar filters to see data here.",
                         showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    df <- bind_rows(base, mutate(base, register = "All")) %>%
      mutate(register = factor(register, levels = c("EUCTR", "CTIS", "All")),
             log_days = log10(pmax(days_to_decision, 1)))
    t <- tc()
    pal <- c(register_cols(), All = t$purple)
    tick_vals <- c(1, 10, 30, 100, 365, 1000, 3650)
    plot_ly(df, x = ~register, y = ~log_days, color = ~register,
            colors = pal, type = "violin",
            box = list(visible = TRUE),
            meanline = list(visible = TRUE),
            points = "outliers",
            hoveron = "violins+boxes+points") %>%
      plt_layout(
        xaxis = list(title = "Register"),
        legend = list(orientation = "h", y = -0.2),
        showlegend = FALSE) %>%
      layout(yaxis = list(
        title = "Days (log10 scale)",
        tickvals = log10(tick_vals),
        ticktext = as.character(tick_vals)
      ))
  })

  output$plot_decision_time_sponsor <- renderPlotly({
    base <- filt() %>%
      filter(!is.na(days_to_decision), is.finite(days_to_decision),
             days_to_decision >= 0, days_to_decision < 3650) %>%
      mutate(log_days = log10(pmax(days_to_decision, 1)),
             sponsor_type = factor(sponsor_type_group(sponsor_type), levels = SPONSOR_TYPE_GROUPS))
    if (nrow(base) == 0) return(plotly_empty() %>% layout(
      title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
      annotations = list(text = "Adjust the sidebar filters to see data here.",
                         showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    tick_vals <- c(1, 10, 30, 100, 365, 1000, 3650)
    plot_ly(base, x = ~sponsor_type, y = ~log_days,
            color = ~register, colors = register_cols(),
            type = "box",
            boxpoints = "outliers") %>%
      plt_layout(
        xaxis = list(title = "Sponsor Type"),
        legend = list(orientation = "h", y = -0.2)) %>%
      layout(
        boxmode = "group",
        yaxis = list(
          title = "Days (log10 scale)",
          tickvals = log10(tick_vals),
          ticktext = as.character(tick_vals)
        ))
  })

  output$plot_ctis_date_spread <- renderPlotly({
    df <- filt() %>%
      filter(register == "CTIS", n_countries > 1,
             !is.na(decision_date_spread_days), is.finite(decision_date_spread_days)) %>%
      mutate(country_group = factor(
        case_when(
          n_countries == 2 ~ "2",
          n_countries == 3 ~ "3",
          n_countries == 4 ~ "4",
          n_countries >= 5 ~ "5+"),
        levels = c("2", "3", "4", "5+")))
    if (nrow(df) == 0) return(plotly_empty() %>% layout(
      title = list(text = "No multinational CTIS data for current filters", font = list(size = 14, color = "#888")),
      annotations = list(text = "Adjust the sidebar filters or check that CTIS multinational trials are included.",
                         showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    tick_vals <- c(1, 10, 100, 1000)
    df <- df %>% mutate(log_days = log10(pmax(decision_date_spread_days, 1)))
    plot_ly(df, x = ~country_group, y = ~log_days,
            type = "violin",
            box = list(visible = TRUE),
            meanline = list(visible = TRUE),
            points = "outliers",
            hoveron = "violins+boxes+points") %>%
      plt_layout(showlegend = FALSE) %>%
      layout(
        xaxis = list(title = "Number of Member States (countries participating in trial)"),
        yaxis = list(
          title = "Days (log10 scale)",
          tickvals = log10(tick_vals),
          ticktext = as.character(tick_vals)))
  })

  output$plot_top_sponsors_ui <- renderUI({
    h <- max(300, input$top_n_sponsor * 22 + 60)
    withSpinner(plotlyOutput("plot_top_sponsors", height = paste0(h, "px")), type = 6)
  })

  output$plot_top_sponsors <- renderPlotly({
    df <- sponsor_long(filt()) %>% filter(!is.na(sponsor_label))
    if(nrow(df)==0) return(plotly_empty()%>%layout(title=list(text="No data for current filters",font=list(size=14,color="#888")),annotations=list(text="Adjust the sidebar filters to see data here.",showarrow=FALSE,font=list(size=12,color="#aaa"))))
    t <- tc()
    sp <- df %>%
      group_by(sponsor_label) %>%
      summarise(
        n = n(),
        # Grouped first, so 2 academic + 2 hospital + 3 industry trials make a
        # Non-commercial sponsor (4 vs 3). Ties go to the first group in
        # SPONSOR_TYPE_GROUPS order.
        sponsor_type = {
          tbl <- table(factor(sponsor_type_group(sponsor_type), levels = SPONSOR_TYPE_GROUPS))
          names(tbl)[which.max(tbl)]
        },
        .groups = "drop"
      ) %>%
      arrange(desc(n)) %>%
      slice_head(n = input$top_n_sponsor) %>%
      mutate(sponsor_label = factor(sponsor_label, levels = rev(sponsor_label)))
    sp$sponsor_type <- factor(sp$sponsor_type, levels = intersect(SPONSOR_TYPE_GROUPS, sp$sponsor_type))
    pal <- sponsor_group_cols(t)
    plot_ly(sp, x = ~n, y = ~sponsor_label, color = ~sponsor_type, colors = pal,
            type = "bar", orientation = "h",
            customdata = ~paste0(sponsor_label, "<br>", n, " trial(s) — ", sponsor_type),
            hovertemplate = "%{customdata}<extra></extra>") %>%
      plt_layout(
        xaxis = list(title = "Number of Trials"),
        yaxis = list(title = "", tickfont = list(size = 11)),
        legend = list(orientation = "h", y = -0.15),
        margin = list(l = 180))
  })

  output$sponsor_portfolio_ui <- renderUI({
    n <- length(input$sponsor_filter)
    help_box <- function(icon_name, icon_color = "#3c8dbc", title, lines) {
      fluidRow(column(12, div(
        style = "padding:42px 20px;text-align:center;",
        tags$i(class = paste0("fa fa-", icon_name),
               style = paste0("font-size:42px;color:", icon_color, ";margin-bottom:14px;")),
        h3(title),
        tagList(lines))))
    }

    if (n == 0) return(help_box("building", title = "Sponsor Portfolio Over Time", lines = tagList(
      p("Select one sponsor in the sidebar to inspect its trial-level portfolio over time."),
      p(em("The portfolio view shows trial swimlanes and therapeutic-area bubbles."),
        style = "color:#888;"))))

    if (n > 1) return(help_box("building", icon_color = "#e67e22",
      title = "Single Sponsor Portfolio", lines = tagList(
        p(paste0(n, " sponsors are currently selected.")),
        p("Narrow the Sponsor / Company filter to one sponsor to show trial-level portfolio views."))))

    tagList(
      fluidRow(column(12,
        div(
          h3(style = "margin:0;", icon("stream"), " Sponsor Portfolio Over Time — ", input$sponsor_filter[[1]]),
          p(em("Each view keeps the current sidebar filters and shows individual trials for the selected sponsor."),
            style = "font-size:12px;opacity:0.7;margin:4px 0 8px;")
        )
      )),
      fluidRow(
        tabBox(id = "sponsor_portfolio_tabs", width = 12,
          tabPanel("Swimlane",
            withSpinner(plotlyOutput("plot_sponsor_swimlane", height = "480px"), type = 6)),
          tabPanel("Therapeutic Bubbles",
            withSpinner(plotlyOutput("plot_sponsor_bubble_area", height = "420px"), type = 6))
        )
      )
    )
  })

  sponsor_portfolio_data <- reactive({
    req(input$tabs == "analytics_sponsors")
    req(length(input$sponsor_filter) == 1)
    d <- sponsor_long(filt()) %>%
      filter(!is.na(sponsor_label), sponsor_label %in% input$sponsor_filter)

    empty_chr <- rep(NA_character_, nrow(d))
    unknown_chr <- rep("Unknown", nrow(d))
    get_chr <- function(nm) {
      if (nm %in% names(d)) as.character(d[[nm]]) else empty_chr
    }
    get_date <- function(nm) {
      if (nm %in% names(d)) as.Date(d[[nm]]) else as.Date(rep(NA_character_, nrow(d)))
    }

    trial_id <- dplyr::coalesce(
      get_chr("CT_number"),
      get_chr("canonical_trial_id"),
      get_chr("trial_base_id"),
      get_chr("_id")
    )
    title <- dplyr::coalesce(get_chr("Full_title"), trial_id)
    submission <- get_date("first_registration_date")
    member_state <- get_chr("Member_state")
    country_count <- vapply(member_state, function(x) {
      if (is.na(x) || !nzchar(str_trim(x))) return(NA_integer_)
      parts <- unique(str_trim(unlist(strsplit(x, " / ", fixed = TRUE))))
      length(parts[nzchar(parts)])
    }, integer(1))

    tibble(
      `_id` = get_chr("_id"),
      trial_id = trial_id,
      trial_title = title,
      trial_label = if_else(
        !is.na(trial_id) & nzchar(str_trim(trial_id)),
        trial_id,
        str_trunc(title, 42)
      ),
      register = dplyr::coalesce(get_chr("analysis_register"), get_chr("register"), unknown_chr),
      status = dplyr::coalesce(get_chr("status"), unknown_chr),
      phase = dplyr::coalesce(get_chr("phase"), unknown_chr),
      therapeutic_area = dplyr::coalesce(get_chr("MEDDRA_organ_class"), unknown_chr),
      condition = dplyr::coalesce(get_chr("MEDDRA_term"), unknown_chr),
      substance = dplyr::coalesce(get_chr("substance_label"), unknown_chr),
      pip = dplyr::coalesce(get_chr("has_PIP"), unknown_chr),
      countries = member_state,
      country_count = country_count,
      submission_date = submission,
      start_date = get_date("start_date"),
      decision_date = get_date("decision_date")
    ) %>%
      mutate(
        event_date = submission_date,
        hover = paste0(
          "<b>", htmltools::htmlEscape(str_trunc(trial_title, 120)), "</b><br>",
          "Trial: ", htmltools::htmlEscape(trial_label), "<br>",
          "Register: ", htmltools::htmlEscape(register), "<br>",
          "Status: ", htmltools::htmlEscape(status), "<br>",
          "Phase: ", htmltools::htmlEscape(phase), "<br>",
          "Area: ", htmltools::htmlEscape(therapeutic_area), "<br>",
          "Condition: ", htmltools::htmlEscape(condition), "<br>",
          "Substance: ", htmltools::htmlEscape(substance), "<br>",
          "Countries: ", htmltools::htmlEscape(dplyr::coalesce(countries, unknown_chr)), "<br>",
          "PIP: ", htmltools::htmlEscape(pip)
        )
      )
  })

  output$plot_sponsor_swimlane <- renderPlotly({
    req(input$tabs == "analytics_sponsors")
    req(length(input$sponsor_filter) == 1)
    df <- sponsor_portfolio_data() %>%
      mutate(
        span_start = dplyr::coalesce(start_date, submission_date),
        span_end = case_when(
          status == "Completed" & !is.na(decision_date) ~ decision_date,
          status %in% c("Ongoing", "Active", "Recruiting") ~ Sys.Date(),
          !is.na(decision_date) ~ decision_date,
          TRUE ~ as.Date(NA)
        ),
        span_end = if_else(!is.na(span_start) & !is.na(span_end) & span_end < span_start, span_start, span_end),
        duration_days = as.numeric(span_end - span_start),
        trial_axis = str_trunc(trial_label, 36),
        swim_hover = paste0(
          hover, "<br>",
          "Start: ", if_else(is.na(span_start), "Unknown", as.character(span_start)), "<br>",
          "End: ", if_else(is.na(span_end), "Unknown", as.character(span_end)), "<br>",
          "Duration: ", if_else(is.na(duration_days), "Unknown", paste0(round(duration_days), " days"))
        )
      ) %>%
      filter(!is.na(span_start), !is.na(span_end)) %>%
      arrange(desc(span_start))
    validate(need(nrow(df) > 0, "No start/end date data available for this sponsor."))

    pal <- plot_status_cols(df$status)
    df$trial_axis <- factor(df$trial_axis, levels = rev(unique(df$trial_axis)))
    plot_ly(df) %>%
      add_segments(x = ~span_start, xend = ~span_end,
                   y = ~trial_axis, yend = ~trial_axis,
                   color = ~status, colors = pal,
                   line = list(width = 7),
                   text = ~swim_hover, hoverinfo = "text") %>%
      add_markers(x = ~span_start, y = ~trial_axis,
                  color = ~status, colors = pal,
                  marker = list(size = 7),
                  text = ~swim_hover, hoverinfo = "text",
                  showlegend = FALSE) %>%
      plt_layout(
        xaxis = list(title = "Trial Timeline"),
        yaxis = list(title = "", automargin = TRUE, tickfont = list(size = 9)),
        legend = list(orientation = "h", y = -0.22),
        margin = list(l = 150))
  })

  output$plot_sponsor_bubble_area <- renderPlotly({
    req(input$tabs == "analytics_sponsors")
    req(length(input$sponsor_filter) == 1)
    df <- sponsor_portfolio_data() %>%
      filter(!is.na(event_date)) %>%
      mutate(
        country_count = if_else(is.na(country_count) | country_count < 1L, 1L, country_count)
      ) %>%
      separate_rows(therapeutic_area, sep = " / ") %>%
      separate_rows(phase, sep = " / ") %>%
      mutate(
        therapeutic_area = str_squish(therapeutic_area),
        phase = str_squish(phase)
      ) %>%
      filter(!is.na(therapeutic_area), nzchar(therapeutic_area))
    validate(need(nrow(df) > 0, "No therapeutic-area date data available for this sponsor."))

    phase_pal <- plot_phase_cols(df$phase)
    plot_ly(df,
            x = ~event_date, y = ~therapeutic_area,
            color = ~phase, colors = phase_pal,
            size = ~country_count, sizes = c(14, 44),
            type = "scatter", mode = "markers",
            marker = list(opacity = 0.78, line = list(width = 0.7, color = "white")),
            text = ~paste0(hover, "<br>Member States: ", country_count),
            hoverinfo = "text") %>%
      plt_layout(
        xaxis = list(title = "Submission Date"),
        yaxis = list(title = "Therapeutic Area", automargin = TRUE),
        legend = list(orientation = "h", y = -0.25),
        margin = list(l = 230))
  })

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
