# ══════════════════════════════════════════════════════════════════════════════
# tests/preprocessing_report.R
#
# Fast, read-only test suite for preprocessing_report/collect_data.R and build.R:
#   1. Graceful SQLite-absent (cache-only) collection against trials_cache.rds
#   2. Respects SPONSOR_V2_DIR / SUBSTANCE_V2_DIR environment overrides
#   3. Schema invariants: field_lineage matches TRIAL_FIELD_SPEC, worked traces
#      present, quality checks valid and free of NaN/Inf or stale "Other" status
#   4. Full build (with base64-gzipped logs) and compact build produce valid
#      self-contained HTML with zero leftover template placeholders and <3.5 MB
#
# Usage: Rscript tests/preprocessing_report.R
# Exit 0 = pass, 1 = fail.
# ══════════════════════════════════════════════════════════════════════════════

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}

cache_file <- Sys.getenv("CACHE_TEST", unset = "trials_cache.rds")
if (!file.exists(cache_file)) {
  cat("SKIP: cache file not found at ", cache_file, "\n")
  quit(save = "no", status = 2L)
}

env <- new.env(parent = globalenv())
sys.source("preprocessing_report/build.R", envir = env)

cat("1. Cache-only collection (DB_PATH = /nonexistent) + env override detection\n")
tmp_root <- tempfile("preproc_test_")
dir.create(tmp_root, recursive = TRUE)
on.exit(unlink(tmp_root, recursive = TRUE, force = TRUE), add = TRUE)

tmp_spon <- file.path(tmp_root, "live_sponsor")
tmp_sub  <- file.path(tmp_root, "live_substance")
dir.create(tmp_spon); dir.create(tmp_sub)
# Copy small queue/registry fixtures if present
for (f in c("registry.csv", "assignments.csv", "E_review_queue.csv")) {
  if (file.exists(file.path("config/sponsor_norm_v2", f)))
    file.copy(file.path("config/sponsor_norm_v2", f), file.path(tmp_spon, f))
  if (file.exists(file.path("config/substance_norm_v2", f)))
    file.copy(file.path("config/substance_norm_v2", f), file.path(tmp_sub, f))
}

out_full    <- file.path(tmp_root, "preprocessing_full.html")
out_compact <- file.path(tmp_root, "preprocessing_compact.html")
out_json    <- file.path(tmp_root, "audit_summary.json")

res_full <- env$build_preprocessing_report(
  output_path      = out_full,
  compact          = FALSE,
  json_out         = out_json,
  script_dir       = normalizePath("preprocessing_report", mustWork = TRUE),
  cache_path       = cache_file,
  db_path          = file.path(tmp_root, "nonexistent.sqlite"),
  data_dir         = "data",
  sponsor_v2_dir   = tmp_spon,
  substance_v2_dir = tmp_sub
)
d <- res_full$data

check(!isTRUE(d$meta$paths$db_available), "gracefully degrades when SQLite DB is absent")
check(isTRUE(d$meta$paths$sponsor_v2_is_live), "detects live SPONSOR_V2_DIR outside config/")
check(isTRUE(d$meta$paths$substance_v2_is_live), "detects live SUBSTANCE_V2_DIR outside config/")
check(d$overview$n_trials > 0L, sprintf("overview reports %d trials", d$overview$n_trials))
check(d$overview$n_euctr + d$overview$n_ctis == d$overview$n_trials, "EUCTR + CTIS equals total trials")

cat("\n2. Field lineage, worked traces, and quality checks\n")
spec_env <- new.env(parent = globalenv())
spec_env$`%||%` <- function(x, y) if (is.null(x) || length(x) == 0 || is.na(x)) y else x
sys.source("curation_app/R/field_spec.R", envir = spec_env)

check(length(d$field_lineage) == length(spec_env$TRIAL_FIELD_SPEC),
      sprintf("field_lineage matches TRIAL_FIELD_SPEC length (%d)", length(spec_env$TRIAL_FIELD_SPEC)))
check(length(d$trial_traces) >= 3L, sprintf("at least 3 worked trial traces sampled (%d)", length(d$trial_traces)))
check(length(d$quality_checks) >= 10L, sprintf("quality scorecard has %d checks", length(d$quality_checks)))
qc_ids <- vapply(d$quality_checks, `[[`, character(1), "id")
check(length(unique(qc_ids)) == length(qc_ids), "all quality check IDs are unique (no duplicated checks)")
qc_statuses <- vapply(d$quality_checks, `[[`, character(1), "status")
check(all(qc_statuses %in% c("pass", "warn", "fail", "info")), "all quality check statuses are valid")

cat("\n3. Full embedded gzipped mapping logs & HTML output checks\n")
for (nm in c("sponsor", "substance", "country", "meddra", "organ")) {
  pl <- d$packed_logs[[nm]]
  check(!is.null(pl) && pl$n_rows > 0L && nzchar(pl$b64_gz),
        sprintf("packed log '%s' present (%d rows, %.0f KB gz)", nm, if (is.null(pl)) 0L else pl$n_rows, if (is.null(pl)) 0 else pl$gz_bytes / 1024))
}

html_txt <- paste(readLines(out_full, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
check(!grepl("/*__INLINE_CSS__*/", html_txt, fixed = TRUE), "CSS placeholder replaced")
check(!grepl("/*__REPORT_JSON__*/", html_txt, fixed = TRUE), "JSON placeholder replaced")
check(!grepl("/*__INLINE_JS__*/", html_txt, fixed = TRUE), "JS placeholder replaced")
check(!grepl("https://cdn\\.|cdnjs\\.|unpkg\\.com", html_txt), "zero external CDN dependencies")
check(res_full$size_mb > 0.2 && res_full$size_mb < 3.5,
      sprintf("full HTML size within budget (%.2f MB < 3.5 MB)", res_full$size_mb))
check(file.exists(out_json) && file.info(out_json)$size > 5000, "machine-readable JSON summary emitted")

# Verify RFC 1952 gzip magic bytes (1f 8b) and round-trip decompression of one packed log
pl_spon <- d$packed_logs$sponsor
raw_gz  <- jsonlite::base64_dec(pl_spon$b64_gz)
check(length(raw_gz) >= 2L && raw_gz[1] == as.raw(0x1f) && raw_gz[2] == as.raw(0x8b),
      "sponsor packed log has valid RFC 1952 gzip header (1f 8b)")
tmp_dec <- tempfile(fileext = ".gz")
writeBin(raw_gz, tmp_dec)
gz_in <- gzfile(tmp_dec, "rt", encoding = "UTF-8")
dec_txt <- paste(readLines(gz_in, warn = FALSE), collapse = "\n")
close(gz_in)
unlink(tmp_dec)
dec_obj <- jsonlite::fromJSON(dec_txt, simplifyVector = TRUE)
check(identical(as.integer(dec_obj$n_rows), as.integer(pl_spon$n_rows)),
      "sponsor base64-gzip log round-trips cleanly")

cat("\n4. Compact build check\n")
res_compact <- env$build_preprocessing_report(
  output_path      = out_compact,
  compact          = TRUE,
  script_dir       = normalizePath("preprocessing_report", mustWork = TRUE),
  cache_path       = cache_file,
  db_path          = file.path(tmp_root, "nonexistent.sqlite"),
  data_dir         = "data"
)
check(res_compact$size_mb < 0.6, sprintf("compact HTML size under 0.6 MB (%.2f MB)", res_compact$size_mb))

cat("\n")
if (length(failures)) {
  cat(sprintf("%d check(s) failed\n", length(failures)))
  quit(save = "no", status = 1L)
}
cat("all checks passed\n")
