# Evaluate named definitions from app.R and the R/ files it loads, WITHOUT
# sourcing app.R.
#
# Sourcing app.R loads (and may rebuild) the data. These helpers parse the
# files and evaluate only the assignments whose target is one of `want`, found
# at the top level of app.R or of an R/ file listed in R/load_all.R, or one
# level inside `server <- function(input, output, session) { ... }` (where the
# filter and plot helpers live today). Functions get the returned environment
# as their enclosure, so they see each other.
#
#   source("tests/helpers/app_defs.R")
#   app <- app_defs(c("plt_layout_args", "apply_trial_filters"))

# The files the app is assembled from, in load order: the R/ files that
# R/load_all.R lists, then app.R. Only R/load_all.R is evaluated, and it
# assigns nothing but the two lists and source_files().
app_source_files <- function() {
  layer <- new.env()
  sys.source("R/load_all.R", envir = layer)
  c(layer$DATA_LAYER_FILES, layer$APP_LAYER_FILES, "app.R")
}

app_defs <- function(want, files = app_source_files(), env = new.env()) {
  is_assign <- function(e) is.call(e) && (identical(e[[1]], as.name("<-")) || identical(e[[1]], as.name("="))) &&
    is.name(e[[2]])
  exprs <- unlist(lapply(files, function(f) as.list(parse(f, keep.source = FALSE))), recursive = FALSE)
  srv <- Filter(function(e) is_assign(e) && identical(as.character(e[[2]]), "server"), exprs)
  if (length(srv)) {
    body <- srv[[1]][[3]][[3]]           # function(...) { body }
    if (is.call(body) && identical(body[[1]], as.name("{"))) exprs <- c(exprs, as.list(body)[-1])
  }
  for (e in exprs)
    if (is_assign(e) && as.character(e[[2]]) %in% want) eval(e, env)
  for (f in ls(env)) if (is.function(env[[f]])) environment(env[[f]]) <- env
  missing <- setdiff(want, ls(env))
  if (length(missing)) stop("not found in ", paste(files, collapse = ", "), ": ", paste(missing, collapse = ", "))
  env
}
