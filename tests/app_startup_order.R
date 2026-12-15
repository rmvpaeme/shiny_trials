# Everything app.R runs while it is being sourced must already be defined.
#
#   Rscript tests/app_startup_order.R
#
# app.R loads the data at its top level (trials_data <- load_trial_data()),
# inside a tryCatch that turns any error into "no data". A constant defined
# BELOW that line but used by a function the load calls is therefore not a
# crash: the app starts, empty. SPONSOR_SEP did exactly that.
#
# This parses app.R and never evaluates it, so it cannot load or rebuild the
# cache. For every top-level statement that runs at source time, it follows the
# functions that statement can reach and checks that every app.R-level name
# they use is assigned earlier in the file.
# Exit 0 = pass, 1 = fail.

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}

exprs <- parse("app.R", keep.source = TRUE)
lines <- vapply(attr(exprs, "srcref"), function(s) as.integer(s[1]), integer(1))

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

# Names a statement can reach: its own globals, plus those of every app.R
# function among them, transitively. The LATEST definition of a function at or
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
  if (length(bad)) late <- c(late, sprintf("app.R:%d uses %s (defined at line %s)", lines[i],
                                           bad, lines[first_at[bad]]))
}
if (length(late)) cat(paste0("        ", unique(late), "\n"), sep = "")
check(!length(late), "no top-level statement reaches a name that is assigned later")

cat("2. the check itself sees the data load and the constant it tripped on\n")
load_at <- which(name_of %in% "trials_data")[1]
check(!is.na(load_at), "app.R assigns trials_data at its top level")
check("SPONSOR_SEP" %in% reach(load_at), "the data load reaches SPONSOR_SEP")
check(first_at[["SPONSOR_SEP"]] < load_at, "SPONSOR_SEP is assigned before the data load")

if (length(failures)) { cat(sprintf("\n%d check(s) FAILED\n", length(failures))); quit(status = 1) }
cat("\nAll checks passed.\n")
