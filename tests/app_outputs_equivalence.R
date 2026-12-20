# Every dashboard output renders the same before and after the refactor.
#
#   tests/with_scratch_app.sh Rscript tests/app_outputs_equivalence.R
#   APP_EQUIV_SET=full tests/with_scratch_app.sh Rscript tests/app_outputs_equivalence.R
#
# The refactor moves every output of the 7,000-line server into Shiny modules.
# An output wired to the wrong reactive, a filter applied in a different place
# or an id that lost its namespace still renders something, so only comparing
# the content catches it. The server of the pinned baseline commit
# (tests/fixtures/app_baseline_ref.txt) and of the working tree are each run
# with shiny::testServer on the same scratch data, for a set of input fixtures
# (filters, compare selections, Chart Builder settings, map metric; listed in
# tests/helpers/app_capture.R), and every output is read back: plotly and
# leaflet widgets as their JSON with per-render ids removed, HTML and text as
# they are, text downloads by their content. DT tables are rendered
# server-side, so the data frames given to DT::datatable() are recorded too and
# compared as a multiset (dimensions, column names, content hash).
#
# Inputs that moved into a module are mapped to their namespaced id through
# tests/fixtures/app_input_namespaces.csv. An output that is MEANT to change in
# a step (the sponsor-type charts in Phase 1) goes into
# tests/fixtures/app_outputs_allowlist.txt; an allowlisted output that turns
# out identical fails the test, so the list is emptied when the baseline pin
# moves.
#
# APP_EQUIV_SET=quick (default) runs four fixtures, full runs all of them. The
# baseline result is cached between runs, keyed on the commit and the inputs.
#
# Only ever run through tests/with_scratch_app.sh: sourcing app.R next to the
# real database rebuilds the cache and deletes database rows.
# Exit 0 = pass, 1 = fail, 2 = cannot measure.

source("tests/helpers/app_harness.R")
scratch <- assert_safe_env()
set <- Sys.getenv("APP_EQUIV_SET", "quick")
if (!set %in% c("quick", "full")) cannot_measure("APP_EQUIV_SET must be quick or full")

read_list <- function(p) {
  x <- trimws(sub("#.*$", "", readLines(p, warn = FALSE)))
  x[nzchar(x)]
}
allow <- read_list(file.path(repo_root(), "tests/fixtures/app_outputs_allowlist.txt"))
ns_csv <- file.path(repo_root(), "tests/fixtures/app_input_namespaces.csv")

ref <- baseline_ref()
base_tree <- extract_baseline(ref, scratch)
cat(sprintf("Baseline %s (in %s) vs working tree (%s), set %s, %d allowlisted output(s)\n\n",
            substr(ref, 1, 7), base_tree, repo_root(), set, length(allow)))

t0 <- Sys.time()
cat("Capturing the baseline\n")
# A baseline that already has the modules (R/mod_*.R) takes the namespaced
# input ids too, and its renderUI ids are mapped back the same way.
base_args <- if (length(list.files(file.path(base_tree, "R"), "^mod_.*[.]R$"))) ns_csv else character()
base <- run_capture(base_tree, "outputs", set, extra_args = base_args, key = ref)
cat("Capturing the working tree\n")
work <- run_capture(repo_root(), "outputs", set, extra_args = ns_csv)
cat(sprintf("        (captures took %.0f s)\n\n", as.numeric(difftime(Sys.time(), t0, units = "secs"))))

is_error <- function(v) is.character(v) && length(v) == 1 && grepl("^<[A-Za-z0-9._]+> ", v)
is_plotly <- function(v) is.list(v) && is.list(v$x) && !is.null(v$x$data) && !is.null(v$x$layout)
table_key <- function(t) paste(paste(t$dim, collapse = "x"), t$hash, paste(t$names, collapse = ","))

cat("1. both sides ran, in different code trees, and rendered real content\n")
check(basename(attr(base, "cwd")) == "baseline_tree" &&
        normalizePath(attr(work, "cwd")) == repo_root(),
      sprintf("baseline ran in %s, working tree in %s", attr(base, "cwd"), attr(work, "cwd")))
check(identical(names(base), names(work)), sprintf("both sides ran the same %d fixtures", length(base)))
for (fx in names(base)) {
  nb <- length(base[[fx]]$outputs); nw <- length(work[[fx]]$outputs)
  check(nb > 80 && nw > 80, sprintf("%s: %d / %d outputs captured (baseline / working tree)", fx, nb, nw))
  eb <- sum(vapply(base[[fx]]$outputs, is_error, logical(1)))
  ew <- sum(vapply(work[[fx]]$outputs, is_error, logical(1)))
  cat(sprintf("          %s: %d / %d outputs are errors (req() or invalid input)\n", fx, eb, ew))
}
if ("default" %in% names(work)) {
  for (side in c("baseline", "working tree")) {
    o <- (if (side == "baseline") base else work)$default
    np <- sum(vapply(o$outputs, is_plotly, logical(1)))
    check(np >= 10, sprintf("%s, default: %d plotly outputs carry data and a layout", side, np))
    check(length(o$tables) > 0, sprintf("%s, default: %d tables recorded from DT::datatable()", side, length(o$tables)))
  }
}

# Fixtures of the full set that only mean something if their inputs took.
for (side in c("baseline", "working tree")) {
  r <- if (side == "baseline") base else work
  if (!is.null(r$mononational))
    check(grepl("Single EEA country only ✓", r$mononational$outputs$mononational_btn_ui, fixed = TRUE),
          sprintf("%s, mononational: mono_btn switched the single-country filter on", side))
  if (!is.null(r$one_sponsor_portfolio))
    check(is_plotly(r$one_sponsor_portfolio$outputs$plot_sponsor_swimlane),
          sprintf("%s, one_sponsor_portfolio: the sponsor swimlane renders", side))
  if (!is.null(r$map_per_million))
    check(grepl('value="trials_per_million_children" checked', r$map_per_million$outputs$map_metric_ui, fixed = TRUE),
          sprintf("%s, map_per_million: the per-million map metric is selected", side))
}
# Working tree only (fixed after the first baseline pin): the Chart Builder
# per-million checkbox re-renders with its current value, not unticked.
if (!is.null(work$narrow_filters))
  check(grepl('<input id="explore_per_million" type="checkbox"[^>]*checked',
              paste(unlist(work$narrow_filters$outputs$explore_per_million_ui), collapse = " ")),
        "working tree, narrow_filters: the per-million checkbox keeps its ticked value when re-rendered")

cat("\n2. every output is the same on both sides\n")
allow_hit <- character()
for (fx in intersect(names(base), names(work))) {
  b <- base[[fx]]$outputs; w <- work[[fx]]$outputs
  only_b <- setdiff(names(b), names(w)); only_w <- setdiff(names(w), names(b))
  allow_hit <- c(allow_hit, intersect(c(only_b, only_w), allow))
  check(!length(setdiff(only_b, allow)), sprintf("%s: no output is missing from the working tree%s", fx,
        if (length(setdiff(only_b, allow))) paste0(" (missing: ", paste(setdiff(only_b, allow), collapse = ", "), ")") else ""))
  check(!length(setdiff(only_w, allow)), sprintf("%s: no output is new in the working tree%s", fx,
        if (length(setdiff(only_w, allow))) paste0(" (new: ", paste(setdiff(only_w, allow), collapse = ", "), ")") else ""))
  common <- intersect(names(b), names(w))
  differ <- common[!vapply(common, function(id) identical(b[[id]], w[[id]]), logical(1))]
  allow_hit <- c(allow_hit, intersect(differ, allow))
  bad <- setdiff(differ, allow)
  check(!length(bad), sprintf("%s: %d common outputs identical%s", fx, length(common) - length(differ),
        if (length(differ) - length(bad)) sprintf(" (+%d allowlisted that differ)", length(differ) - length(bad)) else ""))
  for (id in bad) cat(sprintf("          %s: %s\n", id, describe_diff(b[[id]], w[[id]])))

  # Tables credited to an allowlisted output are left out on both sides. A
  # DT output's own JSON can be identical while its table differs, so a
  # differing table also counts as that allowlisted output differing.
  tab_keys <- function(tabs, id)
    sort(unname(vapply(Filter(function(t) identical(t$output, id), tabs), table_key, character(1))))
  for (id in allow)
    if (!identical(tab_keys(base[[fx]]$tables, id), tab_keys(work[[fx]]$tables, id)))
      allow_hit <- c(allow_hit, id)
  keep <- function(tabs) Filter(function(t) !(t$output %in% allow), tabs)
  tb <- keep(base[[fx]]$tables); tw <- keep(work[[fx]]$tables)
  kb <- sort(vapply(tb, table_key, character(1))); kw <- sort(vapply(tw, table_key, character(1)))
  same_tables <- identical(unname(kb), unname(kw))
  check(same_tables, sprintf("%s: the %d tables given to DT::datatable() are the same", fx, length(kb)))
  if (!same_tables) {
    show <- function(tabs, keys) for (t in tabs[vapply(tabs, table_key, character(1)) %in% keys])
      cat(sprintf("            output %s: %s rows x %s cols\n", t$output, t$dim[1], t$dim[2]))
    cat("          only in the baseline:\n"); show(tb, setdiff(kb, kw))
    cat("          only in the working tree:\n"); show(tw, setdiff(kw, kb))
  }
}

if (length(allow)) {
  cat("\n3. the allowlist is not stale\n")
  for (id in allow)
    check(id %in% allow_hit, sprintf("allowlisted output '%s' differs or is missing in at least one fixture", id))
}

finish()
