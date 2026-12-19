# Browser smoke test: the dashboard starts, every tab renders, and the
# features that live in the browser (URL state, saved filters, JS click
# handlers, downloads, modals) still work.
#
#   tests/with_scratch_app.sh Rscript tests/e2e/smoke.R
#   RECORD_FILTER_FIXTURES=1 tests/with_scratch_app.sh Rscript tests/e2e/smoke.R
#
# Why. The app is split into modules (one per tab, in R/). testServer-based tests
# (tests/app_*_equivalence.R) compare outputs, but they never run the page's
# JavaScript: the ?f= URL rewrite, the KPI/question-card/preset click handlers
# in the header, file upload, download hrefs, conditionalPanel conditions and
# the trial modal only exist in a real browser. A namespacing slip in any of
# them fails silently. This runs them in headless Chrome, before and after
# every refactor step.
#
# Elements are found by tab name, visible text, CSS class or id SUFFIX
# ([id$='plot_compare_phase']) so the test keeps passing when output ids gain
# a module prefix. Sidebar filters and `tabs` stay un-namespaced by contract
# and are addressed by id.
#
# Needs the dev-only packages shinytest2 + chromote (never in manifest.json),
# Chrome, and a free local port. processx (used to start the app) cannot load
# inside the Claude Code sandbox, so run this outside it. ONLY through the
# scratch wrapper: a plain app start rebuilds the cache from the real
# database. The PDF report check runs only when pdflatex is on PATH.
#
# With RECORD_FILTER_FIXTURES=1 the ?f= strings and saved filter JSON for four
# filter combinations are (re)written to tests/fixtures/filter_state/; without
# it, the recorded fixtures are replayed (old links must keep restoring).
#
# Exit 0 = pass, 1 = fail, 2 = cannot measure.

source("tests/e2e/helpers.R")

why_not <- e2e_preflight()
if (!is.null(why_not)) {
  cat(sprintf("cannot measure: %s\n", why_not))
  quit(save = "no", status = 2L)
}

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}
skip <- function(msg) cat(sprintf("  skip  %s\n", msg))
# One failing section must not hide the others. `expr` is evaluated in the
# global environment, so plain `<-` inside a section sets script variables.
section <- function(title, expr) {
  cat(sprintf("\n%s\n", title))
  tryCatch(expr, error = function(e) check(FALSE, sprintf("section crashed: %s", conditionMessage(e))))
}

FIXTURE_DIR <- "tests/fixtures/filter_state"
FILTER_KEYS <- c("status_filter", "register_filter", "date_range", "organ_class_filter",
                 "condition_filter", "country_filter", "phase_filter", "pip_filter",
                 "orphan_filter", "covid_filter", "age_group_filter", "sponsor_filter",
                 "text_search", "product_search", "mononational_filter")
# Inputs a filter state is compared on (mononational is a reactiveVal, not an input).
INPUT_KEYS <- setdiff(FILTER_KEYS, "mononational_filter")
DEBOUNCE_WAIT <- 2.5   # the URL is rewritten 1 s after the last filter change

norm_val <- function(x) {
  x <- unlist(x, use.names = FALSE)
  if (is.null(x) || length(x) == 0) return(character(0))
  sort(as.character(x))
}
# Names of the filter inputs whose browser value differs from `expected`.
input_mismatches <- function(drv, expected) {
  bad <- character()
  for (k in INPUT_KEYS) {
    got <- norm_val(drv$get_value(input = k))
    want <- norm_val(expected[[k]])
    if (!identical(got, want))
      bad <- c(bad, sprintf("%s: got [%s] want [%s]", k,
                            paste(got, collapse = ", "), paste(want, collapse = ", ")))
  }
  bad
}

app <- e2e_start_app()
drivers <- list()
# The app process is supervised (it dies with this R session if we crash);
# finish() stops it and the browsers cleanly on the normal path.
finish <- function(status) {
  for (dd in drivers) try(dd$stop(), silent = TRUE)
  e2e_stop_app(app)
  quit(save = "no", status = status)
}
new_driver <- function(url = app$url) {
  d <- e2e_driver(url); drivers[[length(drivers) + 1]] <<- d; d
}
close_driver <- function(d) try(d$stop(), silent = TRUE)

# Apply one recorded filter combination to a default session.
apply_combo <- function(d, combo) {
  if (!is.null(combo$sponsor_filter)) e2e_set_selectize(d, "sponsor_filter", combo$sponsor_filter)
  if (!is.null(combo$country_filter)) e2e_set_selectize(d, "country_filter", combo$country_filter)
  if (!is.null(combo$register_filter)) e2e_set_selectize(d, "register_filter", combo$register_filter)
  if (!is.null(combo$date_range)) d$set_inputs(date_range = combo$date_range, wait_ = FALSE)
  if (!is.null(combo$text_search)) d$set_inputs(text_search = combo$text_search, wait_ = FALSE)
  if (!is.null(combo$age_group_filter)) e2e_set_select(d, "age_group_filter", combo$age_group_filter)
  Sys.sleep(DEBOUNCE_WAIT); e2e_idle(d)
}

# Download the saved filter JSON; the Save button is on the sidebar's Tools
# tab and only gets its href once that tab is shown.
download_filters <- function(d, dest = NULL) {
  d$run_js("$(\"a[data-value='Tools']\").tab('show');")
  e2e_idle(d)
  path <- d$get_download("dl_filters", filename = dest)
  d$run_js("$(\"a[data-value='Filters']\").tab('show');")
  path
}

# ── 1 ─────────────────────────────────────────────────────────────────────────
d <- NULL
section("1. the app starts with data", {
  d <- new_driver()
  n <- e2e_count(d)
  tot <- suppressWarnings(as.integer(gsub("[^0-9]", "",
           d$get_js("var e=document.querySelector('.trial-count-tot'); e ? e.textContent : ''"))))
  check(isTRUE(n > 0), sprintf("trial count shown and > 0 (%s)", n))
  check(isTRUE(tot >= n), sprintf("total (%s) >= filtered count", tot))
  check(!grepl("No data loaded", e2e_text(d, "#shiny-tab-overview")), "no 'No data loaded' banner")
  check(grepl("^\\?f=", e2e_search(d)), "the URL carries ?f= after the first debounce")
  # Default filters: no group badge counts a filter (Search & Date showed 1
  # because it compared the start date with 2004-01-01, not the data's
  # earliest date that the app sets).
  badges <- d$get_js("Array.from(document.querySelectorAll('.main-sidebar .filter-badge')).map(function(e){return e.parentElement.id + '=' + e.textContent;}).join(' ')")
  check(!nzchar(badges), sprintf("no filter-group badge with default filters%s",
                                 if (nzchar(badges)) paste0(" -- ", badges) else ""))
})

# ── 2 ─────────────────────────────────────────────────────────────────────────
section("2. every tab opens without output errors (validation messages allowed)", {
  # The tab list in app.R is the reference: a tab added there must be added here.
  ui_files <- c("app.R", list.files("R", pattern = "\\.R$", full.names = TRUE))
  src <- paste(vapply(ui_files[file.exists(ui_files)],
                      function(f) paste(readLines(f, warn = FALSE), collapse = "\n"), ""), collapse = "\n")
  in_app <- unique(regmatches(src, gregexpr('tabItem\\(\\s*tabName\\s*=\\s*"[^"]+"', src))[[1]])
  in_app <- sub('.*"([^"]+)"$', "\\1", in_app)
  check(setequal(in_app, E2E_TAB_NAMES),
        sprintf("16 tab names match the tabItem() list in the source (%d found)", length(in_app)))
  for (tab in E2E_TAB_NAMES) {
    e2e_open_tab(d, tab)
    errs <- e2e_tab_errors(d, tab)
    n_plots <- d$get_js(sprintf("document.querySelectorAll('#shiny-tab-%s .js-plotly-plot').length", tab))
    check(length(errs) == 0,
          sprintf("%-24s no output errors (%d plotly charts)%s", tab, n_plots,
                  if (length(errs)) paste0(" -- ", paste(errs, collapse = " | ")) else ""))
  }
  e2e_open_tab(d, "overview")
})

# ── 3 ─────────────────────────────────────────────────────────────────────────
f_url <- NULL; f_expected <- NULL
section("3. a sidebar filter changes the count and rewrites ?f=", {
  n0 <- e2e_count(d); s0 <- e2e_search(d)
  e2e_set_selectize(d, "sponsor_filter", c("GSK", "Novartis"))
  e2e_set_selectize(d, "country_filter", c("Belgium", "France"))
  Sys.sleep(DEBOUNCE_WAIT); e2e_idle(d)
  n1 <- e2e_count(d); s1 <- e2e_search(d)
  check(isTRUE(n1 < n0) && isTRUE(n1 > 0), sprintf("count %s -> %s", n0, n1))
  check(!identical(s0, s1) && grepl("^\\?f=", s1), "?f= rewritten after the debounce")
  st <- e2e_decode_f(s1)
  check(setequal(st$sponsor_filter, c("GSK", "Novartis")) &&
          setequal(st$country_filter, c("Belgium", "France")),
        "the new ?f= decodes to the chosen sponsors and countries")
  check(all(FILTER_KEYS %in% names(st)), "?f= carries every filter key")
  f_url <- s1; f_expected <- st; attr(f_expected, "count") <- n1
})

# ── 4 ─────────────────────────────────────────────────────────────────────────
section("4. opening that ?f= link in a fresh session restores the filters", {
  if (is.null(f_url)) stop("no ?f= from section 3")
  d2 <- new_driver(paste0(app$url, "/", f_url))
  Sys.sleep(DEBOUNCE_WAIT); e2e_idle(d2)
  bad <- input_mismatches(d2, f_expected)
  check(length(bad) == 0, paste0("filter inputs restored",
                                 if (length(bad)) paste0(" -- ", paste(bad, collapse = "; ")) else ""))
  check(identical(e2e_count(d2), attr(f_expected, "count")),
        sprintf("same trial count (%s vs %s)", e2e_count(d2), attr(f_expected, "count")))
  close_driver(d2)
  # A link with a past end date (as every link recorded on an earlier day
  # has) keeps that date: nothing resets it to today after the restore.
  st <- f_expected; attributes(st) <- attributes(st)["names"]
  st$date_range <- c("2012-03-01", "2019-06-30")
  enc <- base64enc::base64encode(charToRaw(as.character(jsonlite::toJSON(st, auto_unbox = TRUE))))
  d4 <- new_driver(paste0(app$url, "/?f=", enc))
  Sys.sleep(DEBOUNCE_WAIT); e2e_idle(d4)
  got <- norm_val(d4$get_value(input = "date_range"))
  check(identical(got, c("2012-03-01", "2019-06-30")),
        sprintf("a link's past date range survives the restore (got %s)", paste(got, collapse = " to ")))
  check(setequal(norm_val(d4$get_value(input = "sponsor_filter")), c("GSK", "Novartis")),
        "... together with its sponsors")
  close_driver(d4)
})

# ── 5 ─────────────────────────────────────────────────────────────────────────
section("5. filter JSON: download (dl_filters) and re-upload (ul_filters) round-trip", {
  p <- download_filters(d)
  js <- jsonlite::read_json(p, simplifyVector = TRUE)
  check(all(FILTER_KEYS %in% names(js)), "saved JSON carries every filter key")
  check(setequal(js$sponsor_filter, c("GSK", "Novartis")) &&
          setequal(js$country_filter, c("Belgium", "France")),
        "saved JSON holds the current filters")
  d3 <- new_driver()
  n_default <- e2e_count(d3)
  d3$upload_file(ul_filters = p, wait_ = FALSE)
  Sys.sleep(DEBOUNCE_WAIT); e2e_idle(d3)
  bad <- input_mismatches(d3, js)
  check(length(bad) == 0, paste0("uploaded JSON restores the filter inputs",
                                 if (length(bad)) paste0(" -- ", paste(bad, collapse = "; ")) else ""))
  check(!identical(e2e_count(d3), n_default), "and the count changes from the default")
  close_driver(d3)
})

# ── 6 ─────────────────────────────────────────────────────────────────────────
compare_case <- function(d, filter_id, values, tab, plot_suffix, help_text) {
  e2e_set_selectize(d, filter_id, values[1])
  d$set_inputs(text_search = "", wait_ = FALSE)
  e2e_open_tab(d, tab)
  check(grepl(help_text, e2e_text(d, paste0("#shiny-tab-", tab)), fixed = TRUE),
        sprintf("%s: 1 selection shows the help text", tab))
  e2e_set_selectize(d, filter_id, values[1:2])
  e2e_idle(d, duration = 1500)
  ok <- tryCatch({
    d$wait_for_js(sprintf("document.querySelector(\"#shiny-tab-%s [id$='%s'].js-plotly-plot\") !== null",
                          tab, plot_suffix), timeout = 60000); TRUE
  }, error = function(e) FALSE)
  n_plots <- d$get_js(sprintf("document.querySelectorAll('#shiny-tab-%s .js-plotly-plot').length", tab))
  check(ok, sprintf("%s: 2 selections draw the comparison (%s; %d charts)", tab, plot_suffix, n_plots))
  check(grepl(paste(values[1:2], collapse = " vs. "), e2e_text(d, paste0("#shiny-tab-", tab)), fixed = TRUE),
        sprintf("%s: title names both", tab))
  errs <- e2e_tab_errors(d, tab)
  check(length(errs) == 0, sprintf("%s: no output errors%s", tab,
                                   if (length(errs)) paste0(" -- ", paste(errs, collapse = " | ")) else ""))
  e2e_set_selectize(d, filter_id, character(0))
}
section("6. compare tabs: 1 selection = help text, 2 = comparison", {
  e2e_set_selectize(d, "country_filter", character(0))
  compare_case(d, "sponsor_filter", c("GSK", "Novartis"), "sponsor_compare",
               "plot_compare_phase", "one or two more sponsors")
  compare_case(d, "country_filter", c("Belgium", "Croatia"), "country_compare",
               "plot_cc_phase", "one or two more countries")
})

# ── 7 ─────────────────────────────────────────────────────────────────────────
# Click the third cell of the first row (not the CT-number link) of the table
# in `tab`, and expect the trial modal.
modal_case <- function(d, tab, label) {
  e2e_open_tab(d, tab)
  cell <- sprintf("#shiny-tab-%s table.dataTable tbody tr td:nth-child(3)", tab)
  d$wait_for_js(sprintf("document.querySelector(%s) !== null", js_str(cell)), timeout = 60000)
  e2e_mouse_click(d, cell)
  ok <- tryCatch({
    d$wait_for_js("(function(){var m=document.querySelector('.modal.in .modal-title, .modal.show .modal-title');
                    return !!(m && m.textContent.indexOf('Trial Detail') >= 0);})()", timeout = 30000); TRUE
  }, error = function(e) FALSE)
  check(ok, sprintf("%s: row click opens the 'Trial Detail' modal", label))
  if (ok) {
    check(grepl("Registry Raw Values", e2e_text(d, ".modal.in"), fixed = TRUE),
          sprintf("%s: modal shows the raw-vs-normalised table", label))
    d$run_js("$('.modal').modal('hide');"); Sys.sleep(1); e2e_idle(d)
  }
}
section("7. trial detail modal from two tables; Data Explorer CSV download", {
  modal_case(d, "overview", "Overview recent trials")
  modal_case(d, "data", "Data Explorer")
  id <- e2e_find_id(d, "dl_csv")
  p <- d$get_download(id)
  hdr <- readLines(p, n = 1, warn = FALSE)
  n_lines <- length(readLines(p, warn = FALSE))
  check(length(hdr) == 1 && grepl("CT_number", hdr, fixed = TRUE) && grepl(",", hdr, fixed = TRUE),
        "CSV has a header row naming CT_number")
  check(n_lines - 1 >= e2e_count(d), sprintf("CSV has >= one line per trial (%d lines, %d trials)",
                                             n_lines - 1, e2e_count(d)))
  px <- d$get_download(e2e_find_id(d, "dl_excel"))
  check(identical(rawToChar(readBin(px, "raw", 2)), "PK") && file.size(px) > 10000,
        sprintf("Excel download is an xlsx (%.0f KB)", file.size(px) / 1024))
})

# ── 8 ─────────────────────────────────────────────────────────────────────────
section("8. KPI cards, question cards and presets navigate (header JS handlers)", {
  e2e_open_tab(d, "overview")
  status_default <- norm_val(d$get_value(input = "status_filter"))
  d$click(selector = "[id$='kpi_ongoing']"); e2e_idle(d)
  check(identical(norm_val(d$get_value(input = "status_filter")), "Ongoing"),
        "KPI 'Ongoing' sets the status filter (vb_click)")
  d$click(selector = "[id$='kpi_pip']"); e2e_idle(d)
  check(identical(d$get_value(input = "pip_filter"), "Yes"), "KPI 'With PIP' sets the PIP filter")
  d$click(selector = "[id$='kpi_total']"); e2e_idle(d)
  check(identical(norm_val(d$get_value(input = "status_filter")), status_default),
        "KPI 'Total' resets the status filter")
  d$click(selector = ".qs-card[data-tab='phase']"); e2e_idle(d)
  check(identical(d$get_value(input = "tabs"), "phase") &&
          e2e_visible(d, "#shiny-tab-phase"), "question card opens Phase Analytics (nav_to_tab)")
  e2e_open_tab(d, "overview")
  d$wait_for_js("document.querySelector(\".preset-btn[data-preset='neuroblastoma_belgium']\") !== null")
  d$click(selector = ".preset-btn[data-preset='neuroblastoma_belgium']"); e2e_idle(d)
  check(identical(d$get_value(input = "text_search"), "neuroblastoma") &&
          identical(norm_val(d$get_value(input = "country_filter")), "Belgium"),
        "preset 'neuroblastoma in Belgium' sets search and country (preset_click)")
  e2e_open_tab(d, "overview")
  d$click(selector = ".preset-btn[data-preset='belgium_croatia_compare']"); e2e_idle(d, duration = 1500)
  check(identical(d$get_value(input = "tabs"), "country_compare") &&
          identical(norm_val(d$get_value(input = "country_filter")), c("Belgium", "Croatia")),
        "preset 'Belgium vs Croatia' opens Country Comparison with both selected")
  d$click(selector = "#reset_filters"); Sys.sleep(DEBOUNCE_WAIT); e2e_idle(d)
})

# ── 9 ─────────────────────────────────────────────────────────────────────────
section("9. Chart Builder: a 'Group by' reveals 'Max categories shown'", {
  e2e_open_tab(d, "chartbuilder")
  slider <- "#shiny-tab-chartbuilder [id$='explore_top_n']"
  check(!e2e_visible(d, slider), "slider hidden with Group by = None")
  grp <- d$get_js("(function(){var el=document.querySelector(\"select[id$='explore_group']\");
                     var ks = el.selectize ? Object.keys(el.selectize.options) :
                              Array.from(el.options).map(function(o){return o.value;});
                     return ks.filter(function(k){return k !== 'None';})[0];})()")
  e2e_set_select(d, "explore_group", grp); e2e_idle(d, duration = 1500)
  check(e2e_visible(d, slider), sprintf("slider shown with Group by = %s", grp))
  errs <- e2e_tab_errors(d, "chartbuilder")
  check(length(errs) == 0, "grouped chart renders without output errors")
  e2e_set_select(d, "explore_group", "None"); e2e_idle(d)
})

# ── 10 ────────────────────────────────────────────────────────────────────────
section("10. recorded ?f= fixtures", {
  combos <- list(
    multi_sponsor = list(sponsor_filter = c("GSK", "Novartis", "Roche")),
    countries     = list(country_filter = c("Belgium", "Netherlands", "Croatia")),
    date_text     = list(date_range = c("2015-01-01", "2020-12-31"), text_search = "leukaemia"),
    adult_ctis    = list(age_group_filter = "≥ 18 years", register_filter = "CTIS"))
  if (identical(Sys.getenv("RECORD_FILTER_FIXTURES"), "1")) {
    dir.create(FIXTURE_DIR, recursive = TRUE, showWarnings = FALSE)
    for (nm in names(combos)) {
      dr <- new_driver()
      apply_combo(dr, combos[[nm]])
      s <- e2e_search(dr)
      writeLines(s, file.path(FIXTURE_DIR, paste0(nm, ".url.txt")))
      download_filters(dr, file.path(FIXTURE_DIR, paste0(nm, ".json")))
      st <- e2e_decode_f(s)
      ok <- all(vapply(names(combos[[nm]]), function(k)
        identical(norm_val(st[[k]]), norm_val(combos[[nm]][[k]])), logical(1)))
      check(ok, sprintf("recorded %s (%d trials)", nm, e2e_count(dr)))
      close_driver(dr)
    }
  }
  urls <- list.files(FIXTURE_DIR, pattern = "\\.url\\.txt$", full.names = TRUE)
  if (!length(urls)) skip("no fixtures in tests/fixtures/filter_state (record with RECORD_FILTER_FIXTURES=1)")
  for (u in urls) {
    nm <- sub("\\.url\\.txt$", "", basename(u))
    s <- readLines(u, warn = FALSE)[1]
    want <- jsonlite::read_json(sub("\\.url\\.txt$", ".json", u), simplifyVector = TRUE)
    check(identical(norm_val(unlist(e2e_decode_f(s))), norm_val(unlist(want))),
          sprintf("%s: ?f= string and saved JSON hold the same state", nm))
    dr <- new_driver(paste0(app$url, "/", s))
    Sys.sleep(DEBOUNCE_WAIT); e2e_idle(dr)
    # date_range on its own line, so a date-restore defect does not drown
    # every other key's result. A fixture recorded with the default range
    # stores the recording day as its end date; an old link restores that as
    # an explicit end date (not today's), so this keeps passing on later days.
    bad <- input_mismatches(dr, want)
    bad_date <- grep("^date_range:", bad, value = TRUE)
    bad <- setdiff(bad, bad_date)
    check(length(bad) == 0, paste0(nm, ": the recorded link restores the filter inputs (date range aside)",
                                   if (length(bad)) paste0(" -- ", paste(bad, collapse = "; ")) else ""))
    check(length(bad_date) == 0, paste0(nm, ": ... and the recorded date range",
                                        if (length(bad_date)) paste0(" -- ", bad_date) else ""))
    close_driver(dr)
  }
})

# ── 11 ────────────────────────────────────────────────────────────────────────
section("11. PDF report downloads", {
  if (!nzchar(Sys.which("pdflatex"))) skip("pdflatex not on PATH: PDF report not checked") else {
  d$run_js("$(\"a[data-value='Tools']\").tab('show');"); e2e_idle(d)
  t0 <- Sys.time()
  # A failing render makes Shiny answer 404; the reason is in the app log.
  p <- tryCatch(d$get_download("dl_report"), error = function(e) NULL)
  magic <- if (!is.null(p) && file.exists(p)) readBin(p, "raw", 4) else raw()
  if (is.null(p)) {
    l <- readLines(app$log, warn = FALSE)
    why <- tail(grep("Quitting from|Error", l, value = TRUE), 3)
    check(FALSE, sprintf("dl_report returns a PDF -- download failed; app log: %s",
                         paste(why, collapse = " | ")))
  } else
  check(identical(rawToChar(magic), "%PDF"),
        sprintf("dl_report returns a PDF (%.0f KB, %.0fs)", file.size(p) / 1024,
                as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  t0 <- Sys.time()
  p2 <- tryCatch(d$get_download("dl_comparison_report_sidebar"), error = function(e) NULL)
  ok2 <- !is.null(p2) && file.exists(p2) && identical(rawToChar(readBin(p2, "raw", 4)), "%PDF")
  check(ok2, sprintf("sidebar 'Compare Paediatric vs Adult' returns a PDF (%.0fs)%s",
                     as.numeric(difftime(Sys.time(), t0, units = "secs")),
                     if (ok2) "" else paste0(" -- app log: ", paste(tail(grep("Quitting from|Error",
                       readLines(app$log, warn = FALSE), value = TRUE), 2), collapse = " | "))))
  }
})

# ── app log ───────────────────────────────────────────────────────────────────
log_lines <- readLines(app$log, warn = FALSE)
warn_lines <- grep("^(Error|Warning: Error)", log_lines, value = TRUE)
if (length(warn_lines)) {
  cat("\nerrors in the app log:\n"); cat(paste0("  ", unique(warn_lines)), sep = "\n")
}

cat("\n")
if (length(failures)) { cat(sprintf("%d check(s) failed\n", length(failures))); finish(1L) }
cat("all checks passed\n")
finish(0L)
