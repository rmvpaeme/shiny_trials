# Derived-column definitions for prepare_trial_data().
#
# Pure functions: vectors in, vectors out, no database and no globals, so
# tests/derive.R can check them without sourcing app.R (which would load or
# rebuild the cache). app.R and rebuild_cache.R load it through R/load_all.R
# (DATA_LAYER_FILES); Shiny does not auto-load R/ (R/_disable_autoload.R).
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

# ── Residual cross-register duplicates (flaw 11) ─────────────────────────────
#
# EUCTR trials that moved to CTIS without being marked "transitioned" (and
# without the EudraCT number in CTIS) survive every dedup pass. The reanalysis
# found them as identical long titles in both registers. A title alone is not
# enough — protocols reuse titles across extensions — so also require the same
# first sponsor or a shared INN, and that the EUCTR record has no completed /
# ended declaration (a trial that finished in EudraCT is not the CTIS one).
#
# Returns the EUCTR _ids to drop, with the CTIS _id each one matched.
norm_title_key <- function(x) gsub("[^a-z0-9]", "", tolower(dplyr::coalesce(as.character(x), "")))
norm_name_key  <- function(x) gsub("[^a-z0-9]", "", tolower(dplyr::coalesce(as.character(x), "")))

find_residual_duplicates <- function(id, register, title, sponsor, inn, euctr_end_status,
                                     min_title_chars = 60) {
  d <- tibble(`_id` = id, register = register, tk = norm_title_key(title),
              sk = norm_name_key(sub(" / .*$", "", dplyr::coalesce(sponsor, ""))),
              inn = inn,
              ended = register == "EUCTR" &
                str_detect(tolower(dplyr::coalesce(euctr_end_status, "")),
                           "completed|ended|terminated")) %>%
    filter(nchar(tk) > min_title_chars)
  e <- d %>% filter(register == "EUCTR", !ended)
  c <- d %>% filter(register == "CTIS")
  m <- inner_join(e, c, by = "tk", suffix = c("", "_ctis"), relationship = "many-to-many")
  if (!nrow(m)) return(tibble(euctr_id = character(), ctis_id = character()))
  inn_overlap <- mapply(function(a, b) {
    ta <- unique(norm_name_key(split_slash(a))); tb <- unique(norm_name_key(split_slash(b)))
    ta <- ta[nzchar(ta)]; tb <- tb[nzchar(tb)]
    length(intersect(ta, tb)) > 0
  }, m$inn, m$inn_ctis)
  m %>%
    filter((nzchar(sk) & sk == sk_ctis) | inn_overlap) %>%
    distinct(euctr_id = `_id`, .keep_all = TRUE) %>%
    transmute(euctr_id, ctis_id = `_id_ctis`)
}

# ── Member States that never authorised the trial (flaw 5) ───────────────────
#
# CTIS keeps a status per Member State (memberStatesConcerned.mscPublicStatusCode,
# aligned with .mscName). A country that refused the application, let it
# expire or cancelled it never ran the trial, so it must not count towards
# Member_state / n_countries. Codes follow ctrdata's CTIS status table:
#   9 Expired, 11 Not authorised, 12 Cancelled.
# Code 13 is not in that table (3 occurrences in Nov 2026) and is kept.
CTIS_MS_EXCLUDED_CODES <- c(9L, 11L, 12L)

# names, codes: lists (one element per trial) as returned before flattening.
# Returns tibble(ms_kept, ms_status) — kept names " / "-joined (NA when the
# lists are missing or misaligned, so the caller keeps its old value), and
# "Country: code" pairs for the record.
ctis_authorised_member_states <- function(names, codes) {
  # ctrdata returns the names already " / "-joined, the codes as a list.
  if (is.character(names)) names <- lapply(names, function(x)
    if (is.na(x)) character() else trimws(strsplit(x, " / ", fixed = TRUE)[[1]]))
  res <- lapply(seq_along(names), function(i) {
    n <- unlist(names[[i]]); c <- suppressWarnings(as.integer(unlist(codes[[i]])))
    if (!length(n) || length(n) != length(c)) return(c(NA_character_, NA_character_))
    keep <- !(c %in% CTIS_MS_EXCLUDED_CODES)
    c(if (any(keep)) paste(n[keep], collapse = " / ") else "",
      paste(paste0(n, ": ", c), collapse = " / "))
  })
  tibble(ms_kept   = vapply(res, `[`, character(1), 1),
         ms_status = vapply(res, `[`, character(1), 2))
}

# ── EUCTR fields that differ between country records (flaw 6) ────────────────
#
# Dedup keeps one EudraCT country record per trial, and its age flags were the
# trial's. Country records disagree on "subjects under 18" for ~300 trials, so
# take the union: a trial includes children if any country record says so.
yes_flag <- function(x) str_detect(tolower(dplyr::coalesce(as.character(x), "")), "\\b(yes|true)\\b")

euctr_age_union <- function(trial_base_id, f11, f12, f13) {
  tibble(trial_base_id, f11 = yes_flag(f11), f12 = yes_flag(f12), f13 = yes_flag(f13)) %>%
    group_by(trial_base_id) %>%
    summarise(f11_any = any(f11), f12_any = any(f12), f13_any = any(f13), .groups = "drop")
}

# Which EudraCT country record represents the trial. ctrdata keeps the Belgian
# record when there is one and a random one otherwise (sample(), no seed), so
# rebuilds were not reproducible and Belgian trials took their fields from a
# different record than every other trial. Rule, the same for all trials: the
# first-entered record (the one whose x6 is the trial's first registration,
# i.e. the original protocol entry), ties and missing x6 broken by lowest _id.
# Returns one _id per trial_base_id.
pick_euctr_record <- function(id, trial_base_id, x6) {
  tibble(`_id` = id, trial_base_id,
         x6 = suppressWarnings(as.Date(substr(as.character(x6), 1, 10)))) %>%
    arrange(trial_base_id, x6, `_id`) %>%
    distinct(trial_base_id, .keep_all = TRUE) %>%
    select(trial_base_id, `_id`)
}

# ── Sites outside the EEA (flaw 9) ───────────────────────────────────────────
#
# Member_state / n_countries count EEA countries only, so a Belgium + USA trial
# is "single-country". has_non_eea_sites (Yes / No / Unknown) says whether the
# trial also runs outside the EEA:
#   EUCTR: E.8.6.1 "conducted both within and outside the EEA" or E.8.6.2
#          "completely outside the EEA" on ANY of its country records
#   CTIS : planned rest-of-world participants (rowSubjectCount) > 0
# Returns tibble(trial_base_id, euctr_non_eea) for the EUCTR part.
euctr_non_eea_union <- function(trial_base_id, e861, e862) {
  tibble(trial_base_id, a = yes_flag(e861), b = yes_flag(e862),
         known = !is.na(e861) | !is.na(e862)) %>%
    group_by(trial_base_id) %>%
    summarise(euctr_non_eea = if (any(a | b)) TRUE else if (any(known)) FALSE else NA,
              .groups = "drop")
}

derive_non_eea_sites <- function(register, euctr_non_eea, ctis_row) {
  row <- suppressWarnings(as.numeric(ctis_row))
  v <- dplyr::case_when(
    register == "EUCTR" ~ euctr_non_eea,
    register == "CTIS" & !is.na(row) ~ row > 0,
    TRUE ~ NA)
  # Yes / No / Unknown, like has_PIP and is_orphan.
  dplyr::case_when(v %in% TRUE ~ "Yes", v %in% FALSE ~ "No", TRUE ~ "Unknown")
}

# ── EudraCT trial status from all country records (flaws 6 and 7) ────────────
#
# Each EudraCT country record has its own status. Taking the kept record's
# made the status depend on which country dedup kept (a first-entered UK
# record now says "GB - no longer in EU/EEA"). `status_set` is the
# " / "-joined set of statuses over every record sharing the trial's EudraCT
# number — which also includes the trial's CTIS record when it transitioned
# (about 650 trials keep the EudraCT record because the CTIS one was not
# swapped in). Trial level, in this order:
#   1. a CTIS status saying the trial runs (Authorised, In progress, Under
#      evaluation, Suspended)                                -> Ongoing
#   2. any end: Completed, Prematurely Ended, or CTIS Ended / Terminated
#                                                            -> Completed
#   3. EudraCT Ongoing / Restarted / Temporarily halted / Suspended by CA
#      -> Unknown: EudraCT closed in 2023 and running trials had to move to
#      CTIS by 30 Jan 2025, so for a trial that never moved this is stale
#   4. a refusal (Not Authorised, Prohibited by CA, Revoked, Expired,
#      Cancelled)                                            -> Not Authorised
#   5. Withdrawn                                             -> Withdrawn
#   6. only administrative records (transitioned, GB)        -> Administrative
#   7. anything else, or nothing                             -> Unknown
EUCTR_STATUS_CTIS_RUNNING <- c("authorised", "in progress", "under evaluation", "suspended")
EUCTR_STATUS_ENDED        <- c("completed", "prematurely ended", "ended", "terminated")
EUCTR_STATUS_STALE        <- c("ongoing", "restarted", "temporarily halted", "suspended by ca")
EUCTR_STATUS_REFUSED      <- c("not authorised", "prohibited by ca", "revoked", "expired", "cancelled")
EUCTR_STATUS_ADMIN        <- c("trial now transitioned", "gb - no longer in eu/eea")

derive_euctr_status <- function(status_set) {
  vapply(as.character(status_set), function(x) {
    p <- tolower(split_slash(x))
    if (!length(p)) return("Unknown")
    if (any(p %in% EUCTR_STATUS_CTIS_RUNNING)) return("Ongoing")
    if (any(p %in% EUCTR_STATUS_ENDED))        return("Completed")
    if (any(p %in% EUCTR_STATUS_STALE))        return("Unknown")
    if (any(p %in% EUCTR_STATUS_REFUSED))      return("Not Authorised")
    if (any(p == "withdrawn"))                 return("Withdrawn")
    if (all(p %in% EUCTR_STATUS_ADMIN))        return("Administrative")
    "Unknown"
  }, character(1), USE.NAMES = FALSE)
}

# ── Population denominators by year (flaw 14) ────────────────────────────────
#
# Per-million rates used one population snapshot (Eurostat 2023) for trials of
# every year. EU/EEA countries now use the population on 1 January of the
# trial's own year (config/population_by_year.csv, Eurostat demo_pjan, built by
# helper_scripts/build_population_by_year.R). Years outside the table use the
# nearest year available for that country; countries not in it (rest of the
# world, Switzerland) fall back to the static table. Populations in thousands.
#
# by_year: data.frame(country, year, child_pop, total_pop[, adult_pop])
# static : data.frame(country, child_pop, total_pop, adult_pop)
population_lookup <- function(country, year, col, by_year, static) {
  if (!"adult_pop" %in% names(by_year))
    by_year$adult_pop <- ifelse(by_year$total_pop > by_year$child_pop,
                                by_year$total_pop - by_year$child_pop, NA_real_)
  rng <- by_year %>% group_by(country) %>%
    summarise(y_min = min(year), y_max = max(year), .groups = "drop")
  q <- tibble(country = as.character(country), year = suppressWarnings(as.integer(year))) %>%
    left_join(rng, by = "country") %>%
    mutate(y = ifelse(is.na(year), y_max, pmin(pmax(year, y_min), y_max)))
  v <- by_year[[col]][match(paste(q$country, q$y), paste(by_year$country, by_year$year))]
  fallback <- static[[col]][match(q$country, static$country)]
  dplyr::coalesce(as.numeric(v), as.numeric(fallback))
}

# Per-country population that makes n / (pop / 1000) equal the sum over the
# trials of 1000 / pop(country, trial year): the trial-weighted harmonic mean of
# the yearly populations. Lets an aggregated count be normalised correctly when
# the chart has no year axis. Returns tibble(country, pop).
effective_population <- function(country, year, col, by_year, static) {
  p <- population_lookup(country, year, col, by_year, static)
  tibble(country = country, w = ifelse(!is.na(p) & p > 0, 1 / p, NA_real_)) %>%
    group_by(country) %>%
    summarise(pop = if (all(is.na(w))) NA_real_ else sum(!is.na(w)) / sum(w, na.rm = TRUE),
              .groups = "drop")
}

# ── Registry-level patterns behind the 2021 spike (flaw 20) ──────────────────
#
# EudraCT counts more trials first entered in 2021 than in 2020 or 2022. Part
# is COVID-19; part is older trials whose FIRST EEA record dates from years
# after their EudraCT number was issued (about 350 in 2021, plausibly
# re-registered after Brexit: no GB records after 2020). Two flags let the
# dashboard show or exclude them.

COVID_RE <- "covid|sars[- ]?cov[- ]?2|2019[- ]?ncov|coronavirus disease 2019|novel coronavirus"

is_covid19_trial <- function(title, meddra_term) {
  txt <- tolower(paste(dplyr::coalesce(as.character(title), ""),
                       dplyr::coalesce(as.character(meddra_term), "")))
  str_detect(txt, COVID_RE)
}

# First EEA record >= `gap` years after the year printed in the EudraCT number.
# Only for trials whose year comes from an EudraCT first entry; NA otherwise.
late_first_eea_record <- function(first_registration_source, analysis_year, eudract_number, gap = 3L) {
  num_year <- suppressWarnings(as.integer(substr(as.character(eudract_number), 1, 4)))
  euctr <- dplyr::coalesce(first_registration_source, "") %in%
    c("EudraCT first entry", "EudraCT first entry (transitioned)")
  ifelse(euctr & !is.na(num_year) & !is.na(analysis_year),
         analysis_year - num_year >= gap, NA)
}

# ── Transitioned trials: always keep the CTIS record ─────────────────────────
#
# ctrdata::dbFindIdsUniqueTrials() prefers EUCTR over CTIS, and the swaps in
# prepare_trial_data() only replaced a kept EUCTR record by its CTIS twin when
# THAT record said "transitioned". When dedup kept another country's record
# ("Completed", "Ongoing"), ~650 transitioned trials stayed EUCTR and lost
# their CTIS record. The CTIS record naming the EudraCT number as its
# transition number is the link; status is irrelevant.
#
# Returns tibble(euctr_id, ctis_id): for each kept EUCTR id with a CTIS twin,
# the latest version of every CTIS trial carrying its EudraCT number (a trial
# split into two CTIS trials keeps both).
ctis_twins_for_euctr <- function(kept_euctr_ids, ctis_ids, ctis_transition_numbers) {
  e <- tibble(euctr_id = kept_euctr_ids, base = euctr_base_id(kept_euctr_ids))
  c <- tibble(ctis_id = ctis_ids, tn = ctis_transition_numbers) %>%
    filter(!is.na(tn), nzchar(tn)) %>%
    mutate(tn = strsplit(tn, " / ", fixed = TRUE)) %>%
    tidyr::unnest(tn) %>%
    mutate(tn = trimws(tn),
           ctis_base = sub("-\\d+$", "", ctis_id),
           version = suppressWarnings(as.integer(sub(".*-", "", ctis_id)))) %>%
    filter(tn %in% e$base) %>%
    group_by(ctis_base) %>%
    slice_max(version, n = 1, with_ties = FALSE) %>%
    ungroup()
  inner_join(e, c %>% select(tn, ctis_id), by = c("base" = "tn"), relationship = "many-to-many") %>%
    select(euctr_id, ctis_id) %>%
    distinct()
}
