# Load the dashboard found in the CURRENT DIRECTORY and save what it produces.
# Called by tests/helpers/app_harness.R::run_capture(), once for the baseline
# copy of the code and once for the working tree; never run by hand.
#
#   Rscript app_capture.R load    <quick|full> <out.rds>
#   Rscript app_capture.R outputs <quick|full> <out.rds> [input-namespace csv]
#
# load:    for each data scenario, what the startup load returns.
# outputs: for each set of inputs, every output of the server.
#
# The same script runs against both copies, so anything that is defined
# differently before and after the refactor is looked up here, not assumed.

args <- commandArgs(trailingOnly = TRUE)
mode <- args[1]; set <- args[2]; out_path <- args[3]
ns_map_path <- if (length(args) >= 4) args[4] else NA_character_

scratch <- Sys.getenv("APP_SCRATCH_ROOT")
repo    <- Sys.getenv("APP_REPO_ROOT")
stopifnot(nzchar(scratch), dir.exists(scratch), nzchar(repo),
          startsWith(normalizePath(Sys.getenv("CACHE_PATH")), normalizePath(scratch)),
          !file.exists(Sys.getenv("DB_PATH")))

# ── Data scenarios (load mode) ───────────────────────────────────────────────
# Each scenario starts from the pristine scratch copy made by
# tests/with_scratch_app.sh and changes the files the app will find.
pristine <- file.path(scratch, "pristine")
if (!dir.exists(pristine)) {
  dir.create(pristine)
  file.copy(file.path(scratch, c("data", "config")), pristine, recursive = TRUE, copy.date = TRUE)
}
reset_scratch <- function() {
  for (d in c("data", "config")) {
    unlink(file.path(scratch, d), recursive = TRUE)
    file.copy(file.path(pristine, d), scratch, recursive = TRUE, copy.date = TRUE)
  }
}
sdata <- function(f) file.path(scratch, "data", f)
sconf <- function(f) file.path(scratch, "config", f)
use_cache <- function(name) {
  dest <- file.path(scratch, paste0("cache_", name))
  if (!file.exists(dest)) file.copy(file.path(repo, name), dest, copy.date = TRUE)
  Sys.setenv(CACHE_PATH = dest)
}
read_chr <- function(p) utils::read.csv(p, colClasses = "character", check.names = FALSE, na.strings = character())
write_chr <- function(x, p) utils::write.csv(x, p, row.names = FALSE, na = "")
raw_names <- function(n) {
  d <- readRDS(Sys.getenv("CACHE_PATH"))
  col <- intersect(c("sponsor_name_raw", "sponsor_name"), names(d))[1]
  utils::head(sort(unique(stats::na.omit(d[[col]]))), n)
}
some_ids <- function(n) utils::head(sort(readRDS(Sys.getenv("CACHE_PATH"))[["_id"]]), n)

scenarios <- list(
  current = function() NULL,
  no_sidecars = function() unlink(c(list.files(file.path(scratch, "data"), full.names = TRUE),
                                    list.files(file.path(scratch, "config"), full.names = TRUE))),
  # The frozen v1 labels: a different column set, no raw_sponsor.
  labels_old_schema = function()
    file.copy(file.path(repo, "data/trial_sponsor_labels_baseline.csv"),
              sdata("trial_sponsor_labels.csv"), overwrite = TRUE),
  labels_minimal_columns = function() {
    x <- read_chr(sdata("trial_sponsor_labels.csv"))
    write_chr(x[, c("_id", "sponsor_clean", "sponsor_parent", "sponsor_type")], sdata("trial_sponsor_labels.csv"))
  },
  # Two rows for one trial: what the labels file holds once a joint sponsor is split.
  labels_multi_row = function() {
    x <- read_chr(sdata("trial_sponsor_labels.csv"))
    extra <- utils::head(x, 300)
    extra$raw_sponsor <- paste(extra$raw_sponsor, "(second)")
    extra$sponsor_clean <- "Second Sponsor Test Institute"
    extra$sponsor_type <- "academic"
    if ("raw_sponsor_full" %in% names(x)) extra$raw_sponsor_full <- extra$raw_sponsor
    write_chr(rbind(x, extra), sdata("trial_sponsor_labels.csv"))
  },
  labels_with_raw_sponsor_full = function() {
    x <- read_chr(sdata("trial_sponsor_labels.csv"))
    x$raw_sponsor_full <- x$raw_sponsor
    write_chr(x, sdata("trial_sponsor_labels.csv"))
  },
  labels_title_case_types = function() {
    x <- read_chr(sdata("trial_sponsor_labels.csv"))
    x$sponsor_type <- ifelse(x$sponsor_type == "industry", "Industry",
                             ifelse(nzchar(x$sponsor_type), "Academic", ""))
    write_chr(x, sdata("trial_sponsor_labels.csv"))
  },
  no_substance_labels = function() unlink(sdata("trial_substance_labels.csv")),
  no_substance_log = function() unlink(sdata("substance_normalisation_log_v2.csv")),
  substance_log_missing_columns = function() {
    x <- read_chr(sdata("substance_normalisation_log_v2.csv"))
    write_chr(x[, setdiff(names(x), c("substance_clean", "n_trials")), drop = FALSE],
              sdata("substance_normalisation_log_v2.csv"))
  },
  # A human ledger with only its two required columns, then one with all of them.
  ledger_minimal = function() {
    r <- raw_names(6)
    write_chr(data.frame(row_key = r, action = rep(c("accept", "reject"), 3)), sconf("review_decisions.csv"))
  },
  ledger_full = function() {
    r <- raw_names(6)
    write_chr(data.frame(row_key = c(r, r[1]), domain = c(rep("sponsor", 5), "substance", "sponsor"),
                         action = c("accept", "edit", "reject", "edit", "accept", "edit", "edit"),
                         final_value = c("", "Edited Sponsor One", "", "Edited Sponsor Two", "", "x", "Latest Edit Wins"),
                         decided_at_utc = sprintf("2026-10-0%dT10:00:00Z", 1:7)),
              sconf("review_decisions.csv"))
  },
  overrides_valid = function() {
    ids <- some_ids(4)
    write_chr(data.frame(`_id` = ids, column = c("phase", "status", "phase", "is_orphan"),
                         value = c("Phase II", "Completed", "Phase III", "Yes"),
                         value_type = "character", decided_at_utc = "2026-10-01T10:00:00Z",
                         decision_id = as.character(1:4), check.names = FALSE), sdata("trial_overrides.csv"))
  },
  overrides_required_columns_only = function() {
    ids <- some_ids(2)
    write_chr(data.frame(`_id` = ids, column = "phase", value = "Phase IV", check.names = FALSE),
              sdata("trial_overrides.csv"))
  },
  # Rows the deny list must refuse: sponsor columns, raw columns, the id.
  overrides_denied_columns = function() {
    ids <- some_ids(4)
    write_chr(data.frame(`_id` = ids, column = c("sponsor_label", "phase_raw", "_id", "phase"),
                         value = c("Nobody", "x", "y", "Phase I"), check.names = FALSE), sdata("trial_overrides.csv"))
  },
  overrides_missing_required_column = function()
    write_chr(data.frame(`_id` = some_ids(2), column = "phase", check.names = FALSE), sdata("trial_overrides.csv")),
  no_review_queue = function() unlink(sconf("E_review_queue.csv")),
  no_pip_decisions = function() unlink(sconf("pip_decisions.csv")),
  pip_decisions_missing_columns = function() {
    x <- read_chr(sconf("pip_decisions.csv"))
    write_chr(x[, setdiff(names(x), c("condition", "ema_url")), drop = FALSE], sconf("pip_decisions.csv"))
  },
  no_population_file = function() unlink(sconf("population_by_year.csv"))
)

main_cache <- basename(Sys.getenv("APP_SCRATCH_CACHE", "trials_cache.rds"))
legacy <- setdiff(c("trials_cache.rds", "trials_cache_local.rds", "trials_cache_small.rds"), main_cache)
legacy <- legacy[file.exists(file.path(repo, legacy))]
plan_full <- c(lapply(names(scenarios), function(s) list(cache = main_cache, scenario = s)),
               unlist(lapply(legacy, function(cch) lapply(
                 c("current", "no_sidecars", "labels_old_schema", "labels_multi_row"),
                 function(s) list(cache = cch, scenario = s))), recursive = FALSE))
quick <- c("current", "no_sidecars", "labels_multi_row", "ledger_full", "overrides_valid")
plan <- if (identical(set, "full")) plan_full else
  Filter(function(p) (p$cache == main_cache && p$scenario %in% quick) || p$scenario == "current", plan_full)

# What the app left behind after it was sourced. The refactor may move these
# into a list; look in both places.
app_state <- function(env) {
  st <- get0("APP_STATE", envir = env, inherits = TRUE)
  pick <- function(global, field) {
    v <- get0(global, envir = env, inherits = TRUE)
    if (is.null(v) && !is.null(st)) st[[field]] else v
  }
  list(trials_data = pick("trials_data", "trials_data"),
       substance_aliases = pick("SUBSTANCE_ALIASES", "substance_aliases"),
       sponsor_aliases = pick("SPONSOR_ALIASES", "sponsor_aliases"),
       sponsor_review_queue = pick("sponsor_review_queue", "sponsor_review_queue"))
}
clear_app_globals <- function() {
  drop <- intersect(c("trials_data", "SUBSTANCE_ALIASES", "SPONSOR_ALIASES", "sponsor_review_queue", "APP_STATE"),
                    ls(globalenv()))
  rm(list = drop, envir = globalenv())
}

if (identical(mode, "load")) {
  res <- list()
  for (p in plan) {
    name <- paste(p$cache, p$scenario, sep = " / ")
    message(">>> ", name)
    reset_scratch(); use_cache(p$cache); scenarios[[p$scenario]]()
    clear_app_globals()
    msgs <- character()
    err <- tryCatch(withCallingHandlers(
      { source("app.R", local = FALSE); NULL },
      message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") },
      warning = function(w) invokeRestart("muffleWarning")),
      error = function(e) conditionMessage(e))
    # The load's own messages are part of its behaviour ("STALE CACHE", "Applied
    # N override(s)"); paths differ between runs, so the scratch root is masked.
    msgs <- gsub(scratch, "<scratch>", trimws(msgs), fixed = TRUE)
    msgs <- gsub("cache_[A-Za-z_]+\\.rds", "<cache>", msgs)
    # "Cached: N trials in 1.2s" / "Built in 3.4s": wall time, not behaviour.
    msgs <- gsub("\\bin [0-9]+(\\.[0-9]+)?s\\b", "in <secs>", msgs)
    res[[name]] <- c(app_state(globalenv()), list(source_error = err, messages = msgs))
  }
  attr(res, "cwd") <- getwd()
  saveRDS(res, out_path)
  quit(status = 0)
}

# ── Outputs mode ─────────────────────────────────────────────────────────────
# DT tables are rendered server-side: the output only carries the column
# definitions, and the rows travel separately. Record what each table was
# given, so a table whose rows change is still a difference.
suppressPackageStartupMessages(library(DT))
.dt_log <- new.env()
.dt_log$tables <- list()
record_table <- function(d) {
  # The output being rendered, for the failure text only: a table built in a
  # shared reactive is credited to whichever output asked first.
  out <- tryCatch(shiny::getCurrentOutputInfo()$name, error = function(e) NULL)
  .dt_log$tables[[length(.dt_log$tables) + 1L]] <-
    list(dim = dim(d), names = names(d), hash = rlang::hash(as.data.frame(d)),
         output = if (is.null(out)) NA_character_ else sub("^.*-", "", out))
}
# trace() on the namespace alone does NOT reach app.R's unqualified
# datatable(): after library(DT) that name resolves to the copy in the
# package:DT environment, which is a separate binding. Trace both; each call
# goes through exactly one of them (DT's own internal calls use the namespace).
for (where in list(asNamespace("DT"), as.environment("package:DT")))
  invisible(utils::capture.output(suppressMessages(
    trace("datatable", where = where, print = FALSE,
          tracer = quote(get("record_table", envir = globalenv())(data))))))

suppressMessages(suppressWarnings(source("app.R", local = FALSE)))
st <- app_state(globalenv())
d <- st$trials_data
stopifnot(!is.null(d), nrow(d) > 0)

top_values <- function(x, n, sep) {
  v <- trimws(unlist(strsplit(as.character(x[!is.na(x)]), sep, fixed = TRUE)))
  tab <- sort(table(v[nzchar(v)]), decreasing = TRUE)
  # Ties broken by name, so both copies pick the same values.
  utils::head(names(tab[order(-as.integer(tab), names(tab))]), n)
}
sponsors  <- top_values(d$sponsor_label, 4, "; ")
countries <- top_values(d$Member_state, 4, " / ")
# Organ classes without regex metacharacters: the organ filter matches its
# values as a regular expression, so "Neoplasms ... (incl cysts and polyps)",
# the most common one, matches no trial at all (a defect of the app, left for
# the refactor to keep or fix knowingly; a fixture on it would render nothing).
organs    <- top_values(d$MEDDRA_organ_class, 20, " / ")
organs    <- organs[!grepl("[][(){}.*+?^$|\\\\]", organs)]
status_default <- get0("STATUS_DEFAULT", ifnotfound = c("Ongoing", "Completed", "Withdrawn", "Administrative", "Unknown"))

base_inputs <- list(
  tabs = "overview", theme_select = "Nord Light", sidebar_tabs = "Filters",
  age_group_filter = "< 18 years", date_range = as.Date(c("2004-01-01", "2026-12-01")),
  text_search = "", product_search = NULL, country_filter = NULL, sponsor_filter = NULL,
  status_filter = status_default, register_filter = c("EUCTR", "CTIS"), phase_filter = NULL,
  pip_filter = "All", orphan_filter = "All", covid_filter = "All",
  organ_class_filter = NULL, condition_filter = NULL,
  explore_x = "analysis_year", explore_group = "None", explore_chart_type = "bar_stacked",
  explore_top_n = 8, explore_per_million = FALSE,
  top_n_organ = 15, top_n_term = 15, sub_top_n = 20, top_n_sponsor = 20,
  compare_pct = "n", country_compare_pct = "n", map_metric = "n_trials",
  eu_map_zoom = 6, eu_map_bounds = list(north = 56, south = 44, east = 16, west = -4),
  sponsor_portfolio_tabs = NULL)
with_inputs <- function(...) utils::modifyList(base_inputs, list(...), keep.null = TRUE)

fixtures <- list(
  default = with_inputs(),
  two_sponsors = with_inputs(tabs = "sponsor_compare", sponsor_filter = sponsors[1:2]),
  three_countries_pct = with_inputs(tabs = "country_compare", country_filter = countries[1:3],
                                    country_compare_pct = "pct"),
  narrow_filters = with_inputs(tabs = "chartbuilder", age_group_filter = "All",
                               status_filter = c("Ongoing", "Completed", "Not Authorised"),
                               register_filter = "CTIS", phase_filter = "Phase III", pip_filter = "Yes",
                               date_range = as.Date(c("2015-01-01", "2024-12-31")),
                               explore_x = "Member_state", explore_group = "phase",
                               explore_chart_type = "bar_pct", explore_per_million = TRUE),
  one_sponsor_portfolio = with_inputs(tabs = "analytics_sponsors", sponsor_filter = sponsors[3]),
  three_sponsors_pct = with_inputs(tabs = "sponsor_compare", sponsor_filter = sponsors[c(1, 3, 4)],
                                   compare_pct = "pct"),
  two_countries = with_inputs(tabs = "country_compare", country_filter = countries[c(2, 4)]),
  adults_orphan_covid = with_inputs(tabs = "compliance", age_group_filter = "≥ 18 years",
                                    orphan_filter = "Yes", covid_filter = "Exclude",
                                    explore_x = "sponsor_type", explore_group = "register",
                                    explore_chart_type = "line"),
  text_and_organ = with_inputs(tabs = "analytics_therapeutic", text_search = "vaccin",
                               organ_class_filter = organs[1], top_n_organ = 8, top_n_term = 25,
                               explore_x = "phase", explore_group = "sponsor_type",
                               explore_chart_type = "bar_grouped", explore_top_n = 4),
  map_per_million = with_inputs(tabs = "map", map_metric = "trials_per_million_children", register_filter = "EUCTR",
                                eu_map_zoom = 7, sub_top_n = 10, top_n_sponsor = 8),
  mononational = with_inputs(tabs = "analytics_geography", mono_btn = 1L, pip_filter = "No"),
  empty_result = with_inputs(text_search = "zzzz-no-such-trial-zzzz"),
  # The compare tabs' other help texts: too many sponsors, a single country.
  four_sponsors_one_country = with_inputs(tabs = "sponsor_compare", sponsor_filter = sponsors[1:4],
                                          country_filter = countries[1])
)
quick_fixtures <- c("default", "two_sponsors", "three_countries_pct", "narrow_filters")
if (!identical(set, "full")) fixtures <- fixtures[quick_fixtures]

# After the refactor an input belongs to a module and its id gains a prefix.
ns_map <- if (!is.na(ns_map_path) && file.exists(ns_map_path))
  utils::read.csv(ns_map_path, colClasses = "character", comment.char = "#") else NULL
namespaced <- function(inputs) {
  if (is.null(ns_map) || !nrow(ns_map)) return(inputs)
  m <- match(names(inputs), ns_map$input)
  names(inputs)[!is.na(m)] <- paste(ns_map$module[m[!is.na(m)]], names(inputs)[!is.na(m)], sep = "-")
  inputs
}
bare <- function(id) sub("^.*-", "", id)
# An input that a module creates inside renderUI carries its namespaced id in
# the rendered HTML (id="pip-pip_compound_decision_token"), where the baseline
# has the bare id. Map back exactly the ids listed in the namespace map, and
# only as whole ids; every other difference stays a difference.
denamespace <- function(v) {
  if (is.null(ns_map) || !nrow(ns_map)) return(v)
  if (is.character(v)) {
    for (i in seq_len(nrow(ns_map)))
      v <- gsub(sprintf("(?<![A-Za-z0-9_-])%s-%s(?![A-Za-z0-9_])", ns_map$module[i], ns_map$input[i]),
                ns_map$input[i], v, perl = TRUE)
    return(v)
  }
  if (is.list(v)) v[] <- lapply(v, denamespace)
  v
}

# The initial values of the select, radio and checkbox inputs in a piece of
# rendered HTML, as a browser would report them. Action buttons and links are
# left out: their initial value is 0, which no observer reacts to.
ui_initial_inputs <- function(html) {
  unescape <- function(x) {
    for (p in list(c("&lt;", "<"), c("&gt;", ">"), c("&quot;", "\""), c("&#39;", "'"), c("&amp;", "&")))
      x <- gsub(p[1], p[2], x, fixed = TRUE)
    x
  }
  attr_of <- function(tag, a) {
    m <- regmatches(tag, regexec(sprintf('\\s%s="([^"]*)"', a), tag))[[1]]
    if (length(m) == 2) unescape(m[2]) else NA_character_
  }
  out <- list()
  for (sel in regmatches(html, gregexpr("(?s)<select[^>]*>.*?</select>", html, perl = TRUE))[[1]]) {
    id <- attr_of(regmatches(sel, regexpr("<select[^>]*>", sel)), "id")
    opts <- regmatches(sel, gregexpr("<option[^>]*>", sel))[[1]]
    chosen <- vapply(opts[grepl("\\sselected", opts)], attr_of, character(1), a = "value")
    if (!is.na(id) && length(chosen)) out[[id]] <- unname(chosen)
  }
  for (tag in regmatches(html, gregexpr("<input[^>]*>", html))[[1]]) {
    type <- attr_of(tag, "type")
    if (identical(type, "radio") && grepl("\\schecked", tag)) out[[attr_of(tag, "name")]] <- attr_of(tag, "value")
    if (identical(type, "checkbox") && !is.na(attr_of(tag, "id"))) out[[attr_of(tag, "id")]] <- grepl("\\schecked", tag)
  }
  out
}

# Keys whose values are generated per render (widget ids, session tokens).
# A DT table's `selection` (mode, target, selected) is NOT one of them: the
# row-click modals of recent_trials_table and trials_table depend on it, so a
# changed selection mode is a difference.
volatile <- c("visdat", "cur_data", "attrs", "elementId", "base_url", "shinyEvents",
              "highlight", "ajax", "jsHooks", "evals", "deps", "html_dependencies", "uid")
scrub <- function(x) {
  if (!is.list(x)) return(x)
  if (!is.null(names(x))) x <- x[!names(x) %in% volatile]
  lapply(x, scrub)
}
# tabsetPanel()/tabBox() number their tabs with a random integer drawn from
# Shiny's private RNG (data-tabsetid="9592", href="#tab-9592-1"), different in
# every process. Only that number is masked; the tab order stays compared.
# shinycssloaders::withSpinner() names its spinner after a hash of the
# element it wraps ("spinner-c7515..."), so an output that gains a module
# prefix inside renderUI gets a different hash. The element itself is compared
# (with its id mapped back), so only that hash is masked.
stable_html <- function(h) {
  h <- gsub('spinner-[0-9a-f]{32}', 'spinner-<hash>', h)
  h <- gsub('data-tabsetid="[0-9]+"', 'data-tabsetid="<n>"', h)
  gsub('(["#])tab-[0-9]+-([0-9]+)"', '\\1tab-<n>-\\2"', h)
}
normalise <- function(v) {
  if (inherits(v, "json") || (is.character(v) && length(v) == 1 && grepl("^\\s*[{\\[]", v))) {
    parsed <- tryCatch(jsonlite::fromJSON(v, simplifyVector = FALSE), error = function(e) NULL)
    if (!is.null(parsed)) return(scrub(parsed))
  }
  if (is.list(v) && !is.null(v$html)) return(stable_html(as.character(v$html)))
  if (is.list(v)) return(scrub(v))
  v
}
# Downloads: text ones are compared by content; the reports (a LaTeX run each)
# and the xlsx (it embeds its creation time) are not rendered here.
skip_outputs <- c("dl_report", "dl_comparison_report", "dl_comparison_report_sidebar", "dl_excel")
read_output <- function(session, id) {
  if (bare(id) %in% skip_outputs) return("<not rendered by this test>")
  v <- session$getOutput(id)
  if (grepl("^dl_", bare(id)) && is.character(v) && length(v) == 1 && file.exists(v))
    return(readLines(v, warn = FALSE))
  normalise(v)
}

res <- list()
for (fx in names(fixtures)) {
  message(">>> ", fx)
  .dt_log$tables <- list()
  captured <- NULL
  suppressWarnings(suppressMessages(shiny::testServer(server, {
    given <- namespaced(fixtures[[fx]])
    do.call(session$setInputs, given)
    session$flushReact()
    # A browser would also send the initial value of every input that a
    # renderUI creates (the PIP compound picker selects its first compound);
    # testServer has no browser, so read those values from the rendered HTML.
    # A value the fixture sets wins. Repeat while new inputs appear.
    for (round in 1:3) {
      ids <- names(session$.__enclos_env__$private$outs)
      found <- list()
      for (id in ids[!grepl("^dl_", bare(ids))]) {
        v <- tryCatch(session$getOutput(id), error = function(e) NULL)
        if (is.list(v) && is.character(v$html)) found <- c(found, ui_initial_inputs(v$html))
      }
      new <- found[!names(found) %in% names(given) & !duplicated(names(found))]
      if (!length(new)) break
      do.call(session$setInputs, new)
      session$flushReact()
      given <- c(given, new)
    }
    ids <- names(session$.__enclos_env__$private$outs)
    vals <- lapply(ids, function(id) tryCatch(
      read_output(session, id),
      error = function(e) paste0("<", class(e)[1], "> ", conditionMessage(e))))
    names(vals) <- bare(ids)
    vals <- lapply(vals, denamespace)
    captured <<- vals
  })))
  stopifnot(!anyDuplicated(names(captured)))
  tables <- .dt_log$tables
  key <- vapply(tables, function(t) paste(t$hash, paste(t$names, collapse = ",")), character(1))
  res[[fx]] <- list(outputs = captured[order(names(captured))], tables = tables[order(key)])
}
# Which copy of the code ran: the test checks the two sides were not the same.
attr(res, "cwd") <- getwd()
saveRDS(res, out_path)
