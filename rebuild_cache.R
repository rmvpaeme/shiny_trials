# Rebuilds the RDS cache from the SQLite database.
# Run this after update_data.R to regenerate trials_cache.rds.
# Usage: Rscript rebuild_cache.R

message("=== Rebuilding RDS cache ===")

# Load the dashboard's data layer (R/, listed in R/load_all.R) and run the trial
# load. After update_data.R runs, the SQLite DB is newer than the cache, so
# load_trial_data() rebuilds and saves the .rds file; with a current cache it
# just reads it, and with no database it serves the stale cache. The data layer
# needs no Shiny: this script used to source app.R for these functions, which
# also loaded Shiny, plotly and leaflet and built the whole UI and server.
try(setwd("/shiny_trials/shiny_trials"), silent = TRUE)
suppressPackageStartupMessages({
  library(ctrdata)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(lubridate)
})
source("R/load_all.R")
source_files(DATA_LAYER_FILES)
trials_data <- tryCatch(load_trial_data(),
                        error = function(e) { message("Data load error: ", e$message); NULL })

rscript_bin <- function() {
  bin <- file.path(R.home("bin"), "Rscript")
  if (file.exists(bin)) bin else "Rscript"
}

run_pipeline <- function(export_script, build_script, label, extra_args = character()) {
  if (!file.exists(export_script) || !file.exists(build_script)) {
    warning(label, " scripts not found — skipping")
    return(invisible(FALSE))
  }
  status <- system2(rscript_bin(), export_script)
  if (!identical(status, 0L)) {
    warning(basename(export_script), " exited with status ", status)
    return(invisible(FALSE))
  }
  status <- system2(rscript_bin(), c(build_script, extra_args))
  if (!identical(status, 0L)) warning(basename(build_script), " exited with status ", status)
  invisible(identical(status, 0L))
}

# run_pipeline() swallows failures into warnings, which is right for the
# substance pipeline but useless when the caller has to branch. run_step()
# returns the status.
run_step <- function(script, args = character(), label = basename(script)) {
  if (!file.exists(script)) {
    message("SKIP  ", label, " — not found at ", script)
    return(127L)
  }
  status <- system2(rscript_bin(), c(script, args))
  if (!identical(status, 0L)) message(sprintf("      %s exited %s", label, status))
  invisible(status)
}

# ── Sponsor normalisation pipeline (v2) ───────────────────────────────────────
# Runs after the cache is on disk so 1_export_trial_sponsors.R can read it.
#
# E_emit.R replaced 3_build_sponsor_labels.R. Both write
# data/trial_sponsor_labels.csv, so leaving the old script here meant the next
# production rebuild would silently overwrite the v2 labels with old-pipeline
# output and undo the rewrite — with no error, because both "succeed".
#
# Only the deterministic tail runs here. A_block/B_mint/C_assign/D_consolidate
# cost money and need an API key, so they stay manual; E_emit just re-derives
# labels from the registry and assignments already on disk. New raw strings that
# appear since the last mint therefore arrive unassigned and are labelled from
# the raw name, which the diff reports rather than hides.
message("=== Building sponsor labels ===")
sp <- function(f) file.path("helper_scripts", "sponsor_norm_pipeline", f)

# Four steps, each branching on the previous one. The governing rule: a sponsor
# hiccup must never cost the data refresh, but it must never look like success
# either — so this block always leaves rebuild_cache.R exiting 0 and reports
# failure through a sentinel file the deploy script tests for.
st_export <- run_step(sp("1_export_trial_sponsors.R"), label = "1_export")

if (!identical(st_export, 0L)) {
  message("*** SPONSOR NIGHTLY FAILED — 1_export did not produce the raw corpus ***")
} else {
  # Resolves strings the registry has never seen. Exits 0 and makes no API call
  # on a normal night; see its header for the exit codes.
  st_new <- run_step(sp("N_nightly_resolve.R"), label = "N_nightly_resolve")
  if (!identical(st_new, 0L)) {
    message(sprintf(
      "*** SPONSOR NIGHTLY FAILED (exit %s) — see N_nightly_runs.csv ***", st_new))
  }

  # Human decisions land BETWEEN the model's pass and the gate, deliberately.
  # N_nightly_resolve assigns strings the registry has never seen; a reviewer's
  # pin must then overwrite whatever it decided, and the gate must measure the
  # final state rather than an intermediate one. Never aborts: export.R exits 0
  # on every failure path and reports through its own sentinel.
  run_step("curation_app/export.R", c("--domain=sponsor", "--write"),
           label = "curation export (sponsor)")

  # Gate BEFORE writing. A regression here means last night's labels are better
  # than tonight's, so keep them: unresolved strings degrade to their raw name,
  # which is visible, rather than to a wrong canonical, which is not.
  st_gate <- run_step(sp("E_emit.R"), c("--diff-only", "--assert-no-regressions"),
                      label = "E_emit gate")
  if (identical(st_gate, 0L)) {
    run_step(sp("E_emit.R"), label = "E_emit")
  } else if (identical(st_gate, 2L)) {
    # 2 = the gate could not measure (no baseline). Still write: good labels are
    # better than stale ones while a one-off setup step is outstanding. But raise
    # the sentinel so the deploy exits non-zero and it actually gets fixed,
    # rather than the gate quietly never running again.
    message("*** SPONSOR REGRESSION GATE DID NOT RUN — no baseline. ",
            "Labels written anyway; create a baseline (see E_emit output). ***")
    run_step(sp("E_emit.R"), label = "E_emit")
    sentinel <- file.path(dirname(DB_PATH), ".sponsor_nightly_failed")
    writeLines(sprintf("%s gate=2 no regression baseline", Sys.time()), sentinel)
  } else {
    message("*** SPONSOR LABELS NOT WRITTEN — regression gate failed; ",
            "keeping the previous data/trial_sponsor_labels.csv ***")
  }
}
message("=== Sponsor labels build complete ===")

# ── Substance normalisation pipeline (v2) ────────────────────────────────────
# Runs after the cache is on disk so 1_export_trial_substances.R can read it.
#
# E_emit.R replaced 3_build_substance_labels.R. Both write
# data/trial_substance_labels.csv, so leaving the v1 script wired here would mean
# the next production rebuild silently overwrites the v2 labels with old-pipeline
# output and undoes the rewrite — with no error, because both "succeed". Exactly
# the trap documented for sponsors above; substances sat in it until 2026-08-21.
#
# Only the deterministic tail runs here. A_resolve/B_assign/C_mint/D_consolidate
# cost money and need an API key, so they stay manual; E_emit just re-derives
# labels from the registry and assignments already on disk.
#
# N_nightly_resolve.R below handles strings that appear after the last mint.
# Because v2 drops v1's raw-string fallback, anything it leaves unresolved gets
# NO label rather than a junk one, and the regression gate is what stops that
# going unnoticed.
message("=== Building substance labels ===")
sb <- function(f) file.path("helper_scripts", "substance_norm_pipeline_v2", f)

st_sub_export <- run_step(sb("1_export_trial_substances.R"), label = "1_export (substance)")

if (!identical(st_sub_export, 0L)) {
  message("*** SUBSTANCE BUILD FAILED — 1_export did not produce the raw corpus ***")
} else {
  # Resolve strings the registry has never seen. Its own deterministic pass
  # handles most of them free (measured: 44% of a nightly delta matched
  # ChEMBL/EPAR outright); only the remainder reaches the API, under a per-run
  # ceiling and budget. Exits 0 and makes no API call on a quiet night.
  st_sub_new <- run_step(sb("N_nightly_resolve.R"), label = "N_nightly_resolve (substance)")
  if (!identical(st_sub_new, 0L)) {
    message(sprintf(
      "*** SUBSTANCE NIGHTLY RESOLVE exited %s — see N_nightly_runs.csv ***", st_sub_new))
  }

  run_step("curation_app/export.R", c("--domain=substance", "--write"),
           label = "curation export (substance)")

  # Gate BEFORE writing, same rule as sponsors: a regression means last night's
  # labels are better than tonight's, so keep them.
  st_sub_gate <- run_step(sb("E_emit.R"), c("--diff-only", "--assert-no-regressions"),
                          label = "E_emit gate (substance)")
  if (identical(st_sub_gate, 0L)) {
    run_step(sb("E_emit.R"), label = "E_emit (substance)")
  } else if (identical(st_sub_gate, 2L)) {
    # 2 = could not measure (no baseline). Write anyway, but raise the sentinel so
    # the deploy exits non-zero and the baseline actually gets created, rather
    # than the gate quietly never running again.
    message("*** SUBSTANCE REGRESSION GATE DID NOT RUN — no baseline. ",
            "Labels written anyway; create a baseline (see E_emit output). ***")
    run_step(sb("E_emit.R"), label = "E_emit (substance)")
    sentinel <- file.path(dirname(DB_PATH), ".substance_nightly_failed")
    writeLines(sprintf("%s gate=2 no regression baseline", Sys.time()), sentinel)
  } else {
    # "Keep last night's labels" is only a safe hold if last night's labels are
    # actually on disk. On the first server rebuild after the v2 switch they are
    # not: the gate has blocked every run, so the file has never been written.
    # The app then falls back to raw DIMP_inn_name strings (prepare_trial_data()
    # in R/data_prep.R) and the substance search aliases go dark, because both
    # read files E_emit did not write. That is a degraded deploy wearing the message of a safe one.
    labels_path <- file.path(dirname(DB_PATH), "trial_substance_labels.csv")
    if (file.exists(labels_path)) {
      message("*** SUBSTANCE LABELS NOT WRITTEN — regression gate failed; ",
              "keeping the previous data/trial_substance_labels.csv ***")
    } else {
      message("*** SUBSTANCE LABELS NOT WRITTEN — regression gate failed AND there ",
              "is no previous data/trial_substance_labels.csv to keep. The app will ",
              "fall back to raw register strings; clear the backlog with ",
              "N_nightly_resolve.R. ***")
      sentinel <- file.path(dirname(DB_PATH), ".substance_nightly_failed")
      writeLines(sprintf("%s gate=%s and no labels on disk", Sys.time(), st_sub_gate),
                 sentinel)
    }
  }
}
message("=== Substance labels build complete ===")

# Per-trial overrides, written before the cache refresh below re-reads them
# through attach_trial_overrides().
run_step("curation_app/export.R", c("--domain=trial", "--write"),
         label = "curation export (trial overrides)")

message("=== Refreshing cache with latest substance/sponsor labels and PIP helpers ===")
tryCatch({
  if (!file.exists(CACHE_PATH))
    stop("Cache not found at ", CACHE_PATH)
  d <- readRDS(CACHE_PATH)
  substance_labels_path <- file.path(dirname(DB_PATH), "trial_substance_labels.csv")
  if (file.exists(substance_labels_path)) {
    d <- dplyr::select(d, -dplyr::any_of("substance_label"))
    sub_labels <- readr::read_csv(substance_labels_path, show_col_types = FALSE,
                                  col_types = readr::cols(
                                    `_id` = readr::col_character(),
                                    substance_label = readr::col_character()))
    d <- dplyr::left_join(d, sub_labels, by = "_id")
  }
  # Use the app's own precedence (R/labels.R) rather than a second copy of it.
  #
  # This block used to re-derive sponsor_label as coalesce(sponsor_clean,
  # sponsor_name), which is attach_sponsor_labels() minus the human-curation
  # layer. load_trial_data() re-applies the real rule at app start, so the app
  # was right — but rmarkdown/preprocessing.Rmd reads this saved cache directly
  # and therefore audited labels the app never shows. One rule, one place.
  d <- attach_sponsor_labels(d, dirname(DB_PATH))
  d <- attach_trial_overrides(d)
  d <- add_pip_analysis_cache(d)
  saveRDS(d, CACHE_PATH)
  message("=== Cache PIP helper refresh complete ===")
}, error = function(e) {
  message("WARNING: cache PIP helper refresh failed — ", conditionMessage(e))
})

message("=== Cache rebuild complete ===")

# ── Regenerate preprocessing report ──────────────────────────────────────────
# Knit rmarkdown/preprocessing.Rmd against the freshly rebuilt cache and write the
# self-contained HTML to www/ so the Shiny app can serve it from the About tab.
render_preprocessing <- identical(Sys.getenv("RENDER_PREPROCESSING", unset = "auto"), "true") ||
  (identical(Sys.getenv("RENDER_PREPROCESSING", unset = "auto"), "auto") &&
     identical(Sys.getenv("CACHE_PATH", unset = "trials_cache.rds"), "trials_cache.rds"))

if (!render_preprocessing) {
  message("=== Skipping preprocessing report for non-standard CACHE_PATH ===")
} else {
  message("=== Regenerating preprocessing report ===")
  tryCatch({
    if (!requireNamespace("rmarkdown", quietly = TRUE))
      stop("rmarkdown package not available")
    preprocessing_path <- file.path("rmarkdown", "preprocessing.Rmd")
    if (!file.exists(preprocessing_path))
      stop("rmarkdown/preprocessing.Rmd not found")

    # Rscript launched from cron/CLI doesn't inherit RStudio's pandoc.
    # Search known locations and expose the first one found.
    if (!rmarkdown::pandoc_available()) {
      pandoc_search <- c(
        Sys.getenv("RSTUDIO_PANDOC"),
        "/Applications/RStudio.app/Contents/Resources/app/quarto/bin/tools",
        "/Applications/RStudio.app/Contents/MacOS/pandoc",
        "/usr/local/bin",
        "/opt/homebrew/bin",
        "/usr/bin"
      )
      pandoc_search <- pandoc_search[nzchar(pandoc_search)]
      has_pandoc <- function(d) file.exists(file.path(d, "pandoc"))
      found <- Filter(has_pandoc, pandoc_search)
      if (length(found) == 0L)
        stop("pandoc not found; install pandoc or run from RStudio")
      Sys.setenv(RSTUDIO_PANDOC = found[[1L]])
      message("Using pandoc from: ", found[[1L]])
    }

    if (!dir.exists("www")) dir.create("www")
    rmarkdown::render(
      input       = preprocessing_path,
      output_file = "preprocessing.html",
      output_dir  = normalizePath("www", mustWork = TRUE),
      params      = list(
        cache_path = "trials_cache.rds",
        log_dir = "data"
      ),
      knit_root_dir = getwd(),
      # Render in its OWN environment. render() defaults to parent.frame(), which
      # dumps every object the Rmd creates — ~100 of them, including the helper
      # `%||%` — into this script's environment. Something walking the globals at
      # session end then hits parse(text = "%||%"), which is not a parseable
      # expression, and Rscript exits non-zero AFTER the cache, the labels and the
      # report have all been written successfully. The nightly reads that exit
      # code, so a cosmetic leak became a reported deploy failure.
      envir       = new.env(parent = globalenv()),
      quiet       = TRUE
    )
    message("=== Preprocessing report written to www/preprocessing.html ===")
  }, error = function(e) {
    message("WARNING: preprocessing report generation failed — ", conditionMessage(e))
    message("         Cache rebuild was successful; report will be stale until next run.")
  })
}
