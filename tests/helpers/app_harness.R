# Shared by the dashboard equivalence tests (tests/app_*_equivalence.R).
#
# The tests compare two copies of the code — a pinned BASELINE commit and the
# working tree — on the same scratch data. Each copy runs in its own Rscript
# process (tests/helpers/app_capture.R) and writes what it saw to a file; the
# test then compares the two files. They must not share an R session: the
# refactored app sources its R/ files into globalenv, so definitions from one
# copy would leak into the other and a difference could cancel out.

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}
finish <- function() {
  if (length(failures)) { cat(sprintf("\n%d check(s) FAILED\n", length(failures))); quit(status = 1) }
  cat("\nAll checks passed.\n"); quit(status = 0)
}
cannot_measure <- function(why) { cat("cannot measure: ", why, "\n", sep = ""); quit(status = 2) }

# Refuse to run anywhere a load could reach the real database or cache.
# tests/with_scratch_app.sh sets all of this up; this is the second lock.
assert_safe_env <- function() {
  scratch <- Sys.getenv("APP_SCRATCH_ROOT")
  db <- Sys.getenv("DB_PATH"); cache <- Sys.getenv("CACHE_PATH")
  # A file that does not exist is not resolved by normalizePath() (on macOS
  # $TMPDIR is under /var -> /private/var), so resolve its directory instead.
  real <- function(p) file.path(normalizePath(dirname(p), mustWork = FALSE), basename(p))
  under <- function(p) nzchar(scratch) && startsWith(real(p), normalizePath(scratch, mustWork = FALSE))
  problems <- c(
    if (!nzchar(scratch) || !dir.exists(scratch)) "APP_SCRATCH_ROOT is not set: run through tests/with_scratch_app.sh",
    if (!nzchar(db) || !under(db)) "DB_PATH is not inside the scratch directory",
    if (nzchar(db) && file.exists(db)) "DB_PATH exists: a load could rebuild the cache from it",
    if (!nzchar(cache) || !under(cache)) "CACHE_PATH is not inside the scratch directory",
    if (any(nzchar(Sys.getenv(c("SPONSOR_V2_DIR", "SUBSTANCE_V2_DIR", "DATA_DIR")))))
      "a rebuild environment (SPONSOR_V2_DIR / SUBSTANCE_V2_DIR / DATA_DIR) is set")
  if (length(problems)) cannot_measure(paste(problems, collapse = "; "))
  invisible(scratch)
}

repo_root <- function() normalizePath(Sys.getenv("APP_REPO_ROOT", unset = "."))

# The commit the working tree is compared against.
baseline_ref <- function() {
  ref <- trimws(readLines(file.path(repo_root(), "tests/fixtures/app_baseline_ref.txt"), warn = FALSE))
  ref <- ref[nzchar(ref) & !startsWith(ref, "#")][1]
  full <- suppressWarnings(system2("git", c("-C", repo_root(), "rev-parse", "--verify", "--quiet",
                                            paste0(ref, "^{commit}")), stdout = TRUE, stderr = FALSE))
  if (!length(full)) cannot_measure(paste("baseline commit not found:", ref))
  full
}

# The baseline's code, extracted read-only into the scratch directory.
extract_baseline <- function(ref, scratch) {
  dest <- file.path(scratch, "baseline_tree")
  if (dir.exists(dest)) return(dest)
  dir.create(dest)
  paths <- c("app.R", "R", "curation_app/R/field_spec.R", "rmarkdown")
  have <- system2("git", c("-C", repo_root(), "ls-tree", "-d", "--name-only", ref, "R"), stdout = TRUE)
  if (!length(have)) paths <- setdiff(paths, "R")
  cmd <- sprintf("git -C %s archive %s %s | tar -x -C %s", shQuote(repo_root()), ref,
                 paste(shQuote(paths), collapse = " "), shQuote(dest))
  if (system(cmd) != 0) cannot_measure("could not extract the baseline with git archive")
  dest
}

# Run the capture script in `tree` and return what it saved. `key`, when given,
# caches the result between runs: the baseline of a pinned commit on unchanged
# inputs never changes, and it is half of every run. `capture` is the script
# (tests/helpers/app_capture.R unless a test brings its own); it is part of the
# cache key.
run_capture <- function(tree, mode, set, extra_args = character(), key = NULL,
                        capture = "tests/helpers/app_capture.R") {
  capture <- file.path(repo_root(), capture)
  cache_file <- NULL
  if (!is.null(key)) {
    cache_dir <- file.path(dirname(Sys.getenv("APP_SCRATCH_ROOT")), "app_equivalence_baselines")
    dir.create(cache_dir, showWarnings = FALSE)
    inputs <- c(capture, file.path(repo_root(), Sys.getenv("APP_SCRATCH_CACHE", "trials_cache.rds")),
                list.files(file.path(Sys.getenv("APP_SCRATCH_ROOT"), c("data", "config")), full.names = TRUE),
                # A file passed to the capture (the namespace map) is hashed by
                # its contents, so editing it invalidates a cached baseline.
                extra_args[file.exists(extra_args)])
    # The date is part of the key: several outputs measure against Sys.Date()
    # (ongoing trials in the sponsor swimlane, overdue results), so a baseline
    # captured yesterday is not comparable with a working tree captured today.
    stamp <- rlang::hash(list(key, mode, set, unname(tools::md5sum(inputs)), Sys.Date()))
    cache_file <- file.path(cache_dir, paste0(stamp, ".rds"))
    if (file.exists(cache_file)) { cat("        (baseline taken from an earlier run)\n"); return(readRDS(cache_file)) }
  }
  out <- tempfile("capture_", tmpdir = Sys.getenv("APP_SCRATCH_ROOT"), fileext = ".rds")
  log <- paste0(out, ".log")
  cmd <- sprintf("cd %s && Rscript %s", shQuote(tree),
                 paste(shQuote(c(capture, mode, set, out, extra_args)), collapse = " "))
  status <- system(paste(cmd, ">", shQuote(log), "2>&1"))
  if (status != 0 || !file.exists(out)) {
    cat(tail(readLines(log, warn = FALSE), 25), sep = "\n")
    cannot_measure(sprintf("the capture run in %s failed (exit %s)", tree, status))
  }
  res <- readRDS(out)
  if (!is.null(cache_file)) saveRDS(res, cache_file)
  res
}

# A short description of how two captured values differ, for the failure text.
describe_diff <- function(a, b) {
  d <- tryCatch(all.equal(a, b), error = function(e) conditionMessage(e))
  if (isTRUE(d)) d <- "values differ only in attributes or type"
  out <- paste(utils::head(d, 3), collapse = " | ")
  # For text (messages, HTML, download contents) the first differing element
  # says more than "1 string mismatch".
  if (is.character(a) && is.character(b)) {
    n <- min(length(a), length(b))
    i <- which(a[seq_len(n)] != b[seq_len(n)] | is.na(a[seq_len(n)]) != is.na(b[seq_len(n)]))[1]
    if (is.na(i) && length(a) != length(b)) i <- n + 1L
    if (!is.na(i)) {
      clip <- function(s) if (is.na(s)) "<missing>" else if (nchar(s) > 160) paste0(substr(s, 1, 160), "...") else s
      out <- sprintf("%s\n            [%d] baseline: %s\n            [%d] working:  %s",
                     out, i, clip(a[i]), i, clip(b[i]))
    }
  }
  out
}
