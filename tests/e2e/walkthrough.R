# Browser walkthrough: one screenshot per tab, plus the sidebar, for a human
# (or an agent) to look at.
#
#   tests/with_scratch_app.sh Rscript tests/e2e/walkthrough.R
#   WALKTHROUGH_OUT=$TMPDIR/before tests/with_scratch_app.sh Rscript tests/e2e/walkthrough.R
#
# Why. The smoke test (tests/e2e/smoke.R) proves outputs render without
# errors; it cannot tell an empty chart from a full one, a legend with odd
# categories, or a box that overflows. Before and after each refactor phase,
# take a set of these and compare them by eye. Default filters, fixed 1440 x
# 900 viewport, full-page captures of each tab once its outputs are idle.
#
# Same requirements as smoke.R: dev-only shinytest2 + chromote, Chrome, a
# local port, outside the Claude Code sandbox, and ONLY through the scratch
# wrapper (a plain app start rebuilds the cache from the real database).
#
# Exit 0 = every screenshot written, 1 = some failed, 2 = cannot measure.

source("tests/e2e/helpers.R")

why_not <- e2e_preflight()
if (!is.null(why_not)) {
  cat(sprintf("cannot measure: %s\n", why_not))
  quit(save = "no", status = 2L)
}

out_dir <- Sys.getenv("WALKTHROUGH_OUT")
if (!nzchar(out_dir)) out_dir <- file.path(Sys.getenv("TMPDIR", tempdir()), "walkthrough")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

app <- e2e_start_app()
d <- NULL
failed <- character()
finish <- function(status) {
  if (!is.null(d)) try(d$stop(), silent = TRUE)
  e2e_stop_app(app)
  quit(save = "no", status = status)
}

d <- e2e_driver(app$url, width = 1440, height = 900)
cat(sprintf("default filters: %s trials\n\n", e2e_count(d)))

shot <- function(file, selector) {
  path <- file.path(out_dir, file)
  ok <- tryCatch({ d$get_screenshot(path, selector = selector); TRUE },
                 error = function(e) { cat("  ", conditionMessage(e), "\n"); FALSE })
  if (ok && file.exists(path)) cat(sprintf("  %s\n", normalizePath(path)))
  else failed <<- c(failed, file)
}

# Sidebar with both collapsible menus expanded.
d$run_js("$('.sidebar-menu .treeview > a').each(function(){
            if (!$(this).parent().hasClass('menu-open')) $(this).click(); });")
Sys.sleep(1)
shot("00_sidebar.png", ".main-sidebar")

for (i in seq_along(E2E_TAB_NAMES)) {
  tab <- E2E_TAB_NAMES[i]
  e2e_open_tab(d, tab)
  # Plotly and leaflet draw after the server goes idle; give them a moment.
  Sys.sleep(2)
  errs <- e2e_tab_errors(d, tab)
  if (length(errs)) cat(sprintf("  %s: output errors: %s\n", tab, paste(errs, collapse = " | ")))
  shot(sprintf("%02d_%s.png", i, tab), sprintf("#shiny-tab-%s", tab))
}

cat("\n")
if (length(failed)) { cat(sprintf("%d screenshot(s) failed\n", length(failed))); finish(1L) }
cat(sprintf("%d screenshots in %s\n", length(E2E_TAB_NAMES) + 1, normalizePath(out_dir)))
finish(0L)
