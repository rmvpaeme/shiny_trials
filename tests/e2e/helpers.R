# Shared plumbing for the browser tests in tests/e2e/ (smoke.R, walkthrough.R).
#
# Sourced, not run. Starts the dashboard in a background R process on a free
# local port, attaches a headless Chrome to it through shinytest2, and offers
# small DOM helpers that find elements by tab name, visible text, CSS class or
# id SUFFIX ([id$='plot_phase']). The app is split into one module per tab, so
# an output called `plot_phase` in the module is `phase-plot_phase` in the page,
# and a suffix selector finds it either way. The sidebar filters and `tabs`
# stay in the root server (backward-compatibility contract), so those are
# addressed by id.
#
# Exit codes follow the repo convention: the caller exits 2 ("cannot
# measure") when e2e_preflight() returns a reason.

E2E_TAB_NAMES <- c("overview", "chartbuilder", "data", "analytics_therapeutic",
                   "analytics_geography", "analytics_pip", "analytics_substances",
                   "migration", "analytics_sponsors", "analytics_general_stats",
                   "phase", "map", "sponsor_compare", "country_compare",
                   "compliance", "about")

# NULL when the browser test can run, otherwise the reason it cannot.
e2e_preflight <- function() {
  # The scratch wrapper points DB_PATH at a file that does not exist. Without
  # it, starting the app rebuilds the cache from the real 12 GB database and
  # deletes rows from it. Refuse rather than risk that.
  root <- Sys.getenv("APP_SCRATCH_ROOT")
  if (!nzchar(root))
    return("not running under tests/with_scratch_app.sh (APP_SCRATCH_ROOT unset)")
  db <- Sys.getenv("DB_PATH")
  if (!nzchar(db) || file.exists(db))
    return(sprintf("DB_PATH '%s' is unset or exists; the app would rebuild from it", db))
  cache <- Sys.getenv("CACHE_PATH")
  if (!nzchar(cache) || !startsWith(normalizePath(cache, mustWork = FALSE),
                                    normalizePath(root, mustWork = FALSE)))
    return("CACHE_PATH is not inside the scratch directory")
  for (v in c("SPONSOR_V2_DIR", "SUBSTANCE_V2_DIR", "DATA_DIR"))
    if (nzchar(Sys.getenv(v))) return(sprintf("%s is set (rebuild env sourced)", v))
  for (p in c("shinytest2", "chromote", "callr", "httpuv"))
    if (!requireNamespace(p, quietly = TRUE))
      return(sprintf("R package '%s' is not installed (dev-only: install.packages(\"%s\"))", p, p))
  chrome <- tryCatch(chromote::find_chrome(), error = function(e) NULL)
  if (is.null(chrome) || !nzchar(chrome))
    return("no Chrome/Chromium binary found (chromote::find_chrome())")
  if (!file.exists("app.R")) return("run from the repository root")
  NULL
}

# Start `shiny::runApp(".")` in a background R session that inherits the
# scratch environment. Returns list(proc, url, log).
e2e_start_app <- function(load_timeout = 300) {
  port <- httpuv::randomPort(host = "127.0.0.1")
  log <- tempfile("e2e_app_", fileext = ".log")
  proc <- callr::r_bg(function(port) {
    options(shiny.testmode = TRUE)   # lets AppDriver read input/output values
    shiny::runApp(".", port = port, host = "127.0.0.1", launch.browser = FALSE)
  }, args = list(port = port), stdout = log, stderr = "2>&1",
     wd = getwd(), supervise = TRUE)
  url <- sprintf("http://127.0.0.1:%d", port)
  t0 <- Sys.time()
  repeat {
    if (!proc$is_alive()) {
      cat(readLines(log, warn = FALSE), sep = "\n")
      stop("app process exited before it served a page")
    }
    ok <- tryCatch(curl::curl_fetch_memory(url)$status_code == 200,
                   error = function(e) FALSE)
    if (ok) break
    if (as.numeric(difftime(Sys.time(), t0, units = "secs")) > load_timeout) {
      proc$kill()
      stop(sprintf("app did not answer within %ds (log: %s)", load_timeout, log))
    }
    Sys.sleep(1)
  }
  cat(sprintf("app up at %s after %.0fs (log: %s)\n", url,
              as.numeric(difftime(Sys.time(), t0, units = "secs")), log))
  list(proc = proc, url = url, log = log)
}

e2e_stop_app <- function(app_proc) {
  if (!is.null(app_proc) && app_proc$proc$is_alive()) {
    app_proc$proc$interrupt(); Sys.sleep(1)
    if (app_proc$proc$is_alive()) app_proc$proc$kill()
  }
}

# A fresh browser session on `url` (may carry ?f=...). Waits until the trial
# count is drawn, i.e. the data has loaded and the first filter pass is done.
e2e_driver <- function(url, width = 1440, height = 900, timeout_ms = 120000) {
  # AppDriver$new() calls testthat::skip_on_cran(), which skips unless this is set.
  Sys.setenv(NOT_CRAN = "true")
  drv <- shinytest2::AppDriver$new(url, width = width, height = height,
                                   load_timeout = timeout_ms, timeout = timeout_ms,
                                   check_names = FALSE)
  drv$wait_for_js("document.querySelector('.trial-count-n') !== null",
                  timeout = timeout_ms)
  e2e_idle(drv)
  drv
}

e2e_idle <- function(drv, duration = 800, timeout = 120000)
  invisible(tryCatch(drv$wait_for_idle(duration = duration, timeout = timeout),
                     error = function(e) NULL))

js_str <- function(x) jsonlite::toJSON(x, auto_unbox = TRUE)

# Trial count from the sidebar bar ("1,234 / 5,678 trials").
e2e_count <- function(drv) {
  txt <- drv$get_js("var e=document.querySelector('.trial-count-n'); e ? e.textContent : ''")
  suppressWarnings(as.integer(gsub("[^0-9]", "", txt)))
}

e2e_open_tab <- function(drv, tab) {
  drv$set_inputs(tabs = tab, wait_ = FALSE)
  drv$wait_for_js(sprintf(
    "(function(){var p=document.getElementById('shiny-tab-%s'); return p && p.classList.contains('active');})()",
    tab), timeout = 30000)
  e2e_idle(drv, duration = 1500)
}

# Output errors inside one tab pane, validation messages excluded.
# Returns the error texts (character(0) = none).
e2e_tab_errors <- function(drv, tab) {
  unlist(drv$get_js(sprintf(
    "Array.from(document.querySelectorAll('#shiny-tab-%s .shiny-output-error'))
       .filter(function(e){return !e.classList.contains('shiny-output-error-validation') &&
                                  !e.classList.contains('shiny-output-error-silent');})
       .map(function(e){return (e.id || '?') + ': ' + e.textContent.trim().slice(0,200);})", tab)))
}

# Set a selectize input (works for server-side selectize, where the options
# are not in the page yet) by its exact id or an id suffix.
e2e_set_selectize <- function(drv, id_suffix, values) {
  drv$run_js(sprintf(
    "(function(){var el=document.querySelector(\"select[id$='%s']\");
      var s=el.selectize; var v=%s;
      v.forEach(function(x){ if(!s.options[x]) s.addOption({value:x,label:x}); });
      s.setValue(v);})()", id_suffix, js_str(as.list(values))))
}

# Set a plain selectInput (selectize or not) by id suffix.
e2e_set_select <- function(drv, id_suffix, value) {
  drv$run_js(sprintf(
    "(function(){var el=document.querySelector(\"select[id$='%s']\");
      if(el.selectize){ el.selectize.setValue(%s); }
      else { el.value=%s; $(el).trigger('change'); }})()",
    id_suffix, js_str(value), js_str(value)))
}

# Full id of the first element whose id ends in `suffix` (for get_download).
e2e_find_id <- function(drv, suffix) {
  drv$get_js(sprintf("var e=document.querySelector(\"[id$='%s']\"); e ? e.id : ''", suffix))
}

# A real mouse click (CDP Input events) at the centre of the first match.
# DT row selection ignores jQuery-triggered clicks; it needs mouse events.
e2e_mouse_click <- function(drv, selector) {
  r <- unlist(drv$get_js(sprintf(
    "(function(){var e=document.querySelector(%s); if(!e) return null;
      e.scrollIntoView({block:'center'}); var b=e.getBoundingClientRect();
      return [b.left + b.width/2, b.top + b.height/2];})()", js_str(selector))))
  if (length(r) != 2) stop("nothing to click: ", selector)
  cs <- drv$get_chromote_session()
  for (type in c("mousePressed", "mouseReleased"))
    cs$Input$dispatchMouseEvent(type = type, x = r[1], y = r[2], button = "left", clickCount = 1)
  invisible(TRUE)
}

e2e_visible <- function(drv, selector) {
  isTRUE(drv$get_js(sprintf(
    "(function(){var e=document.querySelector(%s); return !!(e && e.offsetParent !== null);})()",
    js_str(selector))))
}

e2e_text <- function(drv, selector) {
  drv$get_js(sprintf("(function(){var e=document.querySelector(%s); return e ? e.innerText : '';})()",
                     js_str(selector)))
}

e2e_search <- function(drv) drv$get_js("window.location.search")

# Decode a ?f= search string into the filter list.
e2e_decode_f <- function(search) {
  f <- shiny::parseQueryString(search)$f
  if (is.null(f)) return(NULL)
  jsonlite::fromJSON(rawToChar(base64enc::base64decode(f)), simplifyVector = TRUE)
}
