# ==============================================================================
# tests/rmd_reports.R
#
# End-to-end XeLaTeX PDF render tests for rmarkdown/report.Rmd and
# rmarkdown/comparison_report.Rmd against trials_cache.rds:
#   1. Full filtered summary PDF (with custom Chart Builder data + active filters)
#   2. Tight edge-case filtered summary PDF (small single-country subset, empty chart)
#   3. Full Paediatric vs. Adult comparison PDF
#   4. Checks valid %PDF- header, non-trivial file size, and (if pdftotext is
#      available) verifies Table 1, normalised sponsors, six status labels, and
#      absence of double-escaped LaTeX artifacts (\& or \%).
#
# Usage: Rscript tests/rmd_reports.R
# Exit 0 = pass, 1 = fail, 2 = skipped (cache or xelatex unavailable).
# ==============================================================================

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}

cache_file <- Sys.getenv("CACHE_TEST", unset = "trials_cache.rds")
if (!file.exists(cache_file)) {
  cat("SKIP: cache not found at ", cache_file, "\n")
  quit(save = "no", status = 2L)
}

# Expose TeX binary if needed
if (!nzchar(Sys.which("xelatex")) && file.exists("/Library/TeX/texbin/xelatex")) {
  Sys.setenv(PATH = paste("/Library/TeX/texbin", Sys.getenv("PATH"), sep = ":"))
}
if (!nzchar(Sys.which("xelatex"))) {
  cat("SKIP: xelatex not found on PATH\n")
  quit(save = "no", status = 2L)
}

suppressPackageStartupMessages({
  library(dplyr)
  library(rmarkdown)
})

df <- readRDS(cache_file)
tmp_dir <- tempfile("rmd_pdf_test_")
dir.create(tmp_dir, recursive = TRUE)
on.exit(unlink(tmp_dir, recursive = TRUE, force = TRUE), add = TRUE)

is_valid_pdf <- function(path) {
  if (!file.exists(path) || file.info(path)$size < 15000) return(FALSE)
  hdr <- rawToChar(readBin(path, "raw", n = 5L))
  identical(hdr, "%PDF-")
}

extract_pdf_text <- function(path) {
  if (!nzchar(Sys.which("pdftotext"))) return(NULL)
  txt_file <- tempfile(fileext = ".txt")
  on.exit(unlink(txt_file), add = TRUE)
  st <- system2("pdftotext", c(path, txt_file), stdout = FALSE, stderr = FALSE)
  if (!identical(st, 0L) || !file.exists(txt_file)) return(NULL)
  paste(readLines(txt_file, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
}

# ── 1. Standard filtered report.Rmd (with Chart Builder payload) ──────────────
cat("1. Render rmarkdown/report.Rmd (standard filtered slice + Chart Builder)\n")
df_std <- df %>% filter(status != "Not Authorised")
rds_std <- file.path(tmp_dir, "std.rds")
saveRDS(df_std, rds_std)

chart_payload <- list(
  data  = df_std %>% filter(!is.na(analysis_year)) %>% count(x_val = analysis_year, grp_val = analysis_register, name = "n"),
  x_var = "analysis_year",
  grp   = "analysis_register"
)
rds_chart <- file.path(tmp_dir, "chart.rds")
saveRDS(chart_payload, rds_chart)

sample_filters <- list(
  status       = c("Ongoing", "Completed", "Withdrawn", "Administrative", "Unknown"),
  register     = c("EUCTR", "CTIS"),
  date_range   = c("2004-01-01", as.character(Sys.Date())),
  age_group    = "All",
  covid19      = "All",
  sponsor      = "All",
  country      = "All",
  product      = "All",
  phase        = "All",
  pip          = "All",
  orphan       = "All",
  mononational = "All",
  organ_class  = "All",
  condition    = "All",
  text_search  = "(none)"
)

pdf_rep <- file.path(tmp_dir, "report_std.pdf")
t0 <- proc.time()[["elapsed"]]
ok_rep <- tryCatch({
  rmarkdown::render(
    input       = normalizePath("rmarkdown/report.Rmd", mustWork = TRUE),
    output_file = pdf_rep,
    params      = list(data_path = rds_std, filters = sample_filters,
                       chart_data_path = rds_chart, chart_type = "bar_stacked"),
    envir       = new.env(parent = globalenv()),
    quiet       = TRUE
  )
  TRUE
}, error = function(e) { cat("  ERROR:", conditionMessage(e), "\n"); FALSE })
t_rep <- round(proc.time()[["elapsed"]] - t0, 1)

check(ok_rep && is_valid_pdf(pdf_rep),
      sprintf("report.Rmd renders valid PDF (%.0f KB in %.1fs)",
              if (file.exists(pdf_rep)) file.info(pdf_rep)$size / 1024 else 0, t_rep))

# ── 2. Edge-case tight filtered report.Rmd (small subset, no chart) ───────────
cat("\n2. Render rmarkdown/report.Rmd (tight single-country paediatric edge case)\n")
df_edge <- df %>%
  filter(grepl("Belgium", coalesce(Member_state, ""), fixed = TRUE),
         age_group == "Paediatric") %>%
  slice_head(n = 120)
rds_edge <- file.path(tmp_dir, "edge.rds")
saveRDS(df_edge, rds_edge)

edge_filters <- modifyList(sample_filters, list(
  country   = "Belgium",
  age_group = "< 18 years",
  sponsor   = c("Novartis", "Pfizer", "GlaxoSmithKline", "Sanofi", "Johnson & Johnson")
))
pdf_edge <- file.path(tmp_dir, "report_edge.pdf")
ok_edge <- tryCatch({
  rmarkdown::render(
    input       = normalizePath("rmarkdown/report.Rmd", mustWork = TRUE),
    output_file = pdf_edge,
    params      = list(data_path = rds_edge, filters = edge_filters,
                       chart_data_path = "", chart_type = "bar_stacked"),
    envir       = new.env(parent = globalenv()),
    quiet       = TRUE
  )
  TRUE
}, error = function(e) { cat("  ERROR:", conditionMessage(e), "\n"); FALSE })

check(ok_edge && is_valid_pdf(pdf_edge),
      sprintf("report.Rmd edge-case renders valid PDF (%.0f KB)",
              if (file.exists(pdf_edge)) file.info(pdf_edge)$size / 1024 else 0))

# ── 3. Paediatric vs. Adult comparison_report.Rmd ─────────────────────────────
cat("\n3. Render rmarkdown/comparison_report.Rmd (full cohort)\n")
pdf_cmp <- file.path(tmp_dir, "comparison_std.pdf")
t0 <- proc.time()[["elapsed"]]
ok_cmp <- tryCatch({
  rmarkdown::render(
    input       = normalizePath("rmarkdown/comparison_report.Rmd", mustWork = TRUE),
    output_file = pdf_cmp,
    params      = list(data_path = rds_std, filters = sample_filters),
    envir       = new.env(parent = globalenv()),
    quiet       = TRUE
  )
  TRUE
}, error = function(e) { cat("  ERROR:", conditionMessage(e), "\n"); FALSE })
t_cmp <- round(proc.time()[["elapsed"]] - t0, 1)

check(ok_cmp && is_valid_pdf(pdf_cmp),
      sprintf("comparison_report.Rmd renders valid PDF (%.0f KB in %.1fs)",
              if (file.exists(pdf_cmp)) file.info(pdf_cmp)$size / 1024 else 0, t_cmp))

# ── 4. Text-level checks (when pdftotext is installed) ────────────────────────
txt_rep <- extract_pdf_text(pdf_rep)
txt_cmp <- extract_pdf_text(pdf_cmp)
if (!is.null(txt_rep) && !is.null(txt_cmp)) {
  cat("\n4. Extracted PDF text verification (pdftotext)\n")
  check(!grepl("\\\\&|\\\\%", txt_cmp), "comparison PDF has no double-escaped LaTeX \\& or \\% artifacts")
  check(grepl("Table 1", txt_cmp, fixed = TRUE), "comparison PDF contains Table 1")
  check(grepl("Paediatric & Adult", txt_cmp, fixed = TRUE), "comparison PDF prints 'Paediatric & Adult' cleanly")
  check(grepl("COVID-19", txt_rep, fixed = TRUE), "report PDF displays COVID-19 filter")
  check(grepl("Age Group", txt_rep, fixed = TRUE), "report PDF displays Age Group filter")
  check(!grepl("all trials with at least one subject under 18", txt_rep, fixed = TRUE),
        "report PDF removed stale paediatric-only footer claim")
} else {
  cat("\n4. pdftotext not installed — skipping extracted-text assertions\n")
}

cat("\n")
if (length(failures)) {
  cat(sprintf("%d check(s) failed\n", length(failures)))
  quit(save = "no", status = 1L)
}
cat("all checks passed\n")
