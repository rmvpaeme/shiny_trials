# The About tab: what the dashboard covers, its data sources and filters, the
# changelog excerpt, the trial status definitions and the MedDRA SOC code
# table.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; only the output id
# goes through ns().
#
# about_ui(id)       the tab's content; app.R puts it in tabItem(tabName = "about")
# about_server(id)   output$meddra_soc_table, from ctis_soc_lookup (R/meddra.R)
about_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      box(title="About This Dashboard",width=12,status="primary",solidHeader=TRUE,
          h3(icon("child")," EU Paediatric Clinical Trials Dashboard"),
          p("This dashboard provides a comprehensive view of paediatric clinical trials
                                        registered in the European Union. It integrates data from two official EU
                                        clinical trial registries and allows users to explore, filter, and analyse
                                        trial activity across conditions, countries, and time."),
          h4(icon("database")," Data Sources"),
          tags$ul(
            tags$li(tags$b("EUCTR")," — EU Clinical Trials Register (",
                    tags$a("clinicaltrialsregister.eu", href="https://www.clinicaltrialsregister.eu", target="_blank"),
                    "). The legacy EU registry covering trials authorised under Directive 2001/20/EC.
                                                Contains trials submitted from 2004 onwards."),
            tags$li(tags$b("CTIS")," — Clinical Trials Information System (",
                    tags$a("euclinicaltrials.eu", href="https://euclinicaltrials.eu", target="_blank"),
                    "). The new EU registry under Regulation (EU) No 536/2014, mandatory for new
                                                applications from January 2023 onwards.")
          ),
          h4(icon("filter")," Filters & Features"),
          tags$ul(
            tags$li(tags$b("Trial Status:"), " Filter by ongoing, completed, withdrawn, not authorised, or administrative trial status."),
            tags$li(tags$b("Source Register:"), " View data from EUCTR, CTIS, or both."),
            tags$li(tags$b("Date Range:"), " Restrict results to a specific submission period."),
            tags$li(tags$b("MedDRA Organ Class / Condition:"), " Filter by therapeutic area using standardised MedDRA terminology. Numeric codes (EUCTR prefix format and CTIS EMA vocabulary codes) are automatically resolved to human-readable SOC names."),
            tags$li(tags$b("Country:"), " Restrict to trials active in one or more EU Member States."),
            tags$li(tags$b("PIP Status:"), " Filter by Paediatric Investigation Plan involvement."),
            tags$li(tags$b("Free-text search:"), " Search across trial titles and other fields.")
          ),
          h4(icon("sync")," Data Updates"),
          p("Trial data is retrieved from the registries using the ",
            tags$a("ctrdata", href="https://cran.r-project.org/package=ctrdata", target="_blank"),
            " R package and stored in a local SQLite database. The database is refreshed automatically every night."),
          h4(icon("flask")," Pipeline Report"),
          p("A detailed audit of every data preprocessing and normalisation step —
                                        including per-field statistics, before/after examples, and a ranked
                                        list of data quality issues with suggested fixes.
                                        Regenerated automatically on each nightly cache rebuild."),
          p(tags$a(href="preprocessing.html", target="_blank",
                   class="btn btn-default btn-sm",
                   icon("file-alt"), " Open Preprocessing Report")),
          h4(icon("history")," Changelog"),
          tags$ul(
            tags$li(tags$b("v0.25.0-beta (2026-12-17):"),
              tags$ul(
                tags$li("Sponsor-type charts show Industry, Non-commercial and Unknown; trials without a sponsor type are shown as Unknown instead of being left out."),
                tags$li("Charts show their axis titles again, and the map legend shows value ranges."),
                tags$li("Organ class, condition, country and phase filters match the selected values exactly: values with brackets now find their trials, and 'Ireland' no longer includes 'Northern Ireland'."),
                tags$li("Shared links and saved filter files restore long sponsor or product selections and the date range correctly; the PDF report renders again."),
                tags$li("A free-text search that is not a valid pattern is searched as plain text instead of emptying the dashboard."),
                tags$li("The dashboard code was reorganised into modules; apart from these fixes it behaves as before.")
              )),
            tags$li(tags$b("v0.22.7 (2026-12-02):"),
              tags$ul(
                tags$li("The trial count says how many Not Authorised (refused) applications the default status filter hides, with a link to include them."),
                tags$li("Active filters shows a 'Status: default' chip, because the default status selection itself excludes Not Authorised.")
              ))
          ),
          p(tags$a(href="https://github.com/rmvpaeme/shiny_trials/blob/main/CHANGELOG.md",
                   target="_blank", icon("external-link-alt"), " Full changelog on GitHub")),
          hr(),
          p(em(paste0("v0.25.0-beta — ",Sys.Date()," · Ruben Van Paemel, Levi Hoste")),style="opacity:0.5;")
      ),
    ),
    fluidRow(
      box(title="Trial Status Definitions", width=12, status="warning", solidHeader=TRUE,
          p("The dashboard groups all trials into six categories based on their registry status.
                                        An EudraCT trial has one record per country, each with its own status; its category is worked out from all of them (and from its CTIS record if it moved to CTIS), in the order of the table.
                                        Not Authorised trials are left out by default in the status filter."),
          fluidRow(
            column(5,
              tags$table(
                style="width:100%;border-collapse:collapse;font-size:13px;",
                tags$thead(tags$tr(
                  tags$th(style="background:#5E81AC;color:#FFFFFF;padding:8px 12px;text-align:left;","Dashboard category"),
                  tags$th(style="background:#5E81AC;color:#FFFFFF;padding:8px 12px;text-align:left;","EUCTR status"),
                  tags$th(style="background:#5E81AC;color:#FFFFFF;padding:8px 12px;text-align:left;","CTIS status")
                )),
                tags$tbody(
                  tags$tr(style="background:#E8F5E9;",
                    tags$td(style="padding:8px 12px;font-weight:bold;color:#2E7D32;border-bottom:1px solid #C8E6C9;","Ongoing"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #C8E6C9;","Only through the trial's CTIS record after it moved to CTIS: Authorised, In progress, Under evaluation, Suspended"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #C8E6C9;","Authorised (recruitment pending / recruiting), Ongoing (recruiting / recruitment ended), Temporarily halted, Suspended")
                  ),
                  tags$tr(style="background:#E3F2FD;",
                    tags$td(style="padding:8px 12px;font-weight:bold;color:#1565C0;border-bottom:1px solid #BBDEFB;","Completed"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #BBDEFB;","Completed or Prematurely Ended in at least one country (or Ended in CTIS)"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #BBDEFB;","Ended, Terminated")
                  ),
                  tags$tr(style="background:#FFF8E1;",
                    tags$td(style="padding:8px 12px;font-weight:bold;color:#E65100;border-bottom:1px solid #FFE0B2;","Withdrawn"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #FFE0B2;","Withdrawn"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #FFE0B2;","Withdrawn")
                  ),
                  tags$tr(style="background:#FFF3E0;",
                    tags$td(style="padding:8px 12px;font-weight:bold;color:#E65100;border-bottom:1px solid #FFE0B2;","Not Authorised"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #FFE0B2;","Not Authorised, Prohibited by CA, with no country running or ending the trial"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #FFE0B2;","Not authorised, Cancelled, Expired, Revoked")
                  ),
                  tags$tr(style="background:#F5F5F5;",
                    tags$td(style="padding:8px 12px;font-weight:bold;color:#455A64;border-bottom:1px solid #E0E0E0;","Administrative"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #E0E0E0;","Only \u201cTrial now transitioned\u201d or \u201cGB - no longer in EU/EEA\u201d records"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;border-bottom:1px solid #E0E0E0;","None")
                  ),
                  tags$tr(style="background:#ECEFF1;",
                    tags$td(style="padding:8px 12px;font-weight:bold;color:#37474F;","Unknown"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;","Never moved to CTIS and still Ongoing, Restarted, Temporarily halted or Suspended by CA (out of date since January 2025), or no status"),
                    tags$td(style="padding:8px 12px;color:#1C1C1C;","Under evaluation, or a status not recognised")
                  )
                )
              )
            ),
            column(7,
              tags$dl(style="font-size:13px;column-count:2;column-gap:30px;",
                tags$dt(tags$b("Authorised (CTIS)")),
                tags$dd(style="margin-bottom:6px;","Application approved; recruitment may not have started yet. Counted as Ongoing."),
                tags$dt(tags$b("In Progress / Ongoing (CTIS)")),
                tags$dd(style="margin-bottom:6px;","Trial is running: recruiting, or recruitment ended and participants still being treated."),
                tags$dt(tags$b("Ongoing (EUCTR)")),
                tags$dd(style="margin-bottom:6px;","The country record says the trial is active. EudraCT closed to new trials in 2023 and trials still running had to move to CTIS by 30 January 2025, so for a trial that never moved this is out of date: counted as Unknown, unless another country declared the trial ended."),
                tags$dt(tags$b("Temporarily halted / Restarted / Suspended")),
                tags$dd(style="margin-bottom:6px;","Paused or resumed. Counted as Ongoing in CTIS; in EudraCT out of date like Ongoing, so Unknown."),
                tags$dt(tags$b("Completed")),
                tags$dd(style="margin-bottom:6px;","All participants finished the protocol; trial formally closed."),
                tags$dt(tags$b("Prematurely Ended (EUCTR) / Terminated (CTIS)")),
                tags$dd(style="margin-bottom:6px;","Stopped before completion (e.g. poor recruitment, sponsor decision, safety). Counted as Completed."),
                tags$dt(tags$b("Withdrawn")),
                tags$dd(style="margin-bottom:6px;","Sponsor withdrew before trial start; no participants enrolled."),
                tags$dt(tags$b("Not Authorised")),
                tags$dd(style="margin-bottom:6px;","Application refused, prohibited, cancelled, expired or authorisation revoked."),
                tags$dt(tags$b("Administrative")),
                tags$dd(style="margin-bottom:6px;","EudraCT trials whose only records say the trial moved to CTIS or that the UK left the EU/EEA, with no CTIS record found."),
                tags$dt(tags$b("Unknown")),
                tags$dd(style="margin-bottom:6px;","The register gives no current status: EudraCT trials still marked as running that never moved to CTIS, trials with no status, CTIS applications under evaluation, and any status not recognised.")
              )
            )
          )
      )
    ),
    fluidRow(
      box(title="MedDRA System Organ Class (SOC) Code Reference",
          width=12, status="info", solidHeader=TRUE,
          p("CTIS stores MedDRA organ classes as numeric EMA vocabulary codes.
                                        The table below shows the mapping used to resolve these codes to
                                        human-readable System Organ Class names."),
          DT::dataTableOutput(ns("meddra_soc_table"))
      )
    )
  )
}

about_server <- function(id) {
  moduleServer(id, function(input, output, session) {
    output$meddra_soc_table <- DT::renderDataTable({
      df <- data.frame(
        Code = names(ctis_soc_lookup),
        `System Organ Class` = unname(ctis_soc_lookup),
        check.names = FALSE, stringsAsFactors = FALSE)
      dt_compact(df,
                options = list(pageLength = 30, dom = "ftp", scrollX = TRUE))
    })
  })
}
