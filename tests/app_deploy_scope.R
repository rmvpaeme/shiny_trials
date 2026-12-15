# The dashboard's R/ files must work the way Shiny and Posit run app.R.
#
#   Rscript tests/app_deploy_scope.R
#
# Needs no database and loads no cache: it parses app.R and the R/ files, and
# sources only the data layer (which defines functions and reads two small
# config files). The curation app has the same test (tests/curation_deploy_scope.R)
# because it shipped the bug this one guards against.
#
# ── WHY THIS EXISTS ───────────────────────────────────────────────────────────
#
# app.R loads R/ with source() (R/load_all.R), which evaluates each file into
# globalenv(). app.R's OWN top level is not globalenv: Shiny, even under a
# local runApp(), and Posit Connect evaluate the app file in an environment of
# its own. So a function in R/ that reads trials_data, an alias table or a
# constant assigned in app.R fails with "object not found" on the server —
# while every test that sources app.R with local = FALSE (the equivalence
# tests do) puts everything in globalenv and never sees it.
#
# Exit 0 = pass, 1 = fail.

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}

layer <- new.env()
sys.source("R/load_all.R", envir = layer)
data_files <- layer$DATA_LAYER_FILES
app_files  <- layer$APP_LAYER_FILES
r_files    <- c(data_files, app_files)

assigned_name <- function(e) {
  if (is.call(e) && (identical(e[[1]], as.name("<-")) || identical(e[[1]], as.name("="))) &&
      is.name(e[[2]])) as.character(e[[2]]) else NA_character_
}
top_names <- function(f) unique(stats::na.omit(vapply(as.list(parse(f, keep.source = FALSE)),
                                                      assigned_name, character(1))))
app_names <- top_names("app.R")
r_names   <- unique(unlist(lapply(r_files, top_names)))
# The names server() assigns at its own top level (rv, filt, tc, the chart
# helpers, ...). An app-layer function that reads one of them as a global
# (instead of receiving it as an argument) fails the same way on the server.
server_names <- local({
  srv <- Filter(function(e) identical(assigned_name(e), "server"), as.list(parse("app.R", keep.source = FALSE)))
  body <- if (length(srv)) srv[[1]][[3]][[3]] else NULL
  if (is.call(body) && identical(body[[1]], as.name("{")))
    unique(stats::na.omit(vapply(as.list(body)[-1], assigned_name, character(1)))) else character()
})

cat("1. one load path\n")
check(file.exists("R/_disable_autoload.R"),
      "R/_disable_autoload.R exists, so Shiny does not source R/*.R by itself")
check(all(file.exists(r_files)), "every file in DATA_LAYER_FILES / APP_LAYER_FILES exists")
unlisted <- setdiff(list.files("R", pattern = "\\.[Rr]$", full.names = TRUE),
                    c(r_files, "R/load_all.R", "R/_disable_autoload.R"))
check(!length(unlisted), sprintf("every R/ file is in a layer list (with autoload off an unlisted file never loads)%s",
                                 if (length(unlisted)) paste0(": ", paste(unlisted, collapse = ", ")) else ""))
check(!anyDuplicated(r_files), "no file is listed twice")
app_calls <- vapply(as.list(parse("app.R", keep.source = FALSE)), function(e) paste(deparse(e), collapse = " "), "")
check(any(app_calls == 'source("R/load_all.R")'), "app.R sources R/load_all.R")
check(any(app_calls == "source_files(DATA_LAYER_FILES)"), "app.R loads DATA_LAYER_FILES")
check(!length(app_files) || any(app_calls == "source_files(APP_LAYER_FILES)"),
      "app.R loads APP_LAYER_FILES (when it lists any)")
check(!any(grepl('source\\("R/(?!load_all\\.R)', app_calls, perl = TRUE)),
      "app.R sources no R/ file outside the lists")

cat("\n2. no R/ function depends on a name assigned only in app.R\n")
# Every global an R/ function reads (codetools), against app.R's top-level
# assignments. Column names in dplyr verbs show up as globals too, but they are
# not assigned in app.R, so they do not match.
orphans <- character()
for (f in r_files) {
  for (e in as.list(parse(f, keep.source = FALSE))) {
    nm <- assigned_name(e)
    if (is.na(nm)) next
    # findGlobals() also walks the functions and reactives defined inside a
    # definition's body (closures in chart_helpers(), observers in a
    # *_server() function), so their free names are checked too.
    g <- codetools::findGlobals(eval(call("function", NULL, e[[3]]), baseenv()), merge = TRUE)
    hit <- setdiff(intersect(g, c(app_names, server_names)), r_names)
    if (length(hit)) orphans <- c(orphans, sprintf("%s: %s reads %s", f, nm, paste(hit, collapse = ", ")))
  }
}
if (length(orphans)) cat(paste0("        ", orphans, "\n"), sep = "")
check(length(server_names) > 0, sprintf("server()'s own assignments are found (%d names)", length(server_names)))
check(!length(orphans), "every name an R/ definition reads is defined in R/ or comes from a package (not by app.R or server())")
# The same, by name, for the startup state, whether or not app.R assigns it
# under that name at the moment (a local variable of that name is fine).
state <- c("trials_data", "SPONSOR_ALIASES", "SUBSTANCE_ALIASES", "APP_STATE", "sponsor_review_queue")
readers <- character()
for (f in r_files) for (e in as.list(parse(f, keep.source = FALSE))) {
  nm <- assigned_name(e)
  if (is.na(nm)) next
  g <- codetools::findGlobals(eval(call("function", NULL, e[[3]]), baseenv()), merge = TRUE)
  if (any(state %in% g)) readers <- c(readers, sprintf("%s: %s", f, nm))
}
check(!length(readers), sprintf("no R/ definition reads trials_data, the alias tables or APP_STATE as a global%s",
                                if (length(readers)) paste0(" (", paste(readers, collapse = ", "), ")") else ""))

cat("\n3. app.R does not redefine what R/ defines\n")
dup <- intersect(app_names, r_names)
check(!length(dup), sprintf("no name is assigned both in app.R and in an R/ file%s",
                            if (length(dup)) paste0(" (", paste(dup, collapse = ", "), ")") else ""))
for (k in c("DATA_PROCESSING_VERSION", "SPONSOR_SEP", "DB_PATH", "CACHE_PATH"))
  check(k %in% r_names && !k %in% app_names, sprintf("%s is assigned in R/, not in app.R", k))

cat("\n4. the data layer works when app.R's top level is NOT globalenv\n")
# Reproduce the arrangement: data layer into globalenv, as app.R does; app.R's
# own assignments somewhere else; then call data-layer functions from there.
suppressPackageStartupMessages({
  library(dplyr); library(tidyr); library(stringr); library(lubridate)
})
source("R/load_all.R")
suppressMessages(source_files(DATA_LAYER_FILES))
app_env <- new.env(parent = globalenv())
local({
  # What app.R assigns at its top level lands HERE, not in globalenv. A
  # data-layer function that still read these would see nothing, or this.
  trials_data <- "app.R's copy"
  SPONSOR_ALIASES <- SUBSTANCE_ALIASES <- "app.R's copy"
  d <- tibble::tibble(`_id` = c("t1", "t2"),
                      sponsor_label = c("Uni A; Hospital B", "Pharma C"),
                      sponsor_name_raw = c("Uni A / Hospital B", "Pharma C AG"),
                      sponsor_raw_parts = c("Uni A; Hospital B", "Pharma C AG"),
                      substance_label = c("Drug X / Drug Y", NA),
                      is_covid19 = c(TRUE, FALSE))
  r <- tryCatch({
    lk <- build_sponsor_alias_lookup(d)
    list(sp = sponsor_filter_choices(d, lk),
         su = substance_filter_choices(d, build_alias_lookup(NULL, NULL)),
         dims = chart_dimension_choices(d, include_none = TRUE),
         dims0 = chart_dimension_choices(NULL),
         long = sponsor_long(d),
         grp = sponsor_type_group(c("industry", NA, "academic")),
         valid = cache_is_valid(cp = tempfile(), dp = tempfile()))
  }, error = function(e) conditionMessage(e))
  check(is.list(r), sprintf("the choice, alias, sponsor and cache functions run from a non-global scope%s",
                            if (is.character(r)) paste0(": ", r) else ""))
  if (is.list(r)) {
    check(identical(r$sp$value, c("Hospital B", "Pharma C", "Uni A")) &&
            r$sp$alias[r$sp$value == "Pharma C"] == "Pharma C AG",
          "sponsor_filter_choices() uses the data and lookup it is given")
    check(identical(r$su$value, c("Drug X", "Drug Y")), "substance_filter_choices() uses the data it is given")
    check("is_covid19" %in% r$dims && !"is_covid19" %in% r$dims0 && r$dims[[1]] == "None",
          "chart_dimension_choices() looks at the data it is given, not at trials_data")
    check(nrow(r$long) == 3, "sponsor_long() splits on SPONSOR_SEP from R/config.R")
    check(identical(r$grp, c("Industry", "Unknown", "Non-commercial")), "sponsor_type_group() runs")
    check(identical(r$valid, FALSE), "cache_is_valid() runs (no cache: FALSE)")
  }
  for (fn in c("load_app_state", "load_trial_data", "cache_is_valid", "prepare_trial_data",
               "attach_sponsor_labels", "attach_trial_overrides", "add_pip_analysis_cache"))
    check(identical(environment(get(fn)), globalenv()), sprintf("%s() is defined in globalenv", fn))
}, envir = app_env)

cat("\n5. the data layer loads without Shiny\n")
out <- system2(file.path(R.home("bin"), "Rscript"),
               c("-e", shQuote(paste('source("R/load_all.R");',
                                     'suppressMessages(source_files(DATA_LAYER_FILES));',
                                     'cat("SHINY", "shiny" %in% loadedNamespaces(), "\\n")'))),
               stdout = TRUE, stderr = TRUE)
res <- grep("^SHINY ", out, value = TRUE)
check(identical(res, "SHINY FALSE "),
      sprintf("a fresh R session sources DATA_LAYER_FILES and shiny is not loaded%s",
              if (!identical(res, "SHINY FALSE ")) paste0(" (", paste(utils::tail(out, 3), collapse = " | "), ")") else ""))

cat("\n6. rebuild_cache.R uses the data layer, not app.R\n")
rb <- vapply(as.list(parse("rebuild_cache.R", keep.source = FALSE)), function(e) paste(deparse(e), collapse = " "), "")
check(!any(grepl('source\\("app\\.R"\\)', rb)), "rebuild_cache.R does not source app.R")
check(any(rb == 'source("R/load_all.R")') && any(rb == "source_files(DATA_LAYER_FILES)"),
      "rebuild_cache.R sources R/load_all.R and DATA_LAYER_FILES")
check(!any(grepl("APP_LAYER_FILES|library\\(shiny", rb)), "rebuild_cache.R loads neither the app layer nor Shiny")

cat("\n")
if (length(failures)) { cat(sprintf("%d check(s) failed\n", length(failures))); quit(save = "no", status = 1L) }
cat("all checks passed\n")
