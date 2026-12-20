# The server sends the same input updates before and after the refactor.
#
#   tests/with_scratch_app.sh Rscript tests/app_update_messages.R
#
# The sidebar's choices, a restored ?f= link or filter file, "Reset all", the
# KPI cards and the presets all work by sending update messages to inputs
# (updateSelectizeInput(), updateDateRangeInput(), updateTabItems(), ...).
# Which messages go out, for which input and in which order decides what the
# browser ends up showing: selectize, for one, applies a selection only
# together with the choices of the LAST update an input receives (see
# filters_server() in R/sidebar.R). The output test (app_outputs_equivalence.R)
# sets inputs directly and never sees these messages.
#
# The refactor moves update calls between observers: the Chart Builder module
# took over the updates of explore_x and explore_group, which used to be sent
# by the sidebar's choices observer, so the browser now receives them after the
# sidebar's own updates of that startup flush instead of right after the six
# choice updates. This test records every message the pinned baseline
# (tests/fixtures/app_baseline_ref.txt) and the working tree send, at startup
# (plain, with other Chart Builder axes, and from each recorded ?f= link in
# tests/fixtures/filter_state/), after a filter change, each KPI card, each
# preset, "Include them" (Not Authorised), "Reset all", a quick-start card and
# loading each recorded filter file (tests/helpers/app_update_capture.R).
# Required, for every event:
#   - every input receives the same messages, in the same order;
#   - the messages to the sidebar and the tab menu (every input but the two
#     Chart Builder axes) come in the same order relative to each other.
# Whether the two Chart Builder axes kept their place among the others is
# printed, not required: nothing reads one input's update to decide another's.
#
# A module's messages are recorded with their namespaced id, as the browser
# receives them, and mapped back through tests/fixtures/app_input_namespaces.csv.
#
# Only ever run through tests/with_scratch_app.sh: sourcing app.R next to the
# real database rebuilds the cache and deletes database rows.
# Exit 0 = pass, 1 = fail, 2 = cannot measure.

source("tests/helpers/app_harness.R")
scratch <- assert_safe_env()
ns_csv <- file.path(repo_root(), "tests/fixtures/app_input_namespaces.csv")
CHART_BUILDER_AXES <- c("explore_x", "explore_group")

ref <- baseline_ref()
base_tree <- extract_baseline(ref, scratch)
cat(sprintf("Baseline %s (in %s) vs working tree (%s)\n\n", substr(ref, 1, 7), base_tree, repo_root()))

capture <- "tests/helpers/app_update_capture.R"
cat("Capturing the baseline\n")
# A baseline that already has the modules (R/mod_*.R) takes the namespaced
# input ids too, and its renderUI ids are mapped back the same way.
base_args <- if (length(list.files(file.path(base_tree, "R"), "^mod_.*[.]R$"))) ns_csv else character()
base <- run_capture(base_tree, "updates", "quick", extra_args = base_args, key = ref, capture = capture)
cat("Capturing the working tree\n")
work <- run_capture(repo_root(), "updates", "quick", extra_args = ns_csv, capture = capture)

cat("\n1. both sides ran, in different code trees, and sent updates\n")
check(basename(attr(base, "cwd")) == "baseline_tree" &&
        normalizePath(attr(work, "cwd")) == repo_root(),
      sprintf("baseline ran in %s, working tree in %s", attr(base, "cwd"), attr(work, "cwd")))
check(identical(names(base), names(work)), sprintf("both sides ran the same %d sessions", length(base)))
for (side in c("baseline", "working tree")) {
  r <- if (side == "baseline") base else work
  st <- r$main[r$main$event == "startup", ]
  check(all(c("country_filter", "sponsor_filter", "date_range", CHART_BUILDER_AXES) %in% st$id),
        sprintf("%s: the startup updates the sidebar choices, the date range and both Chart Builder axes (%d messages)",
                side, nrow(st)))
  check(any(r$main$event == "preset:belgium_croatia_compare" & r$main$id == "tabs"),
        sprintf("%s: a preset that opens a tab sends updateTabItems()", side))
  url_runs <- grep("^url:", names(r), value = TRUE)
  check(length(url_runs) > 0 && all(vapply(url_runs, function(u)
          any(r[[u]]$id == "status_filter"), logical(1))),
        sprintf("%s: each of the %d ?f= links restores the status filter", side, length(url_runs)))
}
check(!any(grepl("-", work$main$id, fixed = TRUE)),
      "working tree: every namespaced id is in the namespace map")

cat("\n2. every input gets the same messages in the same order\n")
n_events <- 0L; n_msgs <- 0L; moved <- character()
for (run in intersect(names(base), names(work))) {
  b <- base[[run]]; w <- work[[run]]
  evs <- attr(b, "events")
  check(identical(evs, attr(w, "events")), sprintf("%s: same events on both sides", run))
  for (ev in evs) {
    be <- b[b$event == ev, ]; we <- w[w$event == ev, ]
    n_events <- n_events + 1L; n_msgs <- n_msgs + nrow(be)
    ids <- union(be$id, we$id)
    per_input <- vapply(ids, function(i) identical(be$msg[be$id == i], we$msg[we$id == i]), logical(1))
    others <- function(d) d[!d$id %in% CHART_BUILDER_AXES, c("id", "msg")]
    same_order <- identical(unname(as.list(others(be))), unname(as.list(others(we))))
    ok <- all(per_input) && same_order
    check(ok, sprintf("%s / %s: %d messages; each of %d input(s) the same%s", run, ev, nrow(we),
                      length(ids), if (same_order) "; sidebar/tab order the same" else "; ORDER DIFFERS"))
    for (i in ids[!per_input]) {
      cat(sprintf("          %s: baseline %d message(s), working tree %d\n", i,
                  sum(be$id == i), sum(we$id == i)))
      x <- be$msg[be$id == i]; y <- we$msg[we$id == i]
      k <- which(c(x, rep(NA, max(0, length(y) - length(x)))) != c(y, rep(NA, max(0, length(x) - length(y)))))[1]
      if (!is.na(k)) cat(sprintf("            first difference [%d]\n            baseline: %s\n            working:  %s\n",
                                 k, substr(x[k], 1, 200), substr(y[k], 1, 200)))
    }
    if (!identical(be$id, we$id)) moved <- c(moved, sprintf("%s / %s", run, ev))
  }
}
cat(sprintf("\n  %d events, %d baseline messages compared\n", n_events, n_msgs))
cat(sprintf("  The Chart Builder axes' place among the other messages %s\n",
            if (length(moved)) paste0("changed in: ", paste(moved, collapse = ", ")) else "is unchanged"))

finish()
