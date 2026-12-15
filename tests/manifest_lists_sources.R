# manifest.json lists every file the dashboard sources, with its current
# checksum, and no dev-only package.
#
#   Rscript tests/manifest_lists_sources.R
#
# Posit Connect Cloud deploys the dashboard from manifest.json, and a file that
# is not listed there is assumed not to reach the server. A missing R/ file
# stops the app at startup (app.R sources it); a missing
# R/_disable_autoload.R lets Shiny source R/*.R alphabetically before app.R has
# attached its packages; a missing config/population_by_year.csv makes the
# per-million rates fall back to the static EU_CHILD_POP snapshot, silently.
#
# The checksums are md5 of the file as committed, the form rsconnect writes. A
# file edited without updating its checksum fails here, so the manifest cannot
# drift from the code it describes.
#
# shinytest2 and chromote are development tools for tests/e2e/ only; in the
# manifest they would be installed on the server for nothing.
#
# Exit 0 = pass, 1 = fail.

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}

man <- jsonlite::fromJSON("manifest.json", simplifyVector = FALSE)
layer <- new.env()
sys.source("R/load_all.R", envir = layer)

cat("1. every sourced file is listed with its current checksum\n")
must <- c("R/_disable_autoload.R", "R/load_all.R", "config/population_by_year.csv",
          layer$DATA_LAYER_FILES, layer$APP_LAYER_FILES)
for (f in must) {
  listed <- man$files[[f]]
  actual <- if (file.exists(f)) unname(tools::md5sum(f)) else NA_character_
  if (is.null(listed)) check(FALSE, sprintf("%s is in manifest.json", f))
  else check(identical(listed$checksum, actual),
             sprintf("%s is in manifest.json with its current checksum%s", f,
                     if (!identical(listed$checksum, actual))
                       sprintf(" (manifest %s, file %s)", listed$checksum, actual) else ""))
}
# Needed to start the app as well; their checksums are not policed here.
for (f in c("app.R", "curation_app/R/field_spec.R"))
  check(!is.null(man$files[[f]]), sprintf("%s is in manifest.json", f))
listed_r <- grep("^R/", names(man$files), value = TRUE)
stale <- setdiff(listed_r, must)
check(!length(stale), sprintf("manifest.json lists no R/ file that is not loaded%s",
                              if (length(stale)) paste0(" (", paste(stale, collapse = ", "), ")") else ""))

cat("\n2. no dev-only package is deployed\n")
for (p in c("shinytest2", "chromote"))
  check(!p %in% names(man$packages), sprintf("%s is not in manifest.json's packages", p))

cat("\n")
if (length(failures)) { cat(sprintf("%d check(s) failed\n", length(failures))); quit(save = "no", status = 1L) }
cat("all checks passed\n")
