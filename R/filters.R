# The sidebar filter state: applying it to the trial table, the values the
# PDF reports print, and the ?f= link that carries it.
#
# Data layer (DATA_LAYER_FILES): pure functions, no Shiny, so tests can call
# them on a made-up table. apply_trial_filters() needs dplyr, stringr and
# lubridate attached (app.R and rebuild_cache.R attach them) and the matchers
# in R/choices.R. has_filter_values(), first_filter_value(),
# apply_trial_filters() and report_filter_values() moved verbatim from
# server() in app.R.
#
# ── The filter state ──────────────────────────────────────────────────────────
#
# A filter state is a named list keyed on the sidebar input ids (FILTER_KEYS),
# as filters_server() in R/sidebar.R builds it from the inputs
# (make_filter_settings()). The keys are
# the contract with every shared link and saved filter file, so the sidebar
# inputs keep these ids (they are not namespaced), and a state from an older
# version that lacks a newer key still restores: whoever restores it leaves
# that filter alone (or clears it, for the data-driven boxes).
FILTER_KEYS <- c("status_filter", "register_filter", "date_range", "organ_class_filter",
                 "condition_filter", "country_filter", "phase_filter", "pip_filter",
                 "orphan_filter", "covid_filter", "age_group_filter", "sponsor_filter",
                 "text_search", "product_search", "mononational_filter")

# The ?f= link: base64 of the state's JSON, written with auto_unbox (a single
# selection is a JSON string, several an array, an empty selection {}). Read
# back with simplifyVector, so arrays become character vectors again. The
# saved filter file (Tools > Save, dl_filters) holds the same JSON without
# the base64 (jsonlite::write_json(..., auto_unbox = TRUE), read with
# read_json(simplifyVector = TRUE)). Both formats are unchanged since they
# were introduced; tests/filter_state.R round-trips recorded links and files.
# decode_filter_state() stops with an error on a string that is not base64
# JSON; its callers catch it.
encode_filter_state <- function(s) {
  base64enc::base64encode(charToRaw(jsonlite::toJSON(s, auto_unbox = TRUE)))
}
decode_filter_state <- function(f) {
  raw <- rawToChar(base64enc::base64decode(f))
  jsonlite::fromJSON(raw, simplifyVector = TRUE)
}

# ── Applying it ───────────────────────────────────────────────────────────────

has_filter_values <- function(x) !is.null(x) && length(x) > 0 && !all(is.na(x))
first_filter_value <- function(x, default = "") {
  if (!has_filter_values(x)) default else as.character(x[[1]])
}

# The pattern the free-text search looks for, case-insensitively. The text is a
# regular expression, so "asthma|eczema" finds either word and "^A phase" a
# title that starts that way. Text that is not a valid expression — an
# unmatched "(" or "[", a leading "+" — is searched as plain text instead:
# before, it stopped filt() with a regex error and emptied every tab.
text_search_pattern <- function(search_txt) {
  valid <- tryCatch({
    str_detect("", regex(search_txt, ignore_case = TRUE))
    TRUE
  }, error = function(e) FALSE)
  if (valid) regex(search_txt, ignore_case = TRUE)
  else fixed(search_txt, ignore_case = TRUE)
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
  # The choice lists are the " / "-separated values of these columns
  # (extract_choices), so a selection is matched literally against those
  # values. A regex built from the selections matched nothing for values
  # with parentheses and matched substrings ("Phase I" in "Phase II").
  if (has_filter_values(s$organ_class_filter))
    df <- df %>% filter(matches_any_value(MEDDRA_organ_class, s$organ_class_filter))
  if (has_filter_values(s$condition_filter))
    df <- df %>% filter(matches_any_value(MEDDRA_term, s$condition_filter))
  if (has_filter_values(s$country_filter))
    df <- df %>% filter(matches_any_value(Member_state, s$country_filter))
  if (has_filter_values(s$phase_filter))
    df <- df %>% filter(matches_any_value(phase, s$phase_filter))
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
    pat <- text_search_pattern(search_txt)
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

# What the PDF reports print for each filter ("All" when it is not set).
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
    age_group   = if (!is.null(s$age_group_filter)) s$age_group_filter else "All",
    sponsor     = if (has_filter_values(s$sponsor_filter)) s$sponsor_filter else "All",
    product     = if (has_filter_values(s$product_search)) s$product_search else "All",
    mononational = if (isTRUE(s$mononational_filter)) "Single EEA country only" else "All",
    text_search = if (nzchar(first_filter_value(s$text_search))) first_filter_value(s$text_search) else "(none)"
  )
}
