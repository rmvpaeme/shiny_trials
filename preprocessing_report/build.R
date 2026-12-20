# ══════════════════════════════════════════════════════════════════════════════
# preprocessing_report/build.R
#
# Generates the self-contained www/preprocessing.html audit report from the
# live cache, SQLite database (read-only), normalisation logs, v2 registries,
# and curation_app/R/field_spec.R — with zero Pandoc / R Markdown / external
# CDN dependencies.
#
# CLI usage:
#   Rscript preprocessing_report/build.R
#   Rscript preprocessing_report/build.R --output=www/preprocessing.html
#   Rscript preprocessing_report/build.R --compact          # omit full gzipped logs
#   Rscript preprocessing_report/build.R --json-out=/tmp/audit.json
# ══════════════════════════════════════════════════════════════════════════════

find_script_dir <- function() {
  cmd_args <- commandArgs(trailingOnly = FALSE)
  file_arg <- grep("^--file=", cmd_args, value = TRUE)
  if (length(file_arg) > 0L) {
    return(dirname(normalizePath(sub("^--file=", "", file_arg[[1L]]), mustWork = FALSE)))
  }
  if (dir.exists("preprocessing_report")) return(normalizePath("preprocessing_report", mustWork = TRUE))
  normalizePath(getwd(), mustWork = TRUE)
}

build_preprocessing_report <- function(
    output_path     = "www/preprocessing.html",
    compact         = FALSE,
    json_out        = NULL,
    script_dir      = find_script_dir(),
    ...
) {
  collector_path <- file.path(script_dir, "collect_data.R")
  template_path  <- file.path(script_dir, "template.html")
  css_path       <- file.path(script_dir, "styles.css")
  js_path        <- file.path(script_dir, "app.js")

  for (p in c(collector_path, template_path, css_path, js_path)) {
    if (!file.exists(p)) stop("Required report asset missing: ", p)
  }

  env <- new.env(parent = globalenv())
  sys.source(collector_path, envir = env)

  data <- env$collect_preprocessing_data(embed_full_logs = !isTRUE(compact), ...)

  if (!is.null(json_out) && nzchar(json_out)) {
    dir.create(dirname(json_out), recursive = TRUE, showWarnings = FALSE)
    summary_only <- data
    summary_only$packed_logs <- NULL
    jsonlite::write_json(summary_only, json_out, auto_unbox = TRUE, na = "null", pretty = TRUE)
  }

  json_str <- as.character(jsonlite::toJSON(data, auto_unbox = TRUE, na = "null"))
  # Prevent embedded "</script>" sequences from prematurely closing the JSON tag
  json_str <- gsub("</", "<\\/", json_str, fixed = TRUE)

  read_text <- function(p) paste(readLines(p, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  html <- read_text(template_path)
  css  <- read_text(css_path)
  js   <- read_text(js_path)

  # Use fixed=TRUE replacement via split/join so "$" or "\" in JSON/JS never expand as regex backrefs
  replace_token <- function(haystack, token, value) {
    parts <- strsplit(haystack, token, fixed = TRUE)[[1L]]
    if (length(parts) != 2L) stop("Template token missing or duplicated: ", token)
    paste0(parts[[1L]], value, parts[[2L]])
  }

  html <- replace_token(html, "/*__INLINE_CSS__*/", css)
  html <- replace_token(html, "/*__REPORT_JSON__*/", json_str)
  html <- replace_token(html, "/*__INLINE_JS__*/", js)

  out_dir <- dirname(output_path)
  if (nzchar(out_dir) && !dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)
  con <- file(output_path, open = "wb", encoding = "UTF-8")
  on.exit(close(con), add = TRUE)
  writeBin(charToRaw(enc2utf8(html)), con)

  size_mb <- round(file.info(output_path)$size / 1048576, 2)
  message(sprintf("Preprocessing report written to %s (%.2f MB, collected in %.1fs)",
                  output_path, size_mb, data$meta$collect_seconds))
  invisible(list(output_path = output_path, size_mb = size_mb, data = data))
}

# Run when invoked directly via Rscript
if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  out_path <- "www/preprocessing.html"
  compact  <- "--compact" %in% args
  json_out <- NULL

  for (a in args) {
    if (grepl("^--output=", a))   out_path <- sub("^--output=", "", a)
    if (grepl("^--json-out=", a)) json_out <- sub("^--json-out=", "", a)
  }

  build_preprocessing_report(output_path = out_path, compact = compact, json_out = json_out)
}
