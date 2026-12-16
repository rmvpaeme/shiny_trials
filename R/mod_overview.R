# The Overview tab: the "no data" banner, the KPI cards, the quick-start cards,
# the example questions and the five most recently authorized trials (a row
# click opens the trial-detail modal).
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; output ids go
# through ns(). The KPI cards (kpi_total, kpi_ongoing, kpi_completed, kpi_pip),
# the quick-start cards (.qs-card with data-tab) and the example questions
# (.preset-btn with data-preset) keep their literal DOM ids and attributes: the
# header's click handlers (CLICK_HANDLERS_JS in R/ui_assets.R) match them and
# send the root inputs vb_click, nav_to_tab and preset_click, which
# nav_server() (R/sidebar.R) handles. The KPI strip's output id is now
# overview-kpi_strip, so the small-screen CSS rule in R/ui_assets.R that lays
# its cards out two per row names that id. The trial table is data() (was
# rv$data). DT reports the row selection on the module's own input
# (overview-recent_trials_table_rows_selected).
#
# overview_ui(id)                      the tab's content, inside tabItem(tabName = "overview")
# overview_server(id, data, filt, th)
#   data  the trial table, a reactive (NULL when no data is loaded)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$no_data_banner, kpi_strip, overview_footer and
# recent_trials_table, and the observer that opens trial_detail_modal()
# (R/trial_modal.R) for the selected row.
overview_ui <- function(id) {
  ns <- NS(id)
  tagList(
    uiOutput(ns("no_data_banner")),
    uiOutput(ns("kpi_strip")),

    fluidRow(column(12,
      tags$div(class="analytics-section-header", icon("compass"), " Explore the Dashboard")
    )),
    fluidRow(column(12,
      tags$div(class = "qs-grid",
        tags$div(class="qs-card", `data-tab`="analytics_general_stats",
          tags$div(class="qs-icon", icon("chart-pie")),
          tags$strong("General Statistics"),
          tags$p("Completion and participant distributions")),
        tags$div(class="qs-card", `data-tab`="chartbuilder",
          tags$div(class="qs-icon", icon("chart-line")),
          tags$strong("Chart Builder"),
          tags$p("Build a custom chart from any variable")),
        tags$div(class="qs-card", `data-tab`="map",
          tags$div(class="qs-icon", icon("map")),
          tags$strong("Map"),
          tags$p("See trial distribution across member states")),
        tags$div(class="qs-card", `data-tab`="analytics_therapeutic",
          tags$div(class="qs-icon", icon("stethoscope")),
          tags$strong("Therapeutic Areas"),
          tags$p("Top MedDRA organ classes and conditions")),
        tags$div(class="qs-card", `data-tab`="analytics_geography",
          tags$div(class="qs-icon", icon("globe")),
          tags$strong("Geography"),
          tags$p("Trial distribution across EU member states")),
        tags$div(class="qs-card", `data-tab`="analytics_pip",
          tags$div(class="qs-icon", icon("file-medical")),
          tags$strong("PIP Analysis"),
          tags$p("Inspect PIP waiver evidence, ambiguity, and trends")),
        tags$div(class="qs-card", `data-tab`="migration",
          tags$div(class="qs-icon", icon("route")),
          tags$strong("Register Migration"),
          tags$p("Track EUCTR-era records now sourced from CTIS")),
        tags$div(class="qs-card", `data-tab`="analytics_sponsors",
          tags$div(class="qs-icon", icon("building")),
          tags$strong("Sponsors"),
          tags$p("Top sponsors and time-to-decision analytics")),
        tags$div(class="qs-card", `data-tab`="phase",
          tags$div(class="qs-icon", icon("flask")),
          tags$strong("Phase Analytics"),
          tags$p("Phase distribution and completion by phase")),
        tags$div(class="qs-card", `data-tab`="sponsor_compare",
          tags$div(class="qs-icon", icon("exchange")),
          tags$strong("Sponsor Comparison"),
          tags$p("Compare trial portfolios across sponsors")),
        tags$div(class="qs-card", `data-tab`="country_compare",
          tags$div(class="qs-icon", icon("globe")),
          tags$strong("Country Comparison"),
          tags$p("Compare trial activity across countries")),
        tags$div(class="qs-card", `data-tab`="compliance",
          tags$div(class="qs-icon", icon("file-medical-alt")),
          tags$strong("Result Reporting"),
          tags$p("Track result reporting")),
      )
    )),
    uiOutput(ns("overview_footer")),
    fluidRow(
      box(title="5 Most Recently Authorized Trials", status="warning",
          solidHeader=TRUE, width=12,
          withSpinner(DT::dataTableOutput(ns("recent_trials_table"), height="auto"), type=6)))
  )
}

overview_server <- function(id, data, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc <- th$tc

    output$no_data_banner <- renderUI({
      if(is.null(data()))
        div(class="text-center",style="padding:40px;",
            h3(icon("database")," No data loaded"),
            p("Run ",tags$code("update_data.R")," to populate the database."))
    })

    output$kpi_strip <- renderUI({
      t <- tc()
      n_total     <- if (is.null(data())) 0 else nrow(filt())
      n_ongoing   <- if (is.null(data())) 0 else sum(filt()$status == "Ongoing",   na.rm = TRUE)
      n_completed <- if (is.null(data())) 0 else sum(filt()$status == "Completed", na.rm = TRUE)
      n_pip       <- if (is.null(data())) 0 else sum(filt()$has_PIP == "Yes",       na.rm = TRUE)
      make_kpi <- function(id, val, label, ico, col) {
        tags$div(id = id, class = "kpi-card",
          style = sprintf("background:%s;border-top:none;", col),
          tags$div(class = "kpi-icon", style = "color:rgba(255,255,255,0.8);", icon(ico)),
          tags$div(class = "kpi-val",  style = "color:#fff;", format(val, big.mark = ",")),
          tags$div(class = "kpi-lbl",  style = "color:rgba(255,255,255,0.9);", label)
        )
      }
      tagList(
        fluidRow(style = "margin:0 -6px 4px;",
          column(3, style = "padding:0 6px;", make_kpi("kpi_total",     n_total,     "Total Trials", "flask",        t$frost3)),
          column(3, style = "padding:0 6px;", make_kpi("kpi_ongoing",   n_ongoing,   "Ongoing",      "play-circle",  t$s_ongoing)),
          column(3, style = "padding:0 6px;", make_kpi("kpi_completed", n_completed, "Completed",    "check-circle", t$s_completed)),
          column(3, style = "padding:0 6px;", make_kpi("kpi_pip",       n_pip,       "With PIP",     "child",        t$purple))
        ),
        tags$p("Click any card to filter the dashboard by that group.",
               style = sprintf("font-size:11px;opacity:0.55;text-align:right;margin-top:2px;margin-bottom:14px;color:%s;", t$fg1))
      )
    })

    output$overview_footer <- renderUI({
      t <- tc()
      make_question <- function(label, preset_id, hint = NULL) {
        tags$button(
          class = "preset-btn example-q-btn",
          `data-preset` = preset_id,
          style = sprintf("color:%s;border-color:%s;", t$fg0, t$frost2),
          tagList(
            label,
            if (!is.null(hint)) tags$span(class = "example-q-hint", hint)
          )
        )
      }
      fluidRow(column(12,
        tags$div(style = sprintf("background:%s;border-radius:8px;padding:14px 16px;margin-bottom:14px;", t$bg1),
          tags$div(class = "preset-section-label", style = sprintf("color:%s;", t$fg1),
                   icon("lightbulb"), " Example Questions (click to search)"),
          tags$div(
            make_question("Which trials have been authorized in the last 12 months?",
                          "last_12m"),
            make_question("What are the ongoing trials for neuroblastoma in Belgium?",
                          "neuroblastoma_belgium"),
            make_question("How is the evolution of the PIPs in the past 10 years?",
                          "pip_10y"),
            make_question('How does the portfolio of Novartis differ between paediatrics and adults?',
                          "novartis_compare",
                          hint = 'Apply the filter, then press “Compare Paediatric vs Adult” in the side panel'),
            make_question('How do the clinical trials between Belgium and Croatia differ?',
                          "belgium_croatia_compare"),
            make_question('How does the portfolio of GSK, Novartis and Roche compare?',
                          "gsk_novartis_compare")
          )
        )
      ))
    })

    recent_trials_src <- reactive({
      req(data())
      filt() %>%
        filter(!is.na(decision_date)) %>%
        arrange(desc(decision_date)) %>%
        head(5)
    })

    output$recent_trials_table <- DT::renderDataTable({
      df <- recent_trials_src() %>%
        mutate(`CT Number` = case_when(
          register == "EUCTR" ~ paste0('<a href="https://www.clinicaltrialsregister.eu/ctr-search/trial/', CT_number, '/', str_extract(`_id`, "[A-Z]{2,3}$"), '" target="_blank">', CT_number, '</a>'),
          register == "CTIS"  ~ { ct1 <- str_trim(str_split_fixed(CT_number, " / ", 2)[, 1]); paste0('<a href="https://euclinicaltrials.eu/ctis-public/view/', ct1, '" target="_blank">', ct1, '</a>') },
          TRUE ~ CT_number)) %>%
        select(`CT Number`, Full_title, decision_date) %>%
        rename(Title = Full_title, Authorized = decision_date)
      validate(need(nrow(df) > 0, "No authorization date information available."))
      datatable(df, rownames = FALSE, class = "compact stripe hover", escape = FALSE,
                selection = list(mode = "single", target = "row"),
                options = list(pageLength = 5, scrollX = TRUE, dom = "t",
                               columnDefs = list(list(width = "500px", targets = 1))))
    })

    observeEvent(input$recent_trials_table_rows_selected, {
      idx <- input$recent_trials_table_rows_selected
      req(length(idx) == 1)
      showModal(trial_detail_modal(recent_trials_src()[idx, ]))
    })
  })
}
