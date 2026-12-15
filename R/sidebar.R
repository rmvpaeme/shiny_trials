# The sidebar: its UI, the filters' server side, and navigation from the page.
#
# App layer (APP_LAYER_FILES): needs shiny and shinydashboard attached by
# app.R. Sourced into globalenv, so these functions get the trial table and
# the alias tables as arguments; they never read what app.R assigns.

# ── The sidebar ──────────────────────────────────────────────────────────────
#
# The tab menu, the comparison-report button, the trial count, and the
# Filters / Tools tabset. The filter input ids are NOT namespaced: shared
# ?f= links and saved filter files are keyed on them (FILTER_KEYS). Moved
# verbatim from the ui in app.R.
sidebar_ui <- function() {
  dashboardSidebar(width = 300,
                   sidebarMenu(id = "tabs",
                               menuItem("Overview",tabName="overview",icon=icon("dashboard")),
                               menuItem("Chart Builder",tabName="chartbuilder",icon=icon("chart-line")),
                               menuItem("Map",tabName="map",icon=icon("map")),
                               menuItem("Data Explorer",tabName="data",icon=icon("table")),
                               menuItem("Analysis",icon=icon("chart-bar"),startExpanded=FALSE,
                                 menuSubItem("General Statistics",tabName="analytics_general_stats",icon=icon("chart-pie")),
                                 menuSubItem("Active Substances",tabName="analytics_substances",icon=icon("pills")),
	                                                   menuSubItem("Geography",tabName="analytics_geography",icon=icon("globe")),
                                 menuSubItem("Phase Analytics",tabName="phase",icon=icon("flask")),
	                                                   menuSubItem("PIP Analysis",tabName="analytics_pip",icon=icon("file-medical")),
	                                                   menuSubItem("Register Migration",tabName="migration",icon=icon("route")),
                                 menuSubItem("Result Reporting",tabName="compliance",icon=icon("file-medical-alt")),
	                                                   menuSubItem("Sponsors",tabName="analytics_sponsors",icon=icon("building")),
	                                                   menuSubItem("Therapeutic Areas",tabName="analytics_therapeutic",icon=icon("stethoscope"))
                               ),
                               menuItem("Compare Data",icon=icon("balance-scale"),startExpanded=FALSE,
                                 menuSubItem("Country Comparison",tabName="country_compare",icon=icon("globe")),
                                 menuSubItem("Sponsor Comparison",tabName="sponsor_compare",icon=icon("exchange-alt"))
                               ),
                               menuItem("About",tabName="about",icon=icon("info-circle"))),
                   tags$div(style="padding:10px 14px 6px;",
                     downloadButton(
                       "dl_comparison_report_sidebar",
                       tagList(icon("exchange"), " Compare Paediatric vs Adult"),
                       class = "btn btn-info btn-block",
                       style = "width:100%;font-size:13px;font-weight:600;padding:9px 12px;",
                       title = "Generate a side-by-side comparison report: Paediatric vs Adult"
                     ),
                     tags$p(style="font-size:10px;opacity:0.6;margin:4px 0 0;text-align:center;",
                            "Generates a PDF comparing paediatric vs adult trials under the current filters")
                   ),
                   uiOutput("trial_count_bar"),
                   tags$div(class="sidebar-tabset",
                     tabsetPanel(id="sidebar_tabs",
                       tabPanel("Filters",
                         tags$div(class="filter-groups",
                           selectInput("age_group_filter","Age Group:",
                                       choices=c("< 18 years","≥ 18 years","All"),selected="< 18 years"),
                           tags$p(class="age-group-hint",
                             "Trials enrolling all ages appear under both filters."),
                           tags$details(open=NA,
                             tags$summary(style="display:flex;justify-content:space-between;align-items:center;",
                               "Search & Date", uiOutput("badge_search_date", inline=TRUE)),
                             dateRangeInput("date_range","First Registration Date:",
                                            start="2004-01-01",end=Sys.Date(),format="yyyy-mm-dd"),
                             textInput("text_search","Free-text search:",placeholder="e.g. neuroblastoma\u2026"),
                             # searchField also covers the hidden `alias` column, so a raw
                             # register string finds the normalised entry — see
                             # choices_with_aliases().
                             selectizeInput("product_search","Product / Substance:",
                                            choices=NULL,multiple=TRUE,
                                            options=list(placeholder="All products / substances",
                                                         searchField=c("label","alias")))
                           ),
                           tags$details(open=NA,
                             tags$summary(style="display:flex;justify-content:space-between;align-items:center;",
                               "Geography & Sponsor", uiOutput("badge_geo_sponsor", inline=TRUE)),
                             selectizeInput("country_filter","Country / Member State:",
                                            choices=NULL,multiple=TRUE,options=list(placeholder="All countries")),
                             uiOutput("mononational_btn_ui"),
                             selectizeInput("sponsor_filter","Sponsor / Company:",
                                            choices=NULL,multiple=TRUE,
                                            options=list(placeholder="All sponsors",
                                                         searchField=c("label","alias")))
                           ),
                           tags$details(
                             tags$summary(style="display:flex;justify-content:space-between;align-items:center;",
                               tags$span("Trial", tags$span(" (click to expand)", style="font-size:10px;opacity:0.6;font-weight:normal;")), uiOutput("badge_trial", inline=TRUE)),
                             selectizeInput("status_filter","Trial Status:",
                                            choices=STATUS_CHOICES,selected=STATUS_DEFAULT,
                                            multiple=TRUE,options=list(placeholder="All statuses")),
                             selectizeInput("register_filter","Source Register:",
                                            choices=c("EUCTR","CTIS"),selected=c("EUCTR","CTIS"),
                                            multiple=TRUE,options=list(placeholder="All registers")),
                             selectizeInput("phase_filter","Trial Phase:",
                                            choices=NULL,multiple=TRUE,options=list(placeholder="All phases")),
                             selectInput("pip_filter","Part of PIP:",
                                         choices=c("All","Yes","No","Unknown"),selected="All"),
                             selectInput("orphan_filter","Orphan Designation:",
                                         choices=c("All","Yes","No","Unknown"),selected="All"),
                             tags$p(style="font-size:10px;opacity:0.65;margin-top:-6px;",
                               "PIP: CTIS lists PIPs, so a trial with none is “No”; EudraCT can also be “Unknown”. Orphan: any product designated."),
                             selectInput("covid_filter","COVID-19 trials:",
                                         choices=c("All","Exclude","Only"),selected="All")
                           ),
                           tags$details(
                             tags$summary(style="display:flex;justify-content:space-between;align-items:center;",
                               tags$span("Therapeutic Area", tags$span(" (click to expand)", style="font-size:10px;opacity:0.6;font-weight:normal;")), uiOutput("badge_therapeutic", inline=TRUE)),
                             selectizeInput("organ_class_filter","MedDRA Organ Class:",
                                            choices=NULL,multiple=TRUE,options=list(placeholder="All organ classes")),
                             selectizeInput("condition_filter","Condition / MedDRA Term:",
                                            choices=NULL,multiple=TRUE,options=list(placeholder="Type to search\u2026"))
                           )
                         )
                       ),
                       tabPanel("Tools",
                         tags$div(style="padding:10px 12px;",
                           tags$p(tags$b("Save / restore filters"), style="font-size:11px;margin-bottom:6px;"),
                           downloadButton("dl_filters", " Save",
                                          class="btn-sm btn-primary sidebar-tool-btn",
                                          style="margin-bottom:8px;",
                                          title="Save filters as JSON"),
                           tags$button(tagList(icon("upload"), " Load"),
                             class="btn btn-default btn-sm sidebar-tool-btn",
                             onclick="document.getElementById('ul_filters').click();",
                             title="Load filters from JSON"),
                           div(style="display:none;",
                             fileInput("ul_filters",NULL,accept=".json")),
                           tags$hr(style="margin:8px 0;"),
                           tags$p(tags$b("Report"), style="font-size:11px;margin-bottom:6px;"),
                           downloadButton("dl_report", " Download PDF",
                                          class="btn-sm btn-warning",
                                          style="width:100%;margin-bottom:8px;"),
                           downloadButton("dl_comparison_report", " Compare Paediatric vs Adult",
                                          class="btn-sm btn-info",
                                          style="width:100%;margin-bottom:8px;",
                                          title="Compare current filters: Paediatric vs Adult, with statistical tests"),
                           tags$hr(style="margin:8px 0;"),
                           tags$p(tagList(icon("palette"), tags$b(" Appearance")), style="font-size:11px;margin-bottom:6px;"),
                           selectInput("theme_select", NULL,
                                       choices = c("Light" = "Nord Light"),
                                       selected = "Nord Light"),
                           tags$hr(style="margin:8px 0;"),
                           textOutput("data_info")%>%tagAppendAttributes(style="font-size:11px;opacity:0.75;")
                         )
                       )
                     )
                   )
  )
}

# ── The sidebar filters' server side ─────────────────────────────────────────
#
# filters_server(input, output, session, data, sponsor_aliases, substance_aliases)
#
# A plain function on the ROOT session, not a module: the filter state is
# keyed on the sidebar input ids (FILTER_KEYS in R/filters.R), which every
# shared ?f= link and saved filter file uses, so those ids stay un-namespaced.
# Called once from server(). Owns the sidebar filters: the single-country
# toggle, the data-driven choices, the ?f= restore and rewrite, the trial count
# bar and its "Include them" link (input$show_not_authorised), the filter
# badges, the active-filter chips and "Reset all", and data_info.
#
#   data               a reactive returning the trial table (or NULL)
#   sponsor_aliases,   the alias lookups from the startup load
#   substance_aliases  (app.R's SPONSOR_ALIASES / SUBSTANCE_ALIASES)
#
# Returns a list:
#   filt()              the trial table with every sidebar filter applied
#   filter_state_raw()  the filter state (a list keyed on FILTER_KEYS), undebounced
#   mono_active         reactiveVal: the single-EEA-country toggle
#   restore(s)          apply a whole filter state (?f= link, filter file)
#   reset()             every filter back to its default
#   set_filters(...)    a partial update, e.g. set_filters(status_filter = "Ongoing")
#   age_group(), sponsor_sel(), country_sel()   the age group, sponsor and
#                       country selections, for the tabs that read them
#
# Moved verbatim from server() in app.R, except that the trial table is data()
# (was rv$data) and the alias tables are arguments; set_filters() and the
# three selection reactives are new. The statements keep their order, so the
# observers register in the order they always did.
filters_server <- function(input, output, session, data, sponsor_aliases, substance_aliases) {

  mono_active <- reactiveVal(FALSE)

  output$mononational_btn_ui <- renderUI({
    active <- mono_active()
    actionButton("mono_btn",
      tagList(icon("map-marker-alt", style="font-size:11px;margin-right:5px;"),
              if (active) "Single EEA country only ✓" else "Single EEA country only (click to enable)"),
      class = paste0("btn-sm sidebar-mono-btn", if (active) " active" else ""),
      style = paste0(
        "width:100%;margin:4px 0 6px;text-align:left;font-size:12px;",
        "border-radius:4px;transition:all 0.15s;",
        if (active) "background:#3c8dbc;color:#fff;border-color:#3c8dbc;"
        else "background:rgba(255,255,255,0.06);color:inherit;border-color:rgba(255,255,255,0.18);"
      )
    )
  })

  observeEvent(input$mono_btn, { mono_active(!mono_active()) })

  # The six sidebar selectize inputs whose choices come from the data
  # (choices=NULL in the UI, server-side search). Each update re-sends the
  # choices: the browser then CLEARS the box and fetches the choices from one
  # data object per input, which the next update for that input replaces.
  # The server includes the selected values in what it returns only when they
  # were passed in that same call, and otherwise only the first 1,000
  # (selectize's maxOptions). So a selection can be applied only together with
  # its choices, in the LAST update the input receives:
  #   * the startup observer below sends the choices once (it depends on
  #     data() only; it used to also read input$explore_x/explore_group, so
  #     it ran again after startup and wiped every selection);
  #   * restore_filter_settings() sends choices + selection in one call.
  # Before, a restore set a pending value that re-ran the startup observer
  # with the selection and then, clearing it, once more without: the last
  # data object had no selection, and sponsors and products (over 1,000
  # choices) never came back from a ?f= link or a filter file.
  dynamic_filter_choices <- reactive({
    req(data())
    list(organ_class_filter = extract_choices(data()$MEDDRA_organ_class),
         condition_filter   = extract_choices(data()$MEDDRA_term),
         country_filter     = extract_choices(data()$Member_state, sep = " / "),
         phase_filter       = extract_choices(data()$phase),
         sponsor_filter     = sponsor_filter_choices(data(), sponsor_aliases),
         product_search     = substance_filter_choices(data(), substance_aliases))
  })
  update_dynamic_filters <- function(s = NULL) {
    ch <- dynamic_filter_choices()
    for (id in names(ch))
      updateSelectizeInput(session, id, choices = ch[[id]],
                           selected = if (has_filter_values(s[[id]])) as.character(s[[id]]) else NULL,
                           server = TRUE)
  }

  observe({
    req(data())
    update_dynamic_filters()
    x_choices <- chart_dimension_choices(data())
    grp_choices <- chart_dimension_choices(data(), include_none = TRUE)
    cur_x <- isolate(input$explore_x); cur_grp <- isolate(input$explore_group)
    updateSelectInput(session, "explore_x",
                      choices = x_choices,
                      selected = if (isTruthy(cur_x) && cur_x %in% unname(x_choices))
                        cur_x else "analysis_year")
    updateSelectInput(session, "explore_group",
                      choices = grp_choices,
                      selected = if (isTruthy(cur_grp) && cur_grp %in% unname(grp_choices))
                        cur_grp else "None")
  })

  # The default date range: earliest first-registration date in the data to
  # today (2004-01-01 to today with no dates). Set at startup, by "Reset all",
  # and compared against by the badge and the active-filter chips.
  default_date_range <- reactive({
    d <- data()$first_registration_date
    d <- d[!is.na(d)]
    c(if (length(d) > 0) min(d) else as.Date("2004-01-01"), Sys.Date())
  })
  
  make_filter_settings <- function() {
    list(
      status_filter        = input$status_filter,
      register_filter      = input$register_filter,
      date_range           = if (!is.null(input$date_range)) unname(as.character(input$date_range)) else character(0),
      organ_class_filter   = input$organ_class_filter,
      condition_filter     = input$condition_filter,
      country_filter       = input$country_filter,
      phase_filter         = input$phase_filter,
      pip_filter           = input$pip_filter,
      orphan_filter        = input$orphan_filter,
      covid_filter         = input$covid_filter,
      age_group_filter     = input$age_group_filter,
      sponsor_filter       = input$sponsor_filter,
      text_search          = input$text_search,
      product_search       = input$product_search,
      mononational_filter  = mono_active()
    )
  }

  restore_filter_settings <- function(s) {
    # The six data-driven selectize inputs get their selection together with
    # their choices (see update_dynamic_filters()); every one is re-sent, so
    # a key missing from `s` clears that box, as a fresh session would.
    update_dynamic_filters(s)
    if (!is.null(s$status_filter))
      updateSelectizeInput(session, "status_filter", selected = s$status_filter)
    if (!is.null(s$register_filter))
      updateSelectizeInput(session, "register_filter", selected = s$register_filter)
    if (!is.null(s$date_range) && length(s$date_range) == 2)
      updateDateRangeInput(session, "date_range", start = s$date_range[1], end = s$date_range[2])
    if (!is.null(s$pip_filter))
      updateSelectInput(session, "pip_filter", selected = s$pip_filter)
    if (!is.null(s$orphan_filter))
      updateSelectInput(session, "orphan_filter", selected = s$orphan_filter)
    if (!is.null(s$covid_filter))
      updateSelectInput(session, "covid_filter", selected = s$covid_filter)
    if (!is.null(s$age_group_filter))
      updateSelectInput(session, "age_group_filter", selected = s$age_group_filter)
    if (!is.null(s$text_search))
      updateTextInput(session, "text_search", value = s$text_search)
    if (!is.null(s$mononational_filter))
      mono_active(isTRUE(s$mononational_filter))
  }

  filter_state_raw <- reactive(make_filter_settings())

  filt <- reactive({
    req(data())
    apply_trial_filters(data(), filter_state_raw(), include_age = TRUE)
  })

  # ── URL-based state ──────────────────────────────────────────────────────
  # Restore filters from ?f= query param once data is loaded
  observeEvent(data(), {
    # The default date range first, in the same observer as the restore, so
    # a restored range always comes after it. (It used to be set by the
    # choices observer, which re-ran after a restore and overwrote the
    # restored range with the default.)
    dr <- default_date_range()
    updateDateRangeInput(session, "date_range", start = dr[1], end = dr[2])
    qs <- parseQueryString(session$clientData$url_search)
    if (!is.null(qs$f) && nzchar(qs$f)) {
      tryCatch({
        s <- decode_filter_state(qs$f)
        restore_filter_settings(s)
      }, error = function(e) message("URL state restore failed: ", e$message))
    }
  }, once = TRUE, ignoreNULL = TRUE)

  # Debounced filter state -> encode to URL
  filter_state <- filter_state_raw %>% debounce(1000)

  observe({
    fs <- filter_state()
    tryCatch({
      encoded <- encode_filter_state(fs)
      updateQueryString(paste0("?f=", encoded), mode = "replace", session = session)
    }, error = function(e) NULL)
  })

  # ── Trial count bar ───────────────────────────────────────────────────────
  output$trial_count_bar <- renderUI({
    req(data())
    n   <- nrow(filt())
    tot <- nrow(data())
    # Not Authorised is off by default (STATUS_DEFAULT), so "all filters off"
    # still shows fewer than the total. Say so next to the count, every time
    # they are excluded, so nobody exports "everything" and silently loses them.
    n_na <- sum(data()$status == "Not Authorised", na.rm = TRUE)
    hidden_note <- if (n_na > 0 && !("Not Authorised" %in% input$status_filter))
      div(class = "trial-count-note",
          sprintf("%s not-authorised applications hidden by default. ",
                  format(n_na, big.mark = ",")),
          actionLink("show_not_authorised", "Include them"))
    tagList(
      div(class = "trial-count-bar",
        span(class = "trial-count-n",  format(n, big.mark = ",")),
        span(class = "trial-count-sep", " / "),
        span(class = "trial-count-tot", format(tot, big.mark = ",")),
        span(class = "trial-count-lbl", " trials")
      ),
      hidden_note
    )
  })

  observeEvent(input$show_not_authorised, {
    updateSelectizeInput(session, "status_filter",
                         selected = union(input$status_filter, "Not Authorised"))
  })

  # ── Filter group count badges ─────────────────────────────────────────────
  mk_filter_badge <- function(n) {
    if (n == 0) return(NULL)
    tags$span(class = "filter-badge", n)
  }

  output$badge_search_date <- renderUI({
    req(input$date_range)
    n <- 0L
    if (!is.null(input$date_range)) {
      # The real default (earliest date in the data), not 2004-01-01: with
      # default filters the badge showed 1.
      dflt <- default_date_range()
      if (!isTRUE(as.Date(input$date_range[1]) == dflt[1])) n <- n + 1L
      if (!isTRUE(as.Date(input$date_range[2]) == dflt[2])) n <- n + 1L
    }
    if (nchar(trimws(if (is.null(input$text_search)) "" else input$text_search)) > 0) n <- n + 1L
    if (length(input$product_search) > 0) n <- n + 1L
    mk_filter_badge(n)
  })

  output$badge_geo_sponsor <- renderUI({
    n <- length(input$country_filter) + length(input$sponsor_filter) + if(isTRUE(mono_active())) 1L else 0L
    mk_filter_badge(n)
  })

  output$badge_trial <- renderUI({
    n <- 0L
    if (!setequal(input$status_filter,   STATUS_DEFAULT)) n <- n + 1L
    if (!setequal(input$register_filter, c("EUCTR","CTIS")))                n <- n + 1L
    if (length(input$phase_filter) > 0)                                     n <- n + 1L
    if (!isTRUE(input$pip_filter == "All"))                                  n <- n + 1L
    if (!isTRUE(input$orphan_filter == "All"))                               n <- n + 1L
    if (!isTRUE(input$covid_filter == "All"))                                n <- n + 1L
    if (!isTRUE(input$age_group_filter == "< 18 years"))                     n <- n + 1L
    mk_filter_badge(n)
  })

  output$badge_therapeutic <- renderUI({
    n <- length(input$organ_class_filter) + length(input$condition_filter)
    mk_filter_badge(n)
  })

  # ── Active filters badge row ──────────────────────────────────────────────
  output$active_filters_row <- renderUI({
    req(data())
    chips <- list()
    dflt_dates <- default_date_range()

    mk_chip <- function(key, val)
      span(class = "filter-chip",
           span(class = "filter-chip-key", key),
           span(class = "filter-chip-val", val))

    if (!setequal(input$status_filter, STATUS_DEFAULT))
      chips <- c(chips, list(mk_chip("Status", paste(input$status_filter, collapse = ", "))))
    else
      # The default itself filters (it excludes Not Authorised), so it gets a
      # chip too — styled apart so it does not read as a user-set filter.
      chips <- c(chips, list(span(class = "status-default-chip",
        title = "The status filter is at its default: refused applications (Not Authorised) are excluded. Add them under Trial > Trial Status.",
        tags$b("Status"), "default (excl. Not Authorised)")))

    register_default <- c("EUCTR", "CTIS")
    if (!setequal(input$register_filter, register_default))
      chips <- c(chips, list(mk_chip("Register", paste(input$register_filter, collapse = ", "))))

    if (!is.null(input$date_range)) {
      if (!is.na(input$date_range[1]) && input$date_range[1] != dflt_dates[1])
        chips <- c(chips, list(mk_chip("From", format(input$date_range[1]))))
      if (!is.na(input$date_range[2]) && input$date_range[2] != dflt_dates[2])
        chips <- c(chips, list(mk_chip("To", format(input$date_range[2]))))
    }

    if (length(input$organ_class_filter) > 0)
      chips <- c(chips, list(mk_chip("Organ Class", paste(input$organ_class_filter, collapse = ", "))))

    if (length(input$condition_filter) > 0)
      chips <- c(chips, list(mk_chip("Condition", paste(input$condition_filter, collapse = ", "))))

    if (length(input$country_filter) > 0)
      chips <- c(chips, list(mk_chip("Country", paste(input$country_filter, collapse = ", "))))

    if (length(input$phase_filter) > 0)
      chips <- c(chips, list(mk_chip("Phase", paste(input$phase_filter, collapse = ", "))))

    if (!is.null(input$pip_filter) && input$pip_filter != "All")
      chips <- c(chips, list(mk_chip("PIP", input$pip_filter)))

    if (!is.null(input$orphan_filter) && input$orphan_filter != "All")
      chips <- c(chips, list(mk_chip("Orphan", input$orphan_filter)))
    if (!is.null(input$covid_filter) && input$covid_filter != "All")
      chips <- c(chips, list(mk_chip("COVID-19", input$covid_filter)))

    if (!is.null(input$age_group_filter) && input$age_group_filter != "< 18 years")
      chips <- c(chips, list(mk_chip("Age", input$age_group_filter)))

    if (isTRUE(mono_active()))
      chips <- c(chips, list(mk_chip("Scope", "Single EEA country only")))


    if (length(input$sponsor_filter) > 0)
      chips <- c(chips, list(mk_chip("Sponsor", paste(input$sponsor_filter, collapse = ", "))))

    if (nzchar(input$text_search))
      chips <- c(chips, list(mk_chip("Search", paste0('"', input$text_search, '"'))))

    if (length(input$product_search) > 0)
      chips <- c(chips, list(mk_chip("Product", paste(input$product_search, collapse = ", "))))

    if (length(chips) == 0) return(NULL)

    div(class = "filter-chip-row",
        span(style = "font-size:11px;opacity:0.7;margin-right:6px;", "Active filters:"),
        chips,
        actionButton("reset_filters", "Reset all", class = "btn-xs btn-default",
                     style = "margin-left:8px;font-size:11px;padding:2px 8px;"))
  })

  reset_filters_to_defaults <- function() {
    req(data())
    updateSelectizeInput(session, "status_filter",
                             selected = STATUS_DEFAULT)
    updateSelectizeInput(session, "register_filter",
                             selected = c("EUCTR", "CTIS"))
    dr <- default_date_range()
    updateDateRangeInput(session, "date_range", start = dr[1], end = dr[2])
    updateSelectizeInput(session, "organ_class_filter", selected = character(0))
    updateSelectizeInput(session, "condition_filter",   selected = character(0))
    updateSelectizeInput(session, "country_filter",     selected = character(0))
    updateSelectizeInput(session, "phase_filter",       selected = character(0))
    updateSelectInput(session, "pip_filter", selected = "All")
    updateSelectInput(session, "orphan_filter", selected = "All")
    updateSelectInput(session, "covid_filter", selected = "All")
    updateSelectInput(session, "age_group_filter", selected = "< 18 years")
    updateSelectizeInput(session, "sponsor_filter",     selected = character(0))
    updateTextInput(session, "text_search", value = "")
    updateSelectizeInput(session, "product_search", selected = character(0))
    mono_active(FALSE)
  }

  observeEvent(input$reset_filters, {
    reset_filters_to_defaults()
  })

  output$data_info <- renderText({
    if(!file.exists(CACHE_PATH)) return("Database not yet loaded.")
    mtime <- file.mtime(CACHE_PATH)
    sprintf("Last updated: %s", format(mtime, "%Y-%m-%d %H:%M"))
  })

  # A partial update of the sidebar filters, used by the KPI cards and presets
  # (nav_server()). Each argument is one filter, applied in the order given,
  # with the update call the presets always made for it. The sponsor, product
  # and condition boxes have more choices than selectize loads (1,000), so a
  # selection there is sent with its choices (see update_dynamic_filters());
  # the other data-driven boxes have fewer, and get the selection alone.
  set_filters <- function(...) {
    s <- list(...)
    for (id in names(s)) {
      v <- s[[id]]
      switch(id,
        status_filter = , register_filter = , country_filter = , phase_filter = ,
        organ_class_filter =
          updateSelectizeInput(session, id, selected = v),
        sponsor_filter = , product_search = , condition_filter =
          updateSelectizeInput(session, id, choices = dynamic_filter_choices()[[id]],
                               selected = v, server = TRUE),
        pip_filter = , orphan_filter = , covid_filter = , age_group_filter =
          updateSelectInput(session, id, selected = v),
        date_range = updateDateRangeInput(session, "date_range", start = v[1], end = v[2]),
        text_search = updateTextInput(session, "text_search", value = v),
        mononational_filter = mono_active(isTRUE(v)),
        stop("set_filters(): not a sidebar filter: ", id))
    }
    invisible(NULL)
  }

  age_group   <- reactive(input$age_group_filter)
  sponsor_sel <- reactive(input$sponsor_filter)
  country_sel <- reactive(input$country_filter)

  list(filt = filt, filter_state_raw = filter_state_raw, mono_active = mono_active,
       restore = restore_filter_settings, reset = reset_filters_to_defaults,
       set_filters = set_filters,
       age_group = age_group, sponsor_sel = sponsor_sel, country_sel = country_sel)
}

# ── Navigation from the page ─────────────────────────────────────────────────
#
# nav_server(input, session, filters)
#
# The KPI cards (input$vb_click), the quick-start cards (input$nav_to_tab) and
# the preset / example-question buttons (input$preset_click), all sent by the
# header's click handlers (CLICK_HANDLERS_JS in R/ui_assets.R) as root inputs.
# `filters` is what filters_server() returned: the filters change only through
# filters$reset() and filters$set_filters(), and the tab only through
# go_to_tab(). Called once from server(); returns nothing.
#
# Moved from server() in app.R. The update*Input() calls became set_filters()
# calls with the same filters, values and order, and updateTabItems() became
# go_to_tab(); the inputs, branches and messages sent are unchanged.
nav_server <- function(input, session, filters) {
  observeEvent(input$vb_click, {
    if (input$vb_click == "__reset__") {
      filters$set_filters(status_filter = STATUS_DEFAULT)
    } else if (input$vb_click == "__pip__") {
      filters$set_filters(pip_filter = "Yes")
    } else {
      filters$set_filters(status_filter = input$vb_click)
    }
  })


  observeEvent(input$nav_to_tab, {
    req(input$nav_to_tab)
    go_to_tab(session, input$nav_to_tab)
  })

  observeEvent(input$preset_click, {
    p <- input$preset_click
    filters$reset()
    if (p == "ctis_only") {
      filters$set_filters(register_filter = "CTIS", status_filter = STATUS_DEFAULT,
                          pip_filter = "All", orphan_filter = "All")
    } else if (p == "euctr_only") {
      filters$set_filters(register_filter = "EUCTR", status_filter = STATUS_DEFAULT,
                          pip_filter = "All", orphan_filter = "All")
    } else if (p == "ongoing_pip") {
      filters$set_filters(status_filter = "Ongoing", pip_filter = "Yes")
    } else if (p == "orphan") {
      filters$set_filters(orphan_filter = "Yes", status_filter = STATUS_DEFAULT)
    } else if (p == "completed") {
      filters$set_filters(status_filter = "Completed", pip_filter = "All")
    } else if (p == "last_12m") {
      filters$set_filters(date_range = c(Sys.Date() - 365, Sys.Date()))
    } else if (p == "last_year") {
      yr <- as.integer(format(Sys.Date(), "%Y")) - 1L
      filters$set_filters(date_range = c(as.Date(paste0(yr, "-01-01")),
                                         as.Date(paste0(yr, "-12-31"))))
    } else if (p == "adult_only") {
      filters$set_filters(age_group_filter = "≥ 18 years")
    } else if (p == "paed_only") {
      filters$set_filters(age_group_filter = "< 18 years")
    } else if (p == "neuroblastoma_belgium") {
      filters$set_filters(status_filter = "Ongoing", text_search = "neuroblastoma",
                          country_filter = "Belgium")
    } else if (p == "pip_10y") {
      filters$set_filters(pip_filter = "Yes", date_range = c(Sys.Date() - 3650, Sys.Date()))
    } else if (p == "novartis_compare") {
      filters$set_filters(sponsor_filter = "Novartis")
    } else if (p == "belgium_croatia_compare") {
      filters$set_filters(country_filter = c("Belgium", "Croatia"))
      go_to_tab(session, "country_compare")
    } else if (p == "gsk_novartis_compare") {
      filters$set_filters(sponsor_filter = c("GSK", "Novartis", "Roche"))
      go_to_tab(session, "sponsor_compare")
    }
  })
}

# The one place the selected tab (input$tabs, the sidebar menu) is changed.
go_to_tab <- function(session, tab) updateTabItems(session, "tabs", tab)
