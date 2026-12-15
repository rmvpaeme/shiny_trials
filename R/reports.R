# The PDF reports: the filtered-data report (Tools > Download PDF) and the
# paediatric-vs-adult comparison (Tools and the sidebar button).
#
# App layer (APP_LAYER_FILES). Needs shiny attached by app.R; renders
# rmarkdown/report.Rmd and rmarkdown/comparison_report.Rmd with pdflatex.
#
# reports_server(output, data, filters, explore_data, chart_type)
#
#   data          a reactive returning the trial table (or NULL)
#   filters       what filters_server() returned (filt, filter_state_raw)
#   explore_data  the Chart Builder's chart data, a reactive
#   chart_type    the Chart Builder's chart type, a reactive
#
# Defines output$dl_report, output$dl_comparison_report and
# output$dl_comparison_report_sidebar; returns nothing. Everything is read when
# a report is downloaded, not when this is called: server() passes
# explore_data before it has defined it, which works because an argument is
# only evaluated when first used. So never force() these arguments here.
#
# Moved verbatim from server() in app.R; the trial table is data() (was
# rv$data) and the chart type chart_type() (was input$explore_chart_type).
reports_server <- function(output, data, filters, explore_data, chart_type) {
  filt             <- filters$filt
  filter_state_raw <- filters$filter_state_raw


  output$dl_report <- downloadHandler(
    filename = function() paste0("paediatric_trials_report_", Sys.Date(), ".pdf"),
    content  = function(file) {
      notif <- showNotification("Generating PDF report\u2026 this may take 20\u201330 seconds.",
                                duration = NULL, type = "message")
      on.exit(removeNotification(notif), add = TRUE)

      tmp_data <- tempfile(fileext = ".rds")
      saveRDS(filt(), tmp_data)
      on.exit(unlink(tmp_data), add = TRUE)

      tmp_chart <- tempfile(fileext = ".rds")
      saveRDS(explore_data(), tmp_chart)
      on.exit(unlink(tmp_chart), add = TRUE)

      filters <- report_filter_values(isolate(filter_state_raw()))

      # Ensure pdflatex is on PATH (handles TinyTeX on macOS where it isn't
      # in the system PATH, but is a no-op on shinyapps.io / Docker where
      # system texlive puts pdflatex in /usr/bin directly)
      if (!nzchar(Sys.which("pdflatex"))) {
        tl_candidates <- c(
          path.expand("~/Library/TinyTeX/bin"),
          path.expand("~/.TinyTeX/bin"),
          "/opt/TinyTeX/bin"
        )
        for (d in tl_candidates) {
          subs <- list.files(d, full.names = TRUE)
          if (length(subs) > 0 && file.exists(file.path(subs[[1]], "pdflatex"))) {
            orig_path <- Sys.getenv("PATH")
            Sys.setenv(PATH = paste(c(subs[[1]], orig_path), collapse = ":"))
            on.exit(Sys.setenv(PATH = orig_path), add = TRUE)
            break
          }
        }
      }

      if (!nzchar(Sys.which("pdflatex"))) {
        showNotification("pdflatex not found. Install TinyTeX or a system LaTeX distribution.",
                         type = "error", duration = 10)
        return()
      }

      tryCatch(
        rmarkdown::render(
          input       = file.path(getwd(), "rmarkdown", "report.Rmd"),
          output_file = file,
          params      = list(data_path = tmp_data, filters = filters,
                             chart_data_path = tmp_chart,
                             chart_type      = chart_type()),
          envir       = new.env(parent = globalenv()),
          quiet       = TRUE
        ),
        error = function(e) {
          showNotification(paste("PDF generation failed:", conditionMessage(e)),
                           type = "error", duration = 15)
        }
      )
    }
  )

  make_comparison_report_handler <- function() {
    downloadHandler(
    filename = function() paste0("paediatric_adult_comparison_", Sys.Date(), ".pdf"),
    content  = function(file) {
      notif <- showNotification(
        "Generating comparison PDF… this may take 30–45 seconds.",
        duration = NULL, type = "message")
      on.exit(removeNotification(notif), add = TRUE)

      req(data())
      fs <- isolate(filter_state_raw())
      df_comp <- apply_trial_filters(data(), fs, include_age = FALSE)

      tmp_data <- tempfile(fileext = ".rds")
      saveRDS(df_comp, tmp_data)
      on.exit(unlink(tmp_data), add = TRUE)

      filters <- report_filter_values(fs)

      if(!nzchar(Sys.which("pdflatex"))){
        tl_candidates <- c(
          path.expand("~/Library/TinyTeX/bin"),
          path.expand("~/.TinyTeX/bin"),
          "/opt/TinyTeX/bin"
        )
        for(d in tl_candidates){
          subs <- list.files(d, full.names=TRUE)
          if(length(subs)>0 && file.exists(file.path(subs[[1]],"pdflatex"))){
            orig_path <- Sys.getenv("PATH")
            Sys.setenv(PATH=paste(c(subs[[1]],orig_path),collapse=":"))
            on.exit(Sys.setenv(PATH=orig_path),add=TRUE)
            break
          }
        }
      }

      if(!nzchar(Sys.which("pdflatex"))){
        showNotification("pdflatex not found. Install TinyTeX or a system LaTeX distribution.",
                         type="error", duration=10)
        return()
      }

      tryCatch(
        rmarkdown::render(
          input       = file.path(getwd(), "rmarkdown", "comparison_report.Rmd"),
          output_file = file,
          params      = list(data_path = tmp_data, filters = filters),
          envir       = new.env(parent = globalenv()),
          quiet       = TRUE
        ),
        error = function(e) {
          showNotification(paste("Comparison PDF failed:", conditionMessage(e)),
                           type = "error", duration = 15)
        }
      )
    }
    )
  }

  output$dl_comparison_report <- make_comparison_report_handler()
  output$dl_comparison_report_sidebar <- make_comparison_report_handler()
  invisible(NULL)
}
