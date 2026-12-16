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
                                compare_ui("sponsor_compare", COMPARE_SPECS$sponsor)
                        ),
                        tabItem(tabName="country_compare",
                                compare_ui("country_compare", COMPARE_SPECS$country)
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

  # The two comparison tabs (R/mod_compare.R): one module, two instances.
  compare_server("sponsor_compare", filt = filt, selected = filters$sponsor_sel,
                 spec = COMPARE_SPECS$sponsor, th = th)
  compare_server("country_compare", filt = filt, selected = filters$country_sel,
                 spec = COMPARE_SPECS$country, th = th)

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
