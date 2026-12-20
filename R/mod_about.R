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
      dash_box("About This Dashboard",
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
            tags$li(tags$b("Age group:"), " paediatric (< 18 years), adult, or all trials. Trials enrolling all ages appear under both."),
            tags$li(tags$b("First registration date, free-text search, product / substance:"), " restrict to a registration period, search titles and other fields, or pick normalised active substances."),
            tags$li(tags$b("Country / member state, single EEA country, sponsor / company:"), " trials in given countries, national-only trials, or trials of given (normalised) sponsors."),
            tags$li(tags$b("Trial status, source register, phase:"), " Ongoing, Completed, Withdrawn, Not Authorised, Administrative or Unknown (see below); EUCTR, CTIS or both; Phase I\u2013IV."),
            tags$li(tags$b("Part of a PIP, orphan designation, COVID-19:"), " Paediatric Investigation Plan involvement, orphan designation, and COVID-19 trials included, excluded or alone."),
            tags$li(tags$b("MedDRA organ class / condition:"), " therapeutic area in standardised MedDRA terminology. Numeric codes (EUCTR prefix format and CTIS EMA vocabulary codes) are resolved to System Organ Class names."),
            tags$li(tags$b("Tools:"), " save and load filters as a file, share the page link (it carries the filters), download a PDF report, or compare paediatric and adult trials.")
          ),
          h4(icon("sync")," Data Updates"),
          p("Trial data is retrieved from the registries using the ",
            tags$a("ctrdata", href="https://cran.r-project.org/package=ctrdata", target="_blank"),
            " R package and stored in a local SQLite database. The database is refreshed automatically every night."),
          h4(icon("clipboard-check")," Pipeline Report"),
          p("An interactive end-to-end audit of every ingestion, deduplication,
                                        harmonisation, sponsor/substance v2 normalisation, and human-curation
                                        step — including field lineage, worked trial traces, full searchable
                                        raw-to-normalised mapping logs, and automated data quality checks.
                                        Regenerated automatically on each nightly cache rebuild."),
          pipeline_report_links(),
          h4(icon("history")," Changelog"),
          tags$ul(
            tags$li(tags$b("v0.25.0-beta (2026-12-17, UI revision 2026-12-20):"),
              tags$ul(
                tags$li("Sponsor-type charts show Industry, Non-commercial and Unknown; trials without a sponsor type are shown as Unknown instead of being left out."),
                tags$li("Organ class, condition, country and phase filters match the selected values exactly, and shared links and saved filter files restore every selection."),
                tags$li("Every tab looks the same: one box style, two plot heights, the same empty messages, axis titles and legends, and the Nord colours throughout."),
                tags$li("The sidebar has one comparison-report button, sentence-case labels, and the age group in its first filter group. Phase Analytics is now Trial Phases, PIP Analysis is PIP Status."),
                tags$li("The Data Explorer opens sorted by decision date with a wide Title column; Top-N charts grow with the number of bars shown."),
                tags$li("The About tab's status table uses the same colours as the charts.")
              ))
          ),
          p(tags$a(href="https://github.com/rmvpaeme/shiny_trials/blob/main/CHANGELOG.md",
                   target="_blank", icon("external-link-alt"), " Full changelog on GitHub")),
          hr(),
          p(class = "about-footer", "v0.25.0-beta \u00b7 Ruben Van Paemel, Levi Hoste")
      )
    ),
    fluidRow(
      dash_box("Trial Status Definitions",
          p("The dashboard groups all trials into six categories based on their registry status.
                                        An EudraCT trial has one record per country, each with its own status; its category is worked out from all of them (and from its CTIS record if it moved to CTIS), in the order of the table.
                                        Not Authorised trials are left out by default in the status filter."),
          fluidRow(
            column(5, status_definition_table()),
            column(7,
              tags$dl(class = "status-defs",
                tags$dt(tags$b("Authorised (CTIS)")),
                tags$dd("Application approved; recruitment may not have started yet. Counted as Ongoing."),
                tags$dt(tags$b("In Progress / Ongoing (CTIS)")),
                tags$dd("Trial is running: recruiting, or recruitment ended and participants still being treated."),
                tags$dt(tags$b("Ongoing (EUCTR)")),
                tags$dd("The country record says the trial is active. EudraCT closed to new trials in 2023 and trials still running had to move to CTIS by 30 January 2025, so for a trial that never moved this is out of date: counted as Unknown, unless another country declared the trial ended."),
                tags$dt(tags$b("Temporarily halted / Restarted / Suspended")),
                tags$dd("Paused or resumed. Counted as Ongoing in CTIS; in EudraCT out of date like Ongoing, so Unknown."),
                tags$dt(tags$b("Completed")),
                tags$dd("All participants finished the protocol; trial formally closed."),
                tags$dt(tags$b("Prematurely Ended (EUCTR) / Terminated (CTIS)")),
                tags$dd("Stopped before completion (e.g. poor recruitment, sponsor decision, safety). Counted as Completed."),
                tags$dt(tags$b("Withdrawn")),
                tags$dd("Sponsor withdrew before trial start; no participants enrolled."),
                tags$dt(tags$b("Not Authorised")),
                tags$dd("Application refused, prohibited, cancelled, expired or authorisation revoked."),
                tags$dt(tags$b("Administrative")),
                tags$dd("EudraCT trials whose only records say the trial moved to CTIS or that the UK left the EU/EEA, with no CTIS record found."),
                tags$dt(tags$b("Unknown")),
                tags$dd("The register gives no current status: EudraCT trials still marked as running that never moved to CTIS, trials with no status, CTIS applications under evaluation, and any status not recognised.")
              )
            )
          )
      )
    ),
    fluidRow(
      dash_box("MedDRA System Organ Class (SOC) Code Reference",
          p("CTIS stores MedDRA organ classes as numeric EMA vocabulary codes.
                                        The table below shows the mapping used to resolve these codes to
                                        human-readable System Organ Class names."),
          table_out(ns("meddra_soc_table"))
      )
    )
  )
}

# The pipeline report (www/preprocessing.html, built by
# preprocessing_report/build.R on each nightly cache rebuild): a button that
# opens it, and a link to each of its nine sections (their ids are in
# preprocessing_report/template.html). It opens in a new tab: it is a
# self-contained page with its own navigation.
PIPELINE_REPORT_SECTIONS <- c(
  "Pipeline overview"          = "sec-overview",
  "Field lineage"              = "sec-lineage",
  "Deduplication"              = "sec-dedup",
  "Field harmonisation"        = "sec-fields",
  "Sponsors"                   = "sec-sponsors",
  "Substances"                 = "sec-substances",
  "Curation"                   = "sec-curation",
  "Completeness"               = "sec-completeness",
  "Data quality"               = "sec-quality")
# The link carries the report file's modification time (?v=...), so a browser
# that cached an earlier report (the old R Markdown one was served at the same
# URL) fetches the rebuilt file instead of showing its old copy.
pipeline_report_href <- function(anchor = NULL) {
  f <- file.path("www", "preprocessing.html")
  v <- if (file.exists(f)) format(file.mtime(f), "%Y%m%d%H%M%S") else "missing"
  paste0("preprocessing.html?v=", v, if (!is.null(anchor)) paste0("#", anchor))
}
# A link that saves the report (one self-contained HTML file, readable offline)
# instead of opening it. The file is static, so a plain download link works on
# Posit and in Docker alike. Used here and in the sidebar's Tools tab.
pipeline_report_download <- function(class) {
  f <- file.path("www", "preprocessing.html")
  built <- if (file.exists(f)) format(file.mtime(f), "%Y-%m-%d") else format(Sys.Date())
  tags$a(href = pipeline_report_href(), class = class,
         download = paste0("pipeline_report_", built, ".html"),
         title = "Save the pipeline report as one self-contained HTML file",
         icon("download"), " Download pipeline report (HTML)")
}
pipeline_report_links <- function() {
  tags$div(class = "pipeline-report",
    tags$a(href = pipeline_report_href(), target = "_blank", class = "btn btn-primary btn-sm",
           icon("clipboard-check"), " Open pipeline report"),
    pipeline_report_download(class = "btn btn-default btn-sm"),
    tags$div(class = "pipeline-report-sections",
      tags$span(class = "pipeline-report-label", "Go to:"),
      lapply(names(PIPELINE_REPORT_SECTIONS), function(lbl)
        tags$a(href = pipeline_report_href(PIPELINE_REPORT_SECTIONS[[lbl]]),
               target = "_blank", class = "pipeline-report-chip", lbl))))
}

# The six dashboard status categories with their EUCTR and CTIS statuses. Each
# row is tinted with the colour the charts give that status, with a solid
# swatch beside its name; the text stays dark so every row reads the same.
status_definition_table <- function() {
  t <- THEMES[["Nord Light"]]
  rows <- list(
    list("Ongoing", t$s_ongoing,
         "Only through the trial's CTIS record after it moved to CTIS: Authorised, In progress, Under evaluation, Suspended",
         "Authorised (recruitment pending / recruiting), Ongoing (recruiting / recruitment ended), Temporarily halted, Suspended"),
    list("Completed", t$s_completed,
         "Completed or Prematurely Ended in at least one country (or Ended in CTIS)",
         "Ended, Terminated"),
    list("Withdrawn", t$s_withdrawn, "Withdrawn", "Withdrawn"),
    list("Not Authorised", t$s_other,
         "Not Authorised, Prohibited by CA, with no country running or ending the trial",
         "Not authorised, Cancelled, Expired, Revoked"),
    list("Administrative", t$bg3,
         "Only \u201cTrial now transitioned\u201d or \u201cGB - no longer in EU/EEA\u201d records",
         "None"),
    list("Unknown", t$s_other,
         "Never moved to CTIS and still Ongoing, Restarted, Temporarily halted or Suspended by CA (out of date since January 2025), or no status",
         "Under evaluation, or a status not recognised"))
  tags$table(class = "status-table",
    tags$thead(tags$tr(tags$th("Dashboard Category"), tags$th("EUCTR Status"), tags$th("CTIS Status"))),
    tags$tbody(lapply(rows, function(r)
      tags$tr(style = paste0("background:", alpha_col(r[[2]], 0.16), ";"),
        tags$td(class = "status-name",
                tags$span(class = "status-swatch", style = paste0("background:", r[[2]], ";")), r[[1]]),
        tags$td(r[[3]]),
        tags$td(r[[4]])))))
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
