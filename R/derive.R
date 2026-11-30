# Derived-column definitions for prepare_trial_data().
#
# Pure functions: vectors in, vectors out, no database and no globals, so
# tests/derive.R can check them without sourcing app.R (which would load or
# rebuild the cache). app.R sources this file; Shiny would also auto-load it
# from R/, which is harmless because nothing here has side effects.
#
# Each function exists because the two registers state the same thing in
# different ways, and one definition has to hold across both. See
# manuscript/reanalysis/preprocessing_flaws.md for what went wrong before.

suppressPackageStartupMessages({
  library(dplyr)
  library(stringr)
})

# Split a " / "-flattened register value into trimmed, non-empty parts.
split_slash <- function(x) {
  if (is.na(x) || !nzchar(trimws(x))) return(character())
  p <- trimws(strsplit(x, " / ", fixed = TRUE)[[1]])
  p[nzchar(p) & p != "NA"]
}

# ── Year: one definition across registers (flaw 1) ───────────────────────────
#
# EudraCT stores one record per Member State, and x6 ("date on which this
# record was first entered") is the date THAT COUNTRY was added. The first
# entry of the trial is the earliest x6 over all of its country records, so it
# has to be computed before dedup keeps a single record.

# EUCTR record _id -> trial base ID (the EudraCT number).
# Same pattern as trial_base_id in prepare_trial_data(), so the keys match.
euctr_base_id <- function(id) sub("-[A-Z]{2,3}$", "", id)

# Earliest x6 per EudraCT number, over every EUCTR record given.
# Returns a tibble(trial_base_id, euctr_first_entry).
euctr_first_entry_by_trial <- function(id, x6) {
  d <- suppressWarnings(as.Date(substr(as.character(x6), 1, 10)))
  tibble(trial_base_id = euctr_base_id(id), x6 = d) %>%
    filter(!is.na(x6)) %>%
    group_by(trial_base_id) %>%
    summarise(euctr_first_entry = min(x6), .groups = "drop")
}

# The date a trial first entered either register.
#
#   EUCTR                     earliest x6 over all country records
#   CTIS, transitioned        the same, looked up through its EudraCT number(s)
#   CTIS, native              first CTIS submission
#
# A trial whose EudraCT records are not in the database (transitioned before
# our download, or every x6 missing) gets NA here; analysis_year then falls
# back to the year printed in the EudraCT number. That fallback is the only
# place the number's year is used.
#
# `first_entry` is the lookup returned by euctr_first_entry_by_trial().
derive_first_registration <- function(register, trial_base_id,
                                      transition_eudract_number,
                                      ctis_submission_date, first_entry) {
  lut <- setNames(first_entry$euctr_first_entry, first_entry$trial_base_id)
  look <- function(keys) {
    v <- lut[keys]
    v <- v[!is.na(v)]
    if (length(v)) min(v) else as.Date(NA)
  }
  transitioned <- register == "CTIS" & !is.na(transition_eudract_number)
  euctr_keys <- lapply(seq_along(register), function(i) {
    if (register[i] == "EUCTR") trial_base_id[i]
    else if (transitioned[i]) split_slash(transition_eudract_number[i])
    else character()
  })
  euctr_date <- do.call(c, lapply(euctr_keys, function(k)
    if (length(k)) look(k) else as.Date(NA)))
  if (is.null(euctr_date)) euctr_date <- as.Date(character())

  date <- case_when(
    register == "EUCTR" | transitioned ~ euctr_date,
    register == "CTIS"                 ~ as.Date(ctis_submission_date),
    TRUE                               ~ as.Date(NA))
  number_year <- vapply(euctr_keys, function(k) {
    y <- suppressWarnings(as.integer(substr(k, 1, 4)))
    y <- y[!is.na(y)]
    if (length(y)) min(y) else NA_integer_
  }, integer(1))
  source <- case_when(
    !is.na(date) & register == "EUCTR"   ~ "EudraCT first entry",
    !is.na(date) & transitioned          ~ "EudraCT first entry (transitioned)",
    !is.na(date) & register == "CTIS"    ~ "CTIS first submission",
    !is.na(number_year)                  ~ "EudraCT number year (no first-entry date)",
    TRUE                                 ~ NA_character_)
  year <- dplyr::coalesce(as.integer(format(date, "%Y")), number_year)
  tibble(first_registration_date = date,
         analysis_year = year,
         first_registration_source = source)
}

# ── Phase: CTIS combined phases (flaw 4) ─────────────────────────────────────
#
# CTIS states combined phases in one string ("Phase I and Phase II
# (Integrated)", "Phase II and Phase III", "Phase III and phase IV"). The old
# mapping kept the first regex that matched, so every combined phase collapsed
# to a single one. Emit every phase named, in the format EUCTR's four booleans
# produce ("Phase I / Phase II"), so one filter and one exclusion rule work on
# both registers.
#
# Explicit "Phase <roman>" tokens win; the ICH descriptions (human
# pharmacology, therapeutic exploratory, ...) are used only when the string has
# no explicit phase. An unrecognised non-empty string is returned unchanged so
# it shows up in the phase normalisation log instead of vanishing.
PHASE_LABELS <- c("Phase I", "Phase II", "Phase III", "Phase IV")

map_ctis_phase <- function(x) {
  vapply(as.character(x), function(s) {
    if (is.na(s) || !nzchar(trimws(s))) return(NA_character_)
    l <- tolower(s)
    roman <- str_match_all(l, "phase\\s*(iv|iii|ii|i)\\b")[[1]][, 2]
    hit <- c(i = FALSE, ii = FALSE, iii = FALSE, iv = FALSE)
    hit[unique(roman)] <- TRUE
    if (!any(hit)) {
      hit["i"]   <- grepl("human pharmacology", l)
      hit["ii"]  <- grepl("therapeutic exploratory", l)
      hit["iii"] <- grepl("therapeutic confirmatory", l)
      hit["iv"]  <- grepl("therapeutic use", l)
    }
    if (!any(hit)) return(trimws(s))
    paste(PHASE_LABELS[hit], collapse = " / ")
  }, character(1), USE.NAMES = FALSE)
}

# ── Participants: planned worldwide (flaw 2) ─────────────────────────────────
#
# EUCTR f422 is the planned number for the whole trial, worldwide. CTIS splits
# it: authorizedPartsII.recruitmentSubjectCount is planned per Member State
# (sum = EEA planned; totalNumberEnrolled holds the same sum despite its name),
# and authorizedPartI.rowSubjectCount is planned in the rest of the world. The
# old cache used the EEA figure alone for CTIS, so CTIS-era trials looked
# smaller than they are.

# Sum of a per-Member-State count list, from the RAW list column. Must run
# before deep_flatten_col(), which drops numeric-only values and de-duplicates
# (55, 10, 55 would become nothing, or 55).
sum_count_list <- function(x) {
  vapply(x, function(v) {
    v <- suppressWarnings(as.numeric(unlist(v)))
    v <- v[!is.na(v) & is.finite(v) & v >= 0]
    if (length(v)) sum(v) else NA_real_
  }, numeric(1), USE.NAMES = FALSE)
}

# One count from a register string: the largest positive number in a " / "
# list (EUCTR f422 occasionally repeats across flattened records).
parse_count <- function(x) {
  vapply(as.character(x), function(s) {
    parts <- split_slash(s)
    v <- suppressWarnings(as.numeric(gsub("[^0-9.]", "", parts)))
    v <- v[!is.na(v) & is.finite(v) & v > 0]
    if (length(v)) max(v) else NA_real_
  }, numeric(1), USE.NAMES = FALSE)
}

# Returns tibble(participants_planned, participants_planned_eea).
#   EUCTR: planned = f422; EEA planned is not stated separately (NA).
#   CTIS : EEA = sum per MS (fallback totalNumberEnrolled);
#          planned = EEA + rest of world (rest of world NA counts as 0 only
#          when EEA is known).
planned_participants <- function(register, euctr_f422, ctis_eea_sum,
                                 ctis_total_enrolled, ctis_row) {
  euctr <- parse_count(euctr_f422)
  eea   <- dplyr::coalesce(suppressWarnings(as.numeric(ctis_eea_sum)),
                           parse_count(ctis_total_enrolled))
  eea[!is.na(eea) & eea <= 0] <- NA_real_
  row   <- suppressWarnings(as.numeric(ctis_row))
  row[is.na(row) | row < 0] <- 0
  ctis  <- ifelse(is.na(eea), NA_real_, eea + row)
  tibble(
    participants_planned     = dplyr::case_when(register == "EUCTR" ~ euctr,
                                                register == "CTIS"  ~ ctis,
                                                TRUE ~ NA_real_),
    participants_planned_eea = ifelse(register == "CTIS", eea, NA_real_))
}

# ── PIP and orphan status: one meaning of "No" (flaw 3) ───────────────────────
#
# PIP
#   EUCTR states a7 explicitly (Yes/No); missing stays "Unknown".
#   CTIS lists the PIPs the trial is part of; an empty list means "No".
#   EMEA-000000-PIP00-00 is a placeholder some sponsors enter, not a PIP, so a
#   trial whose only PIP number is the placeholder is "No".
#   The two registers still differ in one way the data cannot fix: EUCTR can be
#   "Unknown", CTIS cannot. The dashboard notes this next to the filter.
PIP_PLACEHOLDER <- "EMEA-000000-PIP00-00"
PIP_NUMBER_RE   <- "EMEA-\\d{6}-PIP\\d{2}-\\d{2}"

derive_pip <- function(register, pip_status) {
  s <- as.character(pip_status)
  l <- tolower(dplyr::coalesce(s, ""))
  nums <- str_extract_all(dplyr::coalesce(s, ""), PIP_NUMBER_RE)
  real <- vapply(nums, function(n) any(n != PIP_PLACEHOLDER), logical(1))
  only_placeholder <- vapply(nums, function(n) length(n) > 0 && all(n == PIP_PLACEHOLDER),
                             logical(1))
  ctis_present <- !is.na(s) & nzchar(trimws(s))
  dplyr::case_when(
    register == "EUCTR" & str_detect(l, "\\b(yes|true)\\b")  ~ "Yes",
    register == "EUCTR" & str_detect(l, "\\b(no|false)\\b")  ~ "No",
    register == "EUCTR"                                       ~ "Unknown",
    register == "CTIS" & real                                 ~ "Yes",
    register == "CTIS" & only_placeholder                     ~ "No",
    register == "CTIS" & ctis_present                         ~ "Yes",
    register == "CTIS"                                        ~ "No",
    TRUE                                                      ~ "Unknown")
}

# Orphan designation
#   EUCTR d25 is a Yes/No per IMP: "Yes" if any IMP says yes, "No" if stated.
#   CTIS has no Yes/No, only a designation number per product. A number means
#   "Yes"; products listed without any number means "No" (this case used to be
#   "Unknown", so CTIS could never say "No"); no products at all is "Unknown".
#   Both registers count ANY product, test or comparator: CTIS flattening drops
#   the empty numbers, so a number cannot be paired with its product's role,
#   and restricting only EUCTR would make the registers differ again.
derive_orphan <- function(register, euctr_d25, ctis_designation, ctis_has_products) {
  e <- tolower(dplyr::coalesce(as.character(euctr_d25), ""))
  c_num <- !is.na(ctis_designation) & nzchar(trimws(dplyr::coalesce(ctis_designation, "")))
  dplyr::case_when(
    register == "EUCTR" & str_detect(e, "\\b(yes|true)\\b")  ~ "Yes",
    register == "EUCTR" & !is.na(euctr_d25) & nzchar(e)       ~ "No",
    register == "CTIS"  & c_num                               ~ "Yes",
    register == "CTIS"  & ctis_has_products %in% TRUE         ~ "No",
    TRUE                                                      ~ "Unknown")
}
