# ==============================================================================
# rmarkdown/_common.R
#
# Shared helpers, Nord Light palettes, ggplot2 theme, LaTeX table/KPI wrappers,
# and dashboard data-layer bridge for report.Rmd and comparison_report.Rmd.
# Pure R + ggplot2 + knitr; no Shiny dependency.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(ggplot2)
  library(stringr)
  library(lubridate)
  library(scales)
  library(knitr)
})

`%||%` <- function(x, y) {
  if (is.null(x) || length(x) == 0L || (length(x) == 1L && is.na(x))) y else x
}

# ── Locate repository root and bridge pure dashboard data-layer helpers ───────
find_report_repo_root <- function() {
  starts <- unique(c(getwd(), dirname(getwd())))
  for (s in starts) {
    cur <- normalizePath(s, mustWork = FALSE)
    for (i in seq_len(6L)) {
      if (file.exists(file.path(cur, "app.R")) && dir.exists(file.path(cur, "R"))) return(cur)
      parent <- dirname(cur)
      if (identical(parent, cur)) break
      cur <- parent
    }
  }
  normalizePath(getwd(), mustWork = FALSE)
}

REPORT_REPO_ROOT <- find_report_repo_root()

# When rendered inside Shiny, globalenv() already has DATA_LAYER_FILES loaded.
# When knitted standalone from CLI / RStudio, source the pure data-layer files
# we rely on so report logic cannot diverge from the dashboard.
ensure_dashboard_helpers <- function(root = REPORT_REPO_ROOT, target_env = parent.frame()) {
  if (!exists("SPONSOR_SEP", envir = target_env, inherits = TRUE)) {
    assign("SPONSOR_SEP", "; ", envir = target_env)
  }
  if (!exists("STATUS_CHOICES", envir = target_env, inherits = TRUE)) {
    assign("STATUS_CHOICES",
           c("Ongoing", "Completed", "Withdrawn", "Not Authorised", "Administrative", "Unknown"),
           envir = target_env)
  }
  pop_path <- file.path(root, "config", "population_by_year.csv")
  if (file.exists(pop_path) && !nzchar(Sys.getenv("POP_BY_YEAR_PATH", ""))) {
    Sys.setenv(POP_BY_YEAR_PATH = pop_path)
  }
  needed <- list(
    sponsor_type_group   = file.path(root, "R", "labels.R"),
    sponsor_long         = file.path(root, "R", "choices.R"),
    effective_population = file.path(root, "R", "derive.R"),
    EU_CHILD_POP         = file.path(root, "R", "countries.R")
  )
  for (fn in names(needed)) {
    if (!exists(fn, envir = target_env, inherits = TRUE) && file.exists(needed[[fn]])) {
      try(sys.source(needed[[fn]], envir = target_env), silent = TRUE)
    }
  }
}

ensure_dashboard_helpers(REPORT_REPO_ROOT, environment())

# Lightweight fallbacks if knitted completely outside the repo tree
if (!exists("SPONSOR_SEP", inherits = TRUE)) SPONSOR_SEP <- "; "
if (!exists("SPONSOR_TYPE_GROUPS", inherits = TRUE)) {
  SPONSOR_TYPE_GROUPS <- c("Industry", "Non-commercial", "Unknown")
}
if (!exists("STATUS_CHOICES", inherits = TRUE)) {
  STATUS_CHOICES <- c("Ongoing", "Completed", "Withdrawn", "Not Authorised", "Administrative", "Unknown")
}
if (!exists("sponsor_type_group", inherits = TRUE)) {
  sponsor_type_group <- function(x) {
    k <- tolower(trimws(as.character(x)))
    out <- rep("Non-commercial", length(k))
    out[!is.na(k) & k == "industry"] <- "Industry"
    out[is.na(k) | k %in% c("", "unknown")] <- "Unknown"
    out
  }
}
if (!exists("sponsor_type_label", inherits = TRUE)) {
  sponsor_type_label <- function(x) {
    s <- trimws(as.character(x))
    s[is.na(s) | s == ""] <- "Unknown"
    str_to_sentence(gsub("_", " ", s))
  }
}
if (!exists("sponsor_long", inherits = TRUE)) {
  sponsor_long <- function(df) {
    if (is.null(df) || !nrow(df) || !"sponsor_label" %in% names(df)) return(df)
    df %>%
      separate_rows(sponsor_label, sep = fixed(SPONSOR_SEP)) %>%
      mutate(sponsor_label = str_trim(sponsor_label)) %>%
      filter(sponsor_label != "")
  }
}

# ── Canonical Nord Light Palette (aligned with R/theme.R) ─────────────────────
BLUE   <- "#5E81AC"; FROST  <- "#81A1C1"; TEAL   <- "#88C0D0"
GREEN  <- "#A3BE8C"; YELLOW <- "#EBCB8B"; ORANGE <- "#D08770"
RED    <- "#BF616A"; PURPLE <- "#B48EAD"; GRAY   <- "#4C566A"
MUTED  <- "#8C96A5"; LIGHT  <- "#ECEFF4"; DARK   <- "#2E3440"
NORD8  <- c(BLUE, GREEN, ORANGE, TEAL, PURPLE, YELLOW, RED, FROST)

REG_COLS <- c(EUCTR = BLUE, CTIS = TEAL)

STATUS_LEVELS <- c("Ongoing", "Completed", "Withdrawn", "Not Authorised", "Administrative", "Unknown")
STATUS_COLS   <- c(
  Ongoing          = GREEN,
  Completed        = BLUE,
  Withdrawn        = ORANGE,
  `Not Authorised` = RED,
  Administrative   = PURPLE,
  Unknown          = MUTED
)

SPONSOR_COLS <- c(
  Industry         = ORANGE,
  `Non-commercial` = BLUE,
  Unknown          = "#A3A8B0"
)

GROUP_COLS <- c(Paediatric = BLUE, Adult = GREEN)

AGE_LEVELS <- c("Paediatric", "Paediatric & Adult", "Adult", "Unknown")
AGE_COLS   <- c(
  Paediatric           = BLUE,
  `Paediatric & Adult` = GREEN,
  Adult                = ORANGE,
  Unknown              = MUTED
)

PIP_COLS     <- c(Yes = GREEN, No = FROST, Unknown = MUTED)
RESULTS_COLS <- c("Results posted" = GREEN, "No results posted" = RED)

# ── ggplot2 Print Theme ───────────────────────────────────────────────────────
theme_rep <- function(base = 9) {
  theme_minimal(base_size = base, base_family = "sans") %+replace% theme(
    plot.title       = element_text(size = base + 1.2, face = "bold", color = DARK, hjust = 0,
                                    margin = margin(b = 2)),
    plot.subtitle    = element_text(size = base - 0.8, color = GRAY, hjust = 0,
                                    margin = margin(b = 6)),
    axis.title       = element_text(size = base - 0.5, color = GRAY),
    axis.text        = element_text(size = base - 1, color = GRAY),
    axis.text.y      = element_text(margin = margin(r = 3)),
    panel.grid.major = element_line(color = LIGHT, linewidth = 0.45),
    panel.grid.minor = element_blank(),
    legend.position  = "bottom",
    legend.title     = element_blank(),
    legend.key.size  = unit(0.32, "cm"),
    legend.text      = element_text(size = base - 1.2, color = GRAY),
    plot.margin      = margin(5, 14, 5, 5),
    plot.background  = element_rect(fill = "white", color = NA),
    panel.background = element_rect(fill = "white", color = NA),
    strip.text       = element_text(size = base - 0.3, face = "bold", color = DARK),
    strip.background = element_rect(fill = "#F4F6F9", color = NA)
  )
}

# ── Formatting & Data Helpers ─────────────────────────────────────────────────
fmt_n   <- function(x) ifelse(is.na(x), "\u2014", format(round(as.numeric(x)), big.mark = ",", scientific = FALSE, trim = TRUE))
fmt_num <- function(x, digits = 1) {
  ifelse(is.na(x) | !is.finite(x), "\u2014",
         formatC(as.numeric(x), format = "f", digits = digits, big.mark = ","))
}
fmt_pct <- function(x, digits = 1) ifelse(is.na(x) | !is.finite(x), "\u2014", sprintf(paste0("%.", digits, "f%%"), x))

# Last complete calendar year present in a Date vector (avoids partial-year cliff drops)
last_complete_year <- function(dates) {
  d <- as.Date(dates)
  d <- d[!is.na(d) & d <= Sys.Date()]
  if (!length(d)) return(as.integer(format(Sys.Date(), "%Y")) - 1L)
  mx <- max(d)
  yr <- as.integer(format(mx, "%Y"))
  if (as.integer(format(mx, "%m")) == 12L && as.integer(format(mx, "%d")) >= 15L) yr else yr - 1L
}

iqr_str <- function(x, digits = 1) {
  x <- x[!is.na(x) & is.finite(x)]
  if (!length(x)) return("\u2014")
  q <- quantile(x, c(0.25, 0.75), na.rm = TRUE)
  paste0(fmt_num(q[1], digits), "\u2013", fmt_num(q[2], digits))
}

med_iqr_str <- function(x, digits = 1) {
  x <- x[!is.na(x) & is.finite(x)]
  if (!length(x)) return("\u2014")
  q <- quantile(x, c(0.25, 0.5, 0.75), na.rm = TRUE)
  sprintf("%s (%s\u2013%s)", fmt_num(q[2], digits), fmt_num(q[1], digits), fmt_num(q[3], digits))
}

mean_sd_str <- function(x, digits = 1) {
  x <- x[!is.na(x) & is.finite(x)]
  if (!length(x)) return("\u2014")
  if (length(x) == 1L) return(fmt_num(x[1], digits))
  sprintf("%s \u00b1 %s", fmt_num(mean(x), digits), fmt_num(sd(x), digits))
}

# Vectorised count of " / "-separated entries per row (replaces slow rowwise())
split_count <- function(x, sep = " / ") {
  ok <- !is.na(x) & nzchar(trimws(as.character(x)))
  out <- rep(NA_integer_, length(x))
  out[ok] <- str_count(as.character(x[ok]), fixed(sep)) + 1L
  out
}

# Dynamic figure height for horizontal bar charts so labels never overlap
bar_fig_height <- function(n_bars, min_h = 3.0, max_h = 7.6, per_bar = 0.23, extra = 1.1) {
  max(min_h, min(max_h, n_bars * per_bar + extra))
}

# Prepare a standard report frame with canonical columns guaranteed present
prepare_report_df <- function(df) {
  if (!"analysis_register" %in% names(df)) df$analysis_register <- df$register
  reg_levels <- unique(c("EUCTR", "CTIS", as.character(na.omit(df$register))))
  an_levels  <- unique(c("EUCTR", "CTIS", as.character(na.omit(df$analysis_register))))
  df$register          <- factor(as.character(df$register), levels = reg_levels)
  df$analysis_register <- factor(coalesce(as.character(df$analysis_register), as.character(df$register)),
                                 levels = an_levels)
  if (!"trial_duration_days" %in% names(df)) df$trial_duration_days <- NA_real_
  if (!"sponsor_label" %in% names(df)) df$sponsor_label <- if ("sponsor_name" %in% names(df)) df$sponsor_name else NA_character_
  if (!"sponsor_type" %in% names(df)) df$sponsor_type <- NA_character_
  if (!"has_non_eea_sites" %in% names(df)) df$has_non_eea_sites <- NA_character_
  if (!"decision_date_spread_days" %in% names(df)) df$decision_date_spread_days <- NA_real_
  if (!"first_registration_date" %in% names(df)) df$first_registration_date <- df$submission_date_parsed

  df$sponsor_type_raw_cat <- sponsor_type_label(df$sponsor_type)
  df$sponsor_group <- factor(sponsor_type_group(df$sponsor_type), levels = SPONSOR_TYPE_GROUPS)
  df$status_f <- factor(coalesce(as.character(df$status), "Unknown"), levels = STATUS_LEVELS)
  df
}

# ── LaTeX Escaping, Booktabs Tables & KPI Strip ───────────────────────────────
latex_esc <- function(x) {
  x <- as.character(x)
  x <- gsub("\\", "\\textbackslash{}", x, fixed = TRUE)
  x <- gsub("([#$%&_{}])", "\\\\\\1", x)
  x <- gsub("~", "\\textasciitilde{}", x, fixed = TRUE)
  x <- gsub("^", "\\textasciicircum{}", x, fixed = TRUE)
  x
}

nk <- function(x, cap = NULL, cn = colnames(x), al = NULL, lw = FALSE) {
  cap_esc <- if (!is.null(cap) && nzchar(cap)) latex_esc(cap) else NULL
  knitr::kable(x, format = "latex", booktabs = TRUE, linesep = "",
               caption = cap_esc, col.names = cn, align = al,
               longtable = lw, escape = TRUE)
}

# Wrapped two-column tabularx table (prevents wide filter lists overflowing A4)
render_filter_table <- function(f, include_age = TRUE) {
  fmt_vec <- function(v, sep = ", ", empty = "All") {
    if (is.null(v) || length(v) == 0L || all(is.na(v)) || identical(v, "All")) return(empty)
    paste(as.character(v), collapse = sep)
  }
  status_val <- fmt_vec(f$status, ", ")
  if (!is.null(f$status) && length(f$status) > 0L && !("Not Authorised" %in% f$status)) {
    status_val <- paste0(status_val, " (excludes Not Authorised)")
  }
  rows <- list(
    c("Trial Status",             status_val),
    c("Source Register",          fmt_vec(f$register, ", ")),
    c("First Registration Date",  if (length(f$date_range) >= 2)
                                    paste(as.character(f$date_range[1]), "to", as.character(f$date_range[2]))
                                  else "All dates"),
    c("Age Group",                if (include_age) fmt_vec(f$age_group, ", ")
                                  else "Not applied (all age groups included for comparison)"),
    c("Sponsor / Company",        fmt_vec(f$sponsor, "; ")),
    c("Country / Member State",   fmt_vec(f$country, "; ")),
    c("Product / Substance",      fmt_vec(f$product, "; ")),
    c("Trial Phase",              fmt_vec(f$phase, ", ")),
    c("Part of PIP",              fmt_vec(f$pip, ", ")),
    c("Orphan Designation",       fmt_vec(f$orphan, ", ")),
    c("COVID-19 Trials",          fmt_vec(f$covid19, ", ")),
    c("Trial Scope",              fmt_vec(f$mononational, ", ")),
    c("MedDRA Organ Class",       fmt_vec(f$organ_class, "; ")),
    c("Condition (MedDRA Term)",  fmt_vec(f$condition, "; ")),
    c("Free-text Search",         if (is.null(f$text_search) || !nzchar(as.character(f$text_search)) ||
                                      identical(f$text_search, "(none)")) "(none)" else as.character(f$text_search))
  )
  # Truncate excessively long selections (>280 chars) to keep page 1 tidy
  body <- vapply(rows, function(r) {
    val <- r[[2]]
    if (nchar(val) > 280L) val <- paste0(substr(val, 1L, 277L), "...")
    sprintf("\\textbf{%s} & %s \\\\", latex_esc(r[[1]]), latex_esc(val))
  }, character(1))
  cat("\\begin{table}[H]\n\\centering\\footnotesize\n")
  cat("\\renewcommand{\\arraystretch}{1.04}\n")
  cat("\\begin{tabularx}{\\textwidth}{@{}lX@{}}\n\\toprule\n")
  cat("\\textbf{Filter} & \\textbf{Active Selection} \\\\\n\\midrule\n")
  cat(paste(body, collapse = "\n"), "\n")
  cat("\\bottomrule\n\\end{tabularx}\n\\end{table}\n")
}

# Executive KPI strip inside a subtle Nord card box (4-5 cells in ONE clean row)
render_kpi_strip <- function(items) {
  n <- length(items)
  col_spec <- paste(rep(">{\\centering\\arraybackslash}X", n), collapse = "")
  vals <- vapply(items, function(it) {
    sub_part <- if (!is.null(it$sub) && nzchar(it$sub)) {
      sprintf("\\newline{\\footnotesize\\color{nordmuted}%s}", latex_esc(it$sub))
    } else ""
    sprintf("{\\large\\bfseries\\color{norddark}%s}\\newline{\\footnotesize\\color{nordgray}%s}%s",
            latex_esc(it$value), latex_esc(it$label), sub_part)
  }, character(1))
  cat("\\begin{kpicardbox}\n")
  cat("\\setlength{\\tabcolsep}{5pt}\n")
  cat(sprintf("\\begin{tabularx}{\\linewidth}{@{}%s@{}}\n", col_spec))
  cat(paste(vals, collapse = " & "), " \\\\\n")
  cat("\\end{tabularx}\n\\end{kpicardbox}\n")
}

# Full-width fitted booktabs table (first column wraps in X, remaining columns right-aligned)
render_fit_table <- function(df, cap = NULL, cn = colnames(df), al = NULL, font_cmd = "\\footnotesize") {
  nc <- ncol(df)
  if (is.null(al)) al <- c("X", rep("r", nc - 1L))
  spec <- paste0("@{}", paste(al, collapse = ""), "@{}")
  head_row <- paste(sprintf("\\textbf{%s}", latex_esc(cn)), collapse = " & ")
  body_rows <- apply(df, 1, function(r) {
    paste(latex_esc(as.character(r)), collapse = " & ")
  })
  cat("\\begin{table}[H]\n\\centering\n")
  if (!is.null(cap) && nzchar(cap)) {
    cat(sprintf("\\caption{%s}\n", latex_esc(cap)))
  }
  cat(font_cmd, "\n\\setlength{\\tabcolsep}{4pt}\n", sep = "")
  cat(sprintf("\\begin{tabularx}{\\textwidth}{%s}\n\\toprule\n", spec))
  cat(head_row, " \\\\\n\\midrule\n")
  cat(paste0(body_rows, " \\\\"), sep = "\n")
  cat("\n\\bottomrule\n\\end{tabularx}\n\\end{table}\n")
}

# Multi-page booktabs longtable with repeated headers on continuation pages
render_long_table <- function(df, cap = NULL, cn = colnames(df), al = NULL, font_cmd = "\\footnotesize") {
  nc <- ncol(df)
  if (is.null(al)) al <- c("l", rep("r", nc - 1L))
  spec <- paste0("@{}", paste(al, collapse = ""), "@{}")
  head_row <- paste(sprintf("\\textbf{%s}", latex_esc(cn)), collapse = " & ")
  body_rows <- apply(df, 1, function(r) {
    paste(latex_esc(as.character(r)), collapse = " & ")
  })
  cat("\\begingroup", font_cmd, "\n", sep = "")
  cat(sprintf("\\begin{longtable}{%s}\n", spec))
  if (!is.null(cap) && nzchar(cap)) {
    cat(sprintf("\\caption{%s} \\\\\n", latex_esc(cap)))
  }
  cat("\\toprule\n", head_row, " \\\\\n\\midrule\n\\endfirsthead\n", sep = "")
  cat(sprintf("\\multicolumn{%d}{@{}l}{\\textit{\\footnotesize Continued from previous page}} \\\\\n", nc))
  cat("\\toprule\n", head_row, " \\\\\n\\midrule\n\\endhead\n", sep = "")
  cat("\\midrule\n",
      sprintf("\\multicolumn{%d}{r@{}}{\\textit{\\footnotesize Continued on next page}} \\\\\n", nc),
      "\\endfoot\n\\bottomrule\n\\endlastfoot\n", sep = "")
  cat(paste0(body_rows, " \\\\"), sep = "\n")
  cat("\n\\end{longtable}\n\\endgroup\n")
}

# ── Population-Normalised Country Rates (Eurostat demo_pjan via R/derive.R) ───
compute_country_pop_rates <- function(df, pop_col = "total_pop") {
  if (!exists("effective_population", inherits = TRUE) ||
      !exists("EU_CHILD_POP", inherits = TRUE)) {
    return(tibble(Member_state = character(), n = integer(), rate_per_m = numeric()))
  }
  by_year <- if (exists("POP_BY_YEAR", inherits = TRUE) && !is.null(POP_BY_YEAR)) POP_BY_YEAR else {
    tibble(country = character(), year = integer(), child_pop = numeric(), total_pop = numeric())
  }
  long <- df %>%
    filter(!is.na(Member_state), Member_state != "") %>%
    select(Member_state, year = analysis_year) %>%
    separate_rows(Member_state, sep = " / ") %>%
    mutate(Member_state = str_trim(Member_state)) %>%
    filter(Member_state != "")
  if (!nrow(long)) return(tibble(Member_state = character(), n = integer(), rate_per_m = numeric()))

  eff <- effective_population(long$Member_state, long$year, pop_col, by_year, EU_CHILD_POP)
  long %>%
    count(Member_state, name = "n") %>%
    left_join(eff, by = c("Member_state" = "country")) %>%
    filter(!is.na(pop), pop > 0) %>%
    mutate(rate_per_m = n / (pop / 1000)) %>%
    arrange(desc(rate_per_m))
}

# ── Top Normalised Sponsors Helper (via sponsor_long()) ───────────────────────
SPONSOR_PLACEHOLDERS <- c("missing", "na", "n/a", "unknown", "none", "not applicable", "not available")

compute_top_sponsors <- function(df, top_n = 20L) {
  if (!nrow(df)) return(tibble(sponsor_label = character(), sponsor_group = factor(), n = integer(), pct = numeric()))
  N_trials <- nrow(df)
  sponsor_long(df) %>%
    filter(!is.na(sponsor_label),
           nzchar(trimws(sponsor_label)),
           !(tolower(trimws(sponsor_label)) %in% SPONSOR_PLACEHOLDERS)) %>%
    group_by(sponsor_label) %>%
    summarise(
      n = n_distinct(`_id`),
      sponsor_group = {
        g <- as.character(sponsor_group)
        known <- g[!is.na(g) & g != "Unknown"]
        if (length(known)) names(sort(table(known), decreasing = TRUE))[1] else "Unknown"
      },
      .groups = "drop"
    ) %>%
    arrange(desc(n), sponsor_label) %>%
    slice_head(n = top_n) %>%
    mutate(
      sponsor_group = factor(sponsor_group, levels = SPONSOR_TYPE_GROUPS),
      pct = round(n / N_trials * 100, 1)
    )
}
