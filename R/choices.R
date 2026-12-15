# Filter choices and value matching: splitting multi-value columns into
# choices, literal whole-value matching for the sidebar filters, one row per
# sponsor for by-sponsor counts, the hidden search aliases, and the Chart
# Builder dimensions. The data and the alias lookups are arguments: these
# functions live in globalenv and cannot see what app.R assigns
# (R/load_all.R). No Shiny.

extract_choices <- function(x, sep = " / ") {
  v <- unlist(str_split(x[!is.na(x)], fixed(sep)))
  v <- str_trim(v); sort(unique(v[v != "" & !is.na(v)]))
}

# TRUE where one of the `sep`-separated values of x is exactly one of
# `selected` (after trimming). A literal, whole-value match: "Phase I" does not
# match "Phase II", and parentheses or other regex characters in a value
# ("Neoplasms benign, malignant and unspecified (incl cysts and polyps)") are
# just characters. Used by every multi-value sidebar filter.
matches_any_value <- function(x, selected, sep = " / ") {
  selected <- str_trim(selected[!is.na(selected) & selected != ""])
  if (length(selected) == 0) return(rep(TRUE, length(x)))
  parts <- strsplit(coalesce(as.character(x), ""), sep, fixed = TRUE)
  hit <- str_trim(unlist(parts, use.names = FALSE)) %in% selected
  out <- logical(length(x))
  out[unique(rep.int(seq_along(parts), lengths(parts))[hit])] <- TRUE
  out
}

matches_substance_label <- function(substance_label, selected, sep = " / ")
  matches_any_value(substance_label, selected, sep = sep)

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

sponsor_filter_choices <- function(d, lookup)
  choices_with_aliases(extract_choices(d$sponsor_label, sep = SPONSOR_SEP), lookup)

substance_filter_choices <- function(d, lookup)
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

chart_dimension_choices <- function(data, include_none = FALSE) {
  labels <- CHART_DIMENSION_LABELS
  if (!is.null(data)) {
    optional <- OPTIONAL_CHART_DIMENSIONS[names(OPTIONAL_CHART_DIMENSIONS) %in% names(data)]
    labels <- c(labels, optional)
  }
  choices <- stats::setNames(names(labels), unname(labels))
  if (include_none) c("None" = "None", choices) else choices
}
