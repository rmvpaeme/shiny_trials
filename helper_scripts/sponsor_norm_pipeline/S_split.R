#!/usr/bin/env Rscript
# Pass S — split a sponsor string that names more than one sponsor.
#
# "University of Edinburgh / NHS Lothian" is two sponsors. Without this pass the
# whole string is ONE string to the pipeline, so the mint has to pick one of the
# two (runs disagree on which: 5 of the disputes in the 500-block run) and the
# trial is credited to one sponsor only. User decision 2026-12-02: each sponsor
# is its own line.
#
# WHERE IT SITS. Before blocking. The decision lands in S_split.csv (raw string
# -> parts), and 1_export_trial_sponsors.R applies it: a split trial gets one row
# per part in trial_sponsors_raw.csv. Every later pass then sees ordinary
# strings, so block / mint / assign / consolidate keep "one string, one
# organisation" and need no change. E_emit writes one label row per (trial,
# sponsor); the app shows them joined with "; " and counts the trial for each.
#
# WHAT IT ASKS. Only candidate strings: ones containing a separator ("/", ";",
# "+", "&", "and", "und", "et", "y", "e", "with", " - ", ...). The model decides;
# the regex only saves calls. Parts must be pieces of the string, copied
# verbatim (checked in R), so a part can never be a name the model invented.
#
# Parts of ONE organisation (two subsidiaries of one company, a department and
# its hospital, a name with its translation) stay whole: the prompt says so, and
# if the model splits them anyway, both parts resolve to one entity and E_emit
# writes one row.
#
# Usage
#   Rscript .../S_split.R --dry-run
#   Rscript .../S_split.R --sync --limit=20                 # Claude, prompt check
#   Rscript .../S_split.R --hpc-export=<tag> [--limit=N] [--only=<csv>]   # Qwen, 5 runs + vote
#   Rscript .../S_split.R --hpc-import=<tag>
#   then: Rscript .../1_export_trial_sponsors.R             # applies the splits
#
# Output: $SPONSOR_V2_DIR/S_split.csv, one row per string asked:
#   cache_key, raw_sponsor, n_parts, parts (" || "-joined), confidence, reason,
#   model_id, prompt_version, decided_at_utc, batch_id

suppressPackageStartupMessages({
  library(dplyr); library(readr); library(tibble); library(purrr)
})

script_path <- local({
  a <- commandArgs(FALSE); hit <- a[grepl("^--file=", a)]
  if (length(hit)) normalizePath(sub("^--file=", "", hit[[1L]]), mustWork = TRUE) else NA_character_
})
script_dir   <- if (!is.na(script_path)) dirname(script_path) else getwd()
project_root <- normalizePath(file.path(script_dir, "..", ".."), mustWork = TRUE)
pp <- function(...) file.path(project_root, ...)

source(pp("helper_scripts", "llm_norm", "client.R"))
source(pp("helper_scripts", "llm_norm", "hpc.R"))
source(pp("helper_scripts", "llm_norm", "consensus.R"))
source(pp("helper_scripts", "sponsor_norm_pipeline", "split_apply.R"))

args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag, default = NA_character_) {
  hit <- args[startsWith(args, paste0(flag, "="))]
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else default
}
dry_run <- "--dry-run" %in% args
do_sync <- "--sync"    %in% args
limit   <- suppressWarnings(as.integer(arg_value("--limit")))
hpc     <- llm_hpc_flags(args)

if (!dry_run && !do_sync && !hpc$any) {
  stop("Pick a mode: --dry-run, --sync, --hpc-export=<tag> or --hpc-import=<tag>", call. = FALSE)
}

MODEL_ID       <- if (hpc$any) LLM_HPC_MODEL_ID else arg_value("--model", "claude-sonnet-5")
PROMPT_VERSION <- "sponsor-split-v1"
MAX_TOKENS     <- 2048L

V2         <- Sys.getenv("SPONSOR_V2_DIR", unset = pp("config", "sponsor_norm_v2"))
DATA_DIR   <- Sys.getenv("DATA_DIR", unset = pp("data"))
RAW_PATH   <- file.path(DATA_DIR, "trial_sponsors_raw.csv")
CACHE_PATH <- sponsor_split_path(V2)
SPEND_PATH <- file.path(V2, "llm_spend.csv")

# ── Schema and prompt ─────────────────────────────────────────────────────────

SPLIT_SCHEMA <- list(
  type = "object",
  additionalProperties = FALSE,
  required = list("parts", "confidence"),
  properties = list(
    parts      = list(type = "array", items = list(type = "string")),
    confidence = list(type = "number"),
    reason     = list(type = "string")
  )
)

SYSTEM_PROMPT <- paste(
  "You decide whether a clinical-trial sponsor string names more than one sponsor organisation.",
  "",
  "Return 'parts': one entry per separate sponsor organisation, each COPIED VERBATIM from the",
  "string (an exact piece of it, same spelling). If the string names one organisation, return",
  "one part: the whole string.",
  "",
  "ONE organisation (return the whole string as the only part):",
  "- a department, clinic, unit or person together with its institution",
  "  ('Department of Oncology, Ghent University Hospital'; 'Prof. Dr. X, Charite Berlin')",
  "- subsidiaries, divisions or country companies of ONE company or group",
  "  ('Boehringer Ingelheim International GmbH / Boehringer Ingelheim Espana S.A.';",
  "  'Bayer Consumer Care AG / Bayer AG')",
  "- a name that itself contains 'and', '&', 'und', 'et', 'y' or 'e'",
  "  ('Guys and St Thomas NHS Foundation Trust'; 'Johnson & Johnson';",
  "  'Barts and the London NHS Trust'; 'Fundacion para la Investigacion y la Formacion')",
  "- one organisation written twice: in two languages, or as acronym plus full name",
  "  ('Universitair Ziekenhuis Gent / Ghent University Hospital';",
  "  'EORTC - European Organisation for Research and Treatment of Cancer')",
  "- an organisation with its address, city or country",
  "",
  "SEVERAL organisations (one part each):",
  "- independent institutions listed together as joint sponsors",
  "  ('University of Edinburgh / NHS Lothian';",
  "  'Cambridge University Hospitals NHS Foundation Trust and the University of Cambridge';",
  "  'Kings College London / Guys and St Thomas NHS Foundation Trust')",
  "- different companies co-sponsoring ('Faes Farma S.A. / A. Menarini Industrie Farmaceutiche')",
  "- an agency and the institution it belongs to, when both are named as sponsors",
  "  ('Inserm-ANRS' is two parts: 'Inserm' and 'ANRS')",
  "A university and its university hospital are DIFFERENT organisations.",
  "",
  "Each part names one organisation completely: keep its department or address with it, and",
  "drop only the connecting words between parts ('/', ';', 'and', 'and the', 'with',",
  "'in collaboration with'). confidence is 0-1: how sure you are of the number of parts.",
  sep = "\n"
)

# ── Work list ─────────────────────────────────────────────────────────────────

if (!is.na(hpc$import)) {
  job  <- llm_hpc_job(hpc$import, pass = "sponsor_S_split")
  work <- job$items
} else {
  if (!file.exists(RAW_PATH)) stop("Missing ", RAW_PATH, " — run 1_export_trial_sponsors.R first.", call. = FALSE)
  raw <- read_csv(RAW_PATH, show_col_types = FALSE, progress = FALSE,
                  col_types = cols(.default = "c"))
  # Ask about the ORIGINAL strings: after a split is applied, raw_sponsor holds
  # the parts and raw_sponsor_full the string they came from.
  full <- if ("raw_sponsor_full" %in% names(raw)) coalesce(raw$raw_sponsor_full, raw$raw_sponsor) else raw$raw_sponsor
  strings <- tibble(raw_sponsor = full, `_id` = raw$`_id`) |>
    distinct() |>
    count(raw_sponsor, name = "n_trials") |>
    filter(sponsor_split_candidate(raw_sponsor)) |>
    arrange(desc(n_trials))

  work <- strings |>
    mutate(key = vapply(raw_sponsor, function(s) llm_cache_key(s, PROMPT_VERSION, MODEL_ID), character(1)))
  cache <- llm_cache_read(CACHE_PATH)
  done  <- if (is.null(cache)) character() else unique(cache$cache_key[!is.na(cache$n_parts)])
  message(sprintf("candidate strings: %d (%d trials); %d already decided",
                  nrow(work), sum(work$n_trials), sum(work$key %in% done)))
  work <- work |> filter(!key %in% done)
  # --only=<csv with a raw_sponsor column>: a chosen test set (e.g. known joint
  # sponsors next to look-alikes), instead of the top of the candidate list.
  only_path <- arg_value("--only")
  if (!is.na(only_path)) {
    keep <- read_csv(only_path, show_col_types = FALSE, col_types = cols(.default = "c"))
    if (!"raw_sponsor" %in% names(keep)) stop("--only file needs a raw_sponsor column", call. = FALSE)
    work <- work |> filter(raw_sponsor %in% keep$raw_sponsor)
    message(sprintf("--only: %d of %d listed strings are candidates", nrow(work), nrow(keep)))
  }
  if (!is.na(limit) && limit > 0L) work <- head(work, limit)
  if (!nrow(work)) { message("Nothing to split."); quit(save = "no", status = 0L) }
  work <- work |>
    mutate(content = purrr::map(raw_sponsor, ~ list(list(type = "text",
             text = paste0("Sponsor string:\n", .x)))))
}

# ── Parse ─────────────────────────────────────────────────────────────────────

parse_split <- function(outcome, item, batch_id = NA_character_) {
  raw <- item$raw_sponsor[[1L]]
  row <- function(parts, conf, reason) tibble(
    cache_key = item$key[[1L]], raw_sponsor = raw,
    n_parts = if (is.null(parts)) NA_integer_ else length(parts),
    parts = if (is.null(parts)) NA_character_ else paste(parts, collapse = SPLIT_PARTS_SEP),
    confidence = conf, reason = reason, model_id = MODEL_ID,
    prompt_version = PROMPT_VERSION, decided_at_utc = utc_now(), batch_id = batch_id)
  if (!isTRUE(outcome$ok)) return(row(NULL, NA_real_, outcome$error %||% "failed"))
  a <- outcome$value
  if (!split_parts_valid(raw, a$parts)) {
    return(row(NULL, NA_real_, "a part is not a piece of the string"))
  }
  parts <- split_parts_clean(raw, a$parts)
  row(parts, suppressWarnings(as.numeric(unlist(a$confidence)))[1] %||% NA_real_,
      as.character(unlist(a$reason))[1] %||% NA_character_)
}

CACHE_COLS <- c("cache_key", "raw_sponsor", "n_parts", "parts", "confidence", "reason",
                "model_id", "prompt_version", "decided_at_utc", "batch_id")

save_rows <- function(rows) {
  merged <- llm_cache_merge(llm_cache_read(CACHE_PATH), rows, key_col = "cache_key")
  llm_cache_write(merged[, CACHE_COLS], CACHE_PATH, sort_by = "raw_sponsor")
  ok <- rows |> filter(!is.na(n_parts))
  message(sprintf("wrote %d rows to %s: %d split, %d kept whole, %d failed",
                  nrow(rows), basename(CACHE_PATH), sum(ok$n_parts > 1L),
                  sum(ok$n_parts == 1L), sum(is.na(rows$n_parts))))
  sp <- ok |> filter(n_parts > 1L)
  if (nrow(sp)) {
    message("  examples:")
    for (i in seq_len(min(10L, nrow(sp)))) {
      message(sprintf("    %s\n      -> %s", sp$raw_sponsor[[i]], gsub(SPLIT_PARTS_SEP, "  |  ", sp$parts[[i]], fixed = TRUE)))
    }
  }
}

spec <- llm_spec(MODEL_ID, PROMPT_VERSION, SYSTEM_PROMPT, SPLIT_SCHEMA,
                 effort = "low", max_tokens = MAX_TOKENS)

# ── Modes ─────────────────────────────────────────────────────────────────────

if (!is.na(hpc$export)) {
  llm_hpc_export(spec, work, hpc$export, pass = "sponsor_S_split", thinking = "on")
  quit(save = "no", status = 0L)
}
if (!is.na(hpc$import)) {
  rows <- llm_hpc_import(job, consensus = function(a, it) consensus_split(a, it),
                         parse = function(o, it, bid) parse_split(o, it, bid))
  if (nrow(rows)) save_rows(rows)
  message("Run 1_export_trial_sponsors.R to apply the splits.")
  quit(save = "no", status = 0L)
}
if (dry_run) {
  est <- llm_dry_run(spec, work, label = paste("S_split /", MODEL_ID), spend_path = SPEND_PATH)
  llm_budget_guard(est$est_cost_batch, SPEND_PATH, "S_split")
  quit(save = "no", status = 0L)
}
if (do_sync) {
  est <- llm_dry_run(spec, work, label = paste("S_split /", MODEL_ID), spend_path = SPEND_PATH)
  llm_budget_guard(est$est_cost_sync %||% est$est_cost_batch, SPEND_PATH, "S_split")
  rows <- llm_sync(spec, work, parse = function(o, it) parse_split(o, it))
  save_rows(rows)
  llm_spend_record_sync(SPEND_PATH, "S_split", MODEL_ID, rows)
  message("Run 1_export_trial_sponsors.R to apply the splits.")
}
