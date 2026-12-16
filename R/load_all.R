# The R/ files of the dashboard, in the order they are loaded, and the loop
# that loads them.
#
#   source("R/load_all.R")
#   source_files(DATA_LAYER_FILES)    # app.R, rebuild_cache.R, tests
#   source_files(APP_LAYER_FILES)     # app.R only
#
# ── One load path ─────────────────────────────────────────────────────────────
#
# Shiny would otherwise source every R/*.R file itself, alphabetically, before
# app.R has attached its packages. R/_disable_autoload.R switches that off, so
# these lists are the only way a file gets loaded, and a file that is in R/ but
# in neither list is not loaded at all (tests/app_deploy_scope.R fails on one).
#
# ── Why plain source() ────────────────────────────────────────────────────────
#
# source() defaults to local = FALSE and evaluates each file into globalenv().
# app.R's own top level is NOT globalenv: Shiny, even under a local runApp(),
# and Posit Connect evaluate the app file in an environment of its own. So a
# function defined in one of these files cannot see anything app.R assigns —
# not trials_data, not the alias tables, not a constant. Whatever such a
# function needs is either an argument or defined in a file listed here (the
# rule curation_app/R/util.R states for the curation app).
#
# library() calls stay in the entry points (app.R, rebuild_cache.R), so each
# says what it attaches; the data layer needs ctrdata, dplyr, tidyr, stringr
# and lubridate, and no Shiny.
#
# Every file listed here must also be listed in manifest.json, or Posit does
# not bundle it (tests/manifest_lists_sources.R).

# Loaded by app.R, rebuild_cache.R and tests. No Shiny.
DATA_LAYER_FILES <- c(
  "R/config.R",
  "R/derive.R",
  "R/meddra.R",
  "R/pip.R",
  "R/countries.R",
  "R/labels.R",
  "R/choices.R",
  "R/filters.R",
  "R/data_prep.R",
  "R/cache.R",
  "R/startup.R"
)

# Loaded by app.R only, after the data layer.
APP_LAYER_FILES <- c(
  "R/theme.R",
  "R/trial_modal.R",
  "R/ui_assets.R",
  "R/ui_helpers.R",
  "R/sidebar.R",
  "R/reports.R",
  # One Shiny module per tab: <tab>_ui(id) / <tab>_server(id, ...).
  "R/mod_about.R",
  "R/mod_therapeutic.R",
  "R/mod_geography.R",
  "R/mod_phase.R",
  "R/mod_pip.R",
  "R/mod_substances.R",
  "R/mod_general_stats.R",
  "R/mod_migration.R",
  "R/mod_compliance.R",
  "R/mod_data_explorer.R",
  "R/mod_overview.R",
  "R/mod_map.R",
  "R/mod_chartbuilder.R",
  "R/mod_sponsors.R",
  "R/mod_compare.R"
)

source_files <- function(files) {
  for (f in files) source(f)
  invisible(files)
}
