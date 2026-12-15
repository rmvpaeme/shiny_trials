# The trial cache: whether trials_cache.rds is usable, and load_trial_data(),
# which reads it (re-attaching the live label files next to DB_PATH), serves a
# stale cache when there is no database, or rebuilds from the database with
# prepare_trial_data() (R/data_prep.R). No Shiny.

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
