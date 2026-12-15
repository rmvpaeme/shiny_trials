# Evaluate named definitions from app.R WITHOUT sourcing it.
#
# Sourcing app.R loads (and may rebuild) the data. These helpers parse the
# file and evaluate only the assignments whose target is one of `want`, found
# at the top level or one level inside `server <- function(input, output,
# session) { ... }` (where the filter and plot helpers live today). Functions
# get the returned environment as their enclosure, so they see each other.
#
#   source("tests/helpers/app_defs.R")
#   app <- app_defs(c("plt_layout_args", "apply_trial_filters"))

app_defs <- function(want, file = "app.R", env = new.env()) {
  is_assign <- function(e) is.call(e) && (identical(e[[1]], as.name("<-")) || identical(e[[1]], as.name("="))) &&
    is.name(e[[2]])
  exprs <- as.list(parse(file, keep.source = FALSE))
  srv <- Filter(function(e) is_assign(e) && identical(as.character(e[[2]]), "server"), exprs)
  if (length(srv)) {
    body <- srv[[1]][[3]][[3]]           # function(...) { body }
    if (is.call(body) && identical(body[[1]], as.name("{"))) exprs <- c(exprs, as.list(body)[-1])
  }
  for (e in exprs)
    if (is_assign(e) && as.character(e[[2]]) %in% want) eval(e, env)
  for (f in ls(env)) if (is.function(env[[f]])) environment(env[[f]]) <- env
  missing <- setdiff(want, ls(env))
  if (length(missing)) stop("not found in ", file, ": ", paste(missing, collapse = ", "))
  env
}
