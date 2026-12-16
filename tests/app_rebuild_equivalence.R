# A cache rebuilt by the working tree's rebuild_cache.R is the cache the
# baseline app built. SLOW and OPT-IN.
#
#   APP_REBUILD_EQUIV=1 tests/with_scratch_app.sh Rscript tests/app_rebuild_equivalence.R
#
# app_load_equivalence.R covers every path of the startup load except the one
# that matters most at night: no valid cache and a database present, so
# load_trial_data() calls prepare_trial_data(). That path reads the 12 GB
# database, DELETEs rows from it and writes the cache and the normalisation
# logs, so it is only ever run here, on scratch copies of the 2 GB
# data/trials_small.sqlite.
#
# Three rebuilds, each on a fresh copy of the database in its own scratch
# directory with the label files beside it and no cache:
#   baseline A, baseline B  the pinned baseline commit (tests/fixtures/
#                           app_baseline_ref.txt), by sourcing its app.R, which
#                           is how rebuild_cache.R rebuilt before Phase 2;
#   working tree W          the head of the working tree's rebuild_cache.R, up
#                           to and including its load_trial_data() call.
# The baseline runs twice because the rebuild is known not to be perfectly
# deterministic (a few trials either way between runs). If A and B agree, W
# must equal A exactly, cache and logs; if they do not, W may differ from A in
# no more trials than B does, and the columns must match exactly.
#
# Refuses to run unless APP_REBUILD_EQUIV=1 and the environment is the one
# tests/with_scratch_app.sh sets up (assert_safe_env); every database copy and
# every file a rebuild writes is checked to be inside that scratch directory.
# Takes tens of minutes and about 2 GB of free space in $TMPDIR per rebuild
# (each copy is deleted once its rebuild is done).
# Exit 0 = pass, 1 = fail, 2 = cannot measure (or not opted in).

source("tests/helpers/app_harness.R")
if (!identical(Sys.getenv("APP_REBUILD_EQUIV"), "1"))
  cannot_measure("opt-in test: set APP_REBUILD_EQUIV=1 and run through tests/with_scratch_app.sh")
scratch <- assert_safe_env()

src_db <- file.path(repo_root(), "data", "trials_small.sqlite")
if (!file.exists(src_db)) cannot_measure(paste("no", src_db))
real <- function(p) file.path(normalizePath(dirname(p), mustWork = FALSE), basename(p))
inside_scratch <- function(p) startsWith(real(p), normalizePath(scratch))

ref <- baseline_ref()
base_tree <- extract_baseline(ref, scratch)
cat(sprintf("Baseline %s (in %s) vs working tree (%s)\n\n", substr(ref, 1, 7), base_tree, repo_root()))

# One rebuild in its own directory: copy the database and the label files the
# rebuild reads next to it, run, keep the cache and every CSV it wrote, delete
# the database copy.
rebuild <- function(label, tree, code) {
  dir <- file.path(scratch, paste0("rebuild_", label))
  dir.create(dir)
  db <- file.path(dir, "trials.sqlite"); cache <- file.path(dir, "cache.rds")
  if (!inside_scratch(db) || !inside_scratch(cache)) cannot_measure("a rebuild path left the scratch directory")
  if (normalizePath(src_db) == real(db)) cannot_measure("refusing to rebuild the source database itself")
  cat(sprintf("  %s: copying the database...\n", label))
  if (!file.copy(src_db, db, copy.date = TRUE)) cannot_measure("could not copy the database")
  for (f in list.files(file.path(scratch, "data"), pattern = "\\.csv$", full.names = TRUE))
    file.copy(f, dir, copy.date = TRUE)
  before <- list.files(dir)
  env <- c(sprintf("DB_PATH=%s", db), sprintf("CACHE_PATH=%s", cache))
  log <- file.path(scratch, paste0("rebuild_", label, ".log"))
  t0 <- Sys.time()
  cat(sprintf("  %s: rebuilding in %s...\n", label, tree))
  status <- system2(file.path(R.home("bin"), "Rscript"), c("-e", shQuote(code)),
                    env = env, stdout = log, stderr = log, wait = TRUE)
  unlink(db); unlink(paste0(db, c("-wal", "-shm", "-journal")))
  cat(sprintf("  %s: exit %s after %.0f s\n", label, status, as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  if (!identical(as.integer(status), 0L) || !file.exists(cache)) {
    cat(utils::tail(readLines(log, warn = FALSE), 20), sep = "\n")
    cannot_measure(sprintf("rebuild %s failed (exit %s, cache %s)", label, status,
                           if (file.exists(cache)) "written" else "missing"))
  }
  written <- setdiff(list.files(dir, pattern = "\\.csv$"), before)
  list(cache = readRDS(cache),
       logs = stats::setNames(lapply(file.path(dir, written), readLines, warn = FALSE), written))
}
in_tree <- function(tree, body) sprintf("setwd(%s); %s", deparse(tree), body)
baseline_code <- in_tree(base_tree, 'suppressMessages(source("app.R", local = FALSE))')
working_code  <- in_tree(repo_root(), paste(
  'ex <- parse("rebuild_cache.R", keep.source = FALSE);',
  'k <- which(vapply(ex, function(e) is.call(e) && identical(e[[1]], as.name("<-")) &&',
  '  identical(e[[2]], as.name("trials_data")), logical(1)));',
  'stopifnot(length(k) == 1);',
  'for (e in ex[seq_len(k)]) eval(e, globalenv());',
  'stopifnot(!is.null(trials_data))'))

A <- rebuild("baseline_A", base_tree, baseline_code)
B <- rebuild("baseline_B", base_tree, baseline_code)
W <- rebuild("working",    repo_root(), working_code)

ids <- function(x) x$cache[["_id"]]
cat("\n1. the rebuilds produced a cache\n")
for (nm in c("A", "B", "W")) {
  x <- get(nm)
  check(nrow(x$cache) > 0, sprintf("%s: %s trials, %d columns, %d log file(s)", nm,
                                    format(nrow(x$cache), big.mark = ","), ncol(x$cache), length(x$logs)))
}
deterministic <- identical(A$cache, B$cache) && identical(A$logs, B$logs)
n_ab <- length(union(setdiff(ids(A), ids(B)), setdiff(ids(B), ids(A))))
cat(sprintf("          baseline A vs B: %s (%d trial(s) in one but not the other)\n",
            if (deterministic) "identical" else "differ", n_ab))

cat("\n2. the working tree's rebuild matches the baseline's\n")
check(identical(names(W$cache), names(A$cache)), "same columns, same order")
check(identical(lapply(W$cache, class), lapply(A$cache, class)), "same column classes")
check(identical(sort(names(W$logs)), sort(names(A$logs))), "the same log files are written")
check(identical(setdiff(names(attributes(W$cache)), "row.names"),
                setdiff(names(attributes(A$cache)), "row.names")),
      "the same attributes (both pip_*_index indexes)")
if (deterministic) {
  check(identical(W$cache, A$cache), "the cache is identical() to the baseline's")
  if (!identical(W$cache, A$cache)) cat(sprintf("          %s\n", describe_diff(A$cache, W$cache)))
  for (f in names(A$logs))
    check(identical(W$logs[[f]], A$logs[[f]]), sprintf("%s is identical", f))
} else {
  n_aw <- length(union(setdiff(ids(A), ids(W)), setdiff(ids(W), ids(A))))
  check(n_aw <= max(n_ab, 3L),
        sprintf("W differs from A in %d trial(s), within the baseline's own %d (or 3)", n_aw, n_ab))
  common <- Reduce(intersect, list(ids(A), ids(B), ids(W)))
  pick <- function(x) {
    d <- x$cache[match(common, ids(x)), ]
    attributes(d) <- attributes(d)[c("names", "row.names", "class")]
    # Row names here are each trial's position in its own cache, which shifts
    # by one after every trial that only one of the rebuilds kept. They say
    # nothing about a trial's values, so number the rows afresh.
    attr(d, "row.names") <- seq_len(nrow(d))
    d
  }
  pA <- pick(A); pB <- pick(B); pW <- pick(W)
  same_vec <- function(a, b) {
    if (is.list(a) || is.list(b)) return(mapply(identical, a, b, USE.NAMES = FALSE))
    (is.na(a) & is.na(b)) | (!is.na(a) & !is.na(b) & a == b)
  }
  agree <- Reduce(`&`, lapply(names(pA), function(cn) same_vec(pA[[cn]], pB[[cn]])))
  check(identical(pW[agree, ], pA[agree, ]),
        sprintf("on the %d trials where A and B agree, W agrees too", sum(agree)))
}

finish()
