# Building the trial table from the SQLite database: flattening nested CTIS
# fields, the normalisation logs, the third-country record ledger, and
# prepare_trial_data() itself. Reached only through load_trial_data() (R/cache.R)
# when the cache is invalid and a database exists, i.e. in rebuild_cache.R. No
# Shiny.

# ══════════════════════════════════════════════════════════════════════════════
# 4. DEEP FLATTEN — handles CTIS nested lists that survive first pass
# ══════════════════════════════════════════════════════════════════════════════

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
  # meta-info and -3RD records, and the nightly has no separate cleanup step
  # (the old standalone cleanup script is retired). What used to be lost with
  # them is which EudraCT trials have third-country (non-EEA) sites, so record
  # the -3RD IDs first. The file accumulates: a -3RD record deleted tonight is not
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

  # Lightweight audit counters written to pipeline_build_stats.json at the end
  # so the preprocessing report shows exact per-pass dedup counts rather than
  # back-calculating them from raw IDs. Never alters trials_cache.rds.
  build_stats <- list(
    build_utc                    = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    data_processing_version      = DATA_PROCESSING_VERSION,
    db_cleanup_uuid              = as.integer(n_uuid),
    db_cleanup_meta              = as.integer(n_meta),
    db_cleanup_3rd               = as.integer(n_3rd),
    raw_rows_loaded              = NA_integer_,
    raw_euctr_rows               = NA_integer_,
    raw_ctis_rows                = NA_integer_,
    raw_euctr_base_trials        = NA_integer_,
    raw_ctis_base_trials         = NA_integer_,
    euctr_refused_country_rows   = 0L,
    ctis_amendment_updated       = 0L,
    swapped_trans_title          = 0L,
    swapped_trans_base_id        = 0L,
    swapped_trans_eudract        = 0L,
    swapped_any_status_twin      = 0L,
    euctr_repicked_first_entered = 0L,
    after_unique_ids_rows        = NA_integer_,
    dropped_pass0_transition_dup = 0L,
    dropped_pass1_ct_dup         = 0L,
    dropped_pass2_title_dup      = 0L,
    dropped_pass3_residual_dup   = 0L,
    final_rows                   = NA_integer_,
    final_euctr_rows             = NA_integer_,
    final_ctis_rows              = NA_integer_,
    migrated_euctr_era_ctis      = 0L
  )

  result <- get_fields_into_df(fields = c(EUCTR_fields, CTIS_fields), con = db)
  build_stats$raw_rows_loaded <- as.integer(nrow(result))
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
  build_stats$raw_euctr_rows <- as.integer(sum(result$register == "EUCTR"))
  build_stats$raw_ctis_rows  <- as.integer(sum(result$register == "CTIS"))
  build_stats$raw_euctr_base_trials <- as.integer(n_distinct(euctr_base_id(result$`_id`[result$register == "EUCTR"])))
  build_stats$raw_ctis_base_trials  <- as.integer(n_distinct(str_replace(result$`_id`[result$register == "CTIS"], "-\\d+$", "")))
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
  build_stats$euctr_refused_country_rows <- as.integer(nrow(result) - nrow(country_rows))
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
      build_stats$ctis_amendment_updated <- as.integer(nrow(to_update))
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
      build_stats$swapped_trans_title <- as.integer(length(euctr_drop))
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
        build_stats$swapped_trans_base_id <- as.integer(length(euctr_base_drop))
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
	        build_stats$swapped_trans_eudract <- as.integer(length(euctr_transition_drop))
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
    build_stats$swapped_any_status_twin <- as.integer(n_distinct(twins$euctr_id))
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
  build_stats$euctr_repicked_first_entered <- as.integer(n_repick)
  unique_ids <- unique(c(setdiff(unique_ids, kept_euctr$`_id`), coalesce(kept_euctr$pick, kept_euctr$`_id`)))
  message(sprintf("EudraCT record choice: %d trial(s) re-pointed to the rule-based record", n_repick))

	  result <- result %>% filter(`_id` %in% unique_ids)
	  build_stats$after_unique_ids_rows <- as.integer(nrow(result))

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
	    build_stats$dropped_pass0_transition_dup <- as.integer(length(transition_dup_euctr))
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
    build_stats$dropped_pass1_ct_dup <- as.integer(length(ct_dup_euctr))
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
    build_stats$dropped_pass2_title_dup <- as.integer(length(title_dup_euctr))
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
    build_stats$dropped_pass3_residual_dup <- as.integer(nrow(resid))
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
  build_stats$migrated_euctr_era_ctis <- as.integer(n_migrated)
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
  # helper_scripts/substance_norm_pipeline_v2/E_emit.R during cache rebuild — no
  # runtime normalisation cost).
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
    message("trial_substance_labels.csv not found — run helper_scripts/substance_norm_pipeline_v2/1_export_trial_substances.R then E_emit.R after cache rebuild.")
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

  build_stats$final_rows       <- as.integer(nrow(result))
  build_stats$final_euctr_rows <- as.integer(sum(result$register == "EUCTR", na.rm = TRUE))
  build_stats$final_ctis_rows  <- as.integer(sum(result$register == "CTIS", na.rm = TRUE))
  tryCatch({
    stats_path <- file.path(dirname(db_path), "pipeline_build_stats.json")
    jsonlite::write_json(build_stats, stats_path, auto_unbox = TRUE, pretty = TRUE)
    message("Pipeline build stats written to ", stats_path)
  }, error = function(e) message("Could not write pipeline_build_stats.json: ", e$message))

  message(sprintf("Ready: %d trials, %d cols", nrow(result), ncol(result)))
  return(result)
}
