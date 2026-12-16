# Load the dashboard found in the CURRENT DIRECTORY and record every input
# update message its server sends (updateSelectInput(), updateSelectizeInput(),
# updateDateRangeInput(), updateTextInput(), updateTabItems(), ...) at startup
# and after each event that changes filters or the tab. Called by
# tests/app_update_messages.R through tests/helpers/app_harness.R::run_capture(),
# once for the baseline copy of the code and once for the working tree; never
# run by hand.
#
#   Rscript app_update_capture.R updates <quick|full> <out.rds> [input-namespace csv]
#
# Every update*Input() call ends in session$sendInputMessage(id, message).
# shiny's MockShinySession makes that a no-op, so this replaces it with a
# recorder. A module's session (session$makeScope()) in a real ShinySession
# prefixes the id with the module's namespace; the mock's does not, so the
# recorder adds that override too, and a module's update arrives as
# "<module>-<input>", exactly as a browser would receive it. The namespace map
# (tests/fixtures/app_input_namespaces.csv) turns such ids back into the
# pre-refactor id, and names the fixture inputs a module owns.
#
# The mock does not echo an update back into the input, as a browser would;
# both copies of the code see the same inputs, so their messages compare.

args <- commandArgs(trailingOnly = TRUE)
mode <- args[1]; set <- args[2]; out_path <- args[3]
ns_map_path <- if (length(args) >= 4) args[4] else NA_character_
stopifnot(identical(mode, "updates"))

scratch <- Sys.getenv("APP_SCRATCH_ROOT")
repo    <- Sys.getenv("APP_REPO_ROOT")
stopifnot(nzchar(scratch), dir.exists(scratch), nzchar(repo),
          startsWith(normalizePath(Sys.getenv("CACHE_PATH")), normalizePath(scratch)),
          !file.exists(Sys.getenv("DB_PATH")))

suppressMessages(suppressWarnings(source("app.R", local = FALSE)))
stopifnot(exists("server"), is.function(server))

status_default <- get0("STATUS_DEFAULT", ifnotfound = c("Ongoing", "Completed", "Withdrawn", "Administrative", "Unknown"))
base_inputs <- list(
  tabs = "overview", theme_select = "Nord Light", sidebar_tabs = "Filters",
  age_group_filter = "< 18 years", date_range = as.Date(c("2004-01-01", "2026-12-01")),
  text_search = "", product_search = NULL, country_filter = NULL, sponsor_filter = NULL,
  status_filter = status_default, register_filter = c("EUCTR", "CTIS"), phase_filter = NULL,
  pip_filter = "All", orphan_filter = "All", covid_filter = "All",
  organ_class_filter = NULL, condition_filter = NULL,
  explore_x = "analysis_year", explore_group = "None", explore_chart_type = "bar_stacked",
  explore_top_n = 8, explore_per_million = FALSE)

ns_map <- if (!is.na(ns_map_path) && file.exists(ns_map_path))
  utils::read.csv(ns_map_path, colClasses = "character", comment.char = "#") else NULL
namespaced <- function(inputs) {
  if (is.null(ns_map) || !nrow(ns_map)) return(inputs)
  m <- match(names(inputs), ns_map$input)
  names(inputs)[!is.na(m)] <- paste(ns_map$module[m[!is.na(m)]], names(inputs)[!is.na(m)], sep = "-")
  inputs
}
# "<module>-<input>" back to "<input>", for the ids in the map only; any other
# namespaced id stays as it is (and is then a difference).
bare_id <- function(id) {
  if (is.null(ns_map) || !nrow(ns_map)) return(id)
  full <- paste(ns_map$module, ns_map$input, sep = "-")
  ifelse(id %in% full, ns_map$input[match(id, full)], id)
}

# The client data the mock reports, with a chosen url_search (?f= links).
`$.urlclientdata` <- function(x, name)
  if (identical(name, "url_search")) attr(x, "url_search") else shiny:::`$.mockclientdata`(x, name)
`[[.urlclientdata` <- function(x, name) `$.urlclientdata`(x, name)

log <- new.env()
new_session <- function(url_search = NULL) {
  s <- shiny::MockShinySession$new()
  s$sendInputMessage <- function(inputId, message) {
    log$rows[[length(log$rows) + 1L]] <- list(
      event = log$event, id = bare_id(inputId), raw_id = inputId,
      msg = as.character(jsonlite::toJSON(message, auto_unbox = TRUE, null = "null",
                                          digits = NA, force = TRUE)))
    invisible()
  }
  orig_scope <- s$makeScope
  unlockBinding("makeScope", s)
  s$makeScope <- function(namespace) {
    p <- orig_scope(namespace)
    nsf <- shiny::NS(namespace)
    ov <- .subset2(p, "overrides")
    ov$sendInputMessage <- function(inputId, message) s$sendInputMessage(nsf(inputId), message)
    assign("overrides", ov, envir = p)
    p
  }
  if (!is.null(url_search)) {
    cd <- s$clientData
    attr(cd, "url_search") <- url_search
    class(cd) <- c("urlclientdata", class(cd))
    s$clientData <- cd
  }
  s
}
`%||%` <- function(a, b) if (is.null(a)) b else a

fx_dir <- file.path(repo, "tests/fixtures/filter_state")
states <- sub("\\.json$", "", list.files(fx_dir, pattern = "\\.json$"))
presets <- c("ctis_only", "euctr_only", "ongoing_pip", "orphan", "completed", "last_12m",
             "last_year", "adult_only", "paed_only", "neuroblastoma_belgium", "pip_10y",
             "novartis_compare", "belgium_croatia_compare", "gsk_novartis_compare")

# Each run is one session: a list of events, each event a list of inputs to
# set (by their pre-refactor ids), applied in order. The first event of a
# run is the startup.
runs <- list(
  main = c(
    list(startup = base_inputs,
         filter_change = list(country_filter = "Belgium"),
         kpi_ongoing = list(vb_click = "Ongoing"),
         kpi_pip = list(vb_click = "__pip__"),
         kpi_reset = list(vb_click = "__reset__")),
    setNames(lapply(presets, function(p) list(preset_click = p)), paste0("preset:", presets)),
    list(show_not_authorised = list(show_not_authorised = 1L),
         reset = list(reset_filters = 1L),
         nav_to_tab = list(nav_to_tab = "map")),
    setNames(lapply(states, function(st) list(ul_filters = list(
      name = paste0(st, ".json"), datapath = file.path(fx_dir, paste0(st, ".json"))))),
      paste0("filter_file:", states))),
  # Chart Builder axes other than the defaults when the session starts.
  custom_axes = list(startup = utils::modifyList(base_inputs,
                       list(explore_x = "phase", explore_group = "register")))
)
for (st in states)
  runs[[paste0("url:", st)]] <- list(startup = base_inputs)
url_of <- function(run) {
  if (!startsWith(run, "url:")) return(NULL)
  trimws(readLines(file.path(fx_dir, paste0(sub("^url:", "", run), ".url.txt")), warn = FALSE)[1])
}

res <- list()
for (run in names(runs)) {
  message(">>> ", run)
  log$rows <- list()
  sess <- new_session(url_of(run))
  evs <- runs[[run]]
  suppressWarnings(suppressMessages(shiny::testServer(server, {
    for (ev in names(evs)) {
      log$event <- ev
      do.call(session$setInputs, namespaced(evs[[ev]]))
      session$flushReact()
    }
  }, session = sess)))
  rows <- log$rows
  res[[run]] <- data.frame(
    event = vapply(rows, `[[`, "", "event"), id = vapply(rows, `[[`, "", "id"),
    raw_id = vapply(rows, `[[`, "", "raw_id"), msg = vapply(rows, `[[`, "", "msg"),
    stringsAsFactors = FALSE)
  attr(res[[run]], "events") <- names(evs)
}
attr(res, "cwd") <- getwd()
saveRDS(res, out_path)
