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
  library(stringdist)
})


# ── EMA CTIS MedDRA SOC code lookup ──────────────────────────────────────────
ctis_soc_lookup <- c(
  "100000004848" = "Investigations",
  "100000004849" = "Cardiac disorders",
  "100000004850" = "Congenital, familial and genetic disorders",
  "100000004851" = "Blood and lymphatic system disorders",
  "100000004852" = "Nervous system disorders",
  "100000004853" = "Eye disorders",
  "100000004854" = "Ear and labyrinth disorders",
  "100000004855" = "Respiratory, thoracic and mediastinal disorders",
  "100000004856" = "Gastrointestinal disorders",
  "100000004857" = "Renal and urinary disorders",
  "100000004858" = "Skin and subcutaneous tissue disorders",
  "100000004859" = "Musculoskeletal and connective tissue disorders",
  "100000004860" = "Endocrine disorders",
  "100000004861" = "Metabolism and nutrition disorders",
  "100000004862" = "Infections and infestations",
  "100000004863" = "Injury, poisoning and procedural complications",
  "100000004864" = "Neoplasms benign, malignant and unspecified (incl cysts and polyps)",
  "100000004865" = "Surgical and medical procedures",
  "100000004866" = "Vascular disorders",
  "100000004867" = "General disorders and administration site conditions",
  "100000004868" = "Pregnancy, puerperium and perinatal conditions",
  "100000004869" = "Social circumstances",
  "100000004870" = "Immune system disorders",
  "100000004871" = "Hepatobiliary disorders",
  "100000004872" = "Reproductive system and breast disorders",
  "100000004873" = "Psychiatric disorders"
)

# Sentence-case a single term string, preserving short all-caps medical acronyms
# (HIV, COPD, ADHD, ...) that are ≤5 uppercase letters, optionally followed by
# digits/hyphens (HIV-1, CAR-T). Longer all-caps words (NERVOUS, SYSTEM) are
# treated as wrongly-cased and lowercased like any other word.
sentence_case_term <- function(s) {
  if (is.na(s) || s == "") return(s)
  words <- strsplit(s, " ")[[1]]
  acronym <- grepl("^[A-Z]{2,5}([-/][A-Z0-9]+)*$", words)
  lowered <- tolower(s)
  out     <- strsplit(lowered, " ")[[1]]
  out[1]  <- paste0(toupper(substr(out[1], 1, 1)), substr(out[1], 2, nchar(out[1])))
  out[acronym] <- words[acronym]
  paste(out, collapse = " ")
}

clean_meddra_term <- function(x) {
  if (is.na(x) || x == "") return(NA_character_)
  parts <- trimws(strsplit(x, " / ")[[1]])
  # American → MedDRA preferred British spelling (case-insensitive)
  parts <- gsub("hemophilia",    "haemophilia",    parts, ignore.case = TRUE)
  parts <- gsub("leukemia",      "leukaemia",      parts, ignore.case = TRUE)
  parts <- gsub("\\btumors?\\b", "tumour",         parts, ignore.case = TRUE, perl = TRUE)
  parts <- gsub("diarrhea",      "diarrhoea",      parts, ignore.case = TRUE)
  parts <- gsub("gastroesophag", "gastrooesophag", parts, ignore.case = TRUE)
  parts <- gsub("(?<![oO])esophag", "oesophag",    parts, ignore.case = TRUE, perl = TRUE)
  parts <- gsub("tyrosinemia",   "tyrosinaemia",   parts, ignore.case = TRUE)
  parts <- gsub("localized",     "localised",      parts, ignore.case = TRUE)
  # Roman numeral type notation → Arabic (IV before III before II before I)
  parts <- gsub("\\btype iv\\b",  "type 4", parts, ignore.case = TRUE)
  parts <- gsub("\\btype iii\\b", "type 3", parts, ignore.case = TRUE)
  parts <- gsub("\\btype ii\\b",  "type 2", parts, ignore.case = TRUE)
  parts <- gsub("\\btype i\\b",   "type 1", parts, ignore.case = TRUE)
  # Collapse staging / disease-state qualifiers to base pathology name.
  # Leading qualifier (space-separated only — "Relapsing-remitting MS" is untouched
  # because of the hyphen; "Refractory" excluded here since it can be a core disease
  # descriptor e.g. "Refractory hypertension").
  parts <- gsub(
    "^(metastatic|advanced|recurrent|relapsed|unresectable|locally advanced|progression of)\\s+",
    "", parts, ignore.case = TRUE, perl = TRUE)
  # Trailing qualifier (refractory safe to strip here — it follows the disease name)
  parts <- gsub(
    "\\s+(metastatic|recurrent|refractory|relapse|relapsed)$",
    "", parts, ignore.case = TRUE, perl = TRUE)
  # WHO clinical stage / NYHA class — run before generic stage so no residue remains
  parts <- gsub("\\s+WHO\\s+clinical\\s+stage\\s+\\w+", "", parts, ignore.case = TRUE)
  parts <- gsub("\\s+NYHA\\s+class\\s+\\w+",            "", parts, ignore.case = TRUE)
  # Trailing stage designation: "stage IV", "stage IIIB", "stage unspecified"
  # "End stage renal disease" is safe — "renal" is not a Roman/Arabic numeral.
  parts <- gsub(
    "\\s+stage\\s+([IVXivx0-9]+[A-Za-z]?|unspecified)(\\s.*)?$",
    "", parts, ignore.case = TRUE, perl = TRUE)
  parts <- trimws(parts)
  # Sentence-case: collapses all case variants into one canonical form
  parts <- vapply(parts, sentence_case_term, character(1))
  parts <- unique(trimws(parts[!is.na(parts) & parts != ""]))
  if (length(parts) == 0) NA_character_ else paste(parts, collapse = " / ")
}

clean_organ_class <- function(x) {
  if (is.na(x) || x == "") return(NA_character_)
  parts <- trimws(strsplit(x, " / ")[[1]])
  cleaned <- sapply(parts, function(p) {
    if (grepl("^[0-9]+ - ", p)) {
      sub("^[0-9]+ - ", "", p)                    # EUCTR: strip numeric prefix
    } else if (grepl("^[0-9]+$", trimws(p))) {
      lbl <- ctis_soc_lookup[trimws(p)]
      if (!is.na(lbl)) unname(lbl) else NA_character_ # CTIS: look up code
    } else {
      p
    }
  })
  # Normalise "unspecified incl cysts and polyps" (EUCTR) to canonical form with parens (CTIS)
  cleaned <- sub("unspecified incl cysts and polyps",
                 "unspecified (incl cysts and polyps)", cleaned, fixed = TRUE)
  cleaned <- vapply(cleaned, sentence_case_term, character(1))
  cleaned <- unique(trimws(cleaned[!is.na(cleaned)]))
  if (length(cleaned) == 0) NA_character_ else paste(cleaned, collapse = " / ")
}

# Normalise a raw substance string to lowercase tokens suitable for joining.
# Strips concentrations, common salt/formulation suffixes, then splits on ; and /.
# Returns a character vector (length 0 for empty input).
norm_pip_substance <- function(x) {
  if (is.na(x) || !nchar(str_trim(as.character(x)))) return(character(0))
  x <- tolower(str_squish(as.character(x)))
  x <- str_remove_all(x, "\\d+[,.]?\\d*\\s*(mg|mcg|micrograms?|µg|ug|g|ml|l|%)/?[a-z]*\\b")
  x <- str_remove_all(x,
    "\\b(hydrochloride|hydrobromide|sulfate|sulphate|phosphate|acetate|maleate|fumarate|tartrate|citrate|mesylate|tosylate|besylate|monohydrate|dihydrate|trihydrate|sesquihydrate|sodium|potassium|calcium|magnesium|zinc|aluminum|aluminium|monosodium|disodium)\\b")
  tokens <- str_squish(unlist(str_split(x, "[;/]")))
  unique(tokens[nchar(tokens) >= 4])
}

is_exploratory_substance <- function(x) {
  key <- str_to_lower(coalesce(as.character(x), ""))
  nchar(key) >= 3 &
    str_detect(key, "[[:alpha:]]") &
    !str_detect(key, regex("^\\d+[,.]?\\d*\\s*%?\\s*(w|w/v|v/v)?$|^dose$|^the placebo|\\bplacebo\\b|not yet established|not available|not applicable|^na$|^n/a$|^none$|^ml\\b|^mg\\b|micrograms?|concentrate|solution|solución|solucion|injectable|inyectable|injection|infusion|injektionslösung|iniettabile|comprimidos|recubiertos|pel[ií]cula|capsules?|tablets?|poudre|polvere|polvo|solvant|solvente|sodium chloride|nacl|magnesium stearate|kwikpen",
                           ignore_case = TRUE))
}

load_pip_decisions <- function(path = PIP_DECISIONS_PATH) {
  required <- c(
    "pip_procedure_number", "pip_decision_number", "ema_url",
    "decision_type_code", "decision_date", "active_substance", "condition"
  )
  if (!file.exists(path)) {
    return(tibble(!!!setNames(rep(list(character()), length(required)), required)))
  }

  df <- tryCatch(read.csv(path, stringsAsFactors = FALSE, check.names = FALSE),
                 error = function(e) NULL)
  if (is.null(df)) {
    warning("Could not read PIP decisions lookup at ", path)
    return(tibble(!!!setNames(rep(list(character()), length(required)), required)))
  }

  for (col in setdiff(required, names(df))) df[[col]] <- NA_character_
  df %>%
    mutate(
      pip_procedure_number = toupper(str_trim(as.character(pip_procedure_number))),
      pip_decision_number  = toupper(str_trim(as.character(pip_decision_number))),
      decision_type_code   = toupper(str_trim(decision_type_code))
    ) %>%
    select(all_of(required)) %>%
    distinct()
}

build_pip_decision_substance_index <- function(path = PIP_DECISIONS_PATH) {
  load_pip_decisions(path) %>%
    filter(!is.na(active_substance), nchar(str_trim(active_substance)) > 0) %>%
    mutate(
      pip_decision_label = coalesce(pip_decision_number, pip_procedure_number, ema_url),
      substance_token = lapply(active_substance, norm_pip_substance)
    ) %>%
    unnest(substance_token) %>%
    filter(!is.na(substance_token), nchar(str_trim(substance_token)) > 0) %>%
    distinct(substance_token, pip_decision_label, .keep_all = TRUE)
}

build_trial_pip_substance_index <- function(d) {
  empty <- tibble(
    `_id` = character(), register = character(), year = integer(),
    active_substance = character(), substance_token = character()
  )
  if (is.null(d) || nrow(d) == 0 || !"substance_label" %in% names(d)) return(empty)

  d %>%
    select(`_id`, register, year = analysis_year, substance_label) %>%
    filter(!is.na(substance_label), nchar(str_trim(substance_label)) > 0) %>%
    separate_rows(substance_label, sep = " / ") %>%
    mutate(active_substance = str_squish(substance_label)) %>%
    filter(is_exploratory_substance(active_substance),
           !is.na(active_substance), nchar(active_substance) > 0) %>%
    mutate(substance_token = lapply(active_substance, norm_pip_substance)) %>%
    unnest(substance_token) %>%
    filter(!is.na(substance_token), nchar(str_trim(substance_token)) > 0) %>%
    distinct(`_id`, register, year, active_substance, substance_token)
}

add_pip_analysis_cache <- function(d) {
  if (is.null(d) || nrow(d) == 0) return(d)
  trial_index <- build_trial_pip_substance_index(d)
  summary <- trial_index %>%
    group_by(`_id`) %>%
    summarise(
      pip_active_substances = paste(sort(unique(active_substance)), collapse = " / "),
      pip_substance_tokens  = paste(sort(unique(substance_token)), collapse = " / "),
      .groups = "drop"
    )

  d <- d %>%
    select(-any_of(c("pip_active_substances", "pip_substance_tokens"))) %>%
    left_join(summary, by = "_id")
  if (!"pip_active_substances" %in% names(d)) d$pip_active_substances <- NA_character_
  if (!"pip_substance_tokens" %in% names(d)) d$pip_substance_tokens <- NA_character_

  attr(d, "pip_trial_substance_index") <- trial_index
  attr(d, "pip_decision_substance_index") <- build_pip_decision_substance_index()
  d
}

# ══════════════════════════════════════════════════════════════════════════════
# 1. CONFIGURATION
# ══════════════════════════════════════════════════════════════════════════════
try(setwd("/shiny_trials/shiny_trials"), silent = TRUE)

DB_PATH       <- Sys.getenv("DB_PATH", unset = "./data/trials.sqlite")
DB_COLLECTION <- Sys.getenv("DB_COLLECTION", unset = "trials")
CACHE_PATH    <- Sys.getenv("CACHE_PATH", unset = "trials_cache.rds")
PIP_DECISIONS_PATH <- Sys.getenv("PIP_DECISIONS_PATH", unset = "config/pip_decisions.csv")
# Human curation outranks everything the pipeline produces — see
# attach_sponsor_labels(). Read fresh on every load, never cached.
REVIEW_LEDGER_PATH <- Sys.getenv("REVIEW_LEDGER_PATH",
                                 unset = "config/review_ledger/review_decisions.csv")
# Per-trial corrections from the curation app. In data/ and not config/ because
# the nightly does `git reset --hard origin/main`, which reverts config/ every
# night — the trap AGENTS/DEPLOY.md documents for SPONSOR_V2_DIR. It reaches
# Posit the same way the label CSVs do, force-added onto the deploy branch.
TRIAL_OVERRIDES_PATH <- Sys.getenv("TRIAL_OVERRIDES_PATH",
                                   unset = "data/trial_overrides.csv")
SPONSOR_QUEUE_PATH <- Sys.getenv("SPONSOR_QUEUE_PATH",
                                 unset = "config/sponsor_norm_v2/E_review_queue.csv")
STATUS_CHOICES <- c("Ongoing", "Completed", "Withdrawn", "Not Authorised", "Administrative", "Unknown")
# What the status filter selects by default and on reset. Refused applications
# never ran, so counting them as trials biases every trend upwards (flaw 5);
# they stay in the cache and one click brings them back.
STATUS_DEFAULT <- setdiff(STATUS_CHOICES, "Not Authorised")
# Cache-invalidation key, NOT the app version: bump it only when the data that
# lands in trials_cache.rds changes shape or meaning. A release that touches the
# UI alone leaves it alone, or every deployment pays for a full rebuild.
DATA_PROCESSING_VERSION <- "2026-12-v0.22.6-population-by-year"
# Joins the labels of a trial with several sponsors (see sponsor_long()). It is
# defined HERE, before the data load, because attach_sponsor_labels() uses it
# while the app starts: defined further down, the load failed with "object
# 'SPONSOR_SEP' not found" and the app came up with no data.
SPONSOR_SEP <- "; "

# The recoded-field catalogue, SHARED with curation_app/. It lives there because
# a Posit bundle is rooted at a directory and cannot reference paths above it, so
# the curation app cannot reach up into the repo root — but this app can reach
# down. manifest.json carries the path explicitly; if it is dropped from the
# bundle this source() is what says so.
#
# Sourced HARD, not guarded with file.exists(). A missing spec would otherwise
# render a trial-detail modal with no rows in it and nothing anywhere would
# report that — the same silent-success failure the regression gate is built to
# avoid.
FIELD_SPEC_PATH <- Sys.getenv("FIELD_SPEC_PATH",
                              unset = "curation_app/R/field_spec.R")
source(FIELD_SPEC_PATH)

# Derived-column definitions (year, participants, phase, orphan, PIP), kept
# apart from app.R so tests/derive.R can check them without loading the cache.
source("R/derive.R")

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

# ══════════════════════════════════════════════════════════════════════════════
# 2. THEMES
# ══════════════════════════════════════════════════════════════════════════════

# R-side colour palette — used by tc() for charts, KPI cards, plot colours.
# AdminLTE shell theming is handled by the `fresh` package below.
THEMES <- list(
  Nord = list(
    bg0="#2E3440",bg1="#3B4252",bg2="#434C5E",bg3="#4C566A",
    fg0="#D8DEE9",fg1="#E5E9F0",fg2="#ECEFF4",
    frost0="#8FBCBB",frost1="#88C0D0",frost2="#81A1C1",frost3="#5E81AC",
    red="#BF616A",orange="#D08770",yellow="#EBCB8B",
    green="#A3BE8C",purple="#B48EAD",
    s_ongoing="#A3BE8C",s_completed="#EBCB8B",s_withdrawn="#D08770",s_other="#BF616A",
    r_euctr="#5E81AC",r_ctis="#88C0D0",
    chart_bg="#434C5E",chart_fg="#D8DEE9",chart_grid="#4C566A",
    spinner="#88C0D0"),
  `Nord Light` = list(
    bg0="#ECEFF4",bg1="#E5E9F0",bg2="#D8DEE9",bg3="#C4CEDE",
    fg0="#2E3440",fg1="#3B4252",fg2="#434C5E",
    frost0="#8FBCBB",frost1="#88C0D0",frost2="#81A1C1",frost3="#5E81AC",
    red="#BF616A",orange="#D08770",yellow="#EBCB8B",
    green="#A3BE8C",purple="#B48EAD",
    s_ongoing="#A3BE8C",s_completed="#EBCB8B",s_withdrawn="#D08770",s_other="#BF616A",
    r_euctr="#5E81AC",r_ctis="#88C0D0",
    chart_bg="#FFFFFF",chart_fg="#2E3440",chart_grid="#E5E9F0",
    spinner="#81A1C1"),
  Default = list(
    bg0="#ecf0f5",bg1="#ffffff",bg2="#f5f5f5",bg3="#d2d6de",
    fg0="#333333",fg1="#666666",fg2="#000000",
    frost0="#3c8dbc",frost1="#00c0ef",frost2="#0073b7",frost3="#3c8dbc",
    red="#dd4b39",orange="#ff851b",yellow="#f39c12",
    green="#00a65a",purple="#605ca8",
    s_ongoing="#00a65a",s_completed="#f39c12",s_withdrawn="#ff851b",s_other="#dd4b39",
    r_euctr="#3c8dbc",r_ctis="#00c0ef",
    chart_bg="#ffffff",chart_fg="#333333",chart_grid="#e5e5e5",
    spinner="#3c8dbc")
)

# ── fresh AdminLTE themes ───────────────────────────────────────────────────
# Written once at startup into www/; served as static linked stylesheets.
# fresh compiles AdminLTE SASS variables so box headers, sidebar, body colours
# are canonical — no !important cascade battles.

.make_fresh_theme <- function(content_bg, box_bg,
                              sidebar_bg = "#2E3440", sidebar_fg = "#D8DEE9",
                              sidebar_hover = "#3B4252") {
  fresh::create_theme(
    fresh::adminlte_color(
      light_blue = "#5E81AC", aqua     = "#2E5F8A",
      green      = "#A3BE8C", yellow   = "#5E81AC",
      red        = "#BF616A", orange   = "#D08770",
      purple     = "#B48EAD", navy     = "#2E3440",
      black      = "#2E3440", gray_lte = "#4C566A"
    ),
    fresh::adminlte_sidebar(
      width                    = "300px",
      dark_bg                  = sidebar_bg,
      dark_color               = sidebar_fg,
      dark_hover_bg            = sidebar_hover,
      dark_hover_color         = "#ECEFF4",
      dark_submenu_bg          = sidebar_hover,
      dark_submenu_color       = sidebar_fg,
      dark_submenu_hover_color = "#ECEFF4"
    ),
    fresh::adminlte_global(
      content_bg  = content_bg,
      box_bg      = box_bg,
      info_box_bg = box_bg
    ),
    output_file = NULL
  )
}

.NORD_FRESH       <- .make_fresh_theme("#3B4252", "#434C5E")
.NORD_LIGHT_FRESH <- .make_fresh_theme("#ECEFF4", "#FFFFFF")

# ── Supplement CSS ──────────────────────────────────────────────────────────
# Covers elements fresh doesn't reach: DataTables, modals, links, sliders,
# sidebar selectize controls, filter chips, and the header/navbar background.
generate_supplement_css <- function(t) {
  sprintf('
  body{background:%s!important;color:%s}
  .skin-blue .main-header .logo{background:%s!important;color:%s!important;font-weight:700;font-size:15px}
  .skin-blue .main-header .logo:hover{background:%s!important}
  .skin-blue .main-header .navbar{background:%s!important}
  .skin-blue .main-header .navbar .sidebar-toggle{color:%s!important}
  .sidebar .form-control,.sidebar .selectize-input{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .sidebar .selectize-dropdown{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .sidebar .selectize-dropdown .active{background:%s!important;color:%s!important}
  .sidebar label,.sidebar .checkbox label,.sidebar .radio label{color:%s!important}
  .dataTables_wrapper{color:%s!important}
  table.dataTable{background:%s!important;color:%s!important}
  table.dataTable thead th,table.dataTable thead td,
  .dataTables_scrollHead table thead th,.dataTables_scrollHead table thead td{
    background:%s!important;color:%s!important;border-bottom:2px solid %s!important}
  table.dataTable thead tr,.dataTables_scrollHead,.dataTables_scrollHeadInner,
  .dataTables_scrollHead table thead tr{background:%s!important}
  table.dataTable thead .sorting,table.dataTable thead .sorting_asc,
  table.dataTable thead .sorting_desc,table.dataTable thead .sorting_asc_disabled,
  table.dataTable thead .sorting_desc_disabled,
  .dataTables_scrollHead table thead .sorting,
  .dataTables_scrollHead table thead .sorting_asc,
  .dataTables_scrollHead table thead .sorting_desc{background-color:%s!important;color:%s!important}
  table.dataTable tbody tr{background:%s!important}
  table.dataTable tbody tr:hover{background:%s!important}
  table.dataTable tbody td{border-top:1px solid %s!important}
  .dataTables_info,.dataTables_length,.dataTables_filter,
  .dataTables_paginate{color:%s!important}
  .dataTables_filter input,.dataTables_length select{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .paginate_button{color:%s!important}
  .paginate_button.current{background:%s!important;color:%s!important;border:1px solid %s!important}
  .dataTables_wrapper thead input,.dataTables_wrapper thead select{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .btn-warning{background:%s!important;border-color:%s!important;color:#fff!important}
  .btn-warning:hover{opacity:.85}
  .btn-info{background:%s!important;border-color:%s!important;color:#fff!important}
  .btn-info:hover{opacity:.85}
  a{color:%s}a:hover{color:%s}
  .modal-content{background:%s!important;color:%s!important;border:1px solid %s}
  .modal-header{border-bottom:1px solid %s!important}
  .modal-footer{border-top:1px solid %s!important}
  .irs--shiny .irs-bar{background:%s;border-color:%s}
  .irs--shiny .irs-handle{background:%s;border:2px solid %s}
  .irs--shiny .irs-single{background:%s;color:%s}
  .irs--shiny .irs-line{background:%s}
  .irs--shiny .irs-grid-text,.irs--shiny .irs-min,.irs--shiny .irs-max{color:%s;background:%s}
  .filter-chip-row{background:%s!important;border-top-color:%s!important;border-bottom-color:%s!important}
  .filter-chip{border-color:%s!important}
  .filter-chip-key{background:%s!important}
  .filter-chip-val{background:%s!important}
  td.ellipsis{max-width:350px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
  body.skin-blue .main-sidebar,body.skin-blue .left-side,
  .skin-blue .main-sidebar,.skin-blue .left-side,
  .main-sidebar,.left-side{background:%s!important;background-color:%s!important}
  .skin-blue .sidebar,.sidebar-wrapper{background:%s!important;background-color:%s!important}',
    t$bg0, t$fg0,
    t$bg0, t$fg2, t$bg1, t$bg0, t$fg0,
    t$bg2, t$fg0, t$bg3,
    t$bg2, t$fg0, t$bg3, t$frost2, t$fg2, t$fg0,
    t$fg0, t$bg1, t$fg0,
    t$bg2, t$fg2, t$bg3, t$bg2,
    t$bg2, t$fg2,
    t$bg1, t$bg2, t$bg3,
    t$fg0, t$bg2, t$fg0, t$bg3,
    t$fg0, t$bg1, t$fg2, t$bg2,
    t$bg2, t$fg0, t$bg3,
    t$orange, t$orange, t$frost3, t$frost3,
    t$frost1, t$frost0,
    t$bg1, t$fg0, t$bg3, t$bg2, t$bg2,
    t$frost2, t$frost2, t$frost1, t$frost3, t$frost2, t$fg2, t$bg3, t$fg0, t$bg2,
    t$bg1, t$frost2, t$bg2, t$frost3, t$frost3, t$frost2,
    t$bg0, t$bg0, t$bg0, t$bg0
  )
}

SIDEBAR_SUBMENU_CSS <- '
  .skin-blue .sidebar-menu .treeview-menu>li>a{color:#B0BAC9!important;padding-left:38px!important}
  .skin-blue .sidebar-menu .treeview-menu>li:hover>a{color:#ECEFF4!important;background:#3B4252!important}
  .skin-blue .sidebar-menu .treeview-menu>li.active>a{color:#ECEFF4!important;background:#3B4252!important;border-left:3px solid #88C0D0!important}
  .skin-blue .sidebar-menu .treeview>a>.fa-angle-left{color:#B0BAC9!important}
'
NORD_SUPPLEMENT <- paste0(generate_supplement_css(THEMES$Nord), SIDEBAR_SUBMENU_CSS)
NORD_LIGHT_SUPPLEMENT <- paste0(
  generate_supplement_css(THEMES[["Nord Light"]]),
  SIDEBAR_SUBMENU_CSS,
  # Sidebar stays dark — override the light-theme colours the supplement generates
  '.sidebar .form-control,.sidebar .selectize-input{background:#3B4252!important;color:#D8DEE9!important;border:1px solid #4C566A!important}
   .sidebar .selectize-dropdown{background:#3B4252!important;color:#D8DEE9!important;border:1px solid #4C566A!important}
   .sidebar .selectize-dropdown .active{background:#434C5E!important;color:#ECEFF4!important}
   .sidebar label,.sidebar .checkbox label,.sidebar .radio label{color:#D8DEE9!important}
   .sidebar-tabset .nav-tabs>li>a{color:#D8DEE9!important}
   .sidebar-tabset .nav-tabs>li.active>a{color:#ECEFF4!important}
   .filter-badge{background:#88C0D0!important;color:#2E3440!important}
   .trial-count-n{color:#88C0D0!important}',
  # Nav cards — use dark overlay on light main panel background
  '.qs-card{background:rgba(0,0,0,0.04)!important;border:1px solid rgba(0,0,0,0.1)!important;box-shadow:0 1px 3px rgba(0,0,0,0.08)!important}
   .qs-card:hover{background:rgba(0,0,0,0.08)!important}',
  # Misc light-theme corrections
  '.bg-yellow{color:#2E3440!important}.bg-green{color:#2E3440!important}.bg-blue{color:#2E3440!important}
   .content-wrapper a:not(.btn){color:#5E81AC!important}.content-wrapper a:not(.btn):hover{color:#4C6E96!important}
   .skin-blue .main-header .navbar .dropdown>a{color:#2E3440!important}
   #nav_subtitle{color:#2E3440!important}',
  # Orientation strip divider is white in static CSS — invisible on light bg
  '.insight-divider{background:rgba(0,0,0,0.15)!important}',
  # Logo bar background must match the dark sidebar, not the light main panel
  '.skin-blue .main-header .logo{background:#2E3440!important;color:#D8DEE9!important;font-weight:700;font-size:15px}
   .skin-blue .main-header .logo:hover{background:#3B4252!important}',
  # Sidebar p/h4 text inherits body dark colour — force light
  '.sidebar p,.sidebar h4,.sidebar .tab-content p{color:#D8DEE9!important}',
  # Filter group summaries: base state inherits dark body text; open state has hardcoded #3c8dbc
  '.sidebar .filter-groups details>summary{color:#D8DEE9!important}
   .sidebar .filter-groups details[open]>summary{color:#88C0D0!important}',
  # Sidebar nav links: global a{color:#5E81AC} bleeds in — restore exact dark-Nord values
  # Full sidebar copy from dark theme — use body.skin-blue compound selector for maximum specificity
  'body.skin-blue .main-sidebar,body.skin-blue .left-side,
   .skin-blue .main-sidebar,.skin-blue .left-side,
   .main-sidebar,.left-side{background:#2E3440!important;background-color:#2E3440!important}
   body.skin-blue .sidebar,.skin-blue .sidebar,.sidebar-wrapper{background:#2E3440!important;background-color:#2E3440!important}
   .skin-blue .sidebar-menu>li>a,.skin-blue .sidebar a{color:#D8DEE9!important}
   .skin-blue .sidebar-menu>li:hover>a{color:#ECEFF4!important;background:#3B4252!important;background-color:#3B4252!important}
   .skin-blue .sidebar-menu>li.active>a{color:#ECEFF4!important;background:#3B4252!important;background-color:#3B4252!important;border-left-color:#88C0D0!important}
   .skin-blue .sidebar-menu>li.header{color:#4C566A!important;background:#2E3440!important;background-color:#2E3440!important}',
  # DataTable — match white box background; base supplement uses bg1/bg2 (too dark for light theme)
  'table.dataTable{background:#FFFFFF!important}
   table.dataTable tbody tr{background:#FFFFFF!important}
   table.dataTable tbody tr:hover{background:#F0F2F5!important}
   table.dataTable tbody td{border-top:1px solid #E5E9F0!important}
   table.dataTable thead th,table.dataTable thead td,
   .dataTables_scrollHead table thead th,.dataTables_scrollHead table thead td,
   table.dataTable thead tr,.dataTables_scrollHead,.dataTables_scrollHeadInner,
   .dataTables_scrollHead table thead tr,
   table.dataTable thead .sorting,table.dataTable thead .sorting_asc,
   table.dataTable thead .sorting_desc,table.dataTable thead .sorting_asc_disabled,
   table.dataTable thead .sorting_desc_disabled,
   .dataTables_scrollHead table thead .sorting,
   .dataTables_scrollHead table thead .sorting_asc,
   .dataTables_scrollHead table thead .sorting_desc{background:#E5E9F0!important;color:#2E3440!important}'
)

generate_css_DELETED <- function(t) {
  sprintf('
  body{background:%s!important;color:%s}
  .skin-blue .main-header .logo{background:%s!important;color:%s!important;font-weight:700;font-size:15px}
  .skin-blue .main-header .logo:hover{background:%s!important}
  .skin-blue .main-header .navbar{background:%s!important}
  .skin-blue .main-header .navbar .sidebar-toggle{color:%s!important}
  .skin-blue .main-header .navbar .sidebar-toggle:hover{background:%s!important}
  .skin-blue .main-sidebar,.skin-blue .left-side{background:%s!important}
  .skin-blue .sidebar-menu>li>a{color:%s!important;border-left:3px solid transparent}
  .skin-blue .sidebar-menu>li:hover>a,.skin-blue .sidebar-menu>li.active>a{
    background:%s!important;color:%s!important;border-left:3px solid %s}
  .skin-blue .sidebar a{color:%s!important}
  .sidebar h4{color:%s!important}.sidebar hr{border-color:%s}
  .sidebar .form-control,.sidebar .selectize-input{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .sidebar .selectize-dropdown{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .sidebar .selectize-dropdown .active{background:%s!important;color:%s!important}
  .sidebar label,.sidebar .checkbox label,.sidebar .radio label{color:%s!important}
  .content-wrapper,.right-side{background:%s!important}
  .box{background:%s!important;border:1px solid %s!important;
    border-radius:6px;box-shadow:0 2px 8px rgba(0,0,0,.25)}
  .box-header{color:%s!important}.box-header .box-title{color:%s!important}
  .box.box-solid.box-primary{border-top:3px solid %s!important}
  .box.box-solid.box-info{border-top:3px solid %s!important}
  .box.box-solid.box-warning{border-top:3px solid %s!important}
  .box.box-solid.box-primary>.box-header,.box.box-solid.box-info>.box-header,
  .box.box-solid.box-warning>.box-header,.box.box-solid.box-success>.box-header,
  .box.box-solid.box-danger>.box-header{background:%s!important;color:%s!important}
  .box-header.with-border{border-bottom:1px solid %s!important}
  .small-box{border-radius:6px;box-shadow:0 2px 8px rgba(0,0,0,.25)}
  .small-box h3,.small-box p{color:%s!important}
  .bg-blue{background:%s!important}.bg-green{background:%s!important}
  .bg-yellow{background:%s!important;color:%s!important}
  .bg-purple{background:%s!important}
  .dataTables_wrapper{color:%s!important}
  table.dataTable{background:%s!important;color:%s!important}
  table.dataTable thead th,table.dataTable thead td,
  .dataTables_scrollHead table thead th,.dataTables_scrollHead table thead td{
    background:%s!important;color:%s!important;
    border-bottom:2px solid %s!important}
  table.dataTable thead tr,.dataTables_scrollHead,.dataTables_scrollHeadInner,
  .dataTables_scrollHead table thead tr{background:%s!important}
  table.dataTable thead .sorting,table.dataTable thead .sorting_asc,
  table.dataTable thead .sorting_desc,table.dataTable thead .sorting_asc_disabled,
  table.dataTable thead .sorting_desc_disabled,
  .dataTables_scrollHead table thead .sorting,
  .dataTables_scrollHead table thead .sorting_asc,
  .dataTables_scrollHead table thead .sorting_desc{background-color:%s!important;color:%s!important}
  table.dataTable tbody tr{background:%s!important}
  table.dataTable tbody tr:hover{background:%s!important}
  table.dataTable tbody td{border-top:1px solid %s!important}
  .dataTables_info,.dataTables_length,.dataTables_filter,
  .dataTables_paginate{color:%s!important}
  .dataTables_filter input,.dataTables_length select{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .paginate_button{color:%s!important}
  .paginate_button.current{background:%s!important;color:%s!important;
    border:1px solid %s!important}
  .dataTables_wrapper thead input,.dataTables_wrapper thead select{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  td.ellipsis{max-width:350px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
  .btn-warning{background:%s!important;border-color:%s!important;color:%s!important}
  .btn-warning:hover{opacity:.85}
  .btn-success{background:%s!important;border-color:%s!important;color:%s!important}
  .btn-info{background:%s!important;border-color:%s!important;color:%s!important}
  a{color:%s}a:hover{color:%s}
  .modal-content{background:%s!important;color:%s!important;border:1px solid %s}
  .modal-header{border-bottom:1px solid %s!important}
  .modal-footer{border-top:1px solid %s!important}
  .irs--shiny .irs-bar{background:%s;border-color:%s}
  .irs--shiny .irs-handle{background:%s;border:2px solid %s}
  .irs--shiny .irs-single{background:%s;color:%s}
  .irs--shiny .irs-line{background:%s}
  .irs--shiny .irs-grid-text,.irs--shiny .irs-min,.irs--shiny .irs-max{
    color:%s;background:%s}
  .filter-chip-row{background:%s!important;border-top-color:%s!important;border-bottom-color:%s!important}
  .filter-chip{border-color:%s!important}
  .filter-chip-key{background:%s!important}
  .filter-chip-val{background:%s!important}',
          t$bg0,t$fg0,t$bg1,t$frost1,t$bg2,t$bg1,t$fg0,t$bg2,
          t$bg0,t$fg0,t$bg2,t$frost1,t$frost1,t$fg0,t$frost1,t$bg3,
          t$bg2,t$fg0,t$bg3,t$bg2,t$fg0,t$bg3,t$frost2,t$fg2,t$fg0,
          t$bg1,t$bg1,t$bg2,t$fg1,t$fg2,t$frost3,t$frost1,t$orange,t$frost3,t$fg2,t$bg2,
          t$fg2,t$frost3,t$green,t$yellow,t$bg0,t$purple,
          t$fg0,t$bg1,t$fg0,t$bg2,t$fg2,t$bg3,t$bg2,t$bg2,t$fg2,t$bg1,t$bg2,t$bg2,
          t$fg0,t$bg2,t$fg0,t$bg3,t$fg0,t$frost2,t$fg2,t$frost2,
          t$bg2,t$fg0,t$bg3,
          t$orange,t$orange,t$bg0,t$green,t$green,t$bg0,t$frost2,t$frost2,t$fg2,
          t$frost1,t$frost0,t$bg1,t$fg0,t$bg3,t$bg2,t$bg2,
          t$frost2,t$frost2,t$frost1,t$frost3,t$frost2,t$fg2,t$bg3,t$fg0,t$bg2,
          t$bg1,t$frost2,t$bg2,t$frost3,t$frost3,t$frost2)
}

# NORD_CSS / NORD_LIGHT_CSS replaced by fresh themes + generate_supplement_css above.

# ══════════════════════════════════════════════════════════════════════════════
# 3. COUNTRY CLEANING
# ══════════════════════════════════════════════════════════════════════════════

KNOWN_COUNTRIES <- c(
  "Austria","Belgium","Bulgaria","Croatia","Cyprus","Czech Republic","Czechia",
  "Denmark","Estonia","Finland","France","Germany","Greece","Hungary","Ireland",
  "Italy","Latvia","Lithuania","Luxembourg","Malta","Netherlands","Poland",
  "Portugal","Romania","Slovakia","Slovenia","Spain","Sweden","Norway","Iceland",
  "Liechtenstein","Switzerland","United Kingdom","Great Britain",
  "Albania","Algeria","Argentina","Armenia","Australia","Azerbaijan","Bangladesh",
  "Belarus","Bolivia","Bosnia and Herzegovina","Brazil","Canada","Chile","China",
  "Colombia","Cuba","Dominican Republic","Ecuador","Egypt","Ethiopia","Georgia",
  "Ghana","Guatemala","India","Indonesia","Iran","Iraq","Israel","Japan","Jordan",
  "Kazakhstan","Kenya","South Korea","Kuwait","Lebanon","Malaysia","Mexico",
  "Moldova","Mongolia","Montenegro","Morocco","Mozambique","Myanmar","Nepal",
  "New Zealand","Nigeria","North Macedonia","Pakistan","Panama","Paraguay","Peru",
  "Philippines","Qatar","Russia","Russian Federation","Rwanda","Saudi Arabia",
  "Senegal","Serbia","Singapore","South Africa","Sri Lanka","Taiwan","Tanzania",
  "Thailand","Tunisia","Turkey","Türkiye","Uganda","Ukraine",
  "United Arab Emirates","United States","Uruguay","Uzbekistan","Venezuela",
  "Vietnam","Zambia","Zimbabwe")

COUNTRY_COORDS <- data.frame(
  country = c(
    "Austria","Belgium","Bulgaria","Croatia","Cyprus","Czech Republic",
    "Denmark","Estonia","Finland","France","Germany","Greece","Hungary",
    "Ireland","Italy","Latvia","Lithuania","Luxembourg","Malta","Netherlands",
    "Poland","Portugal","Romania","Slovakia","Slovenia","Spain","Sweden",
    "Norway","Iceland","Liechtenstein","Switzerland","United Kingdom",
    "Albania","Algeria","Argentina","Armenia","Australia","Azerbaijan",
    "Bangladesh","Belarus","Bolivia","Bosnia and Herzegovina","Brazil",
    "Canada","Chile","China","Colombia","Cuba","Dominican Republic",
    "Ecuador","Egypt","Ethiopia","Georgia","Ghana","Guatemala","India",
    "Indonesia","Iran","Iraq","Israel","Japan","Jordan","Kazakhstan",
    "Kenya","South Korea","Kuwait","Lebanon","Malaysia","Mexico",
    "Moldova","Mongolia","Montenegro","Morocco","Mozambique","Myanmar",
    "Nepal","New Zealand","Nigeria","North Macedonia","Pakistan","Panama",
    "Paraguay","Peru","Philippines","Qatar","Russia","Rwanda","Saudi Arabia",
    "Senegal","Serbia","Singapore","South Africa","Sri Lanka","Taiwan",
    "Tanzania","Thailand","Tunisia","Turkey","Uganda","Ukraine",
    "United Arab Emirates","United States","Uruguay","Uzbekistan","Venezuela",
    "Vietnam","Zambia","Zimbabwe"
  ),
  lat = c(
    47.52, 50.50, 42.73, 45.10, 34.92, 49.82, 56.26, 58.60, 64.96, 46.23,
    51.17, 39.07, 47.16, 53.41, 42.50, 56.88, 55.17, 49.82, 35.94, 52.13,
    51.92, 39.40, 45.94, 48.67, 46.15, 40.46, 60.13,
    60.47, 64.96, 47.14, 46.82, 54.91,
    41.15, 28.03, -38.42, 40.07, -25.27, 40.14, 23.69, 53.71, -16.29,
    43.92, -14.24, 56.13, -35.68, 35.86,  4.57, 21.52, 18.74,  -1.83,
    26.82,  9.15, 42.32,  7.95, 15.78, 20.59,  -0.79, 32.43, 33.22, 31.05,
    36.20, 30.59, 48.02,  -0.02, 35.91, 29.37, 33.86,  4.21, 23.63, 47.41,
    46.86, 42.71, 31.79, -18.67, 16.87, 28.39, -40.90,  9.08, 41.61, 30.38,
     8.54, -23.44,  -9.19, 12.88, 25.35, 61.52,  -1.94, 23.90, 14.50, 44.02,
     1.35, -28.47,  7.87, 23.70,  -6.37, 15.87, 33.89, 38.96,  1.37, 48.38,
    24.47,  37.09, -32.52, 41.38,  8.00, 14.06, -13.13, -19.02
  ),
  lng = c(
    14.55,  4.47, 25.49, 15.20, 32.91, 15.47,  9.50, 25.01, 25.75,  2.21,
    10.45, 21.82, 19.50, -8.24, 12.57, 24.60, 23.88,  6.13, 14.38,  5.29,
    19.15, -8.22, 24.97, 19.70, 14.80, -3.75, 18.64,
     8.47,-18.49,  9.55,  8.23, -3.44,
    20.17,  1.66,-63.62, 45.04,133.78, 47.58, 90.36, 27.95,-63.59,
    17.56,-51.93,-106.35,-71.54,104.20,-74.30,-79.52,-69.97,-78.18,
    30.80, 40.49, 43.36, -1.02,-90.23, 78.96,113.92, 53.69, 43.68, 34.85,
   138.25, 36.24, 66.92, 37.91,127.77, 47.48, 35.86,109.70,-102.55, 28.37,
   103.84, 19.37, -7.09, 35.53, 95.96, 84.12,172.50,  8.68, 21.75, 69.35,
   -80.78,-58.44,-75.02,122.56, 51.18,105.32, 29.87, 45.08,-14.45, 21.01,
   103.82, 25.08, 80.77,120.96, 34.89,100.99,  9.54, 35.24, 32.29, 31.17,
    53.85,-95.71,-56.17, 64.59,-66.59,108.28, 27.85, 29.15
  ),
  stringsAsFactors = FALSE
)

# Population denominators in thousands.
# EU/EEA: Eurostat demo_pjan 2023. All others: UN WPP 2022 (0-14 + 3/5 of 15-19).
# Liechtenstein: no Eurostat 0-17 series -> NA (grey on map in per-million mode).
# Total population: Worldometer 2026, based on latest UN Population Division estimates.
EU_CHILD_POP <- data.frame(
  country = c(
    # EU-27
    "Austria","Belgium","Bulgaria","Croatia","Cyprus",
    "Czech Republic","Denmark","Estonia","Finland","France",
    "Germany","Greece","Hungary","Ireland","Italy",
    "Latvia","Lithuania","Luxembourg","Malta","Netherlands",
    "Poland","Portugal","Romania","Slovakia","Slovenia",
    "Spain","Sweden",
    # EEA / associated
    "Norway","Iceland","Liechtenstein","Switzerland","United Kingdom",
    # Rest of world (alphabetical)
    "Albania","Algeria","Argentina","Armenia","Australia","Azerbaijan",
    "Bangladesh","Belarus","Bolivia","Bosnia and Herzegovina","Brazil",
    "Canada","Chile","China","Colombia","Cuba","Dominican Republic",
    "Ecuador","Egypt","Ethiopia","Georgia","Ghana","Guatemala",
    "India","Indonesia","Iran","Iraq","Israel","Japan","Jordan",
    "Kazakhstan","Kenya","South Korea","Kuwait","Lebanon","Malaysia",
    "Mexico","Moldova","Mongolia","Montenegro","Morocco","Mozambique",
    "Myanmar","Nepal","New Zealand","Nigeria","North Macedonia",
    "Pakistan","Panama","Paraguay","Peru","Philippines","Qatar",
    "Russia","Rwanda","Saudi Arabia","Senegal","Serbia","Singapore",
    "South Africa","Sri Lanka","Taiwan","Tanzania","Thailand",
    "Tunisia","Turkey","Uganda","Ukraine","United Arab Emirates",
    "United States","Uruguay","Uzbekistan","Venezuela","Vietnam",
    "Zambia","Zimbabwe"
  ),
  child_pop = c(
    # EU-27 (Eurostat 2023, thousands)
    1530, 2404,  986,  694,  181,
    1907, 1179,  240, 1064,14088,
   14984, 1706, 1789, 1211, 9468,
     326,  484,  130,   94, 3369,
    6777, 1676, 3398, 1005,  360,
    7908, 2082,
    # EEA / associated
    1069,   79,   NA, 1572,13400,
    # Rest of world (UN WPP 2022, thousands, 0-17)
     530,12000,11500,  450, 5800, 2100,   # Albania..Azerbaijan
   47000, 1800, 3900,  500,58000,         # Bangladesh..Brazil
    7400, 3700,240000,13000, 2000, 3200,  # Canada..Dominican Republic
    4700,34000,50000,  850,11000, 6700,   # Ecuador..Guatemala
  451000,68000,20000,22000, 2700,17500, 3400,  # India..Jordan
    6500,23000, 7500, 1000, 1400, 8100,  # Kazakhstan..Malaysia
   40000,  640,  900,  120,11000,16000,  # Mexico..Mozambique
   14000, 9000, 1100,97000,  390,        # Myanmar..North Macedonia
  100000, 1100, 2300, 9500,33000,  500,  # Pakistan..Qatar
   32000, 7100, 9000, 7700, 1400,  900,  # Russia..Singapore
   20000, 4100, 3400,30000,11000,        # South Africa..Thailand
    3100,22000,24000, 6200, 1900,        # Tunisia..UAE
   74000,  900,11000, 9000,22000,        # United States..Vietnam
    9200, 7500                           # Zambia, Zimbabwe
  ),
  total_pop = c(
    # EU-27
     9107, 11775,  6668,  3822,  1382,
    10528,  6024,  1331,  5622, 66746,
    83644,  9897,  9586,  5357, 58926,
     1836,  2797,   687,   549, 18449,
    37843, 10395, 18801,  5451,  2115,
    47851, 10701,
    # EEA / associated
     5653,   402,    40,  9008, 69932,
    # Rest of world (Worldometer 2026, thousands)
     2751, 48028, 46004,  2931, 27227, 10455,
   177818,  8937, 12749,  3114,213563,
    40468, 19946,1412914, 53936, 10893, 11610,
    18445,120101,138902,  3805, 35698, 18968,
  1476626,287887, 93168, 48007,  9648,122428, 11590,
    21084, 58636, 51600,  5103,  5897, 36385,
   132998,  2961,  3557,   626, 38762, 36640,
    55185, 29629,  5287,242432,  1804,
   259300,  4626,  7095, 34922,117724,  3174,
   143394, 14890, 35166, 19367,  6642,  5906,
    65453, 23348, 23011, 72564, 71560,
    12415, 87926, 52761, 39536, 11575,
   349035,  3383, 37724, 28634,102177,
    22522, 17274
  ),
  stringsAsFactors = FALSE
)
EU_CHILD_POP$adult_pop <- with(EU_CHILD_POP, ifelse(
  !is.na(child_pop) & !is.na(total_pop) & total_pop > child_pop,
  total_pop - child_pop,
  NA_real_
))

# Year-specific EU/EEA populations (Eurostat demo_pjan, 1 January, thousands):
# rates use the population of each trial's own registration year, falling back
# to EU_CHILD_POP above for countries not in the table (flaw 14). Rebuild with
# helper_scripts/build_population_by_year.R.
POP_BY_YEAR <- tryCatch(
  read.csv(Sys.getenv("POP_BY_YEAR_PATH", unset = "config/population_by_year.csv"),
           stringsAsFactors = FALSE),
  error = function(e) {
    message("Population by year not found — per-million rates use the static snapshot: ", e$message)
    data.frame(country = character(), year = integer(), child_pop = numeric(), total_pop = numeric())
  })

COUNTRY_LOOKUP <- setNames(KNOWN_COUNTRIES, tolower(KNOWN_COUNTRIES))
COUNTRY_LOOKUP[c("uk","u.k.","great britain")] <- "United Kingdom"
COUNTRY_LOOKUP[c("us","usa","u.s.a.","united states of america")] <- "United States"
COUNTRY_LOOKUP["czechia"] <- "Czech Republic"
COUNTRY_LOOKUP[c("republic of korea","korea")] <- "South Korea"
COUNTRY_LOOKUP["russian federation"] <- "Russia"
COUNTRY_LOOKUP["türkiye"] <- "Turkey"

clean_member_state <- function(x) {
  sapply(x, function(val) {
    if (is.na(val) || val == "") return(NA_character_)
    parts <- unlist(str_split(val, " / |, "))
    parts <- str_trim(parts)
    parts <- parts[parts != "" & !is.na(parts)]
    if (length(parts) == 0) return(NA_character_)
    parts <- str_replace(parts, "^([A-Za-z][A-Za-z .]+?)\\s*-\\s+.*$", "\\1")
    parts <- str_trim(parts)
    is_junk <- str_detect(parts, "^\\d+$") | str_detect(parts, "^\\d+\\.\\d+$") |
      str_detect(parts, "\\d{4}-\\d{2}-\\d{2}") | str_detect(parts, "T\\d{2}:") |
      str_detect(parts, "^[0-9a-f]{8}-") | (nchar(parts) <= 1)
    parts <- parts[!is_junk]
    if (length(parts) == 0) return(NA_character_)
    resolved <- vapply(parts, function(p) {
      pl <- tolower(p)
      if (pl %in% names(COUNTRY_LOOKUP)) return(COUNTRY_LOOKUP[[pl]])
      for (cn in names(COUNTRY_LOOKUP))
        if (str_starts(pl, fixed(cn))) return(COUNTRY_LOOKUP[[cn]])
      NA_character_
    }, character(1), USE.NAMES = FALSE)
    resolved <- sort(unique(resolved[!is.na(resolved)]))
    if (length(resolved) == 0) NA_character_ else paste(resolved, collapse = " / ")
  }, USE.NAMES = FALSE)
}

# ══════════════════════════════════════════════════════════════════════════════
# 4. DEEP FLATTEN — handles CTIS nested lists that survive first pass
# ══════════════════════════════════════════════════════════════════════════════

normalize_sponsor_name <- function(x) {
  # Minimal stub — full regex normalisation was replaced by the sponsor
  # normalisation pipeline (trial_sponsor_labels.csv). sponsor_label =
  # coalesce(pipeline output, this stub) provides the enriched display name.
  x <- str_trim(as.character(x))
  x[x %in% c("NA", "", "NULL")] <- NA_character_
  x <- str_replace_all(x, "\\s{2,}", " ")
  x
}

# ══════════════════════════════════════════════════════════════════════════════
# SPONSOR DISPLAY LABEL — precedence, highest first
# ══════════════════════════════════════════════════════════════════════════════
#
#   1. HUMAN CURATION   config/review_ledger/review_decisions.csv
#   2. pipeline label   data/trial_sponsor_labels.csv (sponsor_clean)
#   3. raw sponsor      sponsor_name
#
# A reviewer's decision is the top of that list and nothing downstream may
# override it. The ledger is read on EVERY load and never enters
# trials_cache.rds, so a curation decision is live on the next app start without
# a cache rebuild — which matters because curation happens continuously in
# the reviewer app (retired to LEGACY/ pending a rewrite), on its own
# schedule, long after the pipeline last ran.
#
# The ledger is append-only and a reviewer may change their mind, so the LATEST
# row per raw sponsor wins (the same rule curation_app's latest_decisions()
# applies). Join key is the RAW sponsor string: `row_key` in the ledger,
# `raw_sponsor` in the labels file, `sponsor_name_raw` on the trial rows.
#
# A `reject` clears the pipeline label rather than replacing it — the reviewer
# has said the proposal is wrong without supplying a better one, so the display
# falls back to the raw name instead of continuing to show something a human
# has explicitly refused.

read_human_sponsor_decisions <- function(path = REVIEW_LEDGER_PATH) {
  if (!file.exists(path)) return(NULL)
  led <- tryCatch(
    readr::read_csv(path, col_types = readr::cols(.default = readr::col_character()),
                    progress = FALSE),
    error = function(e) NULL)
  if (is.null(led) || !nrow(led)) return(NULL)
  needed <- c("row_key", "action")
  if (!all(needed %in% names(led))) return(NULL)
  if (!"domain" %in% names(led)) led$domain <- "sponsor"
  if (!"final_value" %in% names(led)) led$final_value <- NA_character_
  if (!"decided_at_utc" %in% names(led)) led$decided_at_utc <- ""

  led |>
    dplyr::filter(domain %in% "sponsor",
                  action %in% c("accept", "edit", "reject"),
                  !is.na(row_key), nzchar(row_key)) |>
    dplyr::arrange(decided_at_utc) |>
    dplyr::group_by(row_key) |>
    dplyr::slice_tail(n = 1L) |>
    dplyr::ungroup() |>
    dplyr::transmute(
      sponsor_name_raw = row_key,
      human_label = dplyr::if_else(action %in% "reject", NA_character_,
                                   dplyr::na_if(str_trim(final_value), "")),
      human_action = action
    )
}

attach_sponsor_labels <- function(d, data_dir) {
  d <- dplyr::select(d, -dplyr::any_of(c("sponsor_clean", "sponsor_label",
                                         "sponsor_parent", "sponsor_type",
                                         "sponsor_label_source", "sponsor_raw_parts",
                                         "human_label", "human_action")))
  human <-tryCatch(read_human_sponsor_decisions(), error = function(e) NULL)
  if (is.null(human) || !nrow(human)) {
    human <- tibble::tibble(sponsor_name_raw = character(), human_label = character(),
                            human_action = character())
  }
  if (!"sponsor_name_raw" %in% names(d)) d$sponsor_name_raw <- NA_character_

  # The labels file has one row per (trial, sponsor): a string naming two
  # sponsors is split upstream, and each part has its own label. The human
  # ledger is keyed on the raw string, so it is applied PER PART (raw_sponsor in
  # the labels file); for a trial that was not split, the part IS the trial's
  # raw string, which is what the ledger has always been keyed on.
  slabels <- NULL
  labels_path <- file.path(data_dir, "trial_sponsor_labels.csv")
  if (file.exists(labels_path)) {
    slabels <- tryCatch({
      x <- readr::read_csv(labels_path, show_col_types = FALSE,
                           col_types = readr::cols(.default = readr::col_character()))
      for (cl in c("raw_sponsor", "sponsor_clean", "sponsor_parent", "sponsor_type"))
        if (!cl %in% names(x)) x[[cl]] <- NA_character_
      x
    }, error = function(e) { message("Could not attach sponsor labels: ", e$message); NULL })
  }
  if (!file.exists(labels_path))
    message("WARNING: ", labels_path, " not found; sponsor labels and types are empty")

  if (!is.null(slabels) && nrow(slabels)) {
    # Precedence, per part: human label > pipeline label > the part itself.
    parts <- slabels |>
      dplyr::filter(`_id` %in% d$`_id`) |>
      dplyr::mutate(.ord = dplyr::row_number()) |>
      dplyr::left_join(dplyr::rename(human, raw_sponsor = sponsor_name_raw), by = "raw_sponsor") |>
      dplyr::mutate(
        .curated = !is.na(human_action),
        .label = dplyr::coalesce(human_label,
                                 dplyr::if_else(.curated, NA_character_, sponsor_clean),
                                 raw_sponsor),
        # The separator must stay unambiguous inside one sponsor's name.
        .label = str_replace_all(.label, fixed(SPONSOR_SEP), ", "),
        .source = dplyr::case_when(
          !is.na(human_label)   ~ "human",
          .curated              ~ "human_reject",
          !is.na(sponsor_clean) ~ "pipeline",
          TRUE                  ~ "raw")
      ) |>
      # Two parts that resolve to the same sponsor are one sponsor.
      dplyr::distinct(`_id`, .label, .keep_all = TRUE) |>
      dplyr::arrange(.ord)
    rank_src <- c(human = 1L, human_reject = 2L, pipeline = 3L, raw = 4L)
    per_trial <- parts |>
      dplyr::group_by(`_id`) |>
      dplyr::summarise(
        sponsor_label     = paste(.label, collapse = SPONSOR_SEP),
        sponsor_raw_parts = paste(str_replace_all(raw_sponsor, fixed(SPONSOR_SEP), ", "),
                                  collapse = SPONSOR_SEP),
        sponsor_clean     = paste(stats::na.omit(sponsor_clean), collapse = SPONSOR_SEP),
        # Per-trial charts by type and parent take the FIRST listed sponsor.
        sponsor_parent    = dplyr::first(sponsor_parent),
        sponsor_type      = dplyr::first(sponsor_type),
        sponsor_label_source = .source[which.min(rank_src[.source])],
        human_label       = dplyr::first(stats::na.omit(human_label)),
        human_action      = dplyr::first(stats::na.omit(human_action)),
        .groups = "drop") |>
      dplyr::mutate(sponsor_clean = dplyr::na_if(sponsor_clean, ""))
    d <- dplyr::left_join(d, per_trial, by = "_id")
    # A reviewer's decision on the WHOLE string of a trial that was later split
    # (made before the split existed) still wins over the parts: nothing
    # downstream may override a human decision. It applies only when no part has
    # a decision of its own. A reject there leaves the parts' labels standing.
    hw <- human[match(d$sponsor_name_raw, human$sponsor_name_raw), ]
    whole <- !is.na(hw$human_label) & is.na(d$human_action) &
      !is.na(d$sponsor_raw_parts) & d$sponsor_raw_parts != d$sponsor_name_raw
    if (any(whole)) {
      d$sponsor_label[whole] <- hw$human_label[whole]
      d$sponsor_raw_parts[whole] <- d$sponsor_name_raw[whole]
      d$human_label[whole] <- hw$human_label[whole]
      d$human_action[whole] <- hw$human_action[whole]
      d$sponsor_label_source[whole] <- "human"
    }
    message(sprintf("Attached sponsor labels: %d / %d trials matched (%d with 2+ sponsors)",
                    sum(!is.na(d$sponsor_label)), nrow(d),
                    sum(grepl(SPONSOR_SEP, d$sponsor_label, fixed = TRUE))))
  } else {
    d$sponsor_label <- NA_character_; d$sponsor_raw_parts <- NA_character_
    d$sponsor_clean <- NA_character_; d$sponsor_parent <- NA_character_
    d$sponsor_type <- NA_character_; d$sponsor_label_source <- NA_character_
    d$human_label <- NA_character_; d$human_action <- NA_character_
  }

  # A trial with no row in the labels file: human label on its raw string, else
  # the raw name, exactly as before.
  miss <- is.na(d$sponsor_label)
  if (any(miss)) {
    h <- human[match(d$sponsor_name_raw[miss], human$sponsor_name_raw), ]
    curated <- !is.na(h$human_action)
    d$human_label[miss]  <- h$human_label
    d$human_action[miss] <- h$human_action
    d$sponsor_label[miss] <- dplyr::coalesce(h$human_label,
                                             dplyr::if_else(curated, NA_character_, d$sponsor_name[miss]))
    d$sponsor_label_source[miss] <- dplyr::case_when(
      !is.na(h$human_label) ~ "human",
      curated               ~ "human_reject",
      TRUE                  ~ "raw")
    d$sponsor_label[miss] <- dplyr::coalesce(d$sponsor_label[miss], d$sponsor_name[miss])
  }
  message(sprintf("Applied human curation: %d decision(s), %d trial row(s)",
                  nrow(human), sum(!is.na(d$human_action))))
  d
}

# ══════════════════════════════════════════════════════════════════════════════
# PER-TRIAL OVERRIDES — one reviewer's correction to one cell
# ══════════════════════════════════════════════════════════════════════════════
#
# Sponsor and substance corrections do NOT come through here. They are written
# into the v2 registries as decided_by = "human", so the fix applies to every
# trial carrying that raw string. This file is for the fields that have no
# registry to generalise through — phase, status, MedDRA, country, age group,
# dates — where the only sensible scope is the single trial.
#
# Read on EVERY cache load and never written into trials_cache.rds, so a
# correction goes live on the next app start without a rebuild. Same contract
# read_human_sponsor_decisions() already has.
#
# Schema:
#   _id, field_id, column, value, value_type, reviewer, decided_at_utc,
#   decision_id, comment
#
# `column` is stored explicitly rather than re-derived from field_id, so that
# renaming a field in curation_app/R/field_spec.R cannot silently re-point an
# old override at a different cell. `value_type` is stored because the cache is
# typed — participants_planned is numeric, has_results logical, start_date a Date —
# and casting from a bare string with no declared type is how "12" ends up in a
# numeric column.
#
# THE DENY LIST IS THE LOAD-BEARING PART.
#
# Nothing here may touch sponsor_*, substance_label or any _raw column. The
# field spec already routes those elsewhere, but a spec is a convention and this
# file is hand-editable. Without the deny list a stray row punches a per-trial
# sponsor label through and there are two sources of truth for the same value —
# at which point the routing split is no longer enforced anywhere.
trial_override_deny <- function(d) {
  c("_id", "register", "data_processing_version",
    "sponsor_label", "sponsor_clean", "sponsor_parent", "sponsor_type",
    "sponsor_name", "sponsor_name_raw", "sponsor_label_source", "sponsor_raw_parts",
    "human_label", "human_action", "substance_label",
    grep("_raw$", names(d), value = TRUE))
}

attach_trial_overrides <- function(d, path = TRIAL_OVERRIDES_PATH) {
  # Always present, so downstream code can rely on the column existing.
  d$override_fields <- NA_character_
  if (is.null(d) || !nrow(d) || !file.exists(path)) return(d)

  ov <- tryCatch(
    readr::read_csv(path, col_types = readr::cols(.default = readr::col_character()),
                    progress = FALSE),
    error = function(e) { message("Could not read trial overrides: ", e$message); NULL })
  if (is.null(ov) || !nrow(ov)) return(d)
  if (!all(c("_id", "column", "value") %in% names(ov))) {
    message("Trial overrides: missing required columns — ignoring the file.")
    return(d)
  }
  if (!"value_type"     %in% names(ov)) ov$value_type     <- NA_character_
  if (!"decided_at_utc" %in% names(ov)) ov$decided_at_utc <- ""
  if (!"decision_id"    %in% names(ov)) ov$decision_id    <- ""

  deny <- trial_override_deny(d)
  n_in <- nrow(ov)
  refused <- ov |> dplyr::filter(column %in% deny)
  if (nrow(refused)) {
    message(sprintf("Trial overrides: REFUSED %d row(s) targeting %s — these route through the registries, not here.",
                    nrow(refused),
                    paste(sort(unique(refused$column)), collapse = ", ")))
  }

  # Columns renamed since the override was stored. `column` is stored verbatim
  # on purpose (see above), so a rename has to be mapped here or every earlier
  # decision for that field would silently stop applying.
  renamed <- c(participants_n = "participants_planned")
  hit <- !is.na(ov$column) & ov$column %in% names(renamed)
  ov$column[hit] <- unname(renamed[ov$column[hit]])

  ov <- ov |>
    dplyr::filter(!is.na(`_id`), nzchar(`_id`), !is.na(column),
                  column %in% names(d), !column %in% deny) |>
    # Defensive latest-wins. export.R already emits one row per (_id, column),
    # but this file is hand-editable and a duplicate must resolve the same way
    # the decision store resolves it rather than by row order.
    dplyr::arrange(decided_at_utc, decision_id) |>
    dplyr::distinct(`_id`, column, .keep_all = TRUE)
  if (!nrow(ov)) return(d)

  cast <- function(v, type, target) {
    if (identical(type, "numeric") || is.numeric(target))   return(suppressWarnings(as.numeric(v)))
    if (identical(type, "integer") || is.integer(target))   return(suppressWarnings(as.integer(v)))
    if (identical(type, "logical") || is.logical(target))   return(v %in% c("TRUE", "true", "T", "1", "yes", "Yes"))
    if (identical(type, "date")    || inherits(target, "Date")) return(suppressWarnings(as.Date(v)))
    as.character(v)
  }

  applied <- 0L
  for (cn in unique(ov$column)) {
    rows <- ov[ov$column == cn, ]
    idx  <- match(rows$`_id`, d$`_id`)
    keep <- !is.na(idx)
    if (!any(keep)) next
    idx <- idx[keep]; rows <- rows[keep, ]
    # An empty value means "set this to NA" — a reviewer saying the register's
    # value is wrong and there is no right one. Distinct from clearing the
    # override, which removes the row entirely and is export.R's job.
    val <- rows$value
    val[!is.na(val) & !nzchar(val)] <- NA
    d[[cn]][idx] <- cast(val, rows$value_type[[1]], d[[cn]])
    d$override_fields[idx] <- ifelse(is.na(d$override_fields[idx]), cn,
                                     paste(d$override_fields[idx], cn, sep = " / "))
    applied <- applied + length(idx)
  }

  # Two derived columns are cheap to recompute and actively misleading if not:
  # a three-country list beside "# Countries: 5" reads as a bug in the override,
  # not in the derivation. Everything else derived stays non-editable in the
  # field spec precisely so this list does not grow.
  touched <- unique(ov$column)
  if ("Member_state" %in% touched && "n_countries" %in% names(d)) {
    hit <- !is.na(d$override_fields) & grepl("Member_state", d$override_fields, fixed = TRUE)
    d$n_countries[hit] <- vapply(
      str_split(d$Member_state[hit], fixed(" / ")),
      function(x) length(unique(str_trim(x[nzchar(str_trim(x))]))), integer(1))
  }
  if (any(c("start_date", "trial_duration_end_date") %in% touched) &&
      "trial_duration_days" %in% names(d)) {
    hit <- !is.na(d$override_fields) &
      grepl("start_date|trial_duration_end_date", d$override_fields)
    dur <- as.numeric(d$trial_duration_end_date[hit] - d$start_date[hit])
    dur[is.na(dur) | dur < 0 | dur >= 3650] <- NA_real_
    d$trial_duration_days[hit] <- dur
  }

  message(sprintf("Applied %d trial override(s) across %d field(s)%s",
                  applied, length(touched),
                  if (nrow(refused)) sprintf(" (%d refused of %d)", nrow(refused), n_in) else ""))
  d
}

# The v2 review queue, surfaced so the app can show what still needs a human.
# Its rows are the pipeline's own low-confidence proposals — NOT decisions — so
# nothing here affects a displayed label until a reviewer acts on it.
load_sponsor_review_queue <- function(path = SPONSOR_QUEUE_PATH) {
  if (!file.exists(path)) return(NULL)
  tryCatch(
    readr::read_csv(path, show_col_types = FALSE, progress = FALSE),
    error = function(e) { message("Could not read sponsor review queue: ", e$message); NULL })
}

# ── LEGACY normalize_sponsor_name (commented out — superseded by pipeline) ─────
# normalize_sponsor_name_legacy <- function(x) {
#   x <- str_trim(as.character(x))
#   x[x %in% c("NA", "", "NULL")] <- NA_character_
#   x <- str_replace_all(x, "\\s{2,}", " ")
#   x <- ifelse(!is.na(x) & str_detect(x, regex("\\bBristol\\s*[-.]?\\s*M(ey|y)ers\\s+Squibb\\b|\\bBristol\\s*[-.]\\s*M\\.?\\s*Squibb\\b", ignore_case = TRUE)),
#               "BMS", x)
#   x <- ifelse(!is.na(x) & str_detect(x, regex("\\bALK\\s*[- ]?\\s*Abell[óo]?\\b|\\bALK\\s*[- ]?\\s*Abell\\b", ignore_case = TRUE)),
#               "ALK-Abello", x)
# }

deep_flatten_col <- function(x) {
  if (!is.list(x)) return(as.character(x))
  sapply(x, function(el) {
    if (is.null(el) || length(el) == 0) return(NA_character_)
    # Recursively unlist everything
    flat <- tryCatch({
      u <- unlist(el, recursive = TRUE)
      u <- as.character(u)
      u <- u[!is.na(u) & u != "" & u != "NULL" & u != "NA"]
      # Remove numeric-only IDs/timestamps from CTIS, but keep MedDRA SOC codes
      # so clean_organ_class() can resolve them via ctis_soc_lookup.
      u <- u[!grepl("^[0-9.]+$", u) | u %in% names(ctis_soc_lookup)]
      u <- u[!grepl("\\d{4}-\\d{2}-\\d{2}T", u)]
      u <- u[nchar(u) > 1]
      u
    }, error = function(e) character(0))
    if (length(flat) == 0) return(NA_character_)
    flat <- trimws(flat)
    paste(unique(flat), collapse = " / ")
  }, USE.NAMES = FALSE)
}

# ══════════════════════════════════════════════════════════════════════════════
# 5. NORMALISATION LOGGER
# ══════════════════════════════════════════════════════════════════════════════

write_norm_log <- function(raw_vec, norm_vec, register_vec, type_name, log_dir) {
  tryCatch({
    log_df <- data.frame(
      register   = as.character(register_vec),
      raw        = as.character(raw_vec),
      normalised = as.character(norm_vec),
      stringsAsFactors = FALSE
    ) %>%
      group_by(register, raw, normalised) %>%
      summarise(n_trials = n(), .groups = "drop") %>%
      mutate(changed = !is.na(raw) & raw != coalesce(normalised, "")) %>%
      arrange(register, desc(n_trials))
    log_path <- file.path(log_dir, paste0(type_name, "_normalisation_log.csv"))
    write.csv(log_df, log_path, row.names = FALSE)
    message(sprintf("%s normalisation log: %d rows, %d changed -> %s",
                    type_name, nrow(log_df), sum(log_df$changed, na.rm = TRUE), log_path))
  }, error = function(e) {
    message(sprintf("Could not write %s log: %s", type_name, e$message))
  })
}

# ══════════════════════════════════════════════════════════════════════════════
# 6. DATA PREPARATION
# (normalisation logs written by write_norm_log defined in section 5)
# ══════════════════════════════════════════════════════════════════════════════

# Union of every EUCTR "-3RD" (third-country) record ID ever seen, by trial.
# prepare_trial_data() deletes those records from the SQLite file, so this CSV
# is the only lasting trace that a trial has sites outside the EEA.
record_third_country_ids <- function(ids, path) {
  ids <- unique(ids[!is.na(ids) & nzchar(ids)])
  old <- if (file.exists(path))
    tryCatch(readr::read_csv(path, show_col_types = FALSE,
                             col_types = readr::cols(.default = readr::col_character())),
             error = function(e) NULL)
  else NULL
  new <- tibble::tibble(`_id` = ids, trial_base_id = sub("-3RD$", "", ids))
  all <- dplyr::distinct(dplyr::bind_rows(old, new), `_id`, .keep_all = TRUE)
  all <- dplyr::arrange(all, `_id`)
  if (!length(ids) && file.exists(path)) return(invisible(all))
  tryCatch(readr::write_csv(all, path),
           error = function(e) message("Could not write ", path, ": ", e$message))
  if (length(ids)) message(sprintf("Third-country IDs: %d new this build, %d total in %s",
                                   length(setdiff(ids, old$`_id`)), nrow(all), basename(path)))
  invisible(all)
}

prepare_trial_data <- function(db_path = DB_PATH, collection = DB_COLLECTION) {
  
  db <- nodbi::src_sqlite(dbname = db_path, collection = collection)

  get_fields_into_df <- function(fields, con, chunk_size = 45) {
    fields <- unique(fields)
    chunks <- split(fields, ceiling(seq_along(fields) / chunk_size))
    dfs <- lapply(chunks, function(chunk) dbGetFieldsIntoDf(fields = chunk, con = con))
    Reduce(function(x, y) full_join(x, y, by = "_id"), dfs)
  }
  
  EUCTR_fields <- c(
    "a2_eudract_number","dimp.d31_product_name",
    "dimp.d38_imp_identification_details.d38_inn__proposed_inn",
    "dimp.d391_inn_generic_name",
    "f11_trial_has_subjects_under_18",
    "f12_adults_1864_years","f13_elderly_65_years",
    "f422_in_the_whole_clinical_trial",
    "e12_meddra_classification.e12_term",
    "e12_meddra_classification.e12_system_organ_class",
    "a1_member_state_concerned","a3_full_title_of_the_trial",
    "a7_trial_is_part_of_a_paediatric_investigation_plan","x5_trial_status",
    "a8_ema_decision_number_of_paediatric_investigation_plan",
    "x6_date_on_which_this_record_was_first_entered_in_the_eudract_database",
    "n_date_of_competent_authority_decision",
    "trialInformation.recruitmentStartDate","p_end_of_trial_status",
    "p_date_of_the_global_end_of_the_trial",
    "trialInformation.globalEndOfTrialDate",
    "b1_sponsor.b11_name_of_sponsor",
    "b1_sponsor.b31_and_b32_status_of_the_sponsor",
    "e71_human_pharmacology_phase_i","e72_therapeutic_exploratory_phase_ii",
    "e73_therapeutic_confirmatory_phase_iii","e74_therapeutic_use_phase_iv",
    # Sites outside the EEA (flaw 9)
    "e861_trial_being_conducted_both_within_and_outside_the_eea",
    "e862_trial_being_conducted_completely_outside_of_the_eea",
    # Results: non-NA when results section is populated in EudraCT
    "endPoints.endPoint.readyForValues",
    # Orphan designation per investigational medicinal product
    "dimp.d25_the_imp_has_been_designated_in_this_indication_as_an_orphan_drug_in_the_community")

  CTIS_fields <- c(
    "authorizedApplication.applicationInfo.ctNumber",
    "authorizedApplication.eudraCt.eudraCtCode",
    "authorizedApplication.authorizedPartI.products.productName",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.medicalCondition.meddraConditionTerms.termName",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.medicalCondition.meddraConditionTerms.organClass",
    "authorizedApplication.memberStatesConcerned",
    "authorizedApplication.authorizedPartI.trialDetails.clinicalTrialIdentifiers.fullTitle",
    "authorizedApplication.authorizedPartI.trialDetails.clinicalTrialIdentifiers.publicTitle",
    "authorizedApplication.authorizedPartI.trialDetails.scientificAdviceAndPip.paediatricInvestigationPlan",
    "authorizedApplication.applicationInfo.trialStatus",
    "authorizedApplication.applicationInfo.submissionDate",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.trialDuration.estimatedRecruitmentStartDate",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.trialDuration.estimatedEndDate",
    "authorizedPartI.trialDetails.trialInformation.trialDuration.estimatedRecruitmentStartDate",
    "ctStatus",
    "authorizedApplication.authorizedPartI.sponsors.organisation.name",
    "authorizedApplication.authorizedPartI.sponsors.commercial",
    "trialPhase",
    "authorizedApplication.applicationInfo.decisionDate",
    # Results: TRUE when results have been received by CTIS
    "resultsFirstReceived",
    # Orphan designation numbers (EU/3/... format); non-NA = orphan drug
    "authorizedApplication.authorizedPartI.products.orphanDrugDesigNumber",
    # Age groups: comma-separated string, e.g. "0-17 years, 18-64 years"
    "ageGroup",
    # Per-country decision dates (numeric: days since 1970-01-01, one per MS)
    "authorizedApplication.memberStatesConcerned.firstDecisionDate",
    "authorizedApplication.memberStatesConcerned.lastDecisionDate",
    "authorizedApplication.authorizedPartI.rowSubjectCount",
    "totalNumberEnrolled",
    # Planned participants per Member State; summed below before flattening.
    "authorizedApplication.authorizedPartsII.recruitmentSubjectCount",
    # Per-Member-State status, aligned with the names (flaw 5).
    "authorizedApplication.memberStatesConcerned.mscName",
    "authorizedApplication.memberStatesConcerned.mscPublicStatusCode")
  
  # ── DB cleanup: remove records with invalid IDs before any processing ────────
  # These DELETEs stay: ctrdata::dbFindIdsUniqueTrials() fails on UUID,
  # meta-info and -3RD records (see helper_scripts/clean_db.R), and the nightly
  # has no separate cleanup step. What used to be lost with them is which
  # EudraCT trials have third-country (non-EEA) sites, so record the -3RD IDs
  # first. The file accumulates: a -3RD record deleted tonight is not
  # re-downloaded until the trial changes, so the union is the only full list.
  raw_con <- DBI::dbConnect(RSQLite::SQLite(), db_path)
  third_ids <- DBI::dbGetQuery(raw_con,
    "SELECT _id FROM trials WHERE _id GLOB '*-3RD'")[["_id"]]
  record_third_country_ids(third_ids, file.path(dirname(db_path), "euctr_third_country_ids.csv"))
  n_uuid <- DBI::dbExecute(raw_con,
    "DELETE FROM trials WHERE _id GLOB '????????-????-????-????-????????????'")
  n_meta <- DBI::dbExecute(raw_con,
    "DELETE FROM trials WHERE _id = 'meta-info'")
  n_3rd  <- DBI::dbExecute(raw_con,
    "DELETE FROM trials WHERE _id GLOB '*-3RD'")
  DBI::dbDisconnect(raw_con)
  if (n_uuid + n_meta + n_3rd > 0)
    message(sprintf("DB cleanup: removed %d UUID(s), %d meta-info, %d -3RD record(s)",
                    n_uuid, n_meta, n_3rd))

  result <- get_fields_into_df(fields = c(EUCTR_fields, CTIS_fields), con = db)
  message(sprintf("Raw: %d x %d", nrow(result), ncol(result)))
  
  # Per-Member-State planned counts must be summed from the RAW list:
  # deep_flatten_col() drops numeric-only values and de-duplicates.
  rsc_col <- "authorizedApplication.authorizedPartsII.recruitmentSubjectCount"
  result$ctis_eea_planned_sum <- if (rsc_col %in% names(result))
    sum_count_list(result[[rsc_col]]) else NA_real_
  result[[rsc_col]] <- NULL

  # Countries that refused, let expire or cancelled the application never ran
  # the trial — keep only the others. Done on the raw lists because the status
  # codes are numeric and flattening drops them. See R/derive.R (flaw 5).
  msn_col <- "authorizedApplication.memberStatesConcerned.mscName"
  msc_col <- "authorizedApplication.memberStatesConcerned.mscPublicStatusCode"
  if (all(c(msn_col, msc_col) %in% names(result))) {
    ms <- ctis_authorised_member_states(result[[msn_col]], result[[msc_col]])
    result$ctis_ms_kept <- ms$ms_kept
    result$member_state_status_ctis <- ms$ms_status
    result[[msn_col]] <- NULL; result[[msc_col]] <- NULL
  } else {
    result$ctis_ms_kept <- NA_character_
    result$member_state_status_ctis <- NA_character_
  }

  # ── AGGRESSIVE flatten: two passes ────────────────────────────────────────
  # Pass 1: standard flatten
  result <- result %>% mutate(across(where(is.list), deep_flatten_col))
  
  # Pass 2: anything still a list gets forced to character
  still_list <- sapply(result, is.list)
  if (any(still_list)) {
    message(sprintf("Force-flattening %d remaining list columns: %s",
                    sum(still_list), paste(names(result)[still_list], collapse = ", ")))
    result <- result %>% mutate(across(where(is.list), ~ {
      sapply(.x, function(el) {
        tryCatch(paste(unlist(el), collapse = " / "),
                 error = function(e) NA_character_)
      }, USE.NAMES = FALSE)
    }))
  }
  
  # Coerce ALL to character
  result <- result %>% mutate(across(-`_id`, ~ {
    if (is.character(.x)) .x
    else { o <- as.character(.x); o[o == "NA"] <- NA_character_; o }
  }))
  
  # Verify no lists remain
  still_list2 <- sapply(result, is.list)
  if (any(still_list2)) {
    message(sprintf("WARNING: %d columns still list after double flatten — dropping them",
                    sum(still_list2)))
    result <- result[, !still_list2]
  }
  
  message(sprintf("After flatten: %d x %d, all character: %s",
                  nrow(result), ncol(result),
                  all(sapply(result, is.character) | names(result) == "_id")))

  # Register detection
  # EUCTR IDs: YYYY-NNNNNN-NN-CC  (CC = letter country code, e.g. -BE, -GB3)
  # CTIS  IDs: YYYY-NNNNNN-NN-NN  (last segment is numeric, e.g. -00)
  # Both share the same numeric prefix — require a letter in the suffix for EUCTR.
  result <- result %>% mutate(register = case_when(
    str_detect(`_id`, "^\\d{4}-\\d{6}-\\d{2}-([A-Z]|3RD)") ~ "EUCTR",
    TRUE ~ "CTIS"))
  message(sprintf("Registers: %s",
                  paste(names(table(result$register)), table(result$register), sep="=", collapse=", ")))

  # Earliest EudraCT entry per trial, over ALL country records — computed here
  # because dedup below keeps one record per trial, and that record's x6 is
  # only the date its own country was added.
  is_euctr_row <- result$register == "EUCTR"
  euctr_first_entry <- euctr_first_entry_by_trial(
    result$`_id`[is_euctr_row],
    result$x6_date_on_which_this_record_was_first_entered_in_the_eudract_database[is_euctr_row])
  message(sprintf("EudraCT first entry known for %d trial(s)", nrow(euctr_first_entry)))

  # ── CTIS per-country decision dates ──────────────────────────────────────
  # firstDecisionDate is a " / "-separated string of numeric values (days since
  # 1970-01-01), one per member state. Parse to derive the earliest country
  # decision date and the spread (max - min) across countries.
  .parse_ctis_date_vec <- function(x) {
    if (is.na(x) || x == "") return(list(first = NA_character_, spread = NA_real_))
    parts <- trimws(strsplit(x, "\\s*/\\s*")[[1]])
    dates <- suppressWarnings(as.Date(parts[parts != ""], format = "%Y-%m-%d"))
    dates <- dates[!is.na(dates)]
    if (!length(dates)) return(list(first = NA_character_, spread = NA_real_))
    list(
      first  = format(min(dates), "%Y-%m-%d"),
      spread = as.numeric(max(dates) - min(dates))
    )
  }
  ctis_parsed <- lapply(
    result$`authorizedApplication.memberStatesConcerned.firstDecisionDate`,
    .parse_ctis_date_vec
  )
  result$ctis_decision_date_first <- vapply(ctis_parsed, `[[`, character(1), "first")
  result$decision_date_spread_days <- ifelse(
    result$register == "CTIS",
    vapply(ctis_parsed, `[[`, numeric(1), "spread"),
    NA_real_
  )

  # Ensure columns
  all_expected <- c(
    "a2_eudract_number","dimp.d31_product_name",
    "dimp.d38_imp_identification_details.d38_inn__proposed_inn",
    "dimp.d391_inn_generic_name",
    "e12_meddra_classification.e12_term","e12_meddra_classification.e12_system_organ_class",
    "a1_member_state_concerned","a3_full_title_of_the_trial",
    "a7_trial_is_part_of_a_paediatric_investigation_plan","x5_trial_status",
    "a8_ema_decision_number_of_paediatric_investigation_plan",
    "x6_date_on_which_this_record_was_first_entered_in_the_eudract_database",
    "n_date_of_competent_authority_decision","trialInformation.recruitmentStartDate",
    "p_date_of_the_global_end_of_the_trial",
    "trialInformation.globalEndOfTrialDate",
	    "p_end_of_trial_status",
	    "authorizedApplication.applicationInfo.ctNumber",
	    "authorizedApplication.eudraCt.eudraCtCode",
	    "authorizedApplication.authorizedPartI.products.productName",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.medicalCondition.meddraConditionTerms.termName",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.medicalCondition.meddraConditionTerms.organClass",
    "authorizedApplication.memberStatesConcerned",
    "authorizedApplication.authorizedPartI.trialDetails.clinicalTrialIdentifiers.fullTitle",
    "authorizedApplication.authorizedPartI.trialDetails.clinicalTrialIdentifiers.publicTitle",
    "authorizedApplication.authorizedPartI.trialDetails.scientificAdviceAndPip.paediatricInvestigationPlan",
    "authorizedApplication.applicationInfo.trialStatus",
    "authorizedApplication.applicationInfo.submissionDate",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.trialDuration.estimatedRecruitmentStartDate",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.trialDuration.estimatedEndDate",
    "authorizedPartI.trialDetails.trialInformation.trialDuration.estimatedRecruitmentStartDate",
    "ctStatus",
    "b1_sponsor.b11_name_of_sponsor",
    "b1_sponsor.b31_and_b32_status_of_the_sponsor",
    "authorizedApplication.authorizedPartI.sponsors.organisation.name",
    "authorizedApplication.authorizedPartI.sponsors.commercial",
    "e71_human_pharmacology_phase_i","e72_therapeutic_exploratory_phase_ii",
    "e73_therapeutic_confirmatory_phase_iii","e74_therapeutic_use_phase_iv",
    "trialPhase",
    "f422_in_the_whole_clinical_trial",
    "authorizedApplication.authorizedPartI.rowSubjectCount",
    "totalNumberEnrolled",
    "authorizedApplication.applicationInfo.decisionDate")
  for (col in all_expected)
    if (!col %in% names(result)) result[[col]] <- NA_character_
  
  raw_country_for_log <- result %>%
    select(a1_member_state_concerned, `authorizedApplication.memberStatesConcerned`) %>%
    unite("Member_state", a1_member_state_concerned,
          `authorizedApplication.memberStatesConcerned`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    pull(Member_state)

  # Keep the register's own words. The reviewer app shows raw beside normalised
  # and has no database to fall back on — data/*.sqlite is gitignored and never
  # reaches Posit — so anything not carried in the cache cannot be reviewed.
  # This is the vector the country log already uses; assigning it here is safe
  # because the unite() above ran on a SELECT and left `result` alone.
  result$Member_state_raw <- raw_country_for_log

  # CTIS: count only Member States that did not refuse / let expire / cancel.
  # Member_state_raw above still has every country the register listed.
  result <- result %>% mutate(
    `authorizedApplication.memberStatesConcerned` = if_else(
      register == "CTIS" & !is.na(ctis_ms_kept),
      na_if(ctis_ms_kept, ""), `authorizedApplication.memberStatesConcerned`)) %>%
    select(-ctis_ms_kept)

  # Clean countries
  message("Cleaning countries...")
  result <- result %>% mutate(
    a1_member_state_concerned = clean_member_state(a1_member_state_concerned),
    `authorizedApplication.memberStatesConcerned` =
      clean_member_state(`authorizedApplication.memberStatesConcerned`))
  
	  # Coalesce CTIS title: prefer fullTitle, fall back to publicTitle
	  result <- result %>% mutate(
	    `authorizedApplication.authorizedPartI.trialDetails.clinicalTrialIdentifiers.fullTitle` = coalesce(
      `authorizedApplication.authorizedPartI.trialDetails.clinicalTrialIdentifiers.fullTitle`,
      `authorizedApplication.authorizedPartI.trialDetails.clinicalTrialIdentifiers.publicTitle`
	    )
	  ) %>% select(-`authorizedApplication.authorizedPartI.trialDetails.clinicalTrialIdentifiers.publicTitle`)

	  clean_identifier_list <- function(x) {
	    if (is.na(x) || !nzchar(trimws(x))) return(NA_character_)
	    parts <- unique(str_squish(strsplit(x, " / ", fixed = TRUE)[[1]]))
	    parts <- parts[nzchar(parts)]
	    if (!length(parts)) NA_character_ else paste(parts, collapse = " / ")
	  }

	  result <- result %>%
	    mutate(transition_eudract_number =
	             vapply(`authorizedApplication.eudraCt.eudraCtCode`,
	                    clean_identifier_list, character(1)))

	  # Unite
	  result <- result %>%
    unite("CT_number", a2_eudract_number,
          `authorizedApplication.applicationInfo.ctNumber`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    unite("Full_title", a3_full_title_of_the_trial,
          `authorizedApplication.authorizedPartI.trialDetails.clinicalTrialIdentifiers.fullTitle`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    unite("DIMP_product_name", `dimp.d31_product_name`,
          `authorizedApplication.authorizedPartI.products.productName`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    unite("DIMP_inn_name",
          `dimp.d38_imp_identification_details.d38_inn__proposed_inn`,
          `dimp.d391_inn_generic_name`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    unite("MEDDRA_term", `e12_meddra_classification.e12_term`,
          `authorizedApplication.authorizedPartI.trialDetails.trialInformation.medicalCondition.meddraConditionTerms.termName`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    unite("MEDDRA_organ_class", `e12_meddra_classification.e12_system_organ_class`,
          `authorizedApplication.authorizedPartI.trialDetails.trialInformation.medicalCondition.meddraConditionTerms.organClass`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    unite("Member_state", a1_member_state_concerned,
          `authorizedApplication.memberStatesConcerned`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    unite("PIP_status", a7_trial_is_part_of_a_paediatric_investigation_plan,
          `authorizedApplication.authorizedPartI.trialDetails.scientificAdviceAndPip.paediatricInvestigationPlan`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    unite("trial_status_raw", x5_trial_status,
          `authorizedApplication.applicationInfo.trialStatus`,
          sep = " / ", na.rm = TRUE, remove = TRUE) %>%
    unite("submission_date",
          x6_date_on_which_this_record_was_first_entered_in_the_eudract_database,
          `authorizedApplication.applicationInfo.submissionDate`,
          sep = " / ", na.rm = TRUE, remove = TRUE)
  result <- result %>% mutate(application_status_raw = trial_status_raw)
  
  # For CTIS, submissionDate is a " / "-separated list of per-amendment dates;
  # keep only the earliest (= first submission to CTIS).
  result <- result %>% mutate(
    submission_date = if_else(
      register == "CTIS" & grepl(" / ", submission_date, fixed = TRUE),
      vapply(strsplit(submission_date, " / ", fixed = TRUE), function(parts) {
        dates <- suppressWarnings(as.Date(trimws(parts), format = "%Y-%m-%d"))
        dates <- dates[!is.na(dates)]
        if (!length(dates)) NA_character_ else format(min(dates), "%Y-%m-%d")
      }, character(1)),
      submission_date))

  result <- result %>% mutate(Member_state = clean_member_state(Member_state))
  write_norm_log(raw_country_for_log, result$Member_state, result$register, "country", dirname(db_path))
  result <- result %>% mutate(across(where(is.character), ~ na_if(str_trim(.x), "")))
  
  # ── Dedup ─────────────────────────────────────────────────────────────────
	  result <- result %>% mutate(trial_base_id = case_when(
	    register == "EUCTR" ~ str_replace(`_id`, "-[A-Z]{2,3}$", ""),
	    register == "CTIS" & !is.na(transition_eudract_number) ~
	      str_trim(str_split_fixed(transition_eudract_number, " / ", 2)[, 1]),
	    TRUE ~ `_id`))

  fallback_unique_trial_ids <- function(df, prefer_member_state = "BE") {
    df %>%
      filter(!is.na(`_id`), !is.na(trial_base_id), nzchar(trial_base_id)) %>%
      mutate(
        register_rank = case_when(
          register == "CTIS" ~ 1L,
          register == "EUCTR" ~ 2L,
          TRUE ~ 3L
        ),
        preferred_member_state = if_else(
          register == "EUCTR" & str_detect(`_id`, paste0("-", prefer_member_state, "$")),
          0L, 1L
        ),
        ctis_version = suppressWarnings(as.integer(str_extract(`_id`, "\\d+$"))),
        ctis_version = if_else(is.na(ctis_version), -1L, ctis_version)
      ) %>%
      arrange(trial_base_id, register_rank, preferred_member_state, desc(ctis_version), `_id`) %>%
      group_by(trial_base_id) %>%
      slice_head(n = 1) %>%
      ungroup() %>%
      pull(`_id`) %>%
      unique()
  }

  unique_ids <- tryCatch(
    dbFindIdsUniqueTrials(con = db),
    error = function(e) {
      warning(
        "ctrdata::dbFindIdsUniqueTrials() failed; using local trial_base_id fallback: ",
        conditionMessage(e),
        call. = FALSE
      )
      ids <- fallback_unique_trial_ids(result)
      message(sprintf("Local fallback selected %d unique trial record(s)", length(ids)))
      ids
    }
  )
  
  # Age flags: union over all country records (flaw 6), applied after dedup.
  euctr_rows <- result %>% filter(register == "EUCTR")
  euctr_age_any <- euctr_age_union(euctr_rows$trial_base_id,
                                   euctr_rows$f11_trial_has_subjects_under_18,
                                   euctr_rows$f12_adults_1864_years,
                                   euctr_rows$f13_elderly_65_years)
  # Sites outside the EEA: union over country records too (flaw 9).
  euctr_non_eea <- euctr_non_eea_union(
    euctr_rows$trial_base_id,
    if ("e861_trial_being_conducted_both_within_and_outside_the_eea" %in% names(euctr_rows))
      euctr_rows$e861_trial_being_conducted_both_within_and_outside_the_eea else NA,
    if ("e862_trial_being_conducted_completely_outside_of_the_eea" %in% names(euctr_rows))
      euctr_rows$e862_trial_being_conducted_completely_outside_of_the_eea else NA)
  rm(euctr_rows)

  agg_field <- function(df, col) {
    df %>% filter(!is.na(!!sym(col)) & !!sym(col) != "") %>%
      separate_rows(!!sym(col), sep = " / ") %>%
      mutate(!!sym(col) := str_trim(!!sym(col))) %>%
      filter(!!sym(col) != "") %>%
      group_by(trial_base_id) %>%
      summarise(val = paste(sort(unique(!!sym(col))), collapse = " / "), .groups = "drop")
  }
  
  # A EudraCT country record whose own status is a refusal never ran the trial
  # in that country; leave it out of the country list and count (flaw 5).
  # CTIS refusals were already removed per Member State above.
  country_rows <- result %>%
    filter(!(register == "EUCTR" &
               str_detect(coalesce(trial_status_raw, ""),
                          regex("^(Not Authorised|Prohibited by CA)$", ignore_case = TRUE))))
  message(sprintf("Country lists: %d EudraCT country record(s) with a refusal status left out",
                  nrow(result) - nrow(country_rows)))
  clu <- agg_field(country_rows, "Member_state") %>% rename(all_countries = val)
  nlu <- country_rows %>% filter(!is.na(Member_state)) %>%
    separate_rows(Member_state, sep = " / ") %>%
    mutate(Member_state = str_trim(Member_state)) %>% filter(Member_state != "") %>%
    group_by(trial_base_id) %>%
    summarise(n_countries = n_distinct(Member_state), .groups = "drop")
  clu <- clu %>% left_join(nlu, by = "trial_base_id")
  slu <- agg_field(result, "trial_status_raw") %>% rename(all_statuses_raw = val)
  mlu <- agg_field(result, "MEDDRA_term") %>% rename(all_meddra = val)
  olu <- agg_field(result, "MEDDRA_organ_class") %>% rename(all_organ = val)

  # ── Cross-register overlap: must be computed BEFORE dedup ─────────────────
  # dbFindIdsUniqueTrials removes cross-register duplicates, so after filtering
  # to unique_ids a trial only appears in one register — title matching would
  # find zero overlap.  We therefore build the flag here on the full result.
  result <- result %>% mutate(
    title_key = {
      tt <- as.character(Full_title)
      tt <- tolower(tt)
      tt <- str_replace_all(tt, "[^a-z0-9 ]", " ")
      tt <- str_squish(tt)
      substr(tt, 1, 80)
    })
  latest_ctis_rows <- function(df) {
    df %>%
      filter(register == "CTIS") %>%
      mutate(
        ctis_base = str_replace(`_id`, "-\\d+$", ""),
        version = as.integer(str_extract(`_id`, "\\d+$"))
      ) %>%
      group_by(ctis_base) %>%
      slice_max(version, n = 1, with_ties = FALSE) %>%
      ungroup()
  }

  latest_ctis_ids <- function(ids, lookup = latest_ctis_rows(result)) {
    tibble(`_id` = unique(ids)) %>%
      left_join(
        lookup %>%
          transmute(`_id`, latest_id = `_id`,
                    ctis_base = str_replace(`_id`, "-\\d+$", "")),
        by = "_id"
      ) %>%
      mutate(
        ctis_base = coalesce(ctis_base, str_replace(`_id`, "-\\d+$", "")),
        latest_id = coalesce(
          latest_id,
          lookup$`_id`[match(ctis_base, lookup$ctis_base)],
          `_id`
        )
      ) %>%
      pull(latest_id) %>%
      unique()
  }

  # Identify EUCTR "transitioned" title_keys — used below to prefer CTIS records
  raw_status_cols_pre <- intersect(c("trial_status_raw", "p_end_of_trial_status"), names(result))
  trans_pat_pre <- regex("transitioned", ignore_case = TRUE)
  if (length(raw_status_cols_pre) > 0) {
    trans_tks <- result %>%
      filter(register == "EUCTR", !is.na(title_key), nchar(title_key) >= 20) %>%
      filter(Reduce(`|`, lapply(raw_status_cols_pre, function(col)
        str_detect(coalesce(as.character(.data[[col]]), ""), trans_pat_pre)))) %>%
      pull(title_key) %>%
      unique()
  } else {
    trans_tks <- character(0)
  }

  # ── For CTIS: always use the latest amendment version ─────────────────────
  # CTIS IDs end in -VV (amendment version, e.g. -01, -02).
  # dbFindIdsUniqueTrials may keep an older amendment; find any such cases
  # among the CTIS records already in unique_ids and swap to the latest version.
  ctis_in_unique <- result %>%
    filter(register == "CTIS", `_id` %in% unique_ids) %>%
    mutate(
      base_id = str_replace(`_id`, "-\\d+$", ""),
      version = as.integer(str_extract(`_id`, "\\d+$"))
    ) %>%
    select(`_id`, base_id, version)

  if (nrow(ctis_in_unique) > 0) {
    ctis_latest <- result %>%
      filter(register == "CTIS") %>%
      mutate(
        base_id = str_replace(`_id`, "-\\d+$", ""),
        version = as.integer(str_extract(`_id`, "\\d+$"))
      ) %>%
      group_by(base_id) %>%
      slice_max(version, n = 1, with_ties = FALSE) %>%
      ungroup() %>%
      select(base_id, latest_id = `_id`)

    to_update <- ctis_in_unique %>%
      left_join(ctis_latest, by = "base_id") %>%
      filter(`_id` != latest_id)

    if (nrow(to_update) > 0) {
      unique_ids <- unique(c(setdiff(unique_ids, to_update$`_id`), to_update$latest_id))
      message(sprintf("CTIS: updated %d record(s) to their latest amendment version",
                      nrow(to_update)))
    }
  }

  # ── Prefer CTIS over EUCTR "transitioned" records ─────────────────────────
  # dbFindIdsUniqueTrials may keep an EUCTR "Trial now transitioned" record
  # instead of its CTIS counterpart. Find such cases by normalised title and
  # swap the kept ID so the CTIS version is used after dedup.
  trans_pat <- regex("transitioned", ignore_case = TRUE)
  raw_status_cols <- intersect(c("trial_status_raw", "p_end_of_trial_status"), names(result))
  trans_euctr <- result %>%
    filter(register == "EUCTR", `_id` %in% unique_ids)
  if (length(raw_status_cols) > 0) {
    is_trans <- Reduce(`|`, lapply(raw_status_cols, function(col)
      str_detect(coalesce(as.character(trans_euctr[[col]]), ""), trans_pat)))
    trans_euctr <- trans_euctr[is_trans, ]
  } else {
    trans_euctr <- trans_euctr[0, ]
  }
  if (nrow(trans_euctr) > 0) {
    ctis_matches <- result %>%
      filter(register == "CTIS", !is.na(title_key), nchar(title_key) >= 20,
             title_key %in% trans_euctr$title_key) %>%
      mutate(
        ctis_base = str_replace(`_id`, "-\\d+$", ""),
        version = as.integer(str_extract(`_id`, "\\d+$"))
      ) %>%
      group_by(ctis_base, title_key) %>%
      slice_max(version, n = 1, with_ties = FALSE) %>%
      ungroup()
    if (nrow(ctis_matches) > 0) {
      euctr_drop <- trans_euctr %>% filter(title_key %in% ctis_matches$title_key) %>% pull(`_id`)
      unique_ids <- unique(c(setdiff(unique_ids, euctr_drop), ctis_matches$`_id`))
      message(sprintf("Swapped %d EUCTR 'transitioned' record(s) for CTIS counterpart(s) via title",
                      length(euctr_drop)))
    }
    # Fallback: match by base ID — transitioned EudraCT trials retain their
    # base number in CTIS (e.g. EUCTR 2020-001234-56-BE → CTIS 2020-001234-56-00)
    still_trans <- trans_euctr %>%
      filter(`_id` %in% unique_ids) %>%
      mutate(euctr_base = str_replace(`_id`, "-[A-Z]{2,3}$", ""))
	    if (nrow(still_trans) > 0) {
      ctis_id_matches <- result %>%
        filter(register == "CTIS") %>%
        mutate(
          ctis_base = str_replace(`_id`, "-\\d{2}$", ""),
          version = as.integer(str_extract(`_id`, "\\d+$"))
        ) %>%
        filter(ctis_base %in% still_trans$euctr_base) %>%
        group_by(ctis_base) %>%
        slice_max(version, n = 1, with_ties = FALSE) %>%
        ungroup()
      if (nrow(ctis_id_matches) > 0) {
        euctr_base_drop <- still_trans %>%
          filter(euctr_base %in% ctis_id_matches$ctis_base) %>%
          pull(`_id`)
        unique_ids <- unique(c(setdiff(unique_ids, euctr_base_drop), ctis_id_matches$`_id`))
	        message(sprintf("Swapped %d EUCTR 'transitioned' record(s) for CTIS counterpart(s) via base ID",
	                        length(euctr_base_drop)))
	      }
	    }
	    still_trans <- trans_euctr %>%
	      filter(`_id` %in% unique_ids) %>%
	      mutate(euctr_base = str_replace(`_id`, "-[A-Z]{2,3}$", ""))
	    if (nrow(still_trans) > 0) {
	      ctis_transition_matches <- result %>%
	        filter(register == "CTIS", !is.na(transition_eudract_number)) %>%
	        separate_rows(transition_eudract_number, sep = " / ") %>%
	        mutate(
	          transition_eudract_number = str_trim(transition_eudract_number),
	          ctis_base = str_replace(`_id`, "-\\d{2}$", ""),
	          version = as.integer(str_extract(`_id`, "\\d+$"))
	        ) %>%
	        filter(transition_eudract_number %in% still_trans$euctr_base) %>%
	        group_by(ctis_base, transition_eudract_number) %>%
	        slice_max(version, n = 1, with_ties = FALSE) %>%
	        ungroup()
	      if (nrow(ctis_transition_matches) > 0) {
	        euctr_transition_drop <- still_trans %>%
	          filter(euctr_base %in% ctis_transition_matches$transition_eudract_number) %>%
	          pull(`_id`)
	        unique_ids <- unique(c(setdiff(unique_ids, euctr_transition_drop),
	                               ctis_transition_matches$`_id`))
	        message(sprintf("Swapped %d EUCTR 'transitioned' record(s) for CTIS counterpart(s) via transition EudraCT number",
	                        length(euctr_transition_drop)))
	      }
	    }
	  }

  # Any kept EUCTR record whose EudraCT number a CTIS record names as its
  # transition number is replaced by that CTIS record, whatever the EUCTR
  # record's own status — see ctis_twins_for_euctr() (fixes ~650 trials the
  # status-gated swaps above missed).
  ctis_rows_all <- result %>% filter(register == "CTIS")
  twins <- ctis_twins_for_euctr(
    kept_euctr_ids          = intersect(unique_ids, result$`_id`[result$register == "EUCTR"]),
    ctis_ids                = ctis_rows_all$`_id`,
    ctis_transition_numbers = ctis_rows_all$transition_eudract_number)
  if (nrow(twins) > 0) {
    unique_ids <- unique(c(setdiff(unique_ids, twins$euctr_id), twins$ctis_id))
    message(sprintf("Swapped %d EUCTR record(s) for CTIS twin(s) via transition EudraCT number (any status)",
                    n_distinct(twins$euctr_id)))
  }
  rm(ctis_rows_all)

  # One EudraCT record per trial by a fixed rule (first-entered), replacing
  # ctrdata's Belgian-or-random pick (flaw 6). Done AFTER the transitioned
  # swaps above: they look for "transitioned" on the record ctrdata kept, and
  # re-pointing first hid that status for ~180 trials, keeping their EudraCT
  # copy instead of the CTIS record. Only EUCTR ids still kept are re-pointed.
  euctr_rows <- result %>% filter(register == "EUCTR")
  euctr_pick <- pick_euctr_record(euctr_rows$`_id`, euctr_rows$trial_base_id,
                                  euctr_rows$submission_date)
  kept_euctr <- tibble(`_id` = intersect(unique_ids, euctr_rows$`_id`)) %>%
    mutate(trial_base_id = euctr_rows$trial_base_id[match(`_id`, euctr_rows$`_id`)]) %>%
    left_join(euctr_pick %>% rename(pick = `_id`), by = "trial_base_id")
  n_repick <- sum(kept_euctr$`_id` != kept_euctr$pick, na.rm = TRUE)
  unique_ids <- unique(c(setdiff(unique_ids, kept_euctr$`_id`), coalesce(kept_euctr$pick, kept_euctr$`_id`)))
  message(sprintf("EudraCT record choice: %d trial(s) re-pointed to the rule-based record", n_repick))

	  result <- result %>% filter(`_id` %in% unique_ids)

	  # ── Final cross-register dedup: prefer CTIS over EUCTR ────────────────────
	  # Pass 0: CTIS transition applications carry the old EudraCT number in
	  # authorizedApplication.eudraCt.eudraCtCode, while their CTIS IDs can be new
	  # EU trial numbers (for example 2024-... rather than 2008-...).
	  transition_dup_euctr <- result %>%
	    filter(register == "CTIS", !is.na(transition_eudract_number)) %>%
	    separate_rows(transition_eudract_number, sep = " / ") %>%
	    mutate(transition_eudract_number = str_trim(transition_eudract_number)) %>%
	    inner_join(
	      result %>%
	        filter(register == "EUCTR") %>%
	        transmute(euctr_id = `_id`, euctr_base = str_replace(`_id`, "-[A-Z]{2,3}$", "")),
	      by = c("transition_eudract_number" = "euctr_base")
	    ) %>%
	    pull(euctr_id) %>%
	    unique()
	  if (length(transition_dup_euctr) > 0) {
	    result <- result %>% filter(!(`_id` %in% transition_dup_euctr))
	    message(sprintf("Dropped %d EUCTR record(s) with CTIS transition EudraCT match",
	                    length(transition_dup_euctr)))
	  }

	  # Pass 1: exact CT number match across registers → drop the EUCTR copy
  ct_dup_euctr <- result %>%
    mutate(base_ct = str_replace(CT_number, "-[A-Z]{2,3}$", "")) %>%
    group_by(base_ct) %>%
    filter(n_distinct(register) > 1) %>%
    filter(register == "EUCTR") %>%
    pull(`_id`)
  if (length(ct_dup_euctr) > 0) {
    result <- result %>% filter(!(`_id` %in% ct_dup_euctr))
    message(sprintf("Dropped %d EUCTR record(s) with duplicate CT number in CTIS", length(ct_dup_euctr)))
  }

  # Pass 2: title_key match across registers → drop the EUCTR copy only for
  # records explicitly flagged as transitioned. Generic trial titles are common
  # enough that title-only deduplication is otherwise too aggressive.
  title_dup_euctr <- result %>%
    filter(!is.na(title_key), nchar(title_key) >= 20) %>%
    filter(title_key %in% trans_tks) %>%
    group_by(title_key) %>%
    filter(n_distinct(register) > 1) %>%
    filter(register == "EUCTR") %>%
    pull(`_id`)
  if (length(title_dup_euctr) > 0) {
    result <- result %>% filter(!(`_id` %in% title_dup_euctr))
    message(sprintf("Dropped %d EUCTR record(s) with title match in CTIS", length(title_dup_euctr)))
  }

  # Pass 3: EUCTR trials re-registered in CTIS without any transition link —
  # identical long title plus the same first sponsor or a shared INN, EUCTR
  # record not declared ended. See find_residual_duplicates() (flaw 11).
  resid <- find_residual_duplicates(
    id               = result$`_id`,
    register         = result$register,
    title            = result$Full_title,
    sponsor          = coalesce(result$`b1_sponsor.b11_name_of_sponsor`,
                                result$`authorizedApplication.authorizedPartI.sponsors.organisation.name`),
    inn              = result$DIMP_inn_name,
    euctr_end_status = result$p_end_of_trial_status)
  if (nrow(resid) > 0) {
    result <- result %>% filter(!(`_id` %in% resid$euctr_id))
    message(sprintf("Dropped %d EUCTR record(s) re-registered in CTIS without a transition link: %s",
                    nrow(resid), paste(head(paste(resid$euctr_id, "->", resid$ctis_id), 10), collapse = ", ")))
  }

  message(sprintf("Unique trials after cross-register dedup: %d", nrow(result)))

  # Age flags as the union over the trial's EudraCT country records.
  result <- result %>%
    left_join(euctr_age_any, by = "trial_base_id") %>%
    mutate(
      f11_trial_has_subjects_under_18 = if_else(register == "EUCTR" & f11_any %in% TRUE, "Yes",
                                                as.character(f11_trial_has_subjects_under_18)),
      f12_adults_1864_years = if_else(register == "EUCTR" & f12_any %in% TRUE, "Yes",
                                      as.character(f12_adults_1864_years)),
      f13_elderly_65_years  = if_else(register == "EUCTR" & f13_any %in% TRUE, "Yes",
                                      as.character(f13_elderly_65_years))) %>%
    select(-f11_any, -f12_any, -f13_any)

  # ── Analysis register label for migrated CTIS trials ──────────────────────
  # CTIS records with a transition EudraCT number were originally registered in
  # EudraCT and subsequently migrated to CTIS. Use transition_eudract_number as
  # the definitive signal rather than submission date (CTIS stores its own
  # authorization date, not the original EudraCT registration date).
  n_migrated <- sum(result$register == "CTIS" & !is.na(result$transition_eudract_number))
  result <- result %>%
    mutate(
      analysis_register = if_else(
        register == "CTIS" & !is.na(transition_eudract_number),
        "EUCTR", register)
    )
  message(sprintf("Labelled %d CTIS record(s) with EudraCT transition number as EUCTR-era", n_migrated))
  
  result <- result %>%
    left_join(clu, by="trial_base_id") %>%
    mutate(Member_state = if_else(!is.na(all_countries), all_countries, Member_state)) %>%
    left_join(slu, by="trial_base_id") %>%
    mutate(
      member_state_status_raw = all_statuses_raw,
      trial_status_raw = case_when(
        register == "CTIS" ~ coalesce(application_status_raw, trial_status_raw),
        !is.na(all_statuses_raw) ~ all_statuses_raw,
        TRUE ~ trial_status_raw
      )
    ) %>%
    left_join(mlu, by="trial_base_id") %>%
    mutate(MEDDRA_term = if_else(!is.na(all_meddra), all_meddra, MEDDRA_term)) %>%
    left_join(olu, by="trial_base_id") %>%
    mutate(MEDDRA_organ_class = if_else(!is.na(all_organ), all_organ, MEDDRA_organ_class)) %>%
    select(-all_countries, -all_statuses_raw, -all_meddra, -all_organ)

  raw_product_for_modal <- result$DIMP_product_name
  raw_inn_for_modal     <- result$DIMP_inn_name
  raw_meddra_for_log    <- result$MEDDRA_term
  raw_organ_for_log     <- result$MEDDRA_organ_class

  dedup_slash <- function(x) {
    if (is.na(x) || !nzchar(trimws(x))) return(NA_character_)
    parts <- unique(trimws(strsplit(x, "/", fixed = TRUE)[[1]]))
    parts <- parts[nzchar(parts)]
    if (!length(parts)) NA_character_ else paste(parts, collapse = " / ")
  }

	  result <- result %>%
	    mutate(MEDDRA_term        = vapply(MEDDRA_term, clean_meddra_term, character(1)),
	           MEDDRA_organ_class = vapply(MEDDRA_organ_class, clean_organ_class, character(1)),
	           DIMP_product_name  = vapply(DIMP_product_name, dedup_slash, character(1)),
	           DIMP_inn_name      = vapply(DIMP_inn_name, dedup_slash, character(1)),
             DIMP_product_name_raw  = raw_product_for_modal,
             DIMP_inn_name_raw      = raw_inn_for_modal,
             MEDDRA_term_raw        = raw_meddra_for_log,
             MEDDRA_organ_class_raw = raw_organ_for_log,
	           CT_number          = vapply(CT_number, clean_identifier_list, character(1)),
	           transition_eudract_number =
	             vapply(transition_eudract_number, clean_identifier_list, character(1)),
	           trial_identifiers  = if_else(
	             register == "CTIS" & !is.na(transition_eudract_number),
	             paste0(CT_number, " / EudraCT ", transition_eudract_number),
	             CT_number),
	           canonical_trial_id = trial_base_id)



  write_norm_log(raw_meddra_for_log, result$MEDDRA_term, result$register, "meddra_term", dirname(db_path))
  write_norm_log(raw_organ_for_log,  result$MEDDRA_organ_class, result$register, "organ_class", dirname(db_path))
  
  # ── Start date ────────────────────────────────────────────────────────────
  dcols <- intersect(c(
    "trialInformation.recruitmentStartDate",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.trialDuration.estimatedRecruitmentStartDate",
    "authorizedPartI.trialDetails.trialInformation.trialDuration.estimatedRecruitmentStartDate"),
    names(result))
  if (length(dcols) > 0) {
    ddf <- result %>% select(all_of(dcols)) %>%
      mutate(across(everything(), ~ suppressWarnings(
        as.Date(parse_date_time(as.character(.x),
                                orders = c("ymd","ym","y","ymd HMS","ymd HM"))))))
    # Earliest of the candidate fields: the trial starts when the first
    # recruitment start is reported (was max(), which took the latest).
    result$start_date <- apply(ddf, 1, function(r) {
      v <- as.Date(r[!is.na(r)], origin = "1970-01-01")
      if (length(v) == 0) NA_real_ else as.numeric(min(v))
    })
    result$start_date <- as.Date(result$start_date, origin = "1970-01-01")
  } else result$start_date <- as.Date(NA)
  
  # ── Status ────────────────────────────────────────────────────────────────
  # EUCTR trial status comes from ALL country records — see
  # derive_euctr_status() in R/derive.R (flaws 6 and 7). trial_status_raw is
  # already the set of country statuses (aggregated during dedup). The old
  # rule took the kept record's status and filled a missing one with
  # "Ongoing". status_raw keeps the register's own words.
  if (!"p_end_of_trial_status" %in% names(result)) result$p_end_of_trial_status <- NA_character_
  if (!"ctStatus" %in% names(result)) result$ctStatus <- NA_character_
  result <- result %>% mutate(across(c(p_end_of_trial_status, ctStatus, trial_status_raw), as.character))

  
  ongoing_pat <- regex(paste(c(
    "Recruiting","Active","Ongoing","Temporarily Halted","Restarted",
    "Ongoing, recruiting","Ongoing, recruitment ended",
    "Ongoing, not yet recruiting","Authorised, not started",
    "Active, not recruiting","Enrolling by invitation","Not yet recruiting",
    # CTIS-specific status values (aligned with ctrdata f.statusRecruitment groupings)
    "Authorised","In Progress","Temporarily halted",
    "Halted",     # shorthand used in applicationInfo.trialStatus text
    "Suspended"   # ctrdata groups suspended with ongoing (trial may resume)
  ), collapse = "|"), ignore_case = TRUE)
  completed_pat <- regex("\\b(Completed|Ended|Terminated)\\b", ignore_case = TRUE)
  withdrawn_pat <- regex("\\bWithdrawn\\b", ignore_case = TRUE)
  not_authorised_pat <- regex(paste(c(
    "Not Authorised", "Prohibited", "Cancelled", "Expired", "Revoked"
  ), collapse = "|"), ignore_case = TRUE)
  administrative_pat <- regex(paste(c(
    "Trial now transitioned", "GB - no longer in EU/EEA"
  ), collapse = "|"), ignore_case = TRUE)

  # CTIS numeric status code mapping — authoritative values from ctrdata's
  # f.statusRecruitment function (ctPublicStatusCode and ctStatus share this schema).
  ctis_status_map <- c(
    "1"  = "Under evaluation",
    "2"  = "Authorised, recruitment pending",
    "3"  = "Authorised, recruiting",
    "4"  = "Ongoing, recruiting",
    "5"  = "Ongoing, recruitment ended",
    "6"  = "Temporarily halted",
    "7"  = "Suspended",
    "8"  = "Ended",
    "9"  = "Expired",
    "10" = "Revoked",
    "11" = "Not authorised",
    "12" = "Cancelled")

  result <- result %>% mutate(
    ctis_status_from_code = if_else(
      register == "CTIS" & !is.na(ctStatus) &
        str_trim(ctStatus) %in% names(ctis_status_map),
      ctis_status_map[str_trim(ctStatus)],
      NA_character_),
    # status_raw_orig: used for dashboard status classification only.
    status_raw_orig = case_when(
      register == "CTIS" ~ coalesce(ctis_status_from_code, trial_status_raw, application_status_raw, p_end_of_trial_status),
      # The set of country statuses, not the kept record's (flaw 6).
      TRUE ~ coalesce(trial_status_raw, p_end_of_trial_status, ctStatus)
    ),
    # For CTIS, map numeric codes to human-readable labels before any processing.
    status_raw_orig = if_else(
      register == "CTIS" & !is.na(status_raw_orig) &
        str_trim(status_raw_orig) %in% names(ctis_status_map),
      ctis_status_map[str_trim(status_raw_orig)],
      status_raw_orig),
    # status_raw: display value — strip purely-numeric tokens from CTIS JSON
    # flattening and deduplicate repeated tokens in aggregated multi-country strings.
    status_raw = vapply(status_raw_orig, function(x) {
      if (is.na(x) || !nzchar(str_trim(x))) return(NA_character_)
      parts <- str_trim(unlist(str_split(x, " / ")))
      parts <- parts[nzchar(parts) & !str_detect(parts, "^[0-9]+$")]
      parts <- tolower(parts)
      parts <- dplyr::recode(parts,
        "temporarily halted"          = "Temporarily halted",
        "temporarily halted (current)"= "Temporarily halted",
        "halted"                      = "Temporarily halted",
        "restarted"                   = "Restarted",
        "withdrawn"                   = "Withdrawn",
        "terminated"                  = "Terminated",
        "completed"                   = "Completed",
        "ended"                       = "Completed",
        "authorised"                  = "Authorised",
        "in progress"                 = "Ongoing",
        "ongoing"                     = "Ongoing",
        "not authorised"              = "Not Authorised",
        "suspended"                   = "Suspended",
        "under evaluation"            = "Under evaluation",
        "revoked"                     = "Revoked",
        .default = stringr::str_to_sentence(parts))
      parts <- unique(parts)
      if (length(parts) == 0) NA_character_ else paste(parts, collapse = " / ")
    }, FUN.VALUE = character(1L), USE.NAMES = FALSE),
    status = case_when(
      str_detect(coalesce(status_raw_orig, ""), withdrawn_pat) ~ "Withdrawn",
      str_detect(coalesce(status_raw_orig, ""), administrative_pat) ~ "Administrative",
      str_detect(coalesce(status_raw_orig, ""), not_authorised_pat) ~ "Not Authorised",
      str_detect(coalesce(status_raw_orig, ""), ongoing_pat) ~ "Ongoing",
      str_detect(coalesce(status_raw_orig, ""), completed_pat) ~ "Completed",
      # Unrecognised or missing used to fall back to "Not Authorised" (flaw 5).
      TRUE ~ "Unknown")) %>%
    mutate(
      status = if_else(register == "EUCTR",
                       derive_euctr_status(trial_status_raw), status)) %>%
    # Ensure the display column is never blank: fall back to the status category.
    mutate(status_raw = case_when(
      is.na(status_raw) & !is.na(status) ~ status,
      TRUE ~ status_raw))
  
  # ── Derived ───────────────────────────────────────────────────────────────
  result <- result %>% mutate(
    # THIS record's submission: x6 of the kept EUCTR country record, or the
    # first CTIS submission. Used only where it pairs with the same record's
    # decision date (days_to_decision). Trial-level time is
    # first_registration_date / analysis_year, added just below.
    submission_date_parsed = suppressWarnings(
      as.Date(parse_date_time(submission_date, orders = c("ymd","ym","y","ymd HMS")))),
    # The source columns are dropped below, so this is the only record of what
    # the register reported. CTIS: EEA total and rest-of-world count.
    participants_planned_raw = case_when(
      register == "EUCTR" ~ as.character(f422_in_the_whole_clinical_trial),
      register == "CTIS"  ~ paste0(
        "EEA ", coalesce(as.character(ctis_eea_planned_sum), as.character(totalNumberEnrolled), "NA"),
        " / rest of world ",
        coalesce(as.character(`authorizedApplication.authorizedPartI.rowSubjectCount`), "NA")),
      TRUE ~ NA_character_),
    # See derive_pip() in R/derive.R: placeholder PIP number = "No".
    has_PIP = derive_pip(register, PIP_status),
    # Overlap title key — guaranteed character
    title_key = {
      tt <- as.character(Full_title)
      tt <- tolower(tt)
      tt <- str_replace_all(tt, "[^a-z0-9 ]", " ")
      tt <- str_squish(tt)
      substr(tt, 1, 80)
    },
    # EUCTR states age eligibility as three separate booleans, so "the raw value"
    # has to be reassembled from whichever are true — there is no single column
    # to keep. CTIS sends one string and it is kept verbatim.
    age_group_raw = {
      flag <- function(v, name) ifelse(
        str_detect(tolower(coalesce(as.character(v), "")), "yes|true"), name, NA_character_)
      bits <- cbind(flag(f11_trial_has_subjects_under_18, "under 18"),
                    flag(f12_adults_1864_years,           "adults 18-64"),
                    flag(f13_elderly_65_years,            "elderly 65+"))
      euctr_raw <- apply(bits, 1, function(r) {
        r <- r[!is.na(r)]
        if (length(r) == 0) NA_character_ else paste(r, collapse = " / ")
      })
      case_when(register == "CTIS"  ~ as.character(ageGroup),
                register == "EUCTR" ~ euctr_raw,
                TRUE                ~ NA_character_)
    },
    # Age group: derived from EUCTR boolean flags or CTIS ageGroup string.
    # "Paediatric & Adult" means the trial enrolls subjects across the under-18 and 18+ boundary.
    age_group = {
      has_paed <- (register == "EUCTR" &
                     str_detect(tolower(coalesce(f11_trial_has_subjects_under_18, "")), "yes|true")) |
                  (register == "CTIS" &
                     str_detect(coalesce(ageGroup, ""), "0-17"))
      has_adult <- (register == "EUCTR" &
                      (str_detect(tolower(coalesce(f12_adults_1864_years, "")), "yes|true") |
                       str_detect(tolower(coalesce(f13_elderly_65_years,  "")), "yes|true"))) |
                   (register == "CTIS" &
                      str_detect(coalesce(ageGroup, ""), "18-64|65\\+"))
      case_when(
        has_paed & has_adult ~ "Paediatric & Adult",
        has_paed             ~ "Paediatric",
        has_adult            ~ "Adult",
        TRUE                 ~ "Unknown")
    })

  # ── Trial-level time: one definition across registers ─────────────────────
  # first_registration_date, analysis_year, first_registration_source — see
  # derive_first_registration() in R/derive.R. Every year axis, the date
  # filter and the slider use these.
  # Sites outside the EEA — see derive_non_eea_sites() in R/derive.R.
  result$has_non_eea_sites <- derive_non_eea_sites(
    result$register,
    euctr_non_eea$euctr_non_eea[match(result$trial_base_id, euctr_non_eea$trial_base_id)],
    result$`authorizedApplication.authorizedPartI.rowSubjectCount`)

  # Planned participants, worldwide — see planned_participants() in R/derive.R.
  result <- bind_cols(result, planned_participants(
    register            = result$register,
    euctr_f422          = result$f422_in_the_whole_clinical_trial,
    ctis_eea_sum        = result$ctis_eea_planned_sum,
    ctis_total_enrolled = result$totalNumberEnrolled,
    ctis_row            = result$`authorizedApplication.authorizedPartI.rowSubjectCount`))

  result <- bind_cols(result, derive_first_registration(
    register                  = result$register,
    trial_base_id             = result$trial_base_id,
    transition_eudract_number = result$transition_eudract_number,
    ctis_submission_date      = result$submission_date_parsed,
    first_entry               = euctr_first_entry))
  # Flags for the registry-level 2021 spike (flaw 20) — see R/derive.R.
  result <- result %>% mutate(
    is_covid19 = if_else(is_covid19_trial(Full_title, MEDDRA_term), "Yes", "No"),
    late_first_eea_record = {
      v <- late_first_eea_record(first_registration_source, analysis_year,
                                 if_else(register == "CTIS",
                                         str_trim(str_split_fixed(coalesce(transition_eudract_number, ""), " / ", 2)[, 1]),
                                         trial_base_id))
      case_when(v %in% TRUE ~ "Yes", v %in% FALSE ~ "No", TRUE ~ "Not applicable")
    })

  message(sprintf("First registration: %s",
                  paste(names(table(result$first_registration_source)),
                        table(result$first_registration_source),
                        sep = "=", collapse = ", ")))

  # ── Substance labels for product_search dropdown ─────────────────────────────
  # Preferred: read pre-built trial_substance_labels.csv (written by
  # 3_build_substance_labels.R during cache rebuild — no runtime normalisation cost).
  # Fallback: compute inline if the file is absent (first run / dev environment).
  substance_label_path <- file.path(dirname(db_path), "trial_substance_labels.csv")
  if (file.exists(substance_label_path)) {
    tryCatch({
      substance_labels <- readr::read_csv(substance_label_path, show_col_types = FALSE,
                                          col_types = readr::cols(
                                            `_id`            = readr::col_character(),
                                            substance_label  = readr::col_character()
                                          ))
      result <- result %>% left_join(substance_labels, by = "_id")
      message(sprintf("Loaded substance labels: %d / %d trials have a label",
                      sum(!is.na(result$substance_label)), nrow(result)))
    }, error = function(e) message("Could not load substance labels: ", e$message))
  } else {
    message("trial_substance_labels.csv not found — run 3_build_substance_labels.R after cache rebuild.")
    tryCatch({
      sub_labels <- result %>%
        filter(!is.na(DIMP_inn_name), nchar(str_trim(DIMP_inn_name)) > 0) %>%
        select(`_id`, DIMP_inn_name) %>%
        distinct() %>%
        separate_rows(DIMP_inn_name, sep = " / ") %>%
        mutate(DIMP_inn_name = str_to_sentence(str_squish(DIMP_inn_name))) %>%
        filter(is_exploratory_substance(DIMP_inn_name), nchar(DIMP_inn_name) > 0) %>%
        group_by(`_id`) %>%
        summarise(substance_label = paste(sort(unique(DIMP_inn_name)), collapse = " / "),
                  .groups = "drop")
      result <- result %>% left_join(sub_labels, by = "_id")
    }, error = function(e) message("Could not build fallback substance labels: ", e$message))
  }
  if (!"substance_label" %in% names(result)) result$substance_label <- NA_character_
  
  write_norm_log(result$status_raw_orig, result$status,     result$register, "status_category", dirname(db_path))
  write_norm_log(result$status_raw_orig, result$status_raw, result$register, "status_display",  dirname(db_path))
  result <- result %>% select(-status_raw_orig, -ctis_status_from_code)

  # ── Decision date & time-to-decision ─────────────────────────────────────
  # For CTIS: prefer the per-country minimum (earliest MS decision), falling
  # back to the application-level date when per-country data is absent.
  result <- result %>% mutate(
    decision_date = suppressWarnings(as.Date(parse_date_time(
      case_when(
        register == "EUCTR" ~ as.character(n_date_of_competent_authority_decision),
        register == "CTIS" & !is.na(ctis_decision_date_first) ~ ctis_decision_date_first,
        register == "CTIS"  ~ as.character(`authorizedApplication.applicationInfo.decisionDate`),
        TRUE ~ NA_character_),
      orders = c("ymd", "ym", "y", "ymd HMS")))),
    days_to_decision = {d <- as.numeric(decision_date - submission_date_parsed); if_else(!is.na(d) & d >= 0, d, NA_real_)}
  )

  end_cols <- intersect(c(
    "p_date_of_the_global_end_of_the_trial",
    "trialInformation.globalEndOfTrialDate",
    "authorizedApplication.authorizedPartI.trialDetails.trialInformation.trialDuration.estimatedEndDate"
  ), names(result))
  if (length(end_cols) > 0) {
    edf <- result %>% select(all_of(end_cols)) %>%
      mutate(across(everything(), ~ suppressWarnings(
        as.Date(parse_date_time(as.character(.x),
                                orders = c("ymd","ym","y","ymd HMS","ymd HM"))))))
    result$trial_duration_end_date <- apply(edf, 1, function(r) {
      v <- as.Date(r[!is.na(r)], origin = "1970-01-01")
      if (length(v) == 0) NA_real_ else as.numeric(max(v))
    })
    result$trial_duration_end_date <- as.Date(result$trial_duration_end_date, origin = "1970-01-01")
  } else {
    result$trial_duration_end_date <- as.Date(NA)
  }

  result <- result %>% mutate(
    trial_duration_end_date = if_else(status == "Completed", trial_duration_end_date, as.Date(NA)),
    trial_duration_days = {
      d <- as.numeric(trial_duration_end_date - start_date)
      if_else(!is.na(d) & d >= 0 & d < 3650, d, NA_real_)
    }
  )

  # ── Sponsor type ──────────────────────────────────────────────────────────
  result <- result %>% mutate(
    sponsor_type = case_when(
      register == "EUCTR" & str_detect(tolower(as.character(`b1_sponsor.b31_and_b32_status_of_the_sponsor`)), "non.commercial|non commercial|academic") ~ "Academic",
      register == "EUCTR" & str_detect(tolower(as.character(`b1_sponsor.b31_and_b32_status_of_the_sponsor`)), "commercial") ~ "Industry",
      register == "CTIS" & str_detect(tolower(as.character(`authorizedApplication.authorizedPartI.sponsors.commercial`)), "non.commercial|non commercial|academic") ~ "Academic",
      register == "CTIS" & str_detect(tolower(as.character(`authorizedApplication.authorizedPartI.sponsors.commercial`)), "commercial") ~ "Industry",
      TRUE ~ NA_character_))

  # ── Sponsor name ──────────────────────────────────────────────────────────
  raw_sponsor <- case_when(
    result$register == "EUCTR" ~ str_split_fixed(as.character(result$`b1_sponsor.b11_name_of_sponsor`), " / ", 2)[, 1],
    result$register == "CTIS"  ~ as.character(result$`authorizedApplication.authorizedPartI.sponsors.organisation.name`),
    TRUE ~ NA_character_)
  result <- result %>%
    mutate(
      sponsor_name_raw = raw_sponsor,
      sponsor_name = normalize_sponsor_name(raw_sponsor)
    )

  # Write sponsor normalisation log (raw -> normalised, with register + count)
  tryCatch({
    sponsor_log <- data.frame(
      raw        = raw_sponsor,
      normalised = result$sponsor_name,
      register   = result$register,
      stringsAsFactors = FALSE) %>%
      filter(!is.na(raw), raw != "NA", raw != "") %>%
      group_by(register, raw, normalised) %>%
      summarise(n_trials = n(), .groups = "drop") %>%
      mutate(changed = raw != coalesce(normalised, "")) %>%
      arrange(register, desc(n_trials))
    log_path <- file.path(dirname(db_path), "sponsor_normalisation_log.csv")
    write.csv(sponsor_log, log_path, row.names = FALSE)
    message(sprintf("Sponsor normalisation log written to %s (%d rows)", log_path, nrow(sponsor_log)))
  }, error = function(e) {
    message("Could not write sponsor log: ", e$message)
  })

  # ── Trial phase ───────────────────────────────────────────────────────────
  euctr_phase_cols <- c(
    "e71_human_pharmacology_phase_i",
    "e72_therapeutic_exploratory_phase_ii",
    "e73_therapeutic_confirmatory_phase_iii",
    "e74_therapeutic_use_phase_iv")
  euctr_phase_labels <- c("Phase I", "Phase II", "Phase III", "Phase IV")
  ctis_phase_col <- "trialPhase"

  euctr_phase_cols_present <- intersect(euctr_phase_cols, names(result))
  ctis_phase_col_present <- ctis_phase_col %in% names(result)

  # Capture raw phase inputs for logging before transformation
  raw_phase_for_log <- {
    raw_euctr <- if (length(euctr_phase_cols_present) > 0) {
      apply(result[, euctr_phase_cols_present, drop = FALSE], 1, function(r) {
        flags <- str_detect(tolower(as.character(r)), "true|yes|1")
        flags[is.na(flags)] <- FALSE
        lbs <- euctr_phase_labels[match(euctr_phase_cols_present, euctr_phase_cols)]
        lbs <- lbs[flags]
        if (length(lbs) == 0) NA_character_ else paste(lbs, collapse = " / ")
      })
    } else rep(NA_character_, nrow(result))
    raw_ctis <- if (ctis_phase_col_present) as.character(result[[ctis_phase_col]]) else rep(NA_character_, nrow(result))
    dplyr::coalesce(
      if_else(result$register == "EUCTR", as.character(raw_euctr), NA_character_),
      if_else(result$register == "CTIS",  raw_ctis, NA_character_))
  }

  result <- result %>% mutate(phase = {
    euctr_phases <- if (length(euctr_phase_cols_present) > 0) {
      apply(result[, euctr_phase_cols_present, drop = FALSE], 1, function(r) {
        flags <- str_detect(tolower(as.character(r)), "true|yes|1")
        flags[is.na(flags)] <- FALSE
        lbs <- euctr_phase_labels[match(euctr_phase_cols_present, euctr_phase_cols)]
        lbs <- lbs[flags]
        if (length(lbs) == 0) NA_character_ else paste(lbs, collapse = " / ")
      })
    } else rep(NA_character_, nrow(result))

    # Every phase the CTIS string names, as "Phase I / Phase II" — see
    # map_ctis_phase() in R/derive.R (combined phases used to collapse to one).
    ctis_phases <- if (ctis_phase_col_present) {
      map_ctis_phase(result[[ctis_phase_col]])
    } else rep(NA_character_, nrow(result))

    dplyr::coalesce(
      if_else(register == "EUCTR" & !is.na(euctr_phases), euctr_phases, NA_character_),
      if_else(register == "CTIS"  & !is.na(ctis_phases),  ctis_phases,  NA_character_))
  })

  # Same reasoning as Member_state_raw: the EUCTR phase flags and the CTIS
  # trialPhase string are both dropped below, so this vector is the only
  # surviving record of what the register actually said.
  result$phase_raw <- raw_phase_for_log

  write_norm_log(raw_phase_for_log, result$phase, result$register, "phase", dirname(db_path))

  # ── Results posted ──────────────────────────────────────────────────────────
  # EUCTR: endPoints.endPoint.readyForValues is non-NA when results section exists
  # CTIS:  resultsFirstReceived is a logical TRUE/FALSE
  euctr_res_raw <- as.character(result[["endPoints.endPoint.readyForValues"]])
  ctis_res_raw  <- as.character(result[["resultsFirstReceived"]])
  result <- result %>% mutate(
    results_source_raw = case_when(
      register == "EUCTR" ~ euctr_res_raw,
      register == "CTIS"  ~ ctis_res_raw,
      TRUE ~ NA_character_
    ),
    has_results = case_when(
      register == "EUCTR" ~ !is.na(euctr_res_raw),
      register == "CTIS"  ~ str_detect(tolower(coalesce(ctis_res_raw, "")), "^true$"),
      TRUE ~ FALSE))

  # ── Orphan designation ──────────────────────────────────────────────────────
  # EUCTR: dimp.d25_... is a "Yes / No / ..." string per DIMP product
  # CTIS:  orphanDrugDesigNumber is an EU/3/... designation number string
  euctr_orphan_raw <- as.character(
    result[["dimp.d25_the_imp_has_been_designated_in_this_indication_as_an_orphan_drug_in_the_community"]])
  ctis_orphan_raw  <- as.character(
    result[["authorizedApplication.authorizedPartI.products.orphanDrugDesigNumber"]])
  result <- result %>% mutate(
    # Retained before the source columns are dropped below.
    is_orphan_raw = coalesce(euctr_orphan_raw, ctis_orphan_raw),
    # See derive_orphan() in R/derive.R: CTIS products without a number = "No".
    is_orphan = derive_orphan(register, euctr_orphan_raw, ctis_orphan_raw,
                              ctis_has_products = !is.na(DIMP_product_name_raw)))

  # Drop raw phase columns, raw results/orphan source columns, and raw age columns
  result <- result %>% select(-any_of(c(euctr_phase_cols, ctis_phase_col,
    "endPoints.endPoint.readyForValues", "resultsFirstReceived",
    "dimp.d25_the_imp_has_been_designated_in_this_indication_as_an_orphan_drug_in_the_community",
    "authorizedApplication.authorizedPartI.products.orphanDrugDesigNumber",
    "f11_trial_has_subjects_under_18", "f12_adults_1864_years",
    "f13_elderly_65_years", "ageGroup",
    "f422_in_the_whole_clinical_trial",
    "authorizedApplication.authorizedPartI.rowSubjectCount",
    "totalNumberEnrolled", "ctis_eea_planned_sum",
    "e861_trial_being_conducted_both_within_and_outside_the_eea",
    "e862_trial_being_conducted_completely_outside_of_the_eea")))

  result <- result %>% mutate(data_processing_version = DATA_PROCESSING_VERSION)

  # ── Sponsor labels: human curation > pipeline > raw ──────────────────────────
  result <- attach_sponsor_labels(result, dirname(db_path))
  result <- attach_trial_overrides(result)

  result <- add_pip_analysis_cache(result)

  message(sprintf("Ready: %d trials, %d cols", nrow(result), ncol(result)))
  return(result)
}

# ══════════════════════════════════════════════════════════════════════════════
# 7. CACHING
# ══════════════════════════════════════════════════════════════════════════════

cache_is_valid <- function(cp = CACHE_PATH, dp = DB_PATH) {
  if (!file.exists(cp) || (file.exists(dp) && file.mtime(cp) <= file.mtime(dp))) return(FALSE)
  d <- tryCatch(readRDS(cp), error = function(e) NULL)
  required_cols <- c("transition_eudract_number", "trial_identifiers",
                     "canonical_trial_id", "analysis_register", "analysis_year",
                     "DIMP_inn_name", "application_status_raw",
                     "member_state_status_raw", "pip_active_substances",
                     "pip_substance_tokens", "trial_duration_days",
                     "participants_planned", "first_registration_date",
                     "phase_raw", "Member_state_raw",
                     "data_processing_version")
  !is.null(d) &&
    all(required_cols %in% names(d)) &&
    identical(unique(d$data_processing_version), DATA_PROCESSING_VERSION)
}

load_trial_data <- function(force_rebuild = FALSE) {
  # Labels are re-read from CSV on EVERY cache load, so a pipeline run or a
  # curation decision goes live without rebuilding trials_cache.rds.
  attach_live_labels <- function(d) {
    substance_labels_path <- file.path(dirname(DB_PATH), "trial_substance_labels.csv")
    if (file.exists(substance_labels_path)) {
      tryCatch({
        d <- dplyr::select(d, -dplyr::any_of("substance_label"))
        sub_labels <- readr::read_csv(substance_labels_path, show_col_types = FALSE,
                                  col_types = readr::cols(
                                    `_id`            = readr::col_character(),
                                    substance_label  = readr::col_character()))
        d <- dplyr::left_join(d, sub_labels, by = "_id")
        message(sprintf("Attached substance labels: %d / %d trials",
                        sum(!is.na(d$substance_label)), nrow(d)))
      }, error = function(e) message("Could not attach substance labels: ", e$message))
    }
    if (!"substance_label" %in% names(d)) d$substance_label <- NA_character_
    d <- attach_sponsor_labels(d, dirname(DB_PATH))
    # AFTER the sponsor labels, always. The deny list means ordering cannot
    # actually matter — nothing here may touch a sponsor column — but the two
    # are stated in this order so that stays true by construction rather than
    # by luck if the deny list is ever loosened.
    attach_trial_overrides(d)
  }

  if (!force_rebuild && cache_is_valid()) {
    message("Loading cache..."); t0 <- Sys.time()
    d <- readRDS(CACHE_PATH)
    message(sprintf("Cached: %s trials in %.1fs",
                    format(nrow(d), big.mark=","),
                    as.numeric(Sys.time()-t0, units="secs")))
    return(attach_live_labels(d))
  }

  # A STALE CACHE BEATS NO DASHBOARD.
  #
  # cache_is_valid() also fails when the cache merely predates the current
  # DATA_PROCESSING_VERSION, and the deployed app has no database to rebuild
  # from — data/*.sqlite is gitignored and never reaches Posit. Returning NULL
  # there serves an empty dashboard over what is usually a cosmetic mismatch:
  # a version bump that added display-only columns costs two em-dashes in the
  # trial-detail modal and nothing else.
  #
  # The nightly normally makes this unreachable, because it rebuilds the cache
  # on the server and commits app.R and trials_cache.rds to `deploy` together.
  # This is the path for when that pairing breaks.
  if (!file.exists(DB_PATH) && file.exists(CACHE_PATH)) {
    d <- tryCatch(readRDS(CACHE_PATH), error = function(e) NULL)
    if (!is.null(d)) {
      message("*** STALE CACHE, NO DATABASE — serving it anyway. ***")
      message("    cache version : ", paste(unique(d$data_processing_version), collapse = ", "))
      message("    app expects   : ", DATA_PROCESSING_VERSION)
      message("    Fields added since that build render as em-dashes until the")
      message("    nightly rebuilds. Everything else is current.")
      return(attach_live_labels(d))
    }
  }
  if (!file.exists(DB_PATH)) { message("No database."); return(NULL) }
  message("Rebuilding..."); t0 <- Sys.time()
  d <- prepare_trial_data()
  message(sprintf("Built in %.1fs", as.numeric(Sys.time()-t0, units="secs")))
  saveRDS(d, CACHE_PATH); return(d)
}

trials_data <- tryCatch(load_trial_data(),
                        error = function(e) { message("Data load error: ", e$message); NULL })

# Sponsors the pipeline was not confident about. NULL when the queue is absent,
# so every consumer must tolerate that. These are proposals awaiting a human,
# not decisions: nothing here changes a displayed label until it is curated and
# lands in the review ledger, at which point attach_sponsor_labels() picks it up.
sponsor_review_queue <- load_sponsor_review_queue()
if (!is.null(sponsor_review_queue)) {
  message(sprintf("Sponsor review queue: %d row(s) awaiting curation",
                  nrow(sponsor_review_queue)))
}

extract_choices <- function(x, sep = " / ") {
  v <- unlist(str_split(x[!is.na(x)], fixed(sep)))
  v <- str_trim(v); sort(unique(v[v != "" & !is.na(v)]))
}

matches_substance_label <- function(substance_label, selected, sep = " / ") {
  selected <- str_trim(selected[!is.na(selected) & selected != ""])
  if (length(selected) == 0) return(rep(TRUE, length(substance_label)))
  vapply(coalesce(substance_label, ""), function(sl) {
    any(str_trim(unlist(str_split(sl, fixed(sep)))) %in% selected)
  }, logical(1))
}

# A trial can have more than one sponsor ("University of Edinburgh / NHS
# Lothian" is split into two by the sponsor pipeline). sponsor_label then holds
# both, joined by SPONSOR_SEP, so tables show one cell per trial. Anything that
# counts or compares BY SPONSOR goes through sponsor_long(), which gives one row
# per (trial, sponsor): the trial counts once for each of its sponsors, while
# filt() itself still has one row per trial, so trial totals do not change.
sponsor_long <- function(df) {
  if (is.null(df) || !nrow(df) || !"sponsor_label" %in% names(df)) return(df)
  multi <- !is.na(df$sponsor_label) & grepl(SPONSOR_SEP, df$sponsor_label, fixed = TRUE)
  if (!any(multi)) return(df)
  df %>%
    tidyr::separate_rows(sponsor_label, sep = stringr::fixed(SPONSOR_SEP)) %>%
    mutate(sponsor_label = str_trim(sponsor_label)) %>%
    filter(sponsor_label != "")
}

matches_sponsor_label <- function(sponsor_label, selected)
  matches_substance_label(sponsor_label, selected, sep = SPONSOR_SEP)

# ══════════════════════════════════════════════════════════════════════════════
# HIDDEN SEARCH ALIASES — type the raw string, find the normalised entry
# ══════════════════════════════════════════════════════════════════════════════
#
# The substance and sponsor filters offer normalised labels ("Paclitaxel",
# "GlaxoSmithKline"), but people search with the string the register actually
# printed ("PACLITAXEL", "GlaxoSmithKline AB"). Every raw string the
# normalisation pipeline folded into a label is carried beside that label in an
# `alias` column, and the two filters name that column in selectize's
# `searchField`. Selectize renders `labelField` only, so aliases are matched but
# never displayed: the dropdown, the chips and the stored filter values all stay
# normalised, and nothing downstream of the filter can tell the difference.
#
# Two properties this depends on:
#   * choices must reach updateSelectizeInput() as a DATA FRAME that always has
#     an `alias` column. Server-side search greps data[["alias"]]; if the column
#     is absent that grep yields a zero-length result which silently wipes the
#     whole match vector — the box returns NOTHING rather than falling back to
#     matching on the label. Hence choices_with_aliases() at every call site.
#   * `value` stays the normalised label, so filt(), the comparison tabs and the
#     saved-filter state are untouched.

ALIAS_SEP <- " | "
MAX_ALIASES_PER_LABEL <- 200L   # "Placebo" alone folds in 1,747 raw strings

build_alias_lookup <- function(labels, raws, weight = NULL) {
  empty <- dplyr::tibble(label = character(), alias = character())
  if (is.null(labels) || is.null(raws) || length(labels) == 0) return(empty)
  df <- dplyr::tibble(
    label  = str_trim(as.character(labels)),
    raw    = str_trim(as.character(raws)),
    weight = if (is.null(weight)) 1 else suppressWarnings(as.numeric(weight))
  )
  df$weight[is.na(df$weight)] <- 1
  out <- df %>%
    filter(!is.na(label), label != "", !is.na(raw), raw != "") %>%
    mutate(raw_key = tolower(raw)) %>%
    filter(raw_key != tolower(label)) %>%   # the label itself is already searched
    group_by(label, raw_key) %>%
    summarise(raw = dplyr::first(raw), weight = sum(weight), .groups = "drop_last") %>%
    # Keep the raw strings the most trials actually use; a handful of labels
    # have hundreds of variants and the whole blob would ship to the browser.
    arrange(desc(weight), raw, .by_group = TRUE) %>%
    slice_head(n = MAX_ALIASES_PER_LABEL) %>%
    summarise(alias = paste(raw, collapse = ALIAS_SEP), .groups = "drop")
  if (nrow(out) == 0) empty else out
}

# Substances: from the normalisation log, not the trial rows. A trial with three
# substances carries three raw strings and one combined label, so the trial rows
# cannot say which raw became which label; the log is the pipeline's own
# raw → clean decision, one row per raw string.
build_substance_alias_lookup <- function(data_dir = dirname(DB_PATH)) {
  path <- file.path(data_dir, "substance_normalisation_log_v2.csv")
  if (!file.exists(path)) {
    message("Substance raw-string search disabled: ", path, " not found.")
    return(build_alias_lookup(NULL, NULL))
  }
  log <- tryCatch(
    readr::read_csv(path, show_col_types = FALSE, progress = FALSE,
                    col_types = readr::cols(.default = readr::col_character())),
    error = function(e) { message("Could not read substance log: ", e$message); NULL })
  if (is.null(log) || !all(c("raw_substance", "substance_clean") %in% names(log)))
    return(build_alias_lookup(NULL, NULL))
  build_alias_lookup(log$substance_clean, log$raw_substance,
                     weight = if ("n_trials" %in% names(log)) log$n_trials else NULL)
}

# Sponsors: from the trial rows, where the raw string sits beside the label the
# app will actually display — including labels that came from human curation or
# fell back to the raw name, neither of which the pipeline log knows about.
build_sponsor_alias_lookup <- function(d) {
  if (is.null(d) || !all(c("sponsor_label", "sponsor_name_raw") %in% names(d)))
    return(build_alias_lookup(NULL, NULL))
  # One pair per (sponsor, raw part) on a multi-sponsor trial, so typing "NHS
  # Lothian" finds NHS Lothian and not the university it was listed with.
  # sponsor_raw_parts runs parallel to sponsor_label (attach_sponsor_labels).
  raw_parts <- if ("sponsor_raw_parts" %in% names(d)) dplyr::coalesce(d$sponsor_raw_parts, d$sponsor_name_raw) else d$sponsor_name_raw
  lab <- str_split(coalesce(d$sponsor_label, ""), fixed(SPONSOR_SEP))
  raw <- str_split(coalesce(raw_parts, ""), fixed(SPONSOR_SEP))
  # Lengths differ when a human label replaced a split trial or two parts share
  # one label: pair every label with the trial's whole raw string then.
  same <- lengths(lab) == lengths(raw)
  raw[!same] <- lapply(which(!same), function(i) rep(d$sponsor_name_raw[[i]], length(lab[[i]])))
  build_alias_lookup(str_trim(unlist(lab)), unlist(raw))
}

SUBSTANCE_ALIASES <- tryCatch(build_substance_alias_lookup(),
                              error = function(e) {
                                message("Substance alias build failed: ", e$message)
                                build_alias_lookup(NULL, NULL)
                              })
SPONSOR_ALIASES <- tryCatch(build_sponsor_alias_lookup(trials_data),
                            error = function(e) {
                              message("Sponsor alias build failed: ", e$message)
                              build_alias_lookup(NULL, NULL)
                            })
message(sprintf("Search aliases: %d substance label(s), %d sponsor label(s)",
                nrow(SUBSTANCE_ALIASES), nrow(SPONSOR_ALIASES)))

# Choices in the shape server-side selectize wants: label and value are the
# normalised string, alias is the hidden haystack (empty string, never NULL,
# when a label has no known variants).
choices_with_aliases <- function(labels, lookup) {
  labels <- str_trim(as.character(labels))
  labels <- sort(unique(labels[!is.na(labels) & labels != ""]))
  out <- data.frame(label = labels, value = labels,
                    alias = rep("", length(labels)), stringsAsFactors = FALSE)
  if (!is.null(lookup) && nrow(lookup)) {
    i <- match(out$label, lookup$label)
    out$alias <- ifelse(is.na(i), "", lookup$alias[i])
  }
  out
}

sponsor_filter_choices <- function(d, lookup = SPONSOR_ALIASES)
  choices_with_aliases(extract_choices(d$sponsor_label, sep = SPONSOR_SEP), lookup)

substance_filter_choices <- function(d, lookup = SUBSTANCE_ALIASES)
  choices_with_aliases(extract_choices(d$substance_label), lookup)

CHART_DIMENSION_LABELS <- c(
  "analysis_year"                  = "Year of First Registration",
  "status"                         = "Status",
  "register"                       = "Source Register",
  "analysis_register"              = "Analysis Register",
  "phase"                          = "Phase",
  "sponsor_type"                   = "Sponsor Type",
  "has_PIP"                        = "PIP Status",
  "is_orphan"                      = "Orphan Designation",
  "has_results_label"              = "Results Reporting",
  "age_group"                      = "Age Group",
  "substance_label"                = "Active Substance",
  "MEDDRA_organ_class"             = "Organ Class (MedDRA SOC)",
  "MEDDRA_term"                    = "Condition (MedDRA term)",
  "Member_state"                   = "Country / Member State",
  "n_countries_bin"                = "Trial Scope (# EEA Countries)",
  "participants_n_bin"             = "Participant Size",
  "trial_duration_days_bin"        = "Trial Duration",
  "decision_date_spread_days_bin"  = "CTIS Decision Spread"
)

OPTIONAL_CHART_DIMENSIONS <- c(
  "is_covid19" = "COVID-19 Trial",
  "has_non_eea_sites" = "Sites Outside the EEA",
  "has_pip_waiver"   = "PIP Waiver",
  "has_pip_deferral" = "PIP Deferral",
  "pip_waiver_status" = "PIP Waiver Status"
)

chart_dimension_choices <- function(data = trials_data, include_none = FALSE) {
  labels <- CHART_DIMENSION_LABELS
  if (!is.null(data)) {
    optional <- OPTIONAL_CHART_DIMENSIONS[names(OPTIONAL_CHART_DIMENSIONS) %in% names(data)]
    labels <- c(labels, optional)
  }
  choices <- stats::setNames(names(labels), unname(labels))
  if (include_none) c("None" = "None", choices) else choices
}


# ══════════════════════════════════════════════════════════════════════════════
# 8. UI
# ══════════════════════════════════════════════════════════════════════════════

ui <- tagList(
  tags$head(tags$style(HTML("
    body,
    .content-wrapper,
    .right-side {
      background: #ECEFF4 !important;
      color: #2E3440 !important;
    }
    .skin-blue .main-header .logo,
    .main-header > .logo {
      background: #2E3440 !important;
      color: #D8DEE9 !important;
      font-weight: 700;
      font-size: 15px;
    }
    .skin-blue .main-header .navbar,
    .main-header .navbar {
      background: #ECEFF4 !important;
      color: #2E3440 !important;
    }
    body.skin-blue .main-sidebar,
    body.skin-blue .left-side,
    .skin-blue .main-sidebar,
    .skin-blue .left-side,
    body.skin-blue .sidebar,
    .skin-blue .sidebar,
    .sidebar-wrapper {
      background: #2E3440 !important;
      background-color: #2E3440 !important;
    }
    .skin-blue .sidebar-menu > li > a,
    .skin-blue .sidebar a {
      color: #D8DEE9 !important;
    }
    .skin-blue .sidebar-menu > li:hover > a,
    .skin-blue .sidebar-menu > li.active > a {
      color: #ECEFF4 !important;
      background: #3B4252 !important;
      background-color: #3B4252 !important;
      border-left-color: #88C0D0 !important;
    }
    .box {
      border-top-color: #5E81AC !important;
      background: #FFFFFF !important;
      color: #2E3440 !important;
    }
    .general-stat-split-row {
      display: flex;
      flex-wrap: wrap;
      align-items: stretch;
    }
    .general-stat-split-row > [class*='col-'] {
      display: flex;
      min-width: 0;
    }
    .general-stat-split-row .box {
      width: 100% !important;
      min-width: 0;
      overflow: hidden;
      display: flex;
      flex-direction: column;
    }
    .general-stat-split-row .box-body {
      min-width: 0;
      overflow: hidden;
      flex: 1 1 auto;
    }
    .general-stat-split-row .shiny-plot-output,
    .general-stat-split-row .html-widget,
    .general-stat-split-row .plotly,
    .general-stat-split-row .js-plotly-plot,
    .general-stat-split-row .plot-container {
      width: 100% !important;
      max-width: 100% !important;
      min-width: 0 !important;
    }
    .box.box-solid.box-primary > .box-header,
    .box.box-solid.box-info > .box-header,
    .box.box-solid.box-warning > .box-header,
    .box.box-solid.box-success > .box-header {
      background: #5E81AC !important;
      color: #FFFFFF !important;
    }
    .small-box,
    .kpi-card,
    .qs-card {
      transition: none;
    }
    html:not(.app-ready) body {
      background: #2E3440 !important;
    }
    html:not(.app-ready) .main-header,
    html:not(.app-ready) .main-sidebar,
    html:not(.app-ready) .left-side {
      visibility: hidden !important;
    }
    html:not(.app-ready) .content-wrapper,
    html:not(.app-ready) .right-side {
      background: #2E3440 !important;
    }
    html:not(.app-ready) .content-wrapper > .content > :not(#app-loading-overlay) {
      visibility: hidden !important;
    }
  "))),
  dashboardPage(skin = "blue",
                    title = "EU Paediatric Trial Monitor",
                    dashboardHeader(title = tagList(
                      tags$head(
                        tags$title("EU Paediatric Trial Monitor"),
                        tags$link(rel = "icon", type = "image/svg+xml", href = "favicon.svg"),
                        tags$style(HTML("
                          .kpi-card {
                            padding: 14px 16px 12px;
                            border-radius: 6px;
                            border-top: 3px solid;
                            cursor: pointer;
                            box-shadow: 0 2px 10px rgba(0,0,0,0.3);
                            transition: box-shadow 0.15s, transform 0.12s;
                          }
                          .kpi-card:hover { box-shadow: 0 6px 18px rgba(0,0,0,0.4); transform: translateY(-2px); }
                          .kpi-icon { font-size: 20px; margin-bottom: 6px; }
                          .kpi-val  { font-size: 28px; font-weight: 700; line-height: 1; margin-bottom: 4px; }
                          .kpi-lbl  { font-size: 12px; font-weight: 600; opacity: 0.85; text-transform: uppercase; letter-spacing: 0.6px; }
                          @media (max-width: 1199px) {
                            #nav_subtitle { display: none !important; }
                          }
                          @media (max-width: 767px) {
                            #testing_banner_li { display: none !important; }
                            #kpi_strip .col-sm-3,
                            #kpi_strip_compliance .col-sm-3 { width: 50% !important; float: left !important; padding: 0 5px 10px !important; }
                            .kpi-card { padding: 8px 10px 7px; }
                            .kpi-icon { font-size: 14px; margin-bottom: 3px; }
                            .kpi-val  { font-size: 20px; }
                            .kpi-lbl  { font-size: 10px; letter-spacing: 0.3px; }
                            .skin-blue .main-header .logo, .main-header > .logo {
                              width: 100% !important; float: none !important;
                            }
                            .skin-blue .main-header .navbar, .main-header .navbar {
                              position: absolute !important; top: 0 !important; right: 0 !important;
                              float: none !important; width: auto !important;
                              min-height: 0 !important; background: transparent !important; margin: 0 !important;
                            }
                            .skin-blue .main-header .navbar .sidebar-toggle {
                              height: 50px !important; padding: 15px !important; color: inherit !important;
                            }
                          }
                          .qs-card {
                            cursor: pointer;
                            padding: 18px 12px;
                            border-radius: 6px;
                            border: 1px solid rgba(0,0,0,0.2);
                            background: rgba(0,0,0,0.12);
                            text-align: center;
                            box-shadow: 0 1px 4px rgba(0,0,0,0.15);
                            transition: box-shadow 0.15s, transform 0.15s, background 0.15s;
                            height: 100%;
                          }
                          .qs-card:hover {
                            background: rgba(0,0,0,0.22);
                            box-shadow: 0 6px 20px rgba(0,0,0,0.3);
                            transform: translateY(-3px);
                          }
                          .qs-icon { font-size: 22px; margin-bottom: 8px; opacity: 0.85; }
                          .qs-card strong { display: block; font-size: 13px; font-weight: 600; margin-bottom: 4px; letter-spacing: 0.2px; }
                          .qs-card p { font-size: 12px; opacity: 0.6; margin: 0; line-height: 1.4; }
                          .qs-grid {
                            display: grid;
                            grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
                            gap: 12px;
                            margin-bottom: 14px;
                          }
                          .insight-strip {
                            display: flex;
                            align-items: stretch;
                            padding: 14px 4px;
                            margin-bottom: 10px;
                          }
                          .insight-stat {
                            flex: 1;
                            display: flex;
                            align-items: baseline;
                            gap: 8px;
                          }
                          .insight-val { font-size: 26px; font-weight: 700; line-height: 1; }
                          .insight-lbl { font-size: 12px; opacity: 0.65; }
                          .insight-divider {
                            width: 1px;
                            height: 32px;
                            background: rgba(255,255,255,0.1);
                            margin: 0 24px;
                          }
                          .preset-btn {
                            display: inline-block;
                            margin: 0 6px 4px 0;
                            padding: 5px 14px;
                            border-radius: 20px;
                            font-size: 12px;
                            cursor: pointer;
                            border: 1px solid;
                            background: transparent;
                            transition: opacity 0.15s;
                          }
                          .preset-btn:hover { opacity: 0.7; }
                          .example-q-btn {
                            display: block;
                            width: 100%;
                            text-align: left;
                            padding: 10px 14px;
                            margin: 0 0 8px 0;
                            border-radius: 8px;
                            font-size: 13px;

                            cursor: pointer;
                            border: 1px solid;
                            background: transparent;
                            transition: background 0.15s, opacity 0.15s;
                            line-height: 1.4;
                          }
                          .example-q-btn:hover { opacity: 0.8; background: rgba(128,128,128,0.08); }
                          .example-q-hint {
                            display: block;
                            font-size: 11px;
                            font-style: normal;
                            opacity: 0.6;
                            margin-top: 3px;
                          }
                          .preset-section-label {
                            font-size: 11px;
                            opacity: 0.6;
                            text-transform: uppercase;
                            letter-spacing: 0.6px;
                            margin-bottom: 8px;
                          }

                        ")),
                        tags$script(HTML("
                          $(document).on('click', '#kpi_total',     function() { Shiny.setInputValue('vb_click', '__reset__', {priority:'event'}); });
                          $(document).on('click', '#kpi_ongoing',   function() { Shiny.setInputValue('vb_click', 'Ongoing',   {priority:'event'}); });
                          $(document).on('click', '#kpi_completed', function() { Shiny.setInputValue('vb_click', 'Completed', {priority:'event'}); });
                          $(document).on('click', '#kpi_pip',       function() { Shiny.setInputValue('vb_click', '__pip__',   {priority:'event'}); });
                          $(document).on('click', '.qs-card', function() {
                            Shiny.setInputValue('nav_to_tab', $(this).data('tab'), {priority: 'event'});
                          });
                          $(document).on('click', '.preset-btn', function() {
                            Shiny.setInputValue('preset_click', $(this).data('preset'), {priority: 'event'});
                          });
                        "))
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
                    ),

                    dashboardBody(
                      # ── Loading overlay ──────────────────────────────────────
                      # Shown immediately (pure CSS) before Shiny/theme loads;
                      # hidden once Shiny is connected or the first render cycle is idle.
                      tags$head(tags$style(HTML("
                        #app-loading-overlay {
                          position: fixed; top: 0; left: 0;
                          width: 100%; height: 100%;
                          z-index: 99999;
                          background: #2E3440;
                          display: flex;
                          flex-direction: column;
                          align-items: center;
                          justify-content: center;
                          transition: opacity 0.5s ease;
                          font-family: 'Source Sans Pro', 'Helvetica Neue', Arial, sans-serif;
                        }
                        #app-loading-overlay.fade-out { opacity: 0; pointer-events: none; }
                        .loading-title {
                          font-size: 20px; font-weight: 700;
                          color: #D8DEE9; margin-bottom: 6px; letter-spacing: 0.3px;
                        }
                        .loading-sub {
                          font-size: 13px; color: #81A1C1; margin-bottom: 36px;
                        }
                        .loading-spinner {
                          width: 36px; height: 36px;
                          border: 3px solid #4C566A;
                          border-top-color: #5E81AC;
                          border-radius: 50%;
                          animation: spin-loader 0.75s linear infinite;
                        }
                        @keyframes spin-loader { to { transform: rotate(360deg); } }
                      "))),
                      tags$div(id = "app-loading-overlay",
                        tags$div(class = "loading-title", "EU Paediatric Trial Monitor"),
                        tags$div(class = "loading-sub",
                          "Browse and analyse authorized paediatric clinical trials"),
                        tags$div(class = "loading-spinner")
                      ),
                      tags$script(HTML("
                        (function() {
                          var shownAt = Date.now();
                          var hidden = false;

                          function hideLoadingOverlay() {
                            if (hidden) return;
                            var ov = document.getElementById('app-loading-overlay');
                            if (!ov) return;

                            hidden = true;
                            document.documentElement.classList.add('app-ready');
                            ov.classList.add('fade-out');
                            setTimeout(function() {
                              ov.style.display = 'none';
                            }, 520);
                          }

                          function hideAfterInitialRender() {
                            var minVisibleMs = 900;
                            var remaining = Math.max(0, minVisibleMs - (Date.now() - shownAt));
                            setTimeout(hideLoadingOverlay, remaining);
                          }

                          $(document).one('shiny:idle', hideAfterInitialRender);
                          setTimeout(hideLoadingOverlay, 4000);
                        })();
                      ")),
                      # ── End loading overlay ──────────────────────────────────
                      tags$head(tags$style(HTML("
                        @media (max-width: 768px) {
                          .small-box { min-width: calc(50% - 20px); max-width: calc(50% - 20px); }
                        }
                        @media (max-width: 480px) {
                          .small-box { min-width: 100%; max-width: 100%; }
                        }
                        .analytics-section-header { padding: 6px 0 4px; border-bottom: 2px solid #3c8dbc; margin: 10px 0 14px; color: #3c8dbc; font-size:14px; font-weight:700; letter-spacing:.2px; }
                        .filter-chip-row { padding: 8px 15px; background: #eaf2fb; border-top: 2px solid #3c8dbc; border-bottom: 1px solid #c8dff0; margin-bottom: 18px; min-height: 36px; display:flex; align-items:center; flex-wrap:wrap; gap:6px; }
                        .filter-chip { display:inline-flex; align-items:center; border-radius:12px; overflow:hidden; font-size:11.5px; margin:2px 0; gap:0; border: 1px solid #2d7aaa; }
                        .filter-chip-key { background:#2d7aaa; color:rgba(255,255,255,0.85); padding:3px 7px; font-weight:600; letter-spacing:0.2px; }
                        .filter-chip-val { background:#3c8dbc; color:#fff; padding:3px 10px 3px 7px; }
                        /* ── Trial count bar ── */
                        .trial-count-bar { padding: 6px 15px; display:flex; align-items:baseline; gap:2px; border-top: 1px solid rgba(128,128,128,0.2); }
                        .trial-count-n { font-size:18px; font-weight:700; color:#3c8dbc; line-height:1; }
                        .trial-count-sep { font-size:13px; opacity:0.4; }
                        .trial-count-tot { font-size:13px; opacity:0.5; }
                        .trial-count-lbl { font-size:11px; opacity:0.5; margin-left:2px; }
                        .trial-count-note { padding: 0 15px 6px; font-size:11px; line-height:1.35; opacity:0.75; }
                        .trial-count-note a { text-decoration:underline; cursor:pointer; }
                        /* Default-state chip: own class names so the theme overrides on .filter-chip* do not restyle it */
                        .status-default-chip { display:inline-flex; align-items:center; border-radius:12px; font-size:11.5px; margin:2px 0; border:1px dashed rgba(128,128,128,0.7); padding:2px 9px; color:inherit; opacity:0.85; }
                        .status-default-chip b { font-weight:600; margin-right:5px; }
                        /* ── Sidebar tabset ── */
                        .sidebar-tabset { margin-top: 8px; }
                        .sidebar-tabset .nav-tabs { border-bottom: 1px solid rgba(255,255,255,0.15); display: flex; }
                        .sidebar-tabset .nav-tabs > li { flex: 1; text-align: center; }
                        .sidebar-tabset .nav-tabs > li > a { color: inherit !important; border-radius: 0; border: none !important; padding: 8px 0; font-size: 12px; font-weight: 600; letter-spacing: 0.3px; opacity: 0.6; background: transparent !important; }
                        .sidebar-tabset .nav-tabs > li.active > a, .sidebar-tabset .nav-tabs > li.active > a:focus, .sidebar-tabset .nav-tabs > li.active > a:hover { opacity: 1; border-bottom: 2px solid #3c8dbc !important; background: transparent !important; color: #3c8dbc !important; }
                        .sidebar-tabset .nav-tabs > li > a:hover { opacity: 0.9; background: rgba(255,255,255,0.05) !important; }
                        .sidebar-tabset .tab-content { overflow-y: visible; }
                        .sidebar-tabset .tab-pane { padding-top: 6px; }
                        /* ── Collapsible filter groups ── */
                        .filter-groups details { border-bottom: 1px solid rgba(128,128,128,0.2); }
                        .filter-groups details summary { cursor: pointer; padding: 8px 12px; font-size: 12px; font-weight: 600; letter-spacing: 0.3px; opacity: 0.75; user-select: none; }
                        .filter-groups details summary:hover { opacity: 1; }
                        .filter-groups details > :not(summary) { padding: 0 12px; }
                        .filter-groups details[open] > summary { opacity: 1; color: #3c8dbc; }
                        .filter-groups > .shiny-input-container { padding: 0 12px; }
                        .age-group-hint { font-size:11px; opacity:0.7; margin:-8px 12px 8px; line-height:1.4; padding-bottom:8px; border-bottom:1px solid rgba(128,128,128,0.2); }
                        /* ── Compact tool buttons ── */
                        .sidebar-tool-btn { width: 100%; padding: 4px 6px; font-size: 11px; }
                        /* ── Save / Load buttons ── */
                        .sidebar-tool-btn { display:block; width:100% !important; font-size:12px !important; padding:6px 12px !important; line-height:1.5 !important; box-sizing:border-box; text-align:center; margin-bottom:6px; }
                        /* ── Filter group count badges ── */
                        .filter-badge { display:inline-block; min-width:18px; height:18px; line-height:18px; border-radius:9px; background:#3c8dbc; color:#fff; font-size:10px; font-weight:700; text-align:center; padding:0 5px; pointer-events:none; }
                      "))),
                      uiOutput("active_theme"),
                      uiOutput("active_filters_row"),
                      tabItems(
                        tabItem(tabName="overview",
                                uiOutput("no_data_banner"),
                                uiOutput("kpi_strip"),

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
		                                uiOutput("overview_footer"),
		                                fluidRow(
	                                  box(title="5 Most Recently Authorized Trials", status="warning",
	                                      solidHeader=TRUE, width=12,
                                      withSpinner(DT::dataTableOutput("recent_trials_table", height="auto"), type=6))),
                        ),
                        tabItem(tabName="chartbuilder",
                                fluidRow(
                                  box(title="Chart Builder", status="primary", solidHeader=TRUE, width=12,
                                      p(em("Build a custom chart. Select an X axis, chart type, and optional grouping variable."),
                                        style="font-size:12px;opacity:0.75;margin-bottom:10px;"),
                                      fluidRow(
                                        column(3,
                                               selectInput("explore_x","X axis:",
                                                           choices=chart_dimension_choices(),
                                                           selected="analysis_year")),
                                        column(3,
                                               selectInput("explore_group","Group by (optional):",
                                                           choices=chart_dimension_choices(include_none=TRUE),
                                                           selected="None")),
                                        column(3,
                                               selectInput("explore_chart_type","Chart type:",
                                                           choices=c(
                                                             "Bar (stacked)"="bar_stacked",
                                                             "Bar (grouped)"="bar_grouped",
                                                             "Bar (100% stacked)"="bar_pct",
                                                             "Line"="line"),
                                                           selected="bar_stacked")),
                                        column(3,
                                               conditionalPanel(
                                                 condition="input.explore_group !== 'None' || input.explore_x === 'substance_label'",
                                                 sliderInput("explore_top_n","Max categories shown:",
                                                             min=3, max=20, value=8, step=1)))
                                      ),
                                      uiOutput("explore_note"),
                                      uiOutput("explore_per_million_ui"),
                                      withSpinner(plotlyOutput("plot_explore", height="450px"), type=6))
                                ),
                                fluidRow(
                                  box(title="Summary Table", status="info", solidHeader=TRUE, width=8,
                                      withSpinner(DT::dataTableOutput("table_explore"), type=6)),
                                  box(title="Statistics", status="warning", solidHeader=TRUE, width=4,
                                      withSpinner(DT::dataTableOutput("stats_explore"), type=6))
                                )
                        ),
                        tabItem(tabName="data",
                                fluidRow(box(title="Filtered Trial Data",width=12,status="primary",solidHeader=TRUE,
                                             downloadButton("dl_csv","CSV",class="btn-sm btn-success"),
                                             downloadButton("dl_excel","Excel",class="btn-sm btn-info"),br(),br(),
                                             withSpinner(DT::dataTableOutput("trials_table"),type=6)))
                        ),
                        tabItem(tabName="analytics_therapeutic",
                                fluidRow(
                                  box(title="Top MedDRA Organ Classes",status="primary",solidHeader=TRUE,width=12,
                                      sliderInput("top_n_organ","Top N:",min=5,max=30,value=15),
                                      withSpinner(plotlyOutput("plot_organ",height="420px"),type=6))),
                                fluidRow(
                                  box(title="Top Conditions / MedDRA Terms",status="info",solidHeader=TRUE,width=12,
                                      sliderInput("top_n_term","Top N:",min=5,max=30,value=15),
                                      withSpinner(plotlyOutput("plot_term",height="420px"),type=6)))
                        ),
                        tabItem(tabName="analytics_geography",
                                fluidRow(
                                  box(title="Trials by Country",status="primary",solidHeader=TRUE,width=12,height=460,
                                      p(em("Counts split multinational trials across all listed EU member states and update with the sidebar filters."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
                                      withSpinner(plotlyOutput("plot_country",height="390px"),type=6))),
                                fluidRow(
                                  box(title="Country Co-occurrence in Multinational Trials",status="primary",solidHeader=TRUE,width=12,
                                      p(em("Heatmap shows how often pairs of countries appear together in the same multinational trial. Darker cells indicate more frequent collaboration. Only trials with ≥2 countries are included."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
                                      withSpinner(plotlyOutput("plot_country_cooccur",height="550px"),type=6)))
                        ),
	                        tabItem(tabName="analytics_pip",
	                                fluidRow(
                                  box(title="PIP Status",status="info",solidHeader=TRUE,width=6,height=420,
                                      withSpinner(plotlyOutput("plot_pip",height="360px"),type=6)),
                                  box(title="PIP Status by Year",status="warning",solidHeader=TRUE,width=6,height=420,
                                      withSpinner(plotlyOutput("plot_pip_year",height="360px"),type=6))),
                                fluidRow(
                                  box(title="Compounds with Multiple EMA Decisions",status="info",solidHeader=TRUE,width=12,
                                      p(em("Substances with two or more EMA PIP decisions from the local EMA lookup. A trial cannot reliably be coupled to a single decision for these substances. Counts update with current sidebar filters."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
                                      withSpinner(DT::dataTableOutput("table_pip_compound_complexity"),type=6))),
                                fluidRow(
                                  box(title="Linked EMA Decisions for Selected Compound",status="primary",solidHeader=TRUE,width=12,
                                      uiOutput("pip_compound_decision_picker"),
                                      p(em("Use this to inspect why a compound-level waiver label can be unsafe. A compound such as dexamethasone can have several EMA PIP decisions covering different indications, combinations, decision types, and years."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
                                      withSpinner(DT::dataTableOutput("table_pip_compound_decisions"),type=6)))
                        ),
                        tabItem(tabName="analytics_substances",
                                fluidRow(
                                  box(title="Active Substance Selection",status="primary",solidHeader=TRUE,width=12,
                                      sliderInput("sub_top_n", "Number of top substances to show:",
                                                  min=5, max=50, value=20, step=5, width="100%"))),
                                fluidRow(
                                  box(title="Top N Active Substances by Trial Count",status="primary",solidHeader=TRUE,width=12,height=480,
                                      withSpinner(plotlyOutput("plot_top_substances",height="420px"),type=6))),
                                fluidRow(
                                  box(title="Active Substance Evolution Over Time",status="info",solidHeader=TRUE,width=12,height=480,
                                      withSpinner(plotlyOutput("plot_substance_timeline",height="420px"),type=6))),
                                fluidRow(
                                  box(title="First Year Active Substances Appeared",status="warning",solidHeader=TRUE,width=12,height=480,
                                      withSpinner(plotlyOutput("plot_substance_debut",height="420px"),type=6)))
                        ),
	                        tabItem(tabName="migration",
	                                fluidRow(
	                                  box(title="EUCTR to CTIS Migration Signal", status="primary",
	                                      solidHeader=TRUE, width=12, height=420,
	                                      p(em("CTIS records carrying a transition EudraCT number are shown at their EudraCT first-entry year. Trials without a transition number are native CTIS-era registrations."),
	                                        style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
	                                      withSpinner(plotlyOutput("plot_migration_signal", height="340px"), type=6))),
	                                fluidRow(
	                                  box(title="Migration Timeline", status="primary",
	                                      solidHeader=TRUE, width=12, height=380,
	                                      p(em("CTIS authorization date of migrated trials — bars show new migrations per month; line shows cumulative total."),
	                                        style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
	                                      withSpinner(plotlyOutput("plot_migration_timeline", height="290px"), type=6)))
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
                                fluidRow(
                                  box(title="Number of Trials by Year",status="primary",solidHeader=TRUE,width=12,height=430,
                                      p(em("Filtered trials by year of first registration: the earliest EudraCT entry over all country records, or the first CTIS submission for trials that started in CTIS. Trials transitioned to CTIS keep their EudraCT first-entry year."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
                                      withSpinner(plotlyOutput("plot_general_trials_year",height="340px"),type=6))),
                                fluidRow(class = "general-stat-split-row",
                                  box(title="Completion Rate by Sponsor Type",status="warning",solidHeader=TRUE,width=6,height=460,
                                      p(em("% completed per authorization year, split by Academic vs Industry sponsor."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
                                      withSpinner(plotlyOutput("plot_completion_sponsor",height="370px"),type=6)),
                                  box(title="Completion Rate by Authorization Cohort",status="info",solidHeader=TRUE,width=6,height=460,
                                      p(em("% of trials authorized in each year that have completed. More recent cohorts naturally show lower rates."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
                                      withSpinner(plotlyOutput("plot_completion_cohort",height="370px"),type=6))),
                                fluidRow(class = "general-stat-split-row",
                                  box(title="Trial Participants per Trial",status="primary",solidHeader=TRUE,width=6,height=500,
                                      p(em("Planned/enrolled participant counts from EUCTR and CTIS. The axis uses linear participant labels on a log-spaced scale because trial sizes are highly skewed."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
                                      withSpinner(plotlyOutput("plot_participants_hist",height="410px"),type=6)),
                                  box(title="Trial Duration by Register",status="success",solidHeader=TRUE,width=6,height=500,
                                      p(em("Completed trials with both start and end-date information. Duration is measured from recruitment start to the recorded or estimated trial end date."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
                                      withSpinner(plotlyOutput("plot_trial_duration",height="410px"),type=6)))
                        ),
                        tabItem(tabName="phase",
                                fluidRow(
                                  box(title="Trial Phase by Register",status="primary",solidHeader=TRUE,width=6,height=420,
                                      withSpinner(plotlyOutput("plot_phase",height="360px"),type=6)),
                                  box(title="Trial Phase by Status",status="info",solidHeader=TRUE,width=6,height=420,
                                      withSpinner(plotlyOutput("plot_phase_status",height="360px"),type=6))),
                                fluidRow(
                                  box(title="Trial Phase by Sponsor Type",status="warning",solidHeader=TRUE,width=12,height=420,
                                      withSpinner(plotlyOutput("plot_phase_sponsor",height="360px"),type=6))),
                                fluidRow(column(12, h4(icon("chart-area"), " Phase Completion", class="analytics-section-header"))),
                                fluidRow(
                                  box(title="Completion Rate by Phase",status="primary",solidHeader=TRUE,width=12,height=460,
                                      p(em("% of trials in each phase that have completed, based on current filters."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
                                      withSpinner(plotlyOutput("plot_completion_phase",height="370px"),type=6)))
                        ),
                        tabItem(tabName="map",
                                fluidRow(
                                  box(title="Filtered Trials by Country", status="primary", solidHeader=TRUE, width=12,
                                      p(em("Circle size and colour reflect the currently filtered trial set. All sidebar filters apply before country counts are calculated. Zoom in to level 5+ to see the filtered trial list below the map."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
                                      div(style="margin-bottom:8px;",
                                        uiOutput("map_metric_ui")),
                                      withSpinner(leafletOutput("eu_map", height="520px"), type=6))
                                ),
                                uiOutput("map_table_ui")
                        ),
                        tabItem(tabName="sponsor_compare",
                                uiOutput("sponsor_compare_tab_ui")
                        ),
                        tabItem(tabName="country_compare",
                                uiOutput("country_compare_tab_ui")
                        ),
                        tabItem(tabName="compliance",
                                uiOutput("kpi_strip_compliance"),
                                fluidRow(
                                  box(title="Result Reporting by Authorization Year",status="primary",solidHeader=TRUE,width=12,height=500,
                                      p(em("Completed trials grouped by authorization year. Green = results confirmed reported in the registry; red = no results reported. Results data is sourced directly from EUCTR (endPoints.endPoint.readyForValues) and CTIS (resultsFirstReceived). Rebuild the cache to reflect the latest registry data."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
                                      withSpinner(plotlyOutput("plot_results_compliance_overview",height="380px"),type=6))
                                ),
                                fluidRow(
                                  box(title="Result Reporting by Sponsor Type",status="warning",solidHeader=TRUE,width=12,height=460,
                                      withSpinner(plotlyOutput("plot_results_by_sponsor",height="380px"),type=6))
                                ),
                                fluidRow(
                                  box(title="CTIS Results Source Audit",status="info",solidHeader=TRUE,width=12,
                                      p(em("Completed CTIS trials by dashboard result flag and retained raw source value. Older caches may only retain the derived result flag."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
                                      withSpinner(DT::dataTableOutput("table_ctis_results_audit"),type=6))
                                ),
                                fluidRow(
                                  box(title="Completed Trials With Results Reported",status="success",solidHeader=TRUE,width=12,
                                      p(em("Completed trials where results have been confirmed reported in the registry. Links open the registry record."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
                                      downloadButton("dl_results_posted","Download list",class="btn-sm btn-success",style="margin-bottom:8px;"),
                                      br(),
                                      withSpinner(DT::dataTableOutput("table_results_posted"),type=6))
                                ),
                                fluidRow(
                                  box(title="Completed Trials Without Results Reported",status="warning",solidHeader=TRUE,width=12,
                                      p(em("Completed trials where results have not been confirmed reported in the registry. Links open the registry record."),
                                        style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
                                      downloadButton("dl_overdue_list","Download list",class="btn-sm btn-success",style="margin-bottom:8px;"),
                                      br(),
                                      withSpinner(DT::dataTableOutput("table_overdue"),type=6))
                                )
                        ),
                        tabItem(tabName="about",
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
	                                        tags$li(tags$b("v0.22.7 (2026-12-02):"),
		                                          tags$ul(
		                                            tags$li("The trial count says how many Not Authorised (refused) applications the default status filter hides, with a link to include them."),
		                                            tags$li("Active filters shows a 'Status: default' chip, because the default status selection itself excludes Not Authorised.")
		                                          )),
	                                        tags$li(tags$b("v0.22.6 (2026-11-30):"),
		                                          tags$ul(
		                                            tags$li("Per-million rates divide each trial by its country's population in the trial's own registration year (Eurostat, EU/EEA), instead of a single 2023 snapshot."),
		                                            tags$li("New filter: COVID-19 trials (All / Exclude / Only), part of the 2021 peak in EudraCT registrations.")
		                                          ))
                                      ),
                                      p(tags$a(href="https://github.com/rmvpaeme/shiny_trials/blob/main/CHANGELOG.md",
                                               target="_blank", icon("external-link-alt"), " Full changelog on GitHub")),
                                      hr(),
	                                      p(em(paste0("v0.22.7 — ",Sys.Date()," · Ruben Van Paemel, Levi Hoste")),style="opacity:0.5;")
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
                                      DT::dataTableOutput("meddra_soc_table")
                                  )
                                ))
                      )
                    )
))

# ══════════════════════════════════════════════════════════════════════════════
# 9. SERVER
# ══════════════════════════════════════════════════════════════════════════════

server <- function(input, output, session) {
  rv <- reactiveValues(data = trials_data)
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

  tc <- reactive(THEMES[[input$theme_select]])
  output$active_theme <- renderUI({
    switch(input$theme_select,
      "Nord" = tagList(
        fresh::use_theme(.NORD_FRESH),
        tags$style(NORD_SUPPLEMENT),
        tags$script(HTML("window.dispatchEvent(new Event('app-theme-ready'));"))
      ),
      "Nord Light" = tagList(
        fresh::use_theme(.NORD_LIGHT_FRESH),
        tags$style(NORD_LIGHT_SUPPLEMENT),
        # JS inline-style: bypasses all CSS cascade — sidebar background is definitive
        tags$script(HTML("
          (function fixSidebar() {
            var els = document.querySelectorAll('.main-sidebar,.left-side,.skin-blue .main-sidebar');
            if (els.length === 0) { setTimeout(fixSidebar, 100); return; }
            els.forEach(function(el) {
              el.style.setProperty('background', '#2E3440', 'important');
              el.style.setProperty('background-color', '#2E3440', 'important');
            });
            window.dispatchEvent(new Event('app-theme-ready'));
          })();
        ")),
        # Button text colour: a{color:#5E81AC} bleeds into .btn text — force white
        tags$style(HTML("
          .btn-primary,.btn-success,.btn-info,.btn-warning,.btn-danger,
          .btn-primary a,.btn-success a,.btn-info a,.btn-warning a{color:#fff!important}
        "))
      ),
      NULL
    )
  })
  
  # The last two registration years are still filling in: countries join a
  # trial after its first registration (median 1.1 months, 90th percentile 9
  # months for Belgium) and the registers publish only after a decision.
  # Year charts shade them so a dip there is not read as a trend (flaw 10).
  provisional_shape <- function() {
    y <- as.integer(format(Sys.Date(), "%Y"))
    list(type = "rect", xref = "x", yref = "paper", x0 = y - 1.5, x1 = y + 0.5,
         y0 = 0, y1 = 1, fillcolor = "rgba(128,128,128,0.13)",
         line = list(width = 0), layer = "below")
  }
  provisional_note <- function() {
    list(x = as.integer(format(Sys.Date(), "%Y")) - 0.5, y = 1, xref = "x", yref = "paper",
         text = "provisional", showarrow = FALSE, yanchor = "bottom",
         font = list(size = 10, color = tc()$chart_fg))
  }

  plt_layout <- function(p, ...) {
    t <- tc()
    p %>% layout(paper_bgcolor=t$chart_bg,plot_bgcolor=t$chart_bg,
                 font=list(color=t$chart_fg),
                 xaxis=list(gridcolor=t$chart_grid,zerolinecolor=t$chart_grid,
                            tickfont=list(color=t$chart_fg),titlefont=list(color=t$chart_fg)),
                 yaxis=list(gridcolor=t$chart_grid,zerolinecolor=t$chart_grid,
                            tickfont=list(color=t$chart_fg),titlefont=list(color=t$chart_fg)),
                 legend=list(font=list(color=t$chart_fg)),...) %>%
      config(displayModeBar=TRUE, displaylogo=FALSE,
             modeBarButtonsToRemove=list("lasso2d","select2d","autoScale2d",
               "zoom2d","pan2d","resetScale2d","hoverClosestCartesian",
               "hoverCompareCartesian","toggleSpikelines"))
  }
  
  gg_theme <- function() {
    t <- tc()
    theme_minimal(base_size=13) %+replace% theme(
      text=element_text(colour=t$chart_fg),
      plot.background=element_rect(fill=t$chart_bg,colour=NA),
      panel.background=element_rect(fill=t$chart_bg,colour=NA),
      panel.grid.major=element_line(colour=t$chart_grid,linewidth=0.3),
      panel.grid.minor=element_blank(),
      axis.text=element_text(colour=t$chart_fg),
      legend.background=element_rect(fill=t$chart_bg,colour=NA),
      legend.text=element_text(colour=t$chart_fg),legend.position="bottom")
  }
  
  status_cols <- reactive(c(
    "Ongoing" = tc()$s_ongoing,
    "Completed" = tc()$s_completed,
    "Withdrawn" = tc()$s_withdrawn,
    "Not Authorised" = tc()$s_other,
    "Administrative" = tc()$bg3,
    "Unknown" = tc()$s_other
  ))
  register_cols <- reactive(c("EUCTR"=tc()$r_euctr,"CTIS"=tc()$r_ctis))

  plot_status_cols <- function(values = NULL) {
    pal <- status_cols()
    vals <- unique(as.character(values))
    missing <- setdiff(vals[!is.na(vals)], names(pal))
    if (length(missing)) pal <- c(pal, setNames(rep(tc()$fg0, length(missing)), missing))
    pal
  }

  plot_phase_cols <- function(values = NULL) {
    t <- tc()
    pal <- c("Phase I" = t$frost1, "Phase II" = t$green,
             "Phase III" = t$orange, "Phase IV" = t$purple,
             "Unknown" = t$bg3)
    vals <- unique(as.character(values))
    missing <- setdiff(vals[!is.na(vals)], names(pal))
    if (length(missing)) pal <- c(pal, setNames(rep(t$bg3, length(missing)), missing))
    pal
  }
  
  # Selections pending restore from a ?f= URL state for the dynamic
  # (server=TRUE) selectize inputs below. Those inputs have choices=NULL at
  # UI-definition time, so a `selected=` value can only be applied once the
  # choices are populated — setting it from a separate, later-firing
  # observer races the choices update and silently no-ops. Stashing the
  # pending selection here lets the choices-populating observer apply
  # `selected=` in the same updateSelectizeInput() call that sets `choices=`.
  pending_restore <- reactiveVal(NULL)

  observe({
    req(rv$data)
    pr <- pending_restore()
    pr_sel <- function(field) if (!is.null(pr) && has_filter_values(pr[[field]])) pr[[field]] else NULL
    updateSelectizeInput(session,"organ_class_filter",
                         choices=extract_choices(rv$data$MEDDRA_organ_class),
                         selected=pr_sel("organ_class_filter"),server=TRUE)
    updateSelectizeInput(session,"condition_filter",
                         choices=extract_choices(rv$data$MEDDRA_term),
                         selected=pr_sel("condition_filter"),server=TRUE)
    updateSelectizeInput(session,"country_filter",
                         choices=extract_choices(rv$data$Member_state,sep=" / "),
                         selected=pr_sel("country_filter"),server=TRUE)
    updateSelectizeInput(session,"phase_filter",
                         choices=extract_choices(rv$data$phase),
                         selected=pr_sel("phase_filter"),server=TRUE)
    updateSelectizeInput(session,"sponsor_filter",
                         choices=sponsor_filter_choices(rv$data),
                         selected=pr_sel("sponsor_filter"),server=TRUE)
    updateSelectizeInput(session, "product_search",
                         choices = substance_filter_choices(rv$data),
                         selected=pr_sel("product_search"),
                         server = TRUE)
    if (!is.null(pr)) pending_restore(NULL)
    x_choices <- chart_dimension_choices(rv$data)
    grp_choices <- chart_dimension_choices(rv$data, include_none = TRUE)
    updateSelectInput(session, "explore_x",
                      choices = x_choices,
                      selected = if (isTruthy(input$explore_x) && input$explore_x %in% unname(x_choices))
                        input$explore_x else "analysis_year")
    updateSelectInput(session, "explore_group",
                      choices = grp_choices,
                      selected = if (isTruthy(input$explore_group) && input$explore_group %in% unname(grp_choices))
                        input$explore_group else "None")
    d<-rv$data$first_registration_date[!is.na(rv$data$first_registration_date)]
    if(length(d)>0)updateDateRangeInput(session,"date_range",start=min(d),end=Sys.Date())
  })
  
  has_filter_values <- function(x) !is.null(x) && length(x) > 0 && !all(is.na(x))
  first_filter_value <- function(x, default = "") {
    if (!has_filter_values(x)) default else as.character(x[[1]])
  }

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

  apply_trial_filters <- function(df, s, include_age = TRUE) {
    if (has_filter_values(s$status_filter))
      df <- df %>% filter(status %in% s$status_filter)
    if (has_filter_values(s$register_filter))
      df <- df %>% filter(register %in% s$register_filter)
    if (!is.null(s$date_range) && length(s$date_range) == 2 &&
        all(!is.na(s$date_range)) && all(nzchar(s$date_range))) {
      dr <- as.Date(s$date_range)
      # Same variable as every year axis. A trial with only a year (EudraCT
      # number fallback, no first-entry date) is kept when that year is in range.
      df <- df %>% filter(
        (!is.na(first_registration_date) &
           first_registration_date >= dr[1] & first_registration_date <= dr[2]) |
        (is.na(first_registration_date) &
           (is.na(analysis_year) |
              (analysis_year >= year(dr[1]) & analysis_year <= year(dr[2])))))
    }
    if (has_filter_values(s$organ_class_filter))
      df <- df %>% filter(str_detect(MEDDRA_organ_class,
        regex(paste(s$organ_class_filter, collapse = "|"), ignore_case = TRUE)))
    if (has_filter_values(s$condition_filter))
      df <- df %>% filter(str_detect(MEDDRA_term,
        regex(paste(s$condition_filter, collapse = "|"), ignore_case = TRUE)))
    if (has_filter_values(s$country_filter)) {
      pat <- paste(str_replace_all(s$country_filter, "([.()\\[\\]{}+*?^$|\\\\])", "\\\\\\1"), collapse = "|")
      df <- df %>% filter(str_detect(Member_state, regex(pat, ignore_case = TRUE)))
    }
    if (has_filter_values(s$phase_filter)) {
      # Anchored on the " / " separator: an unanchored "Phase I" also matched
      # Phase II, III and IV.
      esc <- str_replace_all(s$phase_filter, "([.()\\[\\]{}+*?^$|\\\\])", "\\\\\\1")
      pat <- paste0("(^| / )(", paste(esc, collapse = "|"), ")( / |$)")
      df <- df %>% filter(str_detect(coalesce(phase, ""), regex(pat, ignore_case = TRUE)))
    }
    if (!is.null(s$pip_filter) && !identical(s$pip_filter, "All"))
      df <- df %>% filter(has_PIP == s$pip_filter)
    if (!is.null(s$orphan_filter) && !identical(s$orphan_filter, "All") && "is_orphan" %in% names(df))
      df <- df %>% filter(is_orphan == s$orphan_filter)
    # Registry-level patterns behind the 2021 spike (flaw 20).
    if (!is.null(s$covid_filter) && !identical(s$covid_filter, "All") && "is_covid19" %in% names(df))
      df <- df %>% filter((is_covid19 == "Yes") == identical(s$covid_filter, "Only"))
    if (isTRUE(include_age) && !is.null(s$age_group_filter) &&
        !identical(s$age_group_filter, "All") && "age_group" %in% names(df)) {
      if (identical(s$age_group_filter, "< 18 years"))
        df <- df %>% filter(age_group %in% c("Paediatric", "Paediatric & Adult"))
      else if (identical(s$age_group_filter, "≥ 18 years"))
        df <- df %>% filter(age_group %in% c("Adult", "Paediatric & Adult"))
    }
    if (isTRUE(s$mononational_filter) && "n_countries" %in% names(df))
      df <- df %>% filter(n_countries == 1)
    if (has_filter_values(s$sponsor_filter))
      df <- df %>% filter(matches_sponsor_label(sponsor_label, s$sponsor_filter))

    search_txt <- first_filter_value(s$text_search)
    if (nzchar(search_txt)) {
      pat <- regex(search_txt, ignore_case = TRUE)
      df <- df %>% filter(str_detect(Full_title, pat) |
                            str_detect(DIMP_product_name, pat) |
                            str_detect(coalesce(DIMP_inn_name, ""), pat) |
                            str_detect(coalesce(trial_identifiers, CT_number), pat) |
                            str_detect(MEDDRA_term, pat) |
                            str_detect(coalesce(sponsor_label, ""), pat))
    }
    if (has_filter_values(s$product_search))
      df <- df %>% filter(matches_substance_label(substance_label, s$product_search))
    df
  }

  restore_filter_settings <- function(s) {
    # Dynamic (choices=NULL, server=TRUE) selectize inputs — organ_class_filter,
    # condition_filter, country_filter, phase_filter, sponsor_filter,
    # product_search — are NOT restored here. Their choices are populated
    # asynchronously from rv$data, so setting `selected=` before that happens
    # silently no-ops; see pending_restore() above, which applies these in
    # the same updateSelectizeInput() call that sets `choices=`.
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
    pending_restore(s)
  }

  report_filter_values <- function(s) {
    list(
      status      = s$status_filter,
      register    = s$register_filter,
      date_range  = s$date_range,
      organ_class = if (has_filter_values(s$organ_class_filter)) s$organ_class_filter else "All",
      condition   = if (has_filter_values(s$condition_filter)) s$condition_filter else "All",
      country     = if (has_filter_values(s$country_filter)) s$country_filter else "All",
      phase       = if (has_filter_values(s$phase_filter)) s$phase_filter else "All",
      pip         = s$pip_filter,
      orphan      = if (!is.null(s$orphan_filter)) s$orphan_filter else "All",
      covid19     = if (!is.null(s$covid_filter)) s$covid_filter else "All",
      sponsor     = if (has_filter_values(s$sponsor_filter)) s$sponsor_filter else "All",
      product     = if (has_filter_values(s$product_search)) s$product_search else "All",
      mononational = if (isTRUE(s$mononational_filter)) "Single EEA country only" else "All",
      text_search = if (nzchar(first_filter_value(s$text_search))) first_filter_value(s$text_search) else "(none)"
    )
  }

  filter_state_raw <- reactive(make_filter_settings())

  filt <- reactive({
    req(rv$data)
    apply_trial_filters(rv$data, filter_state_raw(), include_age = TRUE)
  })

  # ── URL-based state ──────────────────────────────────────────────────────
  # Restore filters from ?f= query param once data is loaded
  observeEvent(rv$data, {
    qs <- parseQueryString(session$clientData$url_search)
    if (!is.null(qs$f) && nzchar(qs$f)) {
      tryCatch({
        raw <- rawToChar(base64enc::base64decode(qs$f))
        s   <- jsonlite::fromJSON(raw, simplifyVector = TRUE)
        restore_filter_settings(s)
      }, error = function(e) message("URL state restore failed: ", e$message))
    }
  }, once = TRUE, ignoreNULL = TRUE)

  # Debounced filter state -> encode to URL
  filter_state <- filter_state_raw %>% debounce(1000)

  observe({
    fs <- filter_state()
    tryCatch({
      encoded <- base64enc::base64encode(charToRaw(jsonlite::toJSON(fs, auto_unbox = TRUE)))
      updateQueryString(paste0("?f=", encoded), mode = "replace", session = session)
    }, error = function(e) NULL)
  })

  # ── Trial count bar ───────────────────────────────────────────────────────
  output$trial_count_bar <- renderUI({
    req(rv$data)
    n   <- nrow(filt())
    tot <- nrow(rv$data)
    # Not Authorised is off by default (STATUS_DEFAULT), so "all filters off"
    # still shows fewer than the total. Say so next to the count, every time
    # they are excluded, so nobody exports "everything" and silently loses them.
    n_na <- sum(rv$data$status == "Not Authorised", na.rm = TRUE)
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
      default_start <- as.Date("2004-01-01")
      default_end   <- Sys.Date()
      if (!isTRUE(as.Date(input$date_range[1]) == default_start)) n <- n + 1L
      if (!isTRUE(as.Date(input$date_range[2]) == default_end))   n <- n + 1L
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
    req(rv$data)
    chips <- list()
    default_date_start <- min(rv$data$first_registration_date, na.rm = TRUE)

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
      if (!is.na(input$date_range[1]) && input$date_range[1] != default_date_start)
        chips <- c(chips, list(mk_chip("From", format(input$date_range[1]))))
      if (!is.na(input$date_range[2]) && input$date_range[2] != Sys.Date())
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
    req(rv$data)
    updateSelectizeInput(session, "status_filter",
                             selected = STATUS_DEFAULT)
    updateSelectizeInput(session, "register_filter",
                             selected = c("EUCTR", "CTIS"))
    d <- rv$data$first_registration_date[!is.na(rv$data$first_registration_date)]
    updateDateRangeInput(session, "date_range",
                         start = if (length(d) > 0) min(d) else "2004-01-01",
                         end   = Sys.Date())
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
  
  output$no_data_banner <- renderUI({
    if(is.null(rv$data))
      div(class="text-center",style="padding:40px;",
          h3(icon("database")," No data loaded"),
          p("Run ",tags$code("update_data.R")," to populate the database."))
  })
  
  output$kpi_strip <- renderUI({
    t <- tc()
    n_total     <- if (is.null(rv$data)) 0 else nrow(filt())
    n_ongoing   <- if (is.null(rv$data)) 0 else sum(filt()$status == "Ongoing",   na.rm = TRUE)
    n_completed <- if (is.null(rv$data)) 0 else sum(filt()$status == "Completed", na.rm = TRUE)
    n_pip       <- if (is.null(rv$data)) 0 else sum(filt()$has_PIP == "Yes",       na.rm = TRUE)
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

  observeEvent(input$vb_click, {
    if (input$vb_click == "__reset__") {
      updateSelectizeInput(session, "status_filter", selected = STATUS_DEFAULT)
    } else if (input$vb_click == "__pip__") {
      updateSelectInput(session, "pip_filter", selected = "Yes")
    } else {
      updateSelectizeInput(session, "status_filter", selected = input$vb_click)
    }
  })


  observeEvent(input$nav_to_tab, {
    req(input$nav_to_tab)
    updateTabItems(session, "tabs", input$nav_to_tab)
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

  observeEvent(input$preset_click, {
    p <- input$preset_click
    reset_filters_to_defaults()
    if (p == "ctis_only") {
      updateSelectizeInput(session, "register_filter", selected = "CTIS")
      updateSelectizeInput(session, "status_filter",   selected = STATUS_DEFAULT)
      updateSelectInput(session,    "pip_filter",      selected = "All")

      updateSelectInput(session,    "orphan_filter",   selected = "All")
    } else if (p == "euctr_only") {
      updateSelectizeInput(session, "register_filter", selected = "EUCTR")
      updateSelectizeInput(session, "status_filter",   selected = STATUS_DEFAULT)
      updateSelectInput(session,    "pip_filter",      selected = "All")

      updateSelectInput(session,    "orphan_filter",   selected = "All")
    } else if (p == "ongoing_pip") {
      updateSelectizeInput(session, "status_filter",   selected = "Ongoing")
      updateSelectInput(session,    "pip_filter",      selected = "Yes")

    } else if (p == "orphan") {
      updateSelectInput(session,    "orphan_filter",   selected = "Yes")
      updateSelectizeInput(session, "status_filter",   selected = STATUS_DEFAULT)
    } else if (p == "completed") {
      updateSelectizeInput(session, "status_filter",   selected = "Completed")
      updateSelectInput(session,    "pip_filter",      selected = "All")

    } else if (p == "last_12m") {
      updateDateRangeInput(session, "date_range",
                           start = Sys.Date() - 365, end = Sys.Date())
    } else if (p == "last_year") {
      yr <- as.integer(format(Sys.Date(), "%Y")) - 1L
      updateDateRangeInput(session, "date_range",
                           start = as.Date(paste0(yr, "-01-01")),
                           end   = as.Date(paste0(yr, "-12-31")))
    } else if (p == "adult_only") {
      updateSelectInput(session, "age_group_filter", selected = "≥ 18 years")
    } else if (p == "paed_only") {
      updateSelectInput(session, "age_group_filter", selected = "< 18 years")
    } else if (p == "neuroblastoma_belgium") {
      updateSelectizeInput(session, "status_filter",  selected = "Ongoing")
      updateTextInput(session,      "text_search",    value    = "neuroblastoma")
      updateSelectizeInput(session, "country_filter", selected = "Belgium")
    } else if (p == "pip_10y") {
      updateSelectInput(session,    "pip_filter",  selected = "Yes")

      updateDateRangeInput(session, "date_range",
                           start = Sys.Date() - 3650, end = Sys.Date())
    } else if (p == "novartis_compare") {
      req(rv$data)
      updateSelectizeInput(session, "sponsor_filter",
                           choices  = sponsor_filter_choices(rv$data),
                           selected = "Novartis",
                           server   = TRUE)
    } else if (p == "belgium_croatia_compare") {
      updateSelectizeInput(session, "country_filter", selected = c("Belgium", "Croatia"))
      updateTabItems(session, "tabs", "country_compare")
    } else if (p == "gsk_novartis_compare") {
      req(rv$data)
      all_sponsors <- sponsor_filter_choices(rv$data)
      updateSelectizeInput(session, "sponsor_filter",
                           choices  = all_sponsors,
                           selected = c("GSK", "Novartis", "Roche"),
                           server   = TRUE)
      updateTabItems(session, "tabs", "sponsor_compare")
    }
  })

  recent_trials_src <- reactive({
    req(rv$data)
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

  output$plot_cumulative <- renderPlotly({
    df<-filt()%>%filter(!is.na(start_date))
    validate(need(nrow(df)>0,"No trials with known start date."))
    p<-ggplot(df,aes(x=start_date,colour=status))+stat_ecdf(linewidth=0.9)+
      scale_colour_manual(values=status_cols())+labs(x="Start date",y="Cumulative proportion",colour="Status")+gg_theme()
    ggplotly(p)%>%plt_layout(legend=list(orientation="h",y=-0.15))
  })
  
  output$plot_status_pie <- renderPlotly({
    df<-filt()%>%
      filter(!is.na(status))%>%
      mutate(status = factor(status, levels = STATUS_CHOICES))%>%
      count(status)%>%
      filter(n > 0)%>%
      arrange(status)
    validate(need(nrow(df)>0,"No data."))
    t<-tc()
    pal <- plot_status_cols(df$status)
    slice_cols <- unname(pal[as.character(df$status)])
    plot_ly(df,labels=~status,values=~n,type="pie",hole=0.45,
            marker=list(colors=slice_cols,line=list(color=t$chart_bg,width=2)),
            textfont=list(color=t$chart_bg),textinfo="label",hoverinfo="label+value+percent")%>%
      plt_layout(showlegend=TRUE,legend=list(orientation="v"))
  })
  
	  output$plot_yearly <- renderPlotly({
	    df<-filt()%>%
	      filter(!is.na(analysis_year))%>%
	      mutate(register = coalesce(analysis_register, register)) %>%
	      count(analysis_year, register)
    validate(need(nrow(df)>0,"No data."))
    plot_ly(df,x=~analysis_year,y=~n,color=~register,colors=register_cols(),type="bar")%>%
	      plt_layout(barmode="stack",legend=list(orientation="h",y=-0.2),
	                 shapes=list(provisional_shape()),annotations=list(provisional_note()))
	  })

  output$plot_general_trials_year <- renderPlotly({
    df <- filt() %>%
      filter(!is.na(analysis_year)) %>%
      count(analysis_year, name = "n") %>%
      arrange(analysis_year)
    validate(need(nrow(df) > 0, "No year data for current filters."))
    plot_ly(df, x = ~analysis_year, y = ~n, type = "bar",
            marker = list(color = tc()$frost3),
            hovertemplate = "%{x}<br>%{y} trials<extra></extra>") %>%
      plt_layout(
        xaxis = list(title = "Year of first registration", dtick = 2, tickformat = "d"),
        yaxis = list(title = "Number of Trials", rangemode = "tozero"),
        showlegend = FALSE,
        shapes = list(provisional_shape()), annotations = list(provisional_note()))
  })

	  output$plot_migration_signal <- renderPlotly({
	    df <- filt() %>%
	      filter(!is.na(analysis_year)) %>%
	      mutate(
	        source_type = case_when(
	          register == "CTIS" & coalesce(analysis_register, register) == "EUCTR" ~
	            "CTIS source, EUCTR-era migrated",
	          register == "CTIS" ~ "CTIS source, native CTIS-era",
	          register == "EUCTR" ~ "EUCTR source",
	          TRUE ~ "Other"
	        ),
	        source_type = factor(source_type, levels = c(
	          "EUCTR source",
	          "CTIS source, EUCTR-era migrated",
	          "CTIS source, native CTIS-era",
	          "Other"
	        ))
	      ) %>%
	      count(analysis_year, source_type, name = "n")
	    validate(need(nrow(df) > 0, "No submission-year data for the current filters."))
	    t <- tc()
	    pal <- c(
	      "EUCTR source" = t$r_euctr,
	      "CTIS source, EUCTR-era migrated" = t$orange,
	      "CTIS source, native CTIS-era" = t$r_ctis,
	      "Other" = t$bg3
	    )
	    max_y <- max(rowsum(df$n, df$analysis_year), na.rm = TRUE)
	    plot_ly(
	      df, x = ~analysis_year, y = ~n, color = ~source_type, colors = pal,
	      type = "bar",
	      hovertemplate = paste(
	        "%{fullData.name}",
	        "<br>Year of first registration: %{x}",
	        "<br>Trials: %{y}<extra></extra>"
	      )
	    ) %>%
	      plt_layout(
	        barmode = "stack",
	        xaxis = list(title = "Year of first registration", dtick = 2, tickformat = "d"),
	        yaxis = list(title = "Trials"),
	        legend = list(orientation = "h", y = -0.25),
	        shapes = list(provisional_shape(), list(
	          type = "line", x0 = 2023, x1 = 2023, y0 = 0, y1 = max_y,
	          line = list(color = t$fg0, dash = "dot", width = 1)
	        )),
	        annotations = list(provisional_note(), list(
	          x = 2023, y = max_y, xref = "x", yref = "y",
	          text = "CTIS launch", showarrow = FALSE,
	          xanchor = "left", yanchor = "bottom",
	          font = list(size = 11, color = t$chart_fg)
	        ))
	      )
	  })

  output$plot_migration_timeline <- renderPlotly({
    df <- filt() %>%
      filter(register == "CTIS", !is.na(transition_eudract_number), !is.na(decision_date)) %>%
      mutate(month = floor_date(as.Date(decision_date), "month")) %>%
      count(month, name = "n") %>%
      arrange(month) %>%
      mutate(cumulative = cumsum(n))
    validate(need(nrow(df) > 0, "No migration timeline data for current filters."))
    t <- tc()
    plot_ly(df) %>%
      add_bars(x = ~month, y = ~n, name = "New per month",
               marker = list(color = t$orange),
               hovertemplate = "%{x|%b %Y}: %{y} trials<extra></extra>") %>%
      add_lines(x = ~month, y = ~cumulative, name = "Cumulative",
                yaxis = "y2", line = list(color = t$r_ctis, width = 2),
                hovertemplate = "%{x|%b %Y}: %{y} total<extra></extra>") %>%
      plt_layout(
        xaxis = list(title = "CTIS Authorization Month"),
        yaxis = list(title = "New migrations / month"),
        yaxis2 = list(
          title = "Cumulative",
          overlaying = "y", side = "right",
          showgrid = FALSE,
          tickfont = list(color = t$chart_fg),
          titlefont = list(color = t$chart_fg)
        ),
        legend = list(orientation = "h", y = -0.25)
      )
  })

  output$plot_register <- renderPlotly({
    base <- filt() %>% filter(!is.na(status))
    validate(need(nrow(base) > 0, "No data."))
    df2 <- base %>%
      mutate(status = factor(status, levels = STATUS_CHOICES)) %>%
      count(register, status) %>%
      filter(n > 0)
    pal <- plot_status_cols(df2$status)
    plot_ly(df2, x = ~register, y = ~n, color = ~status,
            colors = pal, type = "bar") %>%
      plt_layout(barmode = "stack", legend = list(orientation = "h", y = -0.2))
  })
  
  output$trials_table <- DT::renderDataTable({
    req(rv$data)
    df<-filt()%>%
      mutate(`CT Number`=case_when(
        register=="EUCTR"~paste0('<a href="https://www.clinicaltrialsregister.eu/ctr-search/trial/',CT_number,'/',str_extract(`_id`,"[A-Z]{2,3}$"),'" target="_blank">',CT_number,'</a>'),
        register=="CTIS" ~{ct1=str_trim(str_split_fixed(CT_number," / ",2)[,1]);paste0('<a href="https://euclinicaltrials.eu/ctis-public/view/',ct1,'" target="_blank">',ct1,'</a>')},
        TRUE~CT_number))%>%
	      select(CT_number,trial_identifiers,transition_eudract_number,register,
	             Full_title,DIMP_product_name,DIMP_inn_name,MEDDRA_term,
	             MEDDRA_organ_class,Member_state,n_countries,status_raw,has_PIP,
	             phase,participants_planned,sponsor_label,sponsor_type,
               first_registration_date,start_date,decision_date,`CT Number`)%>%
	      select(-CT_number)%>%
	      rename(Identifiers=trial_identifiers, `Transition EudraCT`=transition_eudract_number,
	             Register=register,Title=Full_title,
	             Product=DIMP_product_name,INN=DIMP_inn_name,Condition=MEDDRA_term,
	             `Organ Class`=MEDDRA_organ_class,Country=Member_state,
	             `# Countries`=n_countries,Status=status_raw,PIP=has_PIP,
             Phase=phase,Participants=participants_planned,
             `Sponsor Name`=sponsor_label,`Sponsor Type`=sponsor_type,
             `First Registered`=first_registration_date,Started=start_date,
             `Decision Date`=decision_date)%>%
      relocate(`CT Number`)
    datatable(df,filter="top",rownames=FALSE,class="compact stripe hover",escape=FALSE,
              selection=list(mode="single",target="row"),
              options=list(pageLength=20,scrollX=TRUE,dom="lBfrtip",
                           order=list(list(12,"desc")),
                           columnDefs=list(list(width="350px",targets=2))))
  })
  
  output$dl_csv<-downloadHandler(filename=function()paste0("eu_trials_",Sys.Date(),".csv"),
                                 content=function(f)readr::write_csv(filt(),f))
  output$dl_excel<-downloadHandler(filename=function()paste0("eu_trials_",Sys.Date(),".xlsx"),
                                   content=function(f)writexl::write_xlsx(filt(),f))

  # ── Trial detail modal ────────────────────────────────────────────────────
  observeEvent(input$trials_table_rows_selected, {
    idx <- input$trials_table_rows_selected
    req(length(idx) == 1)
    showModal(trial_detail_modal(filt()[idx, ]))
  })

  output$dl_filters<-downloadHandler(
    filename=function()paste0("filters_",Sys.Date(),".json"),
    content=function(f){
      settings <- isolate(filter_state_raw())
      jsonlite::write_json(settings,f,auto_unbox=TRUE)
    })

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
                             chart_type      = input$explore_chart_type),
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

      req(rv$data)
      fs <- isolate(filter_state_raw())
      df_comp <- apply_trial_filters(rv$data, fs, include_age = FALSE)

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

  observeEvent(input$ul_filters,{
    req(input$ul_filters)
    tryCatch({
      s<-jsonlite::read_json(input$ul_filters$datapath,simplifyVector=TRUE)
      restore_filter_settings(s)
    },error=function(e)showNotification(paste("Could not load filters:",e$message),type="error"))
  })
  
  output$plot_organ <- renderPlotly({
    df <- filt() %>%
      filter(!is.na(MEDDRA_organ_class)) %>%
      separate_rows(MEDDRA_organ_class, sep = " / ") %>%
      mutate(MEDDRA_organ_class = str_trim(MEDDRA_organ_class)) %>%
      filter(MEDDRA_organ_class != "") %>%
      count(MEDDRA_organ_class, sort = TRUE) %>%
      head(input$top_n_organ)
    if (nrow(df) == 0) return(plotly_empty() %>%
      layout(title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
             annotations = list(text = "Adjust the sidebar filters to see data here.",
                                showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    plot_ly(df, y = ~reorder(MEDDRA_organ_class, n), x = ~n,
            type = "bar", orientation = "h",
            marker = list(color = tc()$frost2)) %>%
      plt_layout(margin = list(l = 220))
  })
  
  output$plot_term <- renderPlotly({
    df<-filt()%>%filter(!is.na(MEDDRA_term))%>%
      separate_rows(MEDDRA_term,sep=" / ")%>%
      mutate(MEDDRA_term=str_trim(MEDDRA_term))%>%
      filter(MEDDRA_term!="")%>%count(MEDDRA_term,sort=TRUE)%>%head(input$top_n_term)
    if(nrow(df)==0) return(plotly_empty()%>%layout(title=list(text="No data for current filters",font=list(size=14,color="#888")),annotations=list(text="Adjust the sidebar filters to see data here.",showarrow=FALSE,font=list(size=12,color="#aaa"))))
    plot_ly(df,y=~reorder(MEDDRA_term,n),x=~n,type="bar",orientation="h",
            marker=list(color=tc()$green))%>%plt_layout(margin=list(l=260))
  })
  
  output$plot_country <- renderPlotly({
    df<-filt()%>%filter(!is.na(Member_state))%>%
      separate_rows(Member_state,sep=" / |, ")%>%
      mutate(Member_state=str_trim(Member_state))%>%filter(Member_state!="")%>%
      count(Member_state,sort=TRUE)%>%head(30)
    if(nrow(df)==0) return(plotly_empty()%>%layout(title=list(text="No data for current filters",font=list(size=14,color="#888")),annotations=list(text="Adjust the sidebar filters to see data here.",showarrow=FALSE,font=list(size=12,color="#aaa"))))
    plot_ly(df,x=~reorder(Member_state,-n),y=~n,type="bar",marker=list(color=tc()$frost1))%>%
      plt_layout(margin=list(b=120),xaxis=list(tickangle=-45,tickfont=list(color=tc()$chart_fg)))
  })

  output$plot_country_cooccur <- renderPlotly({
    t <- tc()
    multi <- filt() %>%
      filter(!is.na(Member_state)) %>%
      mutate(countries = strsplit(Member_state, " / |, ")) %>%
      filter(lengths(countries) >= 2) %>%
      select(`_id`, countries)

    if (nrow(multi) == 0) {
      return(plotly_empty() %>% layout(
        title = list(text = "No multinational trials for current filters", font = list(size = 14, color = "#888")),
        annotations = list(text = "Adjust the sidebar filters to see country co-occurrence data.", showarrow = FALSE, font = list(size = 12, color = "#aaa"))
      ))
    }

    pairs <- multi %>%
      rowwise() %>%
      mutate(countries = list(unique(str_trim(countries[nchar(str_trim(countries)) > 0])))) %>%
      filter(length(countries) >= 2) %>%
      mutate(pairs = list(as.data.frame(t(combn(sort(countries), 2)), stringsAsFactors = FALSE))) %>%
      ungroup() %>%
      select(pairs) %>%
      unnest(pairs) %>%
      rename(a = V1, b = V2) %>%
      count(a, b, name = "n")

    top_countries <- filt() %>%
      filter(!is.na(Member_state)) %>%
      separate_rows(Member_state, sep = " / |, ") %>%
      mutate(Member_state = str_trim(Member_state)) %>%
      filter(Member_state != "") %>%
      count(Member_state, sort = TRUE) %>%
      head(25) %>%
      pull(Member_state)

    pairs <- pairs %>% filter(a %in% top_countries, b %in% top_countries)

    # Build symmetric matrix
    all_countries <- sort(unique(c(pairs$a, pairs$b)))
    mat <- matrix(0L, nrow = length(all_countries), ncol = length(all_countries),
                  dimnames = list(all_countries, all_countries))
    for (i in seq_len(nrow(pairs))) {
      mat[pairs$a[i], pairs$b[i]] <- pairs$n[i]
      mat[pairs$b[i], pairs$a[i]] <- pairs$n[i]
    }

    # Sort by total co-occurrence (most connected first)
    row_order <- order(rowSums(mat), decreasing = TRUE)
    mat <- mat[row_order, row_order]

    plot_ly(
      z = mat,
      x = colnames(mat),
      y = rownames(mat),
      type = "heatmap",
      colorscale = list(c(0, t$chart_bg), c(0.15, t$frost0), c(1, t$frost3)),
      hovertemplate = "%{y} + %{x}: %{z} trials<extra></extra>"
    ) %>% plt_layout(
      margin = list(l = 120, b = 120),
      xaxis = list(tickangle = -45, tickfont = list(size = 10, color = t$chart_fg)),
      yaxis = list(tickfont = list(size = 10, color = t$chart_fg))
    )
  })


  pip_decision_substance_index <- reactive({
    req(rv$data)
    idx <- attr(rv$data, "pip_decision_substance_index")
    if (is.null(idx)) build_pip_decision_substance_index() else idx
  })

  pip_trial_substance_index <- reactive({
    req(rv$data)
    idx <- attr(rv$data, "pip_trial_substance_index")
    if (is.null(idx)) build_trial_pip_substance_index(rv$data) else idx
  })

  pip_complex_compounds <- reactive({
    decision_counts <- pip_decision_substance_index() %>%
      count(substance_token, name = "EMA decisions for substance") %>%
      filter(`EMA decisions for substance` >= 2)

    if (nrow(decision_counts) == 0) {
      return(tibble(
        active_substance = character(),
        substance_token = character(),
        Trials = integer(),
        Registers = character(),
        `EMA decisions for substance` = integer(),
        `First trial year` = integer(),
        `Latest trial year` = integer()
      ))
    }

    filtered_meta <- filt() %>% select(`_id`, register, year = analysis_year)
    trial_tokens <- pip_trial_substance_index() %>%
      semi_join(filtered_meta, by = "_id") %>%
      select(`_id`, active_substance, substance_token) %>%
      left_join(filtered_meta, by = "_id")

    trial_tokens %>%
      inner_join(decision_counts %>% select(substance_token), by = "substance_token") %>%
      group_by(active_substance, substance_token) %>%
      summarise(
        Trials = n_distinct(`_id`),
        Registers = paste(sort(unique(register)), collapse = " / "),
        `First trial year`  = suppressWarnings(min(year, na.rm = TRUE)),
        `Latest trial year` = suppressWarnings(max(year, na.rm = TRUE)),
        .groups = "drop"
      ) %>%
      left_join(decision_counts, by = "substance_token") %>%
      mutate(
        `First trial year`  = if_else(is.infinite(`First trial year`),  NA_integer_, `First trial year`),
        `Latest trial year` = if_else(is.infinite(`Latest trial year`), NA_integer_, `Latest trial year`)
      ) %>%
      arrange(desc(Trials), desc(`EMA decisions for substance`), active_substance)
  })



  output$plot_pip <- renderPlotly({
    df <- filt() %>% count(has_PIP, register) %>% filter(!is.na(has_PIP)) %>%
      mutate(pip_desc = case_when(
        has_PIP == "Yes"     ~ "Trial is part of a Paediatric Investigation Plan (PIP)",
        has_PIP == "No"      ~ "Trial is not part of a PIP",
        has_PIP == "Unknown" ~ "PIP status not recorded in register",
        TRUE ~ has_PIP
      ))
    if (nrow(df) == 0) return(plotly_empty() %>% layout(
      title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
      annotations = list(text = "Adjust the sidebar filters to see data here.",
                         showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    plot_ly(df, x = ~has_PIP, y = ~n, color = ~register, colors = register_cols(),
            type = "bar",
            customdata = ~pip_desc,
            hovertemplate = "<b>%{x}</b><br>%{customdata}<br>Trials: %{y}<extra>%{fullData.name}</extra>") %>%
      plt_layout(barmode = "group", legend = list(orientation = "h", y = -0.2),
                 xaxis = list(title = "PIP status"),
                 yaxis = list(title = "Trials"))
  })





  output$table_pip_compound_complexity <- DT::renderDataTable({
    df <- pip_complex_compounds() %>%
      select(-substance_token) %>%
      slice_head(n = 25) %>%
      rename(`Active substance / product label` = active_substance)
    datatable(df, rownames = FALSE, class = "compact stripe hover",
              options = list(pageLength = 10, dom = "tip", scrollX = TRUE))
  })

  output$pip_compound_decision_picker <- renderUI({
    choices <- pip_complex_compounds() %>%
      filter(`EMA decisions for substance` > 0) %>%
      arrange(desc(Trials), desc(`EMA decisions for substance`), active_substance) %>%
      transmute(label = paste0(active_substance, " (", `EMA decisions for substance`, " EMA decisions)"),
                value = substance_token)
    if (nrow(choices) == 0) return(tags$p("No ambiguous compound matches for current filters."))
    selectizeInput("pip_compound_decision_token", "Compound:",
                   choices = setNames(choices$value, choices$label),
                   selected = choices$value[[1]],
                   multiple = FALSE,
                   options = list(placeholder = "Select a compound"))
  })

  output$table_pip_compound_decisions <- DT::renderDataTable({
    req(input$pip_compound_decision_token)
    df <- pip_decision_substance_index() %>%
      filter(substance_token == input$pip_compound_decision_token) %>%
      transmute(
        `EMA page` = if_else(!is.na(ema_url) & nchar(ema_url) > 0,
                             paste0('<a href="', ema_url, '" target="_blank">EMA page</a>'),
                             NA_character_),
        `Procedure number` = pip_procedure_number,
        `Decision number` = pip_decision_number,
        `Decision type` = decision_type_code,
        `Decision date` = decision_date,
        `Active substance` = active_substance,
        Condition = condition
      ) %>%
      distinct() %>%
      arrange(desc(`Decision date`), `Decision number`)
    datatable(df, rownames = FALSE, escape = FALSE, class = "compact stripe hover",
              options = list(pageLength = 10, dom = "tip", scrollX = TRUE))
  })

  output$plot_pip_year <- renderPlotly({
    df <- filt() %>%
      mutate(year = analysis_year) %>%
      filter(!is.na(year), !is.na(has_PIP)) %>%
      count(year, has_PIP) %>%
      group_by(year) %>%
      mutate(pct = round(100 * n / sum(n), 1)) %>%
      ungroup() %>%
      mutate(
        pip_desc = case_when(
          has_PIP == "Yes"     ~ "Part of a PIP",
          has_PIP == "No"      ~ "Not part of a PIP",
          has_PIP == "Unknown" ~ "PIP status not recorded",
          TRUE ~ has_PIP
        ),
        hover_txt = paste0(pip_desc, " — ", pct, "% of that year's trials")
      )
    validate(need(nrow(df) > 0, "No data."))
    pal <- c("Yes" = tc()$frost1, "No" = tc()$orange, "Unknown" = tc()$bg3)
    plot_ly(df, x = ~year, y = ~n, color = ~has_PIP, colors = pal, type = "bar",
            customdata = ~hover_txt,
            hovertemplate = "<b>%{x} — %{fullData.name}</b><br>%{customdata}<br>Trials: %{y}<extra></extra>") %>%
      plt_layout(barmode = "stack",
                 xaxis = list(title = "Year of first registration"),
                 yaxis = list(title = "Number of Trials"),
                 legend = list(orientation = "h", y = -0.2),
                 shapes = list(provisional_shape()), annotations = list(provisional_note()))
  })

  # ── Active Substances tab ─────────────────────────────────────────────────
  active_substance_rows <- reactive({
    req(rv$data)
    filt() %>%
      filter(!is.na(substance_label), nchar(trimws(substance_label)) > 0) %>%
      select(`_id`, register, year = analysis_year, age_group, substance_label) %>%
      separate_rows(substance_label, sep = " / ") %>%
      filter(nchar(trimws(substance_label)) > 0) %>%
      rename(active_substance = substance_label)
  })

  top_active_substances <- reactive({
    n <- max(5L, min(50L, as.integer(input$sub_top_n %||% 20L)))
    active_substance_rows() %>%
      count(active_substance, name = "total", sort = TRUE) %>%
      slice_head(n = n) %>%
      pull(active_substance)
  })

  output$plot_top_substances <- renderPlotly({
    topN <- top_active_substances()
    df <- active_substance_rows() %>%
      filter(active_substance %in% topN) %>%
      count(active_substance, register) %>%
      group_by(active_substance) %>%
      mutate(total = sum(n)) %>%
      ungroup() %>%
      mutate(active_substance = factor(active_substance, levels = rev(topN)))
    validate(need(nrow(df) > 0, "No active substance data for current filters."))
    plot_ly(df, x = ~n, y = ~active_substance, color = ~register,
            colors = register_cols(), type = "bar", orientation = "h",
            hovertemplate = "<b>%{y}</b><br>Register: %{fullData.name}<br>Trials: %{x}<extra></extra>") %>%
      plt_layout(barmode = "stack",
                 xaxis = list(title = "Trials"),
                 yaxis = list(title = ""),
                 legend = list(orientation = "h", y = -0.15, title = list(text = "Register")),
                 margin = list(l = 200))
  })

  output$plot_substance_timeline <- renderPlotly({
    n <- min(8L, length(top_active_substances()))
    top_n <- head(top_active_substances(), n)
    df <- active_substance_rows() %>%
      filter(active_substance %in% top_n, !is.na(year)) %>%
      count(year, active_substance) %>%
      mutate(active_substance = factor(active_substance, levels = top_n))
    validate(need(nrow(df) > 0, "No active substance timeline data for current filters."))
    pal <- colorRampPalette(c(tc()$frost1, tc()$green, tc()$purple, tc()$orange))(length(top_n))
    plot_ly(df, x = ~year, y = ~n, color = ~active_substance,
            colors = setNames(pal, top_n), type = "scatter", mode = "lines+markers",
            hovertemplate = "<b>%{fullData.name}</b><br>Year: %{x}<br>Trials: %{y}<extra></extra>") %>%
      plt_layout(xaxis = list(title = "Year of first registration", dtick = 2, tickformat = "d"),
                 yaxis = list(title = "Trials"),
                 legend = list(orientation = "h", y = -0.25, title = list(text = "Active substance")))
  })

  output$plot_substance_register <- renderPlotly({
    top10 <- head(top_active_substances(), 10L)
    df <- active_substance_rows() %>%
      filter(active_substance %in% top10) %>%
      count(active_substance, register) %>%
      group_by(active_substance) %>%
      mutate(total = sum(n), pct = round(100 * n / total, 1)) %>%
      ungroup() %>%
      mutate(active_substance = factor(active_substance, levels = rev(top10)))
    validate(need(nrow(df) > 0, "No register mix data for current filters."))
    plot_ly(df, x = ~pct, y = ~active_substance, color = ~register,
            colors = register_cols(), type = "bar", orientation = "h",
            customdata = ~paste0(n, " / ", total, " trials"),
            hovertemplate = "<b>%{y}</b><br>Register: %{fullData.name}<br>%{customdata}<br>%{x}%<extra></extra>") %>%
      plt_layout(barmode = "stack",
                 xaxis = list(title = "% of trials", range = c(0, 100)),
                 yaxis = list(title = ""),
                 legend = list(orientation = "h", y = -0.2, title = list(text = "Register")),
                 margin = list(l = 180))
  })

  output$plot_substance_age <- renderPlotly({
    top10 <- head(top_active_substances(), 10L)
    age_pal <- c(
      "Paediatric" = tc()$frost1,
      "Adult" = tc()$orange,
      "Paediatric & Adult" = tc()$green,
      "Unknown" = tc()$bg3
    )
    df <- active_substance_rows() %>%
      filter(active_substance %in% top10) %>%
      mutate(age_group = coalesce(age_group, "Unknown")) %>%
      count(active_substance, age_group) %>%
      group_by(active_substance) %>%
      mutate(total = sum(n), pct = round(100 * n / total, 1)) %>%
      ungroup() %>%
      mutate(active_substance = factor(active_substance, levels = rev(top10)))
    validate(need(nrow(df) > 0, "No age group data for current filters."))
    plot_ly(df, x = ~pct, y = ~active_substance, color = ~age_group,
            colors = age_pal, type = "bar", orientation = "h",
            customdata = ~paste0(n, " / ", total, " trials"),
            hovertemplate = "<b>%{y}</b><br>Age group: %{fullData.name}<br>%{customdata}<br>%{x}%<extra></extra>") %>%
      plt_layout(barmode = "stack",
                 xaxis = list(title = "% of trials", range = c(0, 100)),
                 yaxis = list(title = ""),
                 legend = list(orientation = "h", y = -0.2, title = list(text = "Age group")),
                 margin = list(l = 180))
  })

  output$plot_substance_debut <- renderPlotly({
    topN <- top_active_substances()
    df <- active_substance_rows() %>%
      filter(active_substance %in% topN, !is.na(year)) %>%
      group_by(active_substance) %>%
      summarise(debut = min(year, na.rm = TRUE),
                total = n_distinct(`_id`),
                .groups = "drop") %>%
      arrange(debut, desc(total)) %>%
      mutate(active_substance = factor(active_substance, levels = rev(active_substance)))
    validate(need(nrow(df) > 0, "No debut year data for current filters."))
    plot_ly(df, x = ~debut, y = ~active_substance, type = "scatter", mode = "markers",
            marker = list(color = tc()$frost1, size = 10, opacity = 0.85),
            customdata = ~total,
            hovertemplate = "<b>%{y}</b><br>First year appeared: %{x}<br>Total trials: %{customdata}<extra></extra>") %>%
      plt_layout(xaxis = list(title = "First year appeared", tickformat = "d"),
                 yaxis = list(title = ""),
                 margin = list(l = 180))
  })

  output$plot_substance_condition <- renderPlotly({
    top5 <- head(top_active_substances(), 5L)
    df <- active_substance_rows() %>%
      filter(active_substance %in% top5) %>%
      left_join(filt() %>% select(`_id`, MEDDRA_term), by = "_id") %>%
      filter(!is.na(MEDDRA_term), nzchar(str_trim(MEDDRA_term))) %>%
      count(active_substance, MEDDRA_term, name = "n") %>%
      group_by(active_substance) %>%
      slice_max(n, n = 5, with_ties = FALSE) %>%
      ungroup() %>%
      mutate(MEDDRA_term = str_trunc(MEDDRA_term, 40))
    validate(need(nrow(df) > 0, "No condition data for current filters."))
    pal <- colorRampPalette(c(tc()$frost1, tc()$green, tc()$purple, tc()$orange))(length(top5))
    plot_ly(df, x = ~n, y = ~MEDDRA_term, color = ~active_substance,
            colors = setNames(pal, top5), type = "bar", orientation = "h",
            hovertemplate = "<b>%{y}</b><br>Substance: %{fullData.name}<br>Trials: %{x}<extra></extra>") %>%
      plt_layout(barmode = "group",
                 xaxis = list(title = "Trials"),
                 yaxis = list(title = ""),
                 legend = list(orientation = "h", y = -0.2, title = list(text = "Substance")),
                 margin = list(l = 260))
  })

  output$plot_phase <- renderPlotly({
    df <- filt() %>%
      filter(!is.na(phase) & nzchar(str_trim(phase))) %>%
      separate_rows(phase, sep = " / ") %>%
      mutate(phase = str_trim(phase)) %>%
      filter(nzchar(phase)) %>%
      count(phase, register) %>%
      mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
    if(nrow(df)==0) return(plotly_empty()%>%layout(title=list(text="No data for current filters",font=list(size=14,color="#888")),annotations=list(text="Adjust the sidebar filters to see data here.",showarrow=FALSE,font=list(size=12,color="#aaa"))))
    plot_ly(df, x = ~phase, y = ~n, color = ~register, colors = register_cols(), type = "bar",
            hovertemplate = "%{x}<br>%{y} trials<extra>%{fullData.name}</extra>") %>%
      plt_layout(barmode = "stack",
                 xaxis = list(title = "Trial Phase"),
                 yaxis = list(title = "Number of Trials"),
                 legend = list(orientation = "h", y = -0.2))
  })

  output$plot_phase_status <- renderPlotly({
    df <- filt() %>%
      filter(!is.na(phase) & nzchar(str_trim(phase)), !is.na(status)) %>%
      separate_rows(phase, sep = " / ") %>%
      mutate(phase = str_trim(phase)) %>%
      filter(nzchar(phase)) %>%
      count(phase, status) %>%
      mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
    validate(need(nrow(df) > 0, "No phase data available."))
    pal <- plot_status_cols(df$status)
    plot_ly(df, x = ~phase, y = ~n, color = ~status, colors = pal, type = "bar",
            hovertemplate = "%{x}<br>%{y} trials<extra>%{fullData.name}</extra>") %>%
      plt_layout(barmode = "stack",
                 xaxis = list(title = "Trial Phase"),
                 yaxis = list(title = "Number of Trials"),
                 legend = list(orientation = "h", y = -0.2))
  })

  output$plot_phase_sponsor <- renderPlotly({
    df <- filt() %>%
      filter(!is.na(phase) & nzchar(str_trim(phase)), !is.na(sponsor_type)) %>%
      separate_rows(phase, sep = " / ") %>%
      mutate(phase = str_trim(phase)) %>%
      filter(nzchar(phase)) %>%
      count(phase, sponsor_type) %>%
      mutate(phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
    validate(need(nrow(df) > 0, "No phase / sponsor type data available."))
    t <- tc()
    pal <- c("Academic" = t$frost1, "Industry" = t$orange)
    plot_ly(df, x = ~phase, y = ~n, color = ~sponsor_type, colors = pal, type = "bar",
            customdata = ~sponsor_type,
            hovertemplate = "%{customdata}: %{y} trials<extra></extra>") %>%
      plt_layout(barmode = "stack",
                 xaxis = list(title = "Trial Phase"),
                 yaxis = list(title = "Number of Trials"),
                 legend = list(orientation = "h", y = -0.2))
  })

  # ── Completion rate by authorization cohort ───────────────────────────────
  output$plot_completion_cohort <- renderPlotly({
    df <- filt() %>%
      filter(!is.na(decision_date), !is.na(status)) %>%
      mutate(auth_year = year(decision_date),
             register = coalesce(analysis_register, register)) %>%
      filter(auth_year >= 2004, auth_year < year(Sys.Date())) %>%
      group_by(auth_year, register) %>%
      summarise(n_total = n(),
                n_completed = sum(status == "Completed", na.rm = TRUE),
                .groups = "drop") %>%
      filter(n_total >= 5) %>%
      mutate(pct_completed = round(n_completed / n_total * 100, 1))
    if (nrow(df) == 0) return(plotly_empty() %>% layout(
      title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
      annotations = list(text = "Adjust the sidebar filters to see data here.",
                         showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    plot_ly(df, x = ~auth_year, y = ~pct_completed,
            color = ~register, colors = register_cols(),
            type = "scatter", mode = "lines+markers",
            line = list(width = 2), marker = list(size = 7),
            text = ~paste0(register, " ", auth_year, "<br>",
                           n_completed, "/", n_total, " completed (", pct_completed, "%)"),
            hoverinfo = "text") %>%
      plt_layout(
        xaxis = list(title = "Authorization Year", dtick = 1, tickformat = "d"),
        yaxis = list(title = "% Completed", range = c(0, 105)),
        legend = list(orientation = "h", y = -0.2)) %>%
      config(responsive = TRUE)
  })

  output$plot_completion_sponsor <- renderPlotly({
    df <- filt() %>%
      filter(!is.na(decision_date), !is.na(status), !is.na(sponsor_type)) %>%
      mutate(auth_year = year(decision_date)) %>%
      filter(auth_year >= 2004, auth_year < year(Sys.Date())) %>%
      group_by(auth_year, sponsor_type) %>%
      summarise(n_total = n(),
                n_completed = sum(status == "Completed", na.rm = TRUE),
                .groups = "drop") %>%
      filter(n_total >= 5) %>%
      mutate(pct_completed = round(n_completed / n_total * 100, 1))
    if (nrow(df) == 0) return(plotly_empty() %>% layout(
      title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
      annotations = list(text = "Adjust the sidebar filters to see data here.",
                         showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    t <- tc()
    pal <- c("Academic" = t$frost1, "Industry" = t$orange)
    plot_ly(df, x = ~auth_year, y = ~pct_completed,
            color = ~sponsor_type, colors = pal,
            type = "scatter", mode = "lines+markers",
            line = list(width = 2), marker = list(size = 7),
            text = ~paste0(sponsor_type, " ", auth_year, "<br>",
                           n_completed, "/", n_total, " completed (", pct_completed, "%)"),
            hoverinfo = "text") %>%
      plt_layout(
        xaxis = list(title = "Authorization Year", dtick = 1, tickformat = "d"),
        yaxis = list(title = "% Completed", range = c(0, 105)),
        legend = list(orientation = "h", y = -0.2)) %>%
      config(responsive = TRUE)
  })

  output$plot_completion_phase <- renderPlotly({
    df <- filt() %>%
      filter(!is.na(status), !is.na(phase), nzchar(str_trim(phase))) %>%
      separate_rows(phase, sep = " / ") %>%
      mutate(phase = str_trim(phase)) %>%
      filter(phase %in% c("Phase I","Phase II","Phase III","Phase IV")) %>%
      group_by(phase) %>%
      summarise(n_total = n(),
                n_completed = sum(status == "Completed", na.rm = TRUE),
                .groups = "drop") %>%
      mutate(pct_completed = round(n_completed / n_total * 100, 1),
             phase = factor(phase, levels = c("Phase I","Phase II","Phase III","Phase IV")))
    if (nrow(df) == 0) return(plotly_empty() %>% layout(
      title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
      annotations = list(text = "Adjust the sidebar filters to see data here.",
                         showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    t <- tc()
    pal <- colorRampPalette(c(t$frost1, t$frost3, t$orange, t$yellow))(nrow(df))
    plot_ly(df, x = ~phase, y = ~pct_completed,
            type = "bar",
            marker = list(color = pal),
            customdata = ~paste0(n_completed, " / ", n_total, " completed"),
            hovertemplate = "%{x}<br>%{customdata}<br>%{y:.1f}%<extra></extra>") %>%
      plt_layout(
        xaxis = list(title = "Trial Phase"),
        yaxis = list(title = "% Completed", range = c(0, 105)))
  })

  output$plot_trial_duration <- renderPlotly({
    df <- filt() %>%
      filter(status == "Completed",
             !is.na(trial_duration_days), is.finite(trial_duration_days),
             trial_duration_days >= 0, trial_duration_days < 3650) %>%
      mutate(
        duration_months = trial_duration_days / 30.4375,
        register = coalesce(analysis_register, register)
      )
    if (nrow(df) == 0) return(plotly_empty() %>% layout(
      title = list(text = "No duration data for current filters", font = list(size = 14, color = "#888")),
      annotations = list(text = "Completed trials need both start and end-date information.",
                         showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    df <- bind_rows(df, mutate(df, register = "All")) %>%
      mutate(register = factor(register, levels = c("EUCTR", "CTIS", "All")))
    t <- tc()
    pal <- c(register_cols(), All = t$purple)
    plot_ly(df, x = ~register, y = ~duration_months,
            color = ~register, colors = pal,
            type = "box", boxpoints = "outliers",
            customdata = ~paste0(CT_number, "<br>", status_raw),
            hovertemplate = "%{customdata}<br>%{y:.1f} months<extra>%{x}</extra>") %>%
      plt_layout(
        xaxis = list(title = "Register"),
        yaxis = list(title = "Trial duration (months)"),
        showlegend = FALSE) %>%
      config(responsive = TRUE)
  })

  output$plot_participants_hist <- renderPlotly({
    bin_width <- 0.1
    df <- filt() %>%
      filter(!is.na(participants_planned), is.finite(participants_planned), participants_planned > 0) %>%
      mutate(
        participants_log10 = log10(participants_planned),
        register = coalesce(analysis_register, register),
        bin_start = floor(participants_log10 / bin_width) * bin_width,
        bin_end = bin_start + bin_width,
        bin_mid = bin_start + bin_width / 2
      ) %>%
      count(register, bin_start, bin_end, bin_mid, name = "n") %>%
      mutate(
        bin_low = pmax(1, floor(10^bin_start)),
        bin_high = ceiling(10^bin_end),
        bin_label = paste0(
          format(bin_low, big.mark = ",", scientific = FALSE),
          "-",
          format(bin_high, big.mark = ",", scientific = FALSE),
          " participants"
        )
      )
    if (nrow(df) == 0) return(plotly_empty() %>% layout(
      title = list(text = "No participant count data for current filters",
                   font = list(size = 14, color = "#888")),
      annotations = list(text = "Participant counts are available only where the source registry reports them.",
                         showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
    tick_vals <- c(10, 100, 1000, 10000, 100000)
    plot_ly(df, x = ~bin_mid, y = ~n,
            color = ~register, colors = register_cols(),
            type = "bar", width = bin_width,
            customdata = ~bin_label,
            hovertemplate = "%{customdata}<br>Trials: %{y}<extra>%{fullData.name}</extra>") %>%
      plt_layout(
        barmode = "stack",
        bargap = 0.05,
        margin = list(l = 70, r = 20, t = 10, b = 80),
        xaxis = list(
          title = "Participants per trial",
          tickmode = "array",
          tickvals = log10(tick_vals),
          ticktext = format(tick_vals, big.mark = ",", scientific = FALSE)
        ),
        yaxis = list(title = "Number of Trials"),
        legend = list(orientation = "h", y = -0.18)) %>%
      config(responsive = TRUE)
  })

  output$plot_timeline_q <- renderPlotly({
    df<-filt()%>%filter(!is.na(start_date))%>%mutate(quarter=floor_date(start_date,"quarter"))%>%
      count(quarter,register)
    validate(need(nrow(df)>0,"No data."))
    plot_ly(df,x=~quarter,y=~n,color=~register,colors=register_cols(),type="bar")%>%
      plt_layout(barmode="stack",legend=list(orientation="h",y=-0.2))
  })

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
             days_to_decision >= 0, days_to_decision < 3650,
             !is.na(sponsor_type)) %>%
      mutate(log_days = log10(pmax(days_to_decision, 1)))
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
        sponsor_type = {
          tbl <- sort(table(coalesce(sponsor_type, "Unknown")), decreasing = TRUE)
          names(tbl)[1]
        },
        .groups = "drop"
      ) %>%
      arrange(desc(n)) %>%
      slice_head(n = input$top_n_sponsor) %>%
      mutate(sponsor_label = factor(sponsor_label, levels = rev(sponsor_label)))
    pal <- c(Academic = t$frost1, Industry = t$orange, Unknown = t$fg)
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
      filter(!is.na(sponsor_type)) %>%
      count(Member_state, sponsor_type) %>%
      group_by(Member_state) %>%
      mutate(pct = round(n / sum(n) * 100, 1)) %>%
      ungroup()
    validate(need(nrow(df) > 0, "No sponsor type data for selected countries."))
    y_col <- if (use_pct) ~pct else ~n
    y_lbl <- if (use_pct) "% of Trials" else "Trials"
    txt   <- if (use_pct) ~paste0(pct, "%") else ~as.character(n)
    t <- tc()
    stype_pal <- c("Academic" = t$frost1, "Industry" = t$orange)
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

  output$plot_sponsor_top <- renderPlotly({
    df<-filt()%>%filter(!is.na(sponsor_type))%>%count(sponsor_type,register)
    validate(need(nrow(df)>0,"No sponsor type data available."))
    all_rows<-df%>%group_by(sponsor_type)%>%summarise(n=sum(n),.groups="drop")%>%mutate(register="All")
    df<-bind_rows(df,all_rows)%>%mutate(register=factor(register,levels=c("CTIS","EUCTR","All")))
    t<-tc()
    pal<-c("Academic"=t$frost1,"Industry"=t$orange)
    plot_ly(df,x=~register,y=~n,color=~sponsor_type,colors=pal,type="bar",
            hovertemplate="%{x}<br>%{y} trials<extra>%{fullData.name}</extra>")%>%
      plt_layout(barmode="group",xaxis=list(title=""),yaxis=list(title="Number of Trials"))
  })

  output$plot_sponsor <- renderPlotly({
    df<-filt()%>%filter(!is.na(sponsor_type))%>%count(sponsor_type,register)
    validate(need(nrow(df)>0,"No sponsor type data available."))
    all_rows<-df%>%group_by(sponsor_type)%>%summarise(n=sum(n),.groups="drop")%>%mutate(register="All")
    df<-bind_rows(df,all_rows)%>%mutate(register=factor(register,levels=c("CTIS","EUCTR","All")))
    t<-tc()
    pal<-c("Academic"=t$frost1,"Industry"=t$orange)
    plot_ly(df,x=~register,y=~n,color=~sponsor_type,colors=pal,type="bar",
            hovertemplate="%{x}<br>%{y} trials<extra>%{fullData.name}</extra>")%>%
      plt_layout(barmode="group",xaxis=list(title=""),yaxis=list(title="Number of Trials"))
  })

  output$meddra_soc_table <- DT::renderDataTable({
    df <- data.frame(
      Code = names(ctis_soc_lookup),
      `System Organ Class` = unname(ctis_soc_lookup),
      check.names = FALSE, stringsAsFactors = FALSE)
    datatable(df, rownames = FALSE, class = "compact stripe hover",
              options = list(pageLength = 30, dom = "ftp", scrollX = TRUE))
  })

  # ── Map tab ───────────────────────────────────────────────────────────────

  eu_map_trials <- reactive({
    df <- filt()
    df %>%
      filter(!is.na(Member_state)) %>%
      separate_rows(Member_state, sep = " / ") %>%
      mutate(Member_state = str_trim(Member_state)) %>%
      filter(Member_state != "")
  })

  eu_country_counts <- reactive({
    # Each trial counts 1000 / population(country, its registration year), so
    # a multi-year rate scales every year by that year's population (flaw 14).
    per_trial <- eu_map_trials() %>%
      distinct(Member_state, `_id`, .keep_all = TRUE) %>%
      select(Member_state, `_id`, analysis_year)
    pm <- function(col) {
      p <- population_lookup(per_trial$Member_state, per_trial$analysis_year, col,
                             POP_BY_YEAR, EU_CHILD_POP)
      ifelse(!is.na(p) & p > 0, 1000 / p, NA_real_)
    }
    per_trial %>%
      mutate(w_child = pm("child_pop"), w_adult = pm("adult_pop"), w_total = pm("total_pop")) %>%
      group_by(Member_state) %>%
      summarise(
        n_trials = n_distinct(`_id`),
        trials_per_million_children = if (all(is.na(w_child))) NA_real_ else round(sum(w_child, na.rm = TRUE), 1),
        trials_per_million_adults   = if (all(is.na(w_adult))) NA_real_ else round(sum(w_adult, na.rm = TRUE), 1),
        trials_per_million_total    = if (all(is.na(w_total))) NA_real_ else round(sum(w_total, na.rm = TRUE), 1),
        .groups = "drop") %>%
      left_join(COUNTRY_COORDS, by = c("Member_state" = "country")) %>%
      filter(!is.na(lat))
  })

  map_metric_choices <- reactive({
    age_group <- if (is.null(input$age_group_filter)) "< 18 years" else input$age_group_filter
    normalised_choice <- if (age_group == "≥ 18 years") {
      c("Per million adults (18+)" = "trials_per_million_adults")
    } else if (age_group == "All") {
      c("Per million total population" = "trials_per_million_total")
    } else {
      c("Per million children (0-17)" = "trials_per_million_children")
    }
    c("Total trials" = "n_trials", normalised_choice)
  })

  output$map_metric_ui <- renderUI({
    choices <- map_metric_choices()
    selected <- if (!is.null(input$map_metric) && input$map_metric %in% unname(choices)) {
      input$map_metric
    } else {
      "n_trials"
    }
    tagList(
      radioButtons("map_metric", NULL, choices = choices, selected = selected, inline = TRUE),
      tags$p(style = "font-size:10px;opacity:0.65;margin-top:-4px;",
             "Per-million rates divide each trial by its country's population in the trial's registration year (Eurostat, EU/EEA); other countries use a single recent estimate."))
  })

  output$eu_map <- renderLeaflet({
    cc     <- eu_country_counts()
    t      <- tc()
    metric <- if (is.null(input$map_metric)) "n_trials" else input$map_metric
    if (!metric %in% c("n_trials", "trials_per_million_children", "trials_per_million_adults", "trials_per_million_total"))
      metric <- "n_trials"

    metric_label <- switch(metric,
      trials_per_million_children = "per million children (0-17)",
      trials_per_million_adults   = "per million adults (18+)",
      trials_per_million_total    = "per million total population",
      "trial(s)"
    )
    legend_title <- switch(metric,
      trials_per_million_children = "Trials / M children",
      trials_per_million_adults   = "Trials / M adults",
      trials_per_million_total    = "Trials / M population",
      "Trials"
    )

    cc_ok <- cc %>% filter(!is.na(.data[[metric]]))
    cc_na <- cc %>% filter( is.na(.data[[metric]]))

    cc_ok$display_val <- cc_ok[[metric]]
    cc_ok$popup_html  <- if (metric == "n_trials") {
      paste0("<b>", cc_ok$Member_state, "</b><br/>", cc_ok$n_trials, " trial(s)")
    } else {
      paste0("<b>", cc_ok$Member_state, "</b><br/>",
             cc_ok$display_val, " ", metric_label, "<br/>",
             "(", cc_ok$n_trials, " trial(s))")
    }

    pal <- colorNumeric(
      c(t$green, t$yellow, t$orange, t$red),
      domain   = cc_ok$display_val,
      na.color = "grey"
    )

    m <- leaflet(options = leafletOptions(minZoom = 2)) %>%
      addProviderTiles("Esri.WorldTopoMap") %>%
      setView(lng = 15, lat = 52, zoom = 4)

    if (nrow(cc_ok) > 0) {
      m <- m %>%
        addCircleMarkers(
          data        = cc_ok,
          lat = ~lat, lng = ~lng,
          radius      = ~pmin(8 + log1p(display_val) * 4, 35),
          color = "white", weight = 1,
          fillColor   = ~pal(display_val),
          fillOpacity = 0.85,
          label       = ~as.character(display_val),
          labelOptions = labelOptions(
            noHide = TRUE, textOnly = TRUE, direction = "center",
            style  = list("font-weight" = "bold", "color" = "white", "font-size" = "11px")),
          popup = ~popup_html
        ) %>%
        addLegend(
          position = "bottomright", pal = pal, values = cc_ok$display_val,
          title = legend_title, opacity = 0.85
        )
    }

    if (metric != "n_trials" && nrow(cc_na) > 0) {
      cc_na$display_val <- cc_na$n_trials
      cc_na$popup_html  <- paste0("<b>", cc_na$Member_state, "</b><br/>",
                                  cc_na$n_trials, " trial(s)<br/>",
                                  "<i>Population data unavailable</i>")
      m <- m %>%
        addCircleMarkers(
          data        = cc_na,
          lat = ~lat, lng = ~lng,
          radius      = ~pmin(8 + log1p(display_val) * 4, 35),
          color = "white", weight = 1,
          fillColor   = "grey", fillOpacity = 0.65,
          label       = ~as.character(display_val),
          labelOptions = labelOptions(
            noHide = TRUE, textOnly = TRUE, direction = "center",
            style  = list("font-weight" = "bold", "color" = "white", "font-size" = "11px")),
          popup = ~popup_html
        )
    }

    m
  })

  output$map_table_ui <- renderUI({
    zoom <- input$eu_map_zoom
    if (!is.null(zoom) && zoom >= 5) {
      fluidRow(
        box(title = "Filtered Trials in Current Map View", status = "info",
            solidHeader = TRUE, width = 12,
            withSpinner(DT::dataTableOutput("map_trials_table"), type = 6))
      )
    }
  })

  # ── Chart Builder tab ────────────────────────────────────────────────────────

  EXPLORE_MULTI_COLS <- c("MEDDRA_organ_class", "MEDDRA_term", "Member_state", "substance_label")
  EXPLORE_TOP_N_X_COLS <- c("substance_label")
  EXPLORE_LABELS <- c("None" = "None", CHART_DIMENSION_LABELS, OPTIONAL_CHART_DIMENSIONS)

  prepare_explore_base <- function(df) {
    if (!"analysis_register" %in% names(df)) df$analysis_register <- df$register
    if (!"has_results" %in% names(df)) df$has_results <- NA
    if (!"n_countries" %in% names(df)) df$n_countries <- NA_real_
    if (!"participants_planned" %in% names(df)) df$participants_planned <- NA_real_
    if (!"trial_duration_days" %in% names(df)) df$trial_duration_days <- NA_real_
    if (!"decision_date_spread_days" %in% names(df)) df$decision_date_spread_days <- NA_real_

    df %>%
      mutate(
        analysis_register = coalesce(analysis_register, register),
        has_results_label = case_when(
          has_results == TRUE ~ "Results reported",
          has_results == FALSE ~ "No results reported",
          TRUE ~ "Unknown"
        ),
        n_countries_bin = case_when(
          is.na(n_countries) ~ NA_character_,
          n_countries <= 1 ~ "1",
          n_countries == 2 ~ "2",
          n_countries >= 3 & n_countries <= 5 ~ "3-5",
          n_countries >= 6 & n_countries <= 9 ~ "6-9",
          n_countries >= 10 ~ "10+",
          TRUE ~ NA_character_
        ),
        n_countries_bin = factor(n_countries_bin, levels = c("1", "2", "3-5", "6-9", "10+")),
        participants_n_bin = case_when(
          is.na(participants_planned) | !is.finite(participants_planned) | participants_planned <= 0 ~ NA_character_,
          participants_planned < 10 ~ "1-9",
          participants_planned < 100 ~ "10-99",
          participants_planned < 1000 ~ "100-999",
          participants_planned < 10000 ~ "1,000-9,999",
          TRUE ~ "10,000+"
        ),
        participants_n_bin = factor(participants_n_bin,
          levels = c("1-9", "10-99", "100-999", "1,000-9,999", "10,000+")),
        trial_duration_days_bin = case_when(
          is.na(trial_duration_days) | !is.finite(trial_duration_days) ~ NA_character_,
          trial_duration_days < 183 ~ "<6 months",
          trial_duration_days < 365 ~ "6-12 months",
          trial_duration_days < 730 ~ "1-2 years",
          trial_duration_days < 1095 ~ "2-3 years",
          TRUE ~ "3+ years"
        ),
        trial_duration_days_bin = factor(trial_duration_days_bin,
          levels = c("<6 months", "6-12 months", "1-2 years", "2-3 years", "3+ years")),
        decision_date_spread_days_bin = case_when(
          is.na(decision_date_spread_days) | !is.finite(decision_date_spread_days) ~ NA_character_,
          decision_date_spread_days == 0 ~ "0 days",
          decision_date_spread_days <= 7 ~ "1-7 days",
          decision_date_spread_days <= 30 ~ "8-30 days",
          decision_date_spread_days <= 90 ~ "31-90 days",
          TRUE ~ ">90 days"
        ),
        decision_date_spread_days_bin = factor(decision_date_spread_days_bin,
          levels = c("0 days", "1-7 days", "8-30 days", "31-90 days", ">90 days"))
      )
  }

  # Aggregated x_var × group counts (for bar / line charts)
  explore_data <- reactive({
    req(rv$data)
    x_var <- input$explore_x
    grp   <- input$explore_group
    req(x_var)

    # Handle multi-value columns for both x and group axes
    df <- prepare_explore_base(filt())
    req(x_var %in% names(df))
    if (grp != "None") req(grp %in% names(df))

    if (x_var %in% EXPLORE_MULTI_COLS) {
      df <- df %>%
        filter(!is.na(.data[[x_var]]), nzchar(as.character(.data[[x_var]]))) %>%
        separate_rows(all_of(x_var), sep = " / ") %>%
        mutate(across(all_of(x_var), str_trim)) %>%
        filter(nzchar(.data[[x_var]]))
    } else {
      df <- df %>% filter(!is.na(.data[[x_var]]), nzchar(as.character(.data[[x_var]])))
    }

    if (x_var %in% EXPLORE_TOP_N_X_COLS) {
      top_x_n <- max(3L, min(20L, as.integer(input$explore_top_n %||% 8L)))
      top_x <- df %>%
        count(.data[[x_var]], name = "n_total") %>%
        arrange(desc(n_total)) %>%
        head(top_x_n) %>%
        pull(.data[[x_var]])
      df <- df %>% filter(.data[[x_var]] %in% top_x)
    }

    if (grp == "None") {
      d <- df %>% count(x_val = .data[[x_var]], name = "n")
      return(list(data = d, x_var = x_var, grp = "None"))
    }

    if (grp %in% EXPLORE_MULTI_COLS) {
      df <- df %>%
        filter(!is.na(.data[[grp]]), nzchar(as.character(.data[[grp]]))) %>%
        separate_rows(all_of(grp), sep = " / ") %>%
        mutate(across(all_of(grp), str_trim)) %>%
        filter(nzchar(.data[[grp]]))
    } else {
      df <- df %>% filter(!is.na(.data[[grp]]), nzchar(as.character(.data[[grp]])))
    }

    top_groups <- df %>%
      count(.data[[grp]], name = "n_total") %>%
      arrange(desc(n_total)) %>%
      head(max(3L, min(20L, as.integer(input$explore_top_n %||% 8L)))) %>%
      pull(.data[[grp]])

    d <- df %>%
      filter(.data[[grp]] %in% top_groups) %>%
      count(x_val = .data[[x_var]], grp_val = .data[[grp]], name = "n")

    list(data = d, x_var = x_var, grp = grp)
  })

  output$explore_note <- renderUI({
    x_var <- input$explore_x
    grp   <- input$explore_group
    notes <- character(0)
    if (isTruthy(x_var) && x_var %in% EXPLORE_MULTI_COLS)
      notes <- c(notes, paste0(unname(EXPLORE_LABELS[x_var]), " (X axis): trials can match multiple categories; counts may exceed total trials."))
    if (isTruthy(grp) && grp %in% EXPLORE_MULTI_COLS && grp != x_var)
      notes <- c(notes, paste0(unname(EXPLORE_LABELS[grp]), " (group): trials can match multiple categories; counts may exceed total trials."))
    if (isTruthy(x_var) && x_var %in% EXPLORE_TOP_N_X_COLS)
      notes <- c(notes, paste0(unname(EXPLORE_LABELS[x_var]), " (X axis): only the top selected categories are shown."))
    if (length(notes) == 0) return(NULL)
    div(style="font-size:11px;opacity:0.7;margin-bottom:8px;",
        lapply(notes, function(n) p(style="margin:2px 0;", icon("info-circle"), " ", n)))
  })

  output$explore_per_million_ui <- renderUI({
    x_var <- input$explore_x
    grp   <- input$explore_group
    if (!isTruthy(x_var)) return(NULL)
    if (x_var == "Member_state" || (isTruthy(grp) && grp == "Member_state")) {
      pop <- explore_population_metric()
      div(style="margin-bottom:8px;",
        checkboxInput("explore_per_million",
          pop$checkbox_label,
          value = FALSE))
    }
  })

  explore_population_metric <- reactive({
    age_group <- if (is.null(input$age_group_filter)) "< 18 years" else input$age_group_filter
    if (age_group == "≥ 18 years") {
      list(
        pop_col = "adult_pop",
        checkbox_label = "Normalise by adult population (per million adults 18+)",
        y_label = "Trials per million adults (18+)",
        table_label = "Trials / M adults"
      )
    } else if (age_group == "All") {
      list(
        pop_col = "total_pop",
        checkbox_label = "Normalise by total population (per million people)",
        y_label = "Trials per million total population",
        table_label = "Trials / M population"
      )
    } else {
      list(
        pop_col = "child_pop",
        checkbox_label = "Normalise by child population (per million children 0-17)",
        y_label = "Trials per million children (0-17)",
        table_label = "Trials / M children"
      )
    }
  })

  # Per-million for an aggregated count (flaw 14). When the other axis is the
  # year, each cell uses that year's population. Otherwise each country uses
  # the population that reproduces "sum over its filtered trials of 1000 /
  # population(country, trial year)" — see effective_population().
  normalise_explore_country <- function(d, key_col, pop_col, year_col = NULL) {
    if (!is.null(year_col) && year_col %in% names(d)) {
      pop <- population_lookup(d[[key_col]], d[[year_col]], pop_col, POP_BY_YEAR, EU_CHILD_POP)
    } else {
      base <- filt() %>%
        filter(!is.na(Member_state)) %>%
        separate_rows(Member_state, sep = " / ") %>%
        mutate(Member_state = str_trim(Member_state)) %>%
        distinct(Member_state, `_id`, .keep_all = TRUE)
      eff <- effective_population(base$Member_state, base$analysis_year, pop_col,
                                  POP_BY_YEAR, EU_CHILD_POP)
      pop <- eff$pop[match(d[[key_col]], eff$country)]
    }
    d %>% mutate(n = ifelse(!is.na(pop) & pop > 0, round(n / (pop / 1000), 1), NA_real_))
  }

  output$plot_explore <- renderPlotly({
    t          <- tc()
    chart_type <- input$explore_chart_type
    ed         <- explore_data()
    d          <- ed$data
    x_var      <- ed$x_var
    grp        <- ed$grp
    validate(need(nrow(d) > 0, "No data available for this selection."))

    x_lbl  <- unname(EXPLORE_LABELS[x_var])
    x_tick  <- if (x_var == "analysis_year") list(dtick = 1, tickformat = "d") else list()
    y_lbl  <- if (chart_type == "bar_pct") "Percentage of Trials (%)" else "Number of Trials"

    if (isTRUE(input$explore_per_million) && chart_type != "bar_pct") {
      pop <- explore_population_metric()
      if (grp == "Member_state") {
        d <- normalise_explore_country(d, "grp_val", pop$pop_col,
                                       year_col = if (x_var == "analysis_year") "x_val" else NULL)
        y_lbl <- pop$y_label
      } else if (x_var == "Member_state") {
        d <- normalise_explore_country(d, "x_val", pop$pop_col)
        y_lbl <- pop$y_label
      }
    }

    if (grp == "None") {
      p <- if (chart_type == "line") {
        plot_ly(d, x = ~x_val, y = ~n, type = "scatter", mode = "lines+markers",
                line   = list(color = t$frost1, width = 2),
                marker = list(color = t$frost1, size = 7),
                hovertemplate = "%{x}<br>%{y} trials<extra></extra>")
      } else {
        plot_ly(d, x = ~x_val, y = ~n, type = "bar",
                marker = list(color = t$frost1),
                hovertemplate = "%{x}<br>%{y} trials<extra></extra>")
      }
      return(p %>% plt_layout(
        xaxis = c(list(title = x_lbl), x_tick),
        yaxis = list(title = y_lbl, rangemode = "tozero")))
    }

    groups <- sort(unique(d$grp_val))
    pal    <- setNames(
      colorRampPalette(c(t$frost1, t$frost3, t$orange, t$green, t$purple, t$red, t$yellow))(length(groups)),
      groups)

    if (chart_type == "line") {
      p <- plot_ly()
      for (g in groups) {
        sub <- d %>% filter(grp_val == g)
        p   <- p %>% add_lines(
          data = sub, x = ~x_val, y = ~n, name = g,
          line = list(color = pal[[g]], width = 2),
          hovertemplate = paste0(g, " | %{x}<br>%{y} trials<extra></extra>"))
      }
    } else {
      barmode <- if (chart_type == "bar_grouped") "group" else "stack"
      barnorm  <- if (chart_type == "bar_pct")    "percent" else ""
      p <- plot_ly(d, x = ~x_val, y = ~n, color = ~grp_val,
                   colors = pal, type = "bar",
                   hovertemplate = "%{fullData.name} | %{x}<br>%{y:.1f}<extra></extra>") %>%
        layout(barmode = barmode, barnorm = barnorm)
    }

    p %>% plt_layout(
      xaxis  = c(list(title = x_lbl), x_tick),
      yaxis  = list(title = y_lbl, rangemode = "tozero"),
      legend = list(orientation = "h", y = -0.25))
  })

  output$table_explore <- DT::renderDataTable({
    ed    <- explore_data()
    d     <- ed$data
    x_var <- ed$x_var
    grp   <- ed$grp
    validate(need(nrow(d) > 0, "No data available."))

    x_lbl     <- unname(EXPLORE_LABELS[x_var])
    count_lbl <- "Trial Count"

    if (isTRUE(input$explore_per_million)) {
      pop <- explore_population_metric()
      if (grp == "Member_state") {
        d <- normalise_explore_country(d, "grp_val", pop$pop_col,
                                       year_col = if (x_var == "analysis_year") "x_val" else NULL)
        count_lbl <- pop$table_label
      } else if (x_var == "Member_state") {
        d <- normalise_explore_country(d, "x_val", pop$pop_col)
        count_lbl <- pop$table_label
      }
    }

    grand_total <- sum(d$n, na.rm = TRUE)

    if (grp == "None") {
      d %>% arrange(x_val) %>%
        mutate(`% of Total`   = round(n / grand_total * 100, 1),
               `Cumulative %` = round(cumsum(replace(n, is.na(n), 0)) / grand_total * 100, 1)) %>%
        rename(!!x_lbl := x_val, !!count_lbl := n) %>%
        datatable(rownames = FALSE, class = "compact stripe hover",
                  options = list(pageLength = 20, dom = "ftp", scrollX = TRUE))
    } else {
      grp_label <- unname(EXPLORE_LABELS[grp])
      d %>%
        arrange(x_val, grp_val) %>%
        mutate(`% of Total` = round(n / grand_total * 100, 1)) %>%
        rename(!!x_lbl := x_val, !!grp_label := grp_val, !!count_lbl := n) %>%
        datatable(rownames = FALSE, class = "compact stripe hover",
                  options = list(pageLength = 20, dom = "ftp", scrollX = TRUE))
    }
  })

  output$stats_explore <- DT::renderDataTable({
    ed    <- explore_data()
    d     <- ed$data
    grp   <- ed$grp
    validate(need(nrow(d) > 0, "No data available."))

    if (grp == "None") {
      stats <- data.frame(
        Statistic = c("Total", "Mean", "Median", "SD", "Min", "Max"),
        Value     = c(
          sum(d$n),
          round(mean(d$n), 1),
          round(median(d$n), 1),
          round(sd(d$n), 1),
          min(d$n),
          max(d$n)
        ), stringsAsFactors = FALSE)
    } else {
      grand_total <- sum(d$n)
      stats <- d %>%
        group_by(grp_val) %>%
        summarise(
          Total    = sum(n),
          `% Total` = round(sum(n) / grand_total * 100, 1),
          Mean     = round(mean(n), 1),
          Median   = round(median(n), 1),
          SD       = round(sd(n), 1),
          Min      = min(n),
          Max      = max(n),
          .groups  = "drop") %>%
        arrange(desc(Total))
      grp_label <- unname(EXPLORE_LABELS[grp])
      stats <- stats %>% rename(!!grp_label := grp_val)
    }

    datatable(stats, rownames = FALSE, class = "compact stripe hover",
              options = list(pageLength = 20, dom = "t", scrollX = TRUE))
  })

  # ── Compliance tab ────────────────────────────────────────────────────────
  compliance_base <- reactive({
    req(rv$data)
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
    # The two cards split it commercial vs non-commercial; the old comparison
    # against "Academic"/"Industry" matched nothing and always showed 0.
    # Denominators are completed trials of that kind, not all filtered trials.
    known  <- !is.na(df$sponsor_type) & !df$sponsor_type %in% c("", "unknown")
    d_acad <- if (has_res) df[known & df$sponsor_type != "industry", , drop = FALSE] else NULL
    d_ind  <- if (has_res) df[known & df$sponsor_type == "industry", , drop = FALSE] else NULL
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
      filter(!is.na(sponsor_type)) %>%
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
    req(rv$data)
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
    req(rv$data)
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
          TRUE ~ CT_number)) %>%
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
    req(rv$data)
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
          TRUE ~ CT_number)) %>%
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


  output$map_trials_table <- DT::renderDataTable({
    req(input$eu_map_bounds, input$eu_map_zoom)
    req(input$eu_map_zoom >= 5)
    bounds <- input$eu_map_bounds
    visible_ids <- eu_map_trials() %>%
      left_join(COUNTRY_COORDS, by = c("Member_state" = "country")) %>%
      filter(!is.na(lat),
             lat >= bounds$south & lat <= bounds$north,
             lng >= bounds$west & lng <= bounds$east) %>%
      pull(`_id`) %>% unique()
    validate(need(length(visible_ids) > 0, "No filtered trials in the current map view."))
    metric <- if (is.null(input$map_metric)) "n_trials" else input$map_metric
    if (!metric %in% c("n_trials", "trials_per_million_children", "trials_per_million_adults", "trials_per_million_total"))
      metric <- "n_trials"
    metric_col <- switch(metric,
      trials_per_million_children = "Per M children",
      trials_per_million_adults   = "Per M adults",
      trials_per_million_total    = "Per M population",
      "Map metric"
    )
    cc_lookup <- eu_country_counts() %>%
      mutate(map_metric_value = .data[[metric]]) %>%
      select(Member_state, n_trials, map_metric_value)
    filt() %>%
      filter(`_id` %in% visible_ids) %>%
      arrange(desc(first_registration_date)) %>%
      mutate(
        `CT Number` = case_when(
          register == "EUCTR" ~ paste0(
            '<a href="https://www.clinicaltrialsregister.eu/ctr-search/trial/',
            CT_number, "/", str_extract(`_id`, "[A-Z]{2,3}$"),
            '" target="_blank">', CT_number, "</a>"),
          register == "CTIS"  ~ { ct1 <- str_trim(str_split_fixed(CT_number, " / ", 2)[, 1]);
                                  paste0('<a href="https://euclinicaltrials.eu/ctis-public/view/',
                                         ct1, '" target="_blank">', ct1, '</a>') },
          TRUE ~ CT_number),
        primary_country = str_trim(str_split_fixed(Member_state, " / ", 2)[, 1])
      ) %>%
      left_join(cc_lookup, by = c("primary_country" = "Member_state")) %>%
      select(`CT Number`, register, Full_title, Member_state,
             n_trials, map_metric_value,
             MEDDRA_term, status_raw, first_registration_date) %>%
      rename(Register = register, Title = Full_title, Country = Member_state,
             `N (country)` = n_trials, `:=`(!!metric_col, map_metric_value),
             Condition = MEDDRA_term, Status = status_raw, `First Registered` = first_registration_date) %>%
      datatable(rownames = FALSE, class = "compact stripe hover", escape = FALSE,
                options = list(pageLength = 15, scrollX = TRUE, dom = "lBfrtip",
                               order = list(list(8, "desc")),
                               columnDefs = list(list(width = "350px", targets = 2))))
  })

  # ── Lazy tab rendering ───────────────────────────────────────────────────────
  # By default Shiny renders every output on startup regardless of visibility.
  # Setting suspendWhenHidden = TRUE defers rendering until the tab is first
  # opened, so the Overview tab loads immediately and other tabs render on demand.
  #
  # Overview tab outputs (status KPI cards, recent_trials_table,
  # plot_yearly, plot_register, plot_sponsor_top) and global sidebar outputs
  # are intentionally excluded — they render eagerly.
  local({
    lazy <- c(
      # Chart Builder
      "explore_note", "plot_explore", "table_explore", "stats_explore",
      # Map
      "eu_map", "map_table_ui", "map_trials_table",
      # Data Explorer
      "trials_table",
	      # Basic Analytics
	      "plot_organ", "plot_term", "plot_country", "plot_country_cooccur",
	      "table_pip_compound_complexity", "pip_compound_decision_picker",
	      "table_pip_compound_decisions", "plot_pip", "plot_pip_year",
	      "plot_top_substances", "plot_substance_timeline", "plot_substance_debut",
      "plot_migration_signal", "plot_migration_timeline",
	      "plot_timeline_q", "plot_decision_time", "plot_decision_time_sponsor",
      "plot_ctis_date_spread",
      "plot_top_sponsors_ui", "plot_top_sponsors",
      "sponsor_portfolio_ui", "plot_sponsor_swimlane", "plot_sponsor_bubble_area",
      # Phase Analytics
      "plot_phase", "plot_phase_status", "plot_phase_sponsor",
      "plot_completion_cohort",
      "plot_completion_phase",
      # General Statistics
      "plot_general_trials_year", "plot_completion_sponsor",
      "plot_participants_hist", "plot_trial_duration",
      # Sponsor Comparison
      "sponsor_compare_tab_ui",
      "plot_compare_phase", "plot_compare_status", "plot_compare_organ",
      "plot_compare_country", "plot_compare_pip", "plot_compare_participants",
      "plot_compare_duration", "plot_compare_orphan", "plot_compare_scope",
      "plot_compare_year", "plot_compare_results",
      # Country Comparison
      "country_compare_tab_ui",
      "plot_cc_phase", "plot_cc_status", "plot_cc_sponsor_type",
      "plot_cc_pip", "plot_cc_organ", "plot_cc_participants", "plot_cc_duration",
      "plot_cc_orphan", "plot_cc_scope",
      "plot_cc_year", "plot_cc_results",
      # Result Reporting
      "kpi_strip_compliance",
      "plot_results_compliance_overview", "plot_results_by_sponsor",
      "table_ctis_results_audit", "table_results_posted", "table_overdue",
      # About
      "meddra_soc_table", "plot_sponsor"
    )
    for (nm in lazy) outputOptions(output, nm, suspendWhenHidden = TRUE)
  })

}

shinyApp(ui, server)
