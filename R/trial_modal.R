# The trial-detail modal, opened from the Data Explorer table and the Overview
# tab's recent-trials table.
#
# App layer (APP_LAYER_FILES): builds Shiny tags, so shiny must be attached
# when these run. The field catalogue comes from curation_app/R/field_spec.R
# (sourced by R/config.R). Moved verbatim from app.R.

# ── The trial-detail modal ────────────────────────────────────────────────────
#
# ONE definition, at file scope, called by both the Data Explorer table and the
# Overview tab's recent-trials table. Those two carried byte-identical 122-line
# copies of this until 2026-08-23, differing only in which reactive they read
# from — so every field added to one had to be remembered for the other, and the
# curation app would have been a third copy.
#
# The field list itself now lives in curation_app/R/field_spec.R, because the
# curation app renders the SAME catalogue as an editable form. Everything below
# is presentation only.
trial_detail_ct <- function(row) {
  ct <- trial_ct_number(row)
  tags$p(style = "margin-bottom:12px;",
    tags$b("CT Number: "),
    tags$a(ct, href = trial_link(row), target = "_blank"),
    if (!is.null(row$transition_eudract_number) && !is.na(row$transition_eudract_number))
      tagList(tags$br(), tags$b("Transition EudraCT Number: "),
              show_val(row$transition_eudract_number))
  )
}

# Fields the curation app needs but the dashboard modal does not. "Drug name,
# as written" (inn) is the per-trial INN override target for reviewers; on the
# dashboard it only duplicates "Drug name, matched", which is what filters and
# counts actually use. Filtered here, not in field_spec.R, because the spec is
# shared with the curation app.
DASHBOARD_HIDDEN_FIELDS <- c("inn")
DASHBOARD_FIELD_SPEC <- Filter(function(f) !f$id %in% DASHBOARD_HIDDEN_FIELDS,
                               TRIAL_FIELD_SPEC)

# Raw beside normalised, for the fields where the register has its own words.
trial_value_table <- function(rows) {
  tags$table(class = "table table-condensed table-bordered",
    style = "font-size:12px;margin-bottom:14px;",
    tags$thead(tags$tr(
      tags$th(style = "width:24%;", "Field"),
      tags$th(style = "width:38%;", "Registry raw / source value"),
      tags$th(style = "width:38%;", "Normalised dashboard value")
    )),
    tags$tbody(lapply(rows, function(r) {
      tags$tr(
        tags$th(r$label),
        tags$td(show_val(r$raw)),
        tags$td(show_val(r$norm))
      )
    }))
  )
}

trial_status_table <- function(rows) {
  tags$table(class = "table table-condensed table-bordered",
    style = "font-size:12px;margin-bottom:0;",
    tags$tbody(lapply(rows, function(r) {
      tags$tr(tags$th(style = "width:34%;", r$label), tags$td(show_val(r$norm)))
    }))
  )
}

trial_detail_modal <- function(row) {
  modalDialog(
    title = tagList(icon("flask"), " Trial Detail"),
    size  = "l",
    easyClose = TRUE,
    footer = modalButton("Close"),
    tags$h4(show_val(row$Full_title)),
    trial_detail_ct(row),
    tags$h4("Registry Raw Values vs Normalised Values"),
    trial_value_table(field_rows(row, group = "entities", spec = DASHBOARD_FIELD_SPEC)),
    tags$h4("Dates, Status, and Results"),
    trial_status_table(field_rows(row, group = "status"))
  )
}
