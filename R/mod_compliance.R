# The Result Reporting tab: KPI cards for completed trials and results
# reported (overall, Non-commercial, Industry), results by authorization year
# and by sponsor type, the CTIS results-source audit, and the lists of
# completed trials with and without results, each with a CSV download.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
# The KPI cards keep their literal DOM ids (kpi_c_total, ...). The
# req(rv$data) guards of compliance_base and the three tables are dropped:
# filt() already requires the data (filters_server()), so they changed nothing.
# The downloads keep their file names, columns and raw sponsor_type values.
#
# compliance_ui(id)               the tab's content, inside tabItem(tabName = "compliance")
# compliance_server(id, filt, th)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$kpi_strip_compliance (its id is in the small-screen CSS of
# R/ui_assets.R as #compliance-kpi_strip_compliance),
# plot_results_compliance_overview, plot_results_by_sponsor,
# table_ctis_results_audit, table_results_posted, dl_results_posted,
# table_overdue and dl_overdue_list.
compliance_ui <- function(id) {
  ns <- NS(id)
  tagList(
    uiOutput(ns("kpi_strip_compliance")),
    fluidRow(
      box(title="Result Reporting by Authorization Year",status="primary",solidHeader=TRUE,width=12,height=500,
          p(em("Completed trials grouped by authorization year. Green = results confirmed reported in the registry; red = no results reported. Results data is sourced directly from EUCTR (endPoints.endPoint.readyForValues) and CTIS (resultsFirstReceived). Rebuild the cache to reflect the latest registry data."),
            style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
          withSpinner(plotlyOutput(ns("plot_results_compliance_overview"),height="380px"),type=6))
    ),
    fluidRow(
      box(title="Result Reporting by Sponsor Type",status="warning",solidHeader=TRUE,width=12,height=460,
          withSpinner(plotlyOutput(ns("plot_results_by_sponsor"),height="380px"),type=6))
    ),
    fluidRow(
      box(title="CTIS Results Source Audit",status="info",solidHeader=TRUE,width=12,
          p(em("Completed CTIS trials by dashboard result flag and retained raw source value. Older caches may only retain the derived result flag."),
            style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
          withSpinner(DT::dataTableOutput(ns("table_ctis_results_audit")),type=6))
    ),
    fluidRow(
      box(title="Completed Trials With Results Reported",status="success",solidHeader=TRUE,width=12,
          p(em("Completed trials where results have been confirmed reported in the registry. Links open the registry record."),
            style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
          downloadButton(ns("dl_results_posted"),"Download list",class="btn-sm btn-success",style="margin-bottom:8px;"),
          br(),
          withSpinner(DT::dataTableOutput(ns("table_results_posted")),type=6))
    ),
    fluidRow(
      box(title="Completed Trials Without Results Reported",status="warning",solidHeader=TRUE,width=12,
          p(em("Completed trials where results have not been confirmed reported in the registry. Links open the registry record."),
            style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
          downloadButton(ns("dl_overdue_list"),"Download list",class="btn-sm btn-success",style="margin-bottom:8px;"),
          br(),
          withSpinner(DT::dataTableOutput(ns("table_overdue")),type=6))
    )
  )
}

compliance_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc         <- th$tc
    plt_layout <- th$plt_layout

    compliance_base <- reactive({
      filt() %>% filter(status == "Completed", !is.na(decision_date))
    })

    output$kpi_strip_compliance <- renderUI({
      t   <- tc()
      df  <- compliance_base()
      n_completed <- nrow(df)
      has_res <- "has_results" %in% names(df)
      n_posted <- if (has_res) sum(df$has_results, na.rm = TRUE) else NA_integer_
      # sponsor_type is the pipeline's lowercase entity type (industry, hospital,
      # academic, cooperative_group, ...), attached by attach_sponsor_labels().
      # The two cards split it commercial vs non-commercial with
      # sponsor_type_group() (case-insensitive, so a legacy title-case cache
      # counts too); the Unknown group is in neither card.
      # Denominators are completed trials of that kind, not all filtered trials.
      grp    <- sponsor_type_group(df$sponsor_type)
      d_acad <- if (has_res) df[grp == "Non-commercial", , drop = FALSE] else NULL
      d_ind  <- if (has_res) df[grp == "Industry", , drop = FALSE] else NULL
      n_acad       <- if (has_res) sum(!d_acad$has_results, na.rm = TRUE) else NA_integer_
      n_acad_total <- if (has_res) nrow(d_acad) else NA_integer_
      n_ind        <- if (has_res) sum(!d_ind$has_results,  na.rm = TRUE) else NA_integer_
      n_ind_total  <- if (has_res) nrow(d_ind) else NA_integer_
      fmt <- function(x) if (is.na(x)) "N/A" else format(x, big.mark = ",")
      pct_lbl <- if (!is.na(n_posted) && n_completed > 0)
        paste0(fmt(n_posted), " (", round(n_posted / n_completed * 100), "%)")
      else fmt(n_posted)
      acad_lbl <- if (!is.na(n_acad) && n_acad_total > 0)
        paste0(fmt(n_acad), " (", round(n_acad / n_acad_total * 100), "%)")
      else fmt(n_acad)
      ind_lbl  <- if (!is.na(n_ind) && n_ind_total > 0)
        paste0(fmt(n_ind),  " (", round(n_ind  / n_ind_total * 100), "%)")
      else fmt(n_ind)
      make_kpi <- function(id, val, label, ico, col) {
        tags$div(id = id, class = "kpi-card",
          style = sprintf("background:%s;border-top:none;", col),
          tags$div(class = "kpi-icon", style = "color:rgba(255,255,255,0.8);", icon(ico)),
          tags$div(class = "kpi-val",  style = "color:#fff;", val),
          tags$div(class = "kpi-lbl",  style = "color:rgba(255,255,255,0.9);", label)
        )
      }
      fluidRow(style = "margin:0 -6px 16px;",
        column(3, style = "padding:0 6px;", make_kpi("kpi_c_total",  fmt(n_completed), "Completed Trials",            "check-circle", t$green)),
        column(3, style = "padding:0 6px;", make_kpi("kpi_c_posted", pct_lbl,          "Results Reported",               "file-alt",     t$frost3)),
        column(3, style = "padding:0 6px;", make_kpi("kpi_c_acad",   acad_lbl, "Non-commercial — no results reported", "university",   t$yellow)),
        column(3, style = "padding:0 6px;", make_kpi("kpi_c_ind",    ind_lbl,  "Industry — no results reported", "building",     t$orange))
      )
    })

    output$plot_results_compliance_overview <- renderPlotly({
      df <- compliance_base() %>%
        mutate(
          auth_year = year(decision_date),
          results_status = if ("has_results" %in% names(.))
            ifelse(has_results, "Results reported", "No results reported")
          else
            "Unknown (rebuild cache)",
          results_status = factor(results_status,
            levels = c("Results reported", "No results reported", "Unknown (rebuild cache)"))
        ) %>%
        filter(auth_year >= 2004) %>%
        count(auth_year, results_status)
      if (nrow(df) == 0) return(plotly_empty() %>% layout(
        annotations = list(text="No completed trial data for current filters.",
                           showarrow=FALSE, font=list(size=13, color="#888"))))
      t <- tc()
      pal <- c("Results reported"          = t$s_ongoing,
               "No results reported"      = t$s_other,
               "Unknown (rebuild cache)"  = t$yellow)
      plot_ly(df, x = ~auth_year, y = ~n, color = ~results_status,
              colors = pal, type = "bar",
              customdata = ~paste0(results_status, "<br>", n, " trials (", auth_year, ")"),
              hovertemplate = "%{customdata}<extra></extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = "Authorization Year", dtick = 2, tickformat = "d"),
                   yaxis = list(title = "Completed Trials"),
                   legend = list(orientation = "h", y = -0.25))
    })

    output$plot_results_by_sponsor <- renderPlotly({
      df <- compliance_base() %>%
        mutate(sponsor_type = factor(sponsor_type_group(sponsor_type), levels = SPONSOR_TYPE_GROUPS)) %>%
        { if ("has_results" %in% names(.))
            mutate(., results_status = ifelse(has_results, "Results reported", "No results reported"))
          else
            mutate(., results_status = "Unknown (rebuild cache)") } %>%
        group_by(sponsor_type, results_status) %>%
        summarise(n = n(), .groups = "drop") %>%
        group_by(sponsor_type) %>%
        mutate(total = sum(n),
               pct   = round(n / total * 100, 1)) %>%
        ungroup()
      if (nrow(df) == 0) return(plotly_empty() %>% layout(
        annotations = list(text="No data.", showarrow=FALSE, font=list(size=13, color="#888"))))
      t <- tc()
      pal <- c("Results reported"         = t$s_ongoing,
               "No results reported"     = t$s_other,
               "Unknown (rebuild cache)" = t$yellow)
      plot_ly(df, x = ~sponsor_type, y = ~n, color = ~results_status,
              colors = pal, type = "bar",
              customdata = ~paste0(results_status, "<br>", n, "/", total,
                                   " (", pct, "%)"),
              hovertemplate = "%{customdata}<extra></extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = ""),
                   yaxis = list(title = "Completed Trials"),
                   legend = list(orientation = "h", y = -0.2))
    })

    output$table_ctis_results_audit <- DT::renderDataTable({
      df <- filt() %>%
        filter(register == "CTIS", status == "Completed")
      validate(need(nrow(df) > 0, "No completed CTIS trials for current filters."))

      has_res_col <- "has_results" %in% names(df)
      has_raw_col <- "results_source_raw" %in% names(df)
      df <- df %>%
        mutate(
          `Dashboard result flag` = if (has_res_col)
            ifelse(has_results, "Results reported", "No results reported")
          else
            "Unknown (rebuild cache)",
          `Raw result source` = if (has_raw_col)
            coalesce(as.character(results_source_raw), "Missing / false")
          else
            "Raw value not retained in current cache",
          `Raw status` = coalesce(status_raw, "Unknown")
        ) %>%
        count(`Raw result source`, `Dashboard result flag`, `Raw status`, name = "Trials") %>%
        arrange(desc(Trials), `Dashboard result flag`, `Raw status`)

      datatable(df, rownames = FALSE, class = "compact stripe hover",
                options = list(pageLength = 12, scrollX = TRUE, dom = "tip"))
    })

    output$table_results_posted <- DT::renderDataTable({
      df <- compliance_base() %>%
        { if ("has_results" %in% names(.)) filter(., has_results) else filter(., FALSE) } %>%
        mutate(
          `CT Number` = case_when(
            register == "EUCTR" ~ paste0(
              '<a href="https://www.clinicaltrialsregister.eu/ctr-search/trial/',
              CT_number, "/", str_extract(`_id`, "[A-Z]{2,3}$"),
              '" target="_blank">', CT_number, '</a>'),
            register == "CTIS" ~ { ct1 <- str_trim(str_split_fixed(CT_number, " / ", 2)[, 1]);
              paste0('<a href="https://euclinicaltrials.eu/ctis-public/view/', ct1,
                     '" target="_blank">', ct1, '</a>') },
            TRUE ~ CT_number),
          sponsor_type = sponsor_type_label(sponsor_type)) %>%
        select(`CT Number`, register, Full_title, sponsor_label, sponsor_type,
               MEDDRA_organ_class, decision_date) %>%
        rename(Register = register, Title = Full_title,
               Sponsor = sponsor_label, `Sponsor Type` = sponsor_type,
               `Organ Class` = MEDDRA_organ_class,
               `Authorization Date` = decision_date) %>%
        arrange(`Authorization Date`)
      validate(need(nrow(df) > 0, "No completed trials with results reported for current filters."))
      datatable(df, rownames = FALSE, class = "compact stripe hover", escape = FALSE,
                options = list(pageLength = 20, scrollX = TRUE, dom = "lBfrtip",
                               columnDefs = list(list(width = "300px", targets = 2))))
    })

    output$dl_results_posted <- downloadHandler(
      filename = function() paste0("trials_with_results_", Sys.Date(), ".csv"),
      content  = function(f) {
        df <- compliance_base() %>%
          { if ("has_results" %in% names(.)) filter(., has_results) else filter(., FALSE) } %>%
          select(CT_number, register, Full_title, sponsor_label, sponsor_type,
                 MEDDRA_organ_class, Member_state, decision_date) %>%
          arrange(decision_date)
        readr::write_csv(df, f)
      })

    output$table_overdue <- DT::renderDataTable({
      df <- compliance_base() %>%
        { if ("has_results" %in% names(.)) filter(., !has_results) else . } %>%
        mutate(
          `CT Number` = case_when(
            register == "EUCTR" ~ paste0(
              '<a href="https://www.clinicaltrialsregister.eu/ctr-search/trial/',
              CT_number, "/", str_extract(`_id`, "[A-Z]{2,3}$"),
              '" target="_blank">', CT_number, '</a>'),
            register == "CTIS" ~ { ct1 <- str_trim(str_split_fixed(CT_number, " / ", 2)[, 1]);
              paste0('<a href="https://euclinicaltrials.eu/ctis-public/view/', ct1,
                     '" target="_blank">', ct1, '</a>') },
            TRUE ~ CT_number),
          sponsor_type = sponsor_type_label(sponsor_type)) %>%
        select(`CT Number`, register, Full_title, sponsor_label, sponsor_type,
               MEDDRA_organ_class, decision_date) %>%
        rename(Register = register, Title = Full_title,
               Sponsor = sponsor_label, `Sponsor Type` = sponsor_type,
               `Organ Class` = MEDDRA_organ_class,
               `Authorization Date` = decision_date) %>%
        arrange(`Authorization Date`)
      validate(need(nrow(df) > 0, "No completed trials without results for current filters."))
      datatable(df, rownames = FALSE, class = "compact stripe hover", escape = FALSE,
                options = list(pageLength = 20, scrollX = TRUE, dom = "lBfrtip",
                               columnDefs = list(list(width = "300px", targets = 2))))
    })

    output$dl_overdue_list <- downloadHandler(
      filename = function() paste0("trials_no_results_", Sys.Date(), ".csv"),
      content  = function(f) {
        df <- compliance_base() %>%
          { if ("has_results" %in% names(.)) filter(., !has_results) else . } %>%
          select(CT_number, register, Full_title, sponsor_label, sponsor_type,
                 MEDDRA_organ_class, Member_state, decision_date) %>%
          arrange(decision_date)
        readr::write_csv(df, f)
      })
  })
}
