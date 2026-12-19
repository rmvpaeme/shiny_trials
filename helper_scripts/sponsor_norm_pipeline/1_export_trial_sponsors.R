# Export per-trial raw sponsor strings for the normalisation pipeline.
#
# Reads trials_cache.rds and writes data/trial_sponsors_raw.csv with columns:
#   _id         — trial identifier
#   raw_sponsor — raw sponsor name string
#   is_commercial — trial-level commercial sponsor flag, when available
#
# One row per trial (trials have one primary sponsor).
# This is the input to the later passes (A_block.R, S_split.R,
# N_nightly_resolve.R) and to E_emit.R, which writes data/trial_sponsor_labels.csv.
#
# Usage:
#   Rscript helper_scripts/sponsor_norm_pipeline/1_export_trial_sponsors.R
#
# Environment:
#   CACHE_PATH  override for cache file (default: trials_cache.rds)
#   DATA_DIR    override for output directory (default: data/)

suppressPackageStartupMessages({
  library(dplyr)
  library(stringr)
  library(readr)
})

script_path <- local({
  cmd_args   <- commandArgs(FALSE)
  script_arg <- cmd_args[grepl("^--file=", cmd_args)]
  if (length(script_arg)) {
    return(normalizePath(sub("^--file=", "", script_arg[[1]]), mustWork = TRUE))
  }
  ofiles <- vapply(sys.frames(), function(frame) {
    if (!is.null(frame$ofile)) frame$ofile else NA_character_
  }, character(1))
  ofiles <- ofiles[!is.na(ofiles)]
  if (length(ofiles)) normalizePath(ofiles[[length(ofiles)]], mustWork = TRUE) else NA_character_
})
script_dir   <- if (!is.na(script_path)) dirname(script_path) else getwd()
project_root <- normalizePath(file.path(script_dir, "..", ".."), mustWork = TRUE)
project_path <- function(...) file.path(project_root, ...)

cache_path <- Sys.getenv("CACHE_PATH", unset = project_path("trials_cache.rds"))
data_dir   <- Sys.getenv("DATA_DIR",   unset = project_path("data"))
out_path   <- file.path(data_dir, "trial_sponsors_raw.csv")

if (!file.exists(cache_path)) stop("Cache not found: ", cache_path)
if (!dir.exists(data_dir)) dir.create(data_dir, recursive = TRUE)

message("Reading cache: ", cache_path)
cache <- readRDS(cache_path)

# First sponsor's commercial flag from a register value: TRUE/FALSE strings,
# or "Commercial" / "Non-Commercial" text, possibly " / "-joined across
# sponsors. Anything else is NA.
parse_commercial_flag <- function(x) {
  first <- stringr::str_trim(sub(" / .*$", "", as.character(x)))
  dplyr::case_when(
    grepl("^(TRUE|T)$", first, ignore.case = TRUE)        ~ TRUE,
    grepl("^(FALSE|F)$", first, ignore.case = TRUE)       ~ FALSE,
    grepl("^Non[- ]?Commercial", first, ignore.case = TRUE) ~ FALSE,
    grepl("^Commercial", first, ignore.case = TRUE)       ~ TRUE,
    TRUE                                                  ~ NA)
}

extract_sponsor <- function(df) {
  df %>%
    dplyr::mutate(
      raw_sponsor = dplyr::coalesce(
        # EUCTR primary sponsor name
        if ("b1_sponsor.b11_name_of_sponsor" %in% names(df)) {
          .data[["b1_sponsor.b11_name_of_sponsor"]]
        } else NA_character_,
        # CTIS primary sponsor name
        if ("authorizedApplication.authorizedPartI.sponsors.organisation.name" %in% names(df)) {
          .data[["authorizedApplication.authorizedPartI.sponsors.organisation.name"]]
        } else NA_character_,
        # Prepared app cache fallback. Some flattened/cache rows already have a
        # sponsor_name even when the original source-specific field is absent.
        if ("sponsor_name" %in% names(df)) {
          .data[["sponsor_name"]]
        } else NA_character_
      ),
      # The FIRST sponsor's flag, in every register (EUCTR raw_sponsor is the
      # first sponsor too). CTIS `commercial` is the text "Commercial" /
      # "Non-Commercial", flattened with " / " when a trial has several
      # sponsors — as.logical() turned every one of those into NA, so CTIS
      # sponsor types came from the model alone (fixed v0.22.5).
      is_commercial = dplyr::coalesce(
        if ("authorizedApplication.authorizedPartI.sponsors.isCommercial" %in% names(df)) {
          parse_commercial_flag(.data[["authorizedApplication.authorizedPartI.sponsors.isCommercial"]])
        } else NA,
        if ("authorizedApplication.authorizedPartI.sponsors.commercial" %in% names(df)) {
          parse_commercial_flag(.data[["authorizedApplication.authorizedPartI.sponsors.commercial"]])
        } else NA,
        # EUCTR: "Commercial" → TRUE, "Non-Commercial" → FALSE
        if ("b1_sponsor.b31_and_b32_status_of_the_sponsor" %in% names(df)) {
          parse_commercial_flag(.data[["b1_sponsor.b31_and_b32_status_of_the_sponsor"]])
        } else NA
      )
    ) %>%
    dplyr::select(`_id`, raw_sponsor, is_commercial) %>%
    dplyr::filter(
      !is.na(raw_sponsor),
      nchar(stringr::str_trim(raw_sponsor)) > 0
    )
}

out <- extract_sponsor(cache) %>%
  dplyr::distinct(`_id`, .keep_all = TRUE)

# Joint sponsors: a string S_split.R decided names several sponsors becomes one
# row per sponsor ("University of Edinburgh / NHS Lothian" -> two rows), with
# the original kept in raw_sponsor_full. No decision file = no change.
source(file.path(script_dir, "split_apply.R"))
v2_dir <- Sys.getenv("SPONSOR_V2_DIR", unset = project_path("config", "sponsor_norm_v2"))
splits <- sponsor_split_read(sponsor_split_path(v2_dir))
n_trials <- nrow(out)
out <- sponsor_split_apply(out, splits)
if (!is.null(splits)) {
  n_split <- dplyr::n_distinct(out$`_id`[out$raw_sponsor != out$raw_sponsor_full])
  message(sprintf("Applied %d joint-sponsor split(s): %d trial(s) now have 2+ sponsor rows",
                  nrow(splits), n_split))
}

readr::write_csv(out, out_path)
message(sprintf(
  "Wrote %d trial sponsor rows for %d trials (%d unique sponsors, %d with commercial flag) to %s",
  nrow(out), n_trials,
  dplyr::n_distinct(out$raw_sponsor),
  sum(!is.na(out$is_commercial)),
  out_path
))
