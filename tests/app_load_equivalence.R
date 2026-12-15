# The startup data load gives the same result before and after the refactor.
#
#   tests/with_scratch_app.sh Rscript tests/app_load_equivalence.R
#   APP_EQUIV_SET=full tests/with_scratch_app.sh Rscript tests/app_load_equivalence.R
#
# The refactor moves the load (load_trial_data(), the label attachment, the
# ledger and override handling, the alias tables) out of app.R into R/. Moving
# code that silently tolerates missing files and columns is where a fallback
# gets lost without anything failing: the app still starts, with a label
# missing. So the load is run by the pinned baseline commit
# (tests/fixtures/app_baseline_ref.txt) and by the working tree on the same
# scratch data, in several data scenarios (sidecar files absent, older column
# sets, a ledger, overrides, the legacy caches), and everything the load leaves
# behind must be identical(): the trial table with its two pip_*_index
# attributes, both alias tables, the review queue, the error (if any) and the
# messages printed while loading.
#
# APP_EQUIV_SET=quick (default) runs five scenarios on the main cache plus the
# plain load of each legacy cache; full runs every scenario
# (tests/helpers/app_capture.R lists them). The baseline result is cached
# between runs, keyed on the commit and the input files.
#
# Only ever run through tests/with_scratch_app.sh: sourcing app.R next to the
# real database rebuilds the cache and deletes database rows.
# Exit 0 = pass, 1 = fail, 2 = cannot measure.

source("tests/helpers/app_harness.R")
scratch <- assert_safe_env()
set <- Sys.getenv("APP_EQUIV_SET", "quick")
if (!set %in% c("quick", "full")) cannot_measure("APP_EQUIV_SET must be quick or full")

ref  <- baseline_ref()
base_tree <- extract_baseline(ref, scratch)
cat(sprintf("Baseline %s (in %s) vs working tree (%s), set %s\n\n",
            substr(ref, 1, 7), base_tree, repo_root(), set))

t0 <- Sys.time()
cat("Capturing the baseline\n")
base <- run_capture(base_tree, "load", set, key = ref)
cat("Capturing the working tree\n")
work <- run_capture(repo_root(), "load", set)
cat(sprintf("        (captures took %.0f s)\n\n", as.numeric(difftime(Sys.time(), t0, units = "secs"))))

cat("1. the scenarios are the same and the load is not vacuous\n")
check(identical(names(base), names(work)), sprintf("both sides ran the same %d scenarios", length(base)))
main <- grep(" / current$", names(base), value = TRUE)[1]
for (side in c("baseline", "working tree")) {
  r <- if (side == "baseline") base else work
  td <- r[[main]]$trials_data
  check(!is.null(td) && nrow(td) > 0,
        sprintf("%s: '%s' loads %s trials", side, main, if (is.null(td)) "no" else format(nrow(td), big.mark = ",")))
}
cache_of <- sub(" / .*$", "", main)
scen <- function(s) work[[paste(cache_of, s, sep = " / ")]]
cur <- scen("current")
check(!is.null(attr(cur$trials_data, "pip_trial_substance_index")) &&
        !is.null(attr(cur$trials_data, "pip_decision_substance_index")),
      "current: the trial table carries both pip_*_index attributes")
if (!is.null(m <- scen("labels_multi_row")))
  check(any(grepl("; ", m$trials_data$sponsor_label, fixed = TRUE)),
        "labels_multi_row: at least one trial gets two sponsors joined by '; '")
if (!is.null(m <- scen("no_sidecars")))
  check(!is.null(m$trials_data) && "sponsor_type" %in% names(m$trials_data) &&
          all(is.na(m$trials_data$sponsor_type)),
        "no_sidecars: every sponsor_type is NA without the labels file")
for (s in grep("^(ledger|overrides)_", sub("^.* / ", "", names(work)), value = TRUE)) {
  if (s == "overrides_missing_required_column" || s == "overrides_denied_columns") next
  check(!identical(scen(s)$trials_data, cur$trials_data),
        sprintf("%s: the trial table differs from 'current' (the scenario took effect)", s))
}

cat("\n2. every scenario loads identically on both sides\n")
parts <- c("trials_data", "substance_aliases", "sponsor_aliases", "sponsor_review_queue",
           "source_error", "messages")
for (nm in intersect(names(base), names(work))) {
  b <- base[[nm]]; w <- work[[nm]]
  same <- vapply(parts, function(p) identical(b[[p]], w[[p]]), logical(1))
  # identical() already compares attributes; the two PIP indexes are named so
  # that a failure says which one moved.
  pip <- c("pip_trial_substance_index", "pip_decision_substance_index")
  pip_same <- vapply(pip, function(a) identical(attr(b$trials_data, a), attr(w$trials_data, a)), logical(1))
  ok <- all(same) && all(pip_same)
  extra <- if (!is.null(b$trials_data)) sprintf(" (%s rows)", format(nrow(b$trials_data), big.mark = ",")) else ""
  check(ok, paste0(nm, extra))
  if (!ok) {
    for (p in parts[!same]) cat(sprintf("          %s: %s\n", p, describe_diff(b[[p]], w[[p]])))
    for (a in pip[!pip_same]) cat(sprintf("          attr %s differs\n", a))
  }
  if (!is.null(b$source_error)) cat(sprintf("          (both sides: load error '%s')\n", b$source_error))
}

finish()
