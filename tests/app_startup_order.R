# Everything app.R runs while it is being sourced must already be defined.
#
#   Rscript tests/app_startup_order.R
#
# app.R loads the data at its top level (load_app_state(), around
# load_trial_data()),
# inside a tryCatch that turns any error into "no data". A constant defined
# BELOW that line but used by a function the load calls is therefore not a
# crash: the app starts, empty. SPONSOR_SEP did exactly that.
#
# This parses app.R and never evaluates it, so it cannot load or rebuild the
# cache. app.R loads the R/ files listed in R/load_all.R with source_files();
# their statements run at that point, so they are spliced into app.R's
# statement list where it calls source_files() (and where it sources
# R/load_all.R itself). For every statement that runs at source time, it then
# follows the functions that statement can reach and checks that every name
# defined in app.R or a loaded R/ file is assigned earlier in that order.
# Exit 0 = pass, 1 = fail.

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}

parse_file <- function(f) {
  ex <- parse(f, keep.source = TRUE)
  list(exprs = as.list(ex),
       where = sprintf("%s:%d", f, vapply(attr(ex, "srcref"), function(s) as.integer(s[1]), integer(1))))
}
# The lists themselves: R/load_all.R only assigns vectors and one function.
layer <- new.env()
sys.source("R/load_all.R", envir = layer)
loads_files <- function(e) {
  if (is.call(e) && identical(e[[1]], as.name("source_files"))) return(eval(e[[2]], layer))
  if (is.call(e) && identical(e[[1]], as.name("source")) && identical(e[[2]], "R/load_all.R"))
    return("R/load_all.R")
  NULL
}
app <- parse_file("app.R")
exprs <- list(); lines <- character(); spliced <- character()
for (i in seq_along(app$exprs)) {
  files <- loads_files(app$exprs[[i]])
  if (is.null(files)) {
    exprs <- c(exprs, app$exprs[i]); lines <- c(lines, app$where[i]); next
  }
  for (f in files) {
    p <- parse_file(f)
    exprs <- c(exprs, p$exprs); lines <- c(lines, p$where); spliced <- c(spliced, f)
  }
}

assigned_name <- function(e) {
  if (is.call(e) && (identical(e[[1]], as.name("<-")) || identical(e[[1]], as.name("="))) &&
      is.name(e[[2]])) as.character(e[[2]]) else NA_character_
}
is_function_def <- function(e) {
  !is.na(assigned_name(e)) && is.call(e[[3]]) && identical(e[[3]][[1]], as.name("function"))
}

name_of  <- vapply(exprs, assigned_name, character(1))
is_fun   <- vapply(exprs, is_function_def, logical(1))
first_at <- tapply(seq_along(exprs)[!is.na(name_of)], name_of[!is.na(name_of)], min)

globals_of <- function(e) {
  f <- eval(call("function", NULL, e), baseenv())
  codetools::findGlobals(f, merge = TRUE)
}
fun_globals <- lapply(seq_along(exprs), function(i) if (is_fun[i]) globals_of(exprs[[i]][[3]]) else NULL)

# Names a statement can reach: its own globals, plus those of every app.R or
# R/ function among them, transitively. The LATEST definition of a function at or
# before the statement is the one that would run.
reach <- function(i) {
  seen <- character(); todo <- globals_of(exprs[[i]])
  while (length(todo)) {
    g <- todo[1]; todo <- todo[-1]
    if (g %in% seen) next
    seen <- c(seen, g)
    defs <- which(name_of %in% g & is_fun)
    if (length(defs)) todo <- c(todo, unlist(fun_globals[defs]))
  }
  seen
}

cat("1. every statement app.R runs at source time finds its names defined\n")
run_now <- which(!is_fun)
late <- character()
for (i in run_now) {
  used <- intersect(reach(i), names(first_at))
  bad <- used[first_at[used] > i]
  if (length(bad)) late <- c(late, sprintf("%s uses %s (defined at %s)", lines[i],
                                           bad, lines[first_at[bad]]))
}
if (length(late)) cat(paste0("        ", unique(late), "\n"), sep = "")
check(!length(late), "no top-level statement reaches a name that is assigned later")

cat("2. the check itself sees the data load and the constant it tripped on\n")
check(all(layer$DATA_LAYER_FILES %in% spliced) && "R/load_all.R" %in% spliced,
      sprintf("the %d data-layer file(s) and R/load_all.R are followed into the statement list",
              length(layer$DATA_LAYER_FILES)))
load_at <- which(!is_fun & vapply(exprs, function(e)
  any(c("load_app_state", "load_trial_data") %in% globals_of(e)), logical(1)))[1]
check(!is.na(load_at), sprintf("app.R runs the data load at its top level (%s)",
                               if (is.na(load_at)) "not found" else lines[load_at]))
check("SPONSOR_SEP" %in% reach(load_at), "the data load reaches SPONSOR_SEP")
check(first_at[["SPONSOR_SEP"]] < load_at,
      sprintf("SPONSOR_SEP is assigned (%s) before the data load", lines[first_at[["SPONSOR_SEP"]]]))

if (length(failures)) { cat(sprintf("\n%d check(s) FAILED\n", length(failures))); quit(status = 1) }
cat("\nAll checks passed.\n")
