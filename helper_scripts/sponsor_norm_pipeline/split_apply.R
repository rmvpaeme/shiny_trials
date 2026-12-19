# Joint-sponsor splits: read S_split.csv and apply it to trial sponsor rows.
#
# Shared by S_split.R (which writes the decisions) and
# 1_export_trial_sponsors.R (which applies them). No model calls here.

SPLIT_PARTS_SEP <- " || "

sponsor_split_path <- function(v2_dir) file.path(v2_dir, "S_split.csv")

# Strings worth asking about: they contain something that can join two names.
# Recall over precision — the model decides, this only saves calls.
SPLIT_CANDIDATE_RE <- paste0(
  "/|;|\\+|&|\\s-\\s|",
  "\\b(and|und|et|y|e|with|on behalf of|in collaboration with|in cooperation with)\\b")

sponsor_split_candidate <- function(x) {
  !is.na(x) & grepl(SPLIT_CANDIDATE_RE, x, ignore.case = TRUE, perl = TRUE)
}

# A part made only of generic words ('Hospital', 'University Hospital' in
# 'Karolinska Institutet/ Hospital') names no organisation: it would become a
# 'missing' sponsor row. Such parts are dropped; a split left with one part
# maps the string to that part (user decision 2026-12-19).
SPLIT_GENERIC_WORDS <- c(
  "the", "of", "and", "de", "la", "du", "des", "university", "universitaire", "universitario",
  "universitair", "hospital", "hospitals", "hopital", "hopitaux", "clinic", "clinics", "clinical",
  "general", "department", "dept", "centre", "center", "medical", "institute", "research",
  "foundation", "trust", "nhs", "hospitalier", "ospedale", "klinikum", "ziekenhuis", "unit")
split_part_generic <- function(part) {
  w <- strsplit(tolower(gsub("[^A-Za-z0-9 ]", " ",
                             stringi::stri_trans_general(part, "Latin-ASCII"))), " +")
  vapply(w, function(t) { t <- t[nzchar(t)]; length(t) > 0L && all(t %in% SPLIT_GENERIC_WORDS) },
         logical(1))
}

# raw_sponsor -> parts, for decided splits only (2+ parts), newest prompt
# version. NULL when there is no decision file, which leaves the export exactly
# as it was before splitting existed.
sponsor_split_read <- function(path) {
  if (!file.exists(path)) return(NULL)
  s <- readr::read_csv(path, show_col_types = FALSE, progress = FALSE,
                       col_types = readr::cols(.default = "c"))
  if (!nrow(s) || !all(c("raw_sponsor", "parts", "n_parts") %in% names(s))) return(NULL)
  s$n_parts <- suppressWarnings(as.integer(s$n_parts))
  if ("prompt_version" %in% names(s) && any(!is.na(s$prompt_version))) {
    newest <- sort(unique(stats::na.omit(s$prompt_version)), decreasing = TRUE)[[1L]]
    s <- s[s$prompt_version %in% newest, , drop = FALSE]
  }
  s <- s[!is.na(s$n_parts) & s$n_parts > 1L & !is.na(s$parts), , drop = FALSE]
  if (!nrow(s)) return(NULL)
  s <- s[order(s$decided_at_utc %||% seq_len(nrow(s))), , drop = FALSE]
  s <- s[!duplicated(s$raw_sponsor, fromLast = TRUE), , drop = FALSE]
  parts <- lapply(strsplit(s$parts, SPLIT_PARTS_SEP, fixed = TRUE), function(p) {
    p <- trimws(p)
    keep <- p[!split_part_generic(p)]
    if (length(keep)) keep else p          # all generic: leave the split as it was
  })
  tibble::tibble(raw_sponsor = s$raw_sponsor, parts = parts)
}

# One row per (trial, part). `raw_sponsor` becomes the part, `raw_sponsor_full`
# keeps the original string (equal to raw_sponsor when the trial is not split).
# Part order follows the string, so the first-named sponsor stays first.
sponsor_split_apply <- function(rows, splits) {
  rows$raw_sponsor_full <- rows$raw_sponsor
  if (is.null(splits) || !nrow(splits)) return(rows)
  i <- match(rows$raw_sponsor, splits$raw_sponsor)
  hit <- !is.na(i)
  if (!any(hit)) return(rows)
  expanded <- rows[rep(which(hit), lengths(splits$parts[i[hit]])), , drop = FALSE]
  expanded$raw_sponsor <- trimws(unlist(splits$parts[i[hit]], use.names = FALSE))
  out <- dplyr::bind_rows(rows[!hit, , drop = FALSE], expanded)
  out <- out[order(match(out$`_id`, rows$`_id`)), , drop = FALSE]
  out[!duplicated(out[c("_id", "raw_sponsor")]), , drop = FALSE]
}
