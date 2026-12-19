#!/usr/bin/env Rscript
# Pass B2 — adjudicate the mint's disputed names.
#
# The HPC mint asks Qwen five times per block and votes per string on the NAME
# (consensus_clusters). A string whose name has fewer than 3 of 5 votes, or a
# tie, is "disputed": it gets the plurality name at a confidence <= 0.6 and goes
# to the review queue. Measured 2026-12-02 on the 20 largest blocks (prompt v3,
# thinking off): 15 of 685 strings, and 12 of them were the SAME organisation
# under different names (Radboudumc / Radboud Universitair Medisch Centrum /
# Radboud University Medical Center; Academisch Medisch Centrum / Amsterdam
# UMC). The grouping was agreed; only the name was not.
#
# This pass asks the model to CHOOSE, never to invent: for each group of
# disputed strings that the runs named identically, the candidates are
#   1. every name the runs proposed (with how many runs proposed it), and
#   2. the nearest names already in use for OTHER strings (undisputed mint
#      clusters of the same prompt version, plus the live registry), found by
#      C_assign's retrieval, each shown with an example string,
# and the answer is a candidate number, or 0 for none of them. Five runs with
# thinking off (see THINKING below), and the usual vote: a choice needs 3 of
# 5 and no tie; otherwise the mint's answer stands and the string stays in the
# review queue. Confidence is AGREEMENT ONLY (user decision 2026-12-03): the
# agreeing runs over the runs that answered, so a cut-off run does not count
# against a choice and the model's uncalibrated self-rating is not used. A
# unanimous choice (1.0) leaves the review queue; 4 agree + 1 other (0.8)
# leaves it only below 20 trials; 3 + 2 (0.6) stays.
#
# WHERE IT SITS. After B_mint's HPC import (it reads B_mint_clusters.csv and
# B_mint_votes.csv), before C_assign: C_assign applies the decisions
# (adjudicate_apply.R) to the mint rows before building the registry. A
# decision is tied to the exact mint answer it was asked about, so re-minting a
# block retires it.
#
# Usage
#   Rscript .../B2_adjudicate.R --dry-run [--limit=N]       # list groups and candidates
#   Rscript .../B2_adjudicate.R --hpc-export=<tag> [--limit=N] [--thinking=on]
#   Rscript .../B2_adjudicate.R --hpc-import=<tag>
#   then: Rscript .../C_assign.R --materialise             # applies the decisions
#   --blocks=<csv> as in B_mint (trial counts per string; optional here)
#   --only=<csv with raw_sponsor>: only disputes among these strings (the HPC
#   cycle: this cycle's mint, never older disputes)
#
# Output: $SPONSOR_V2_DIR/B2_adjudicate.csv, one row per disputed string asked:
#   cache_key, mint_cache_key, block_id, raw_sponsor, mint_canonical,
#   chosen_index, n_candidates, canonical, entity_type, parent, confidence,
#   reason, model_id, prompt_version, mint_prompt_version, decided_at_utc,
#   batch_id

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
source(pp("helper_scripts", "llm_norm", "registry.R"))
source(pp("helper_scripts", "llm_norm", "retrieve.R"))
source(pp("helper_scripts", "llm_norm", "hpc.R"))
source(pp("helper_scripts", "llm_norm", "consensus.R"))
source(pp("helper_scripts", "sponsor_norm_pipeline", "adjudicate_apply.R"))

args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag, default = NA_character_) {
  hit <- args[startsWith(args, paste0(flag, "="))]
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else default
}
dry_run <- "--dry-run" %in% args
limit   <- suppressWarnings(as.integer(arg_value("--limit")))
# Thinking OFF by default (user decision 2026-12-05). Measured on the same 171
# questions: on took 6.4 h for 162 of them and cut off 8% of the answers; off
# took 16 min with none cut off and chose the same name on 110 of 171. Where they
# differed, on won a few university-vs-hospital and rename cases and off won the
# cases on abstained on or broke a rule ('Unknown Institution'). --thinking=on
# stays for comparisons.
THINKING <- arg_value("--thinking", "off")
if (!THINKING %in% c("on", "off")) stop("--thinking must be on or off", call. = FALSE)
hpc     <- llm_hpc_flags(args)

if (!dry_run && !hpc$any) {
  stop("Pick a mode: --dry-run, --hpc-export=<tag> or --hpc-import=<tag>", call. = FALSE)
}

MODEL_ID       <- LLM_HPC_MODEL_ID
PROMPT_VERSION <- "sponsor-adjudicate-v1"
MAX_TOKENS     <- 2048L    # the JSON; with --thinking=on the HPC floor (16384) applies
MAX_STRINGS    <- 15L      # strings shown per request (a group can be larger)
MAX_RUN_NAMES  <- 6L
MAX_ESTABLISHED <- 6L

V2          <- Sys.getenv("SPONSOR_V2_DIR", unset = pp("config", "sponsor_norm_v2"))
MINT_PATH   <- file.path(V2, "B_mint_clusters.csv")
VOTES_PATH  <- file.path(V2, "B_mint_votes.csv")
REG_PATH    <- file.path(V2, "registry.csv")
ASG_PATH    <- file.path(V2, "assignments.csv")
CACHE_PATH  <- sponsor_adjudicate_path(V2)
BLOCKS_PATH <- arg_value("--blocks", file.path(Sys.getenv("DATA_DIR", unset = pp("data")), "sponsor_blocks.csv"))

# ── Schema and prompt ─────────────────────────────────────────────────────────

ADJ_SCHEMA <- list(
  type = "object",
  additionalProperties = FALSE,
  required = list("chosen_index", "confidence", "reason"),
  properties = list(
    chosen_index = list(type = "integer"),
    confidence   = list(type = "number"),
    reason       = list(type = "string")
  )
)

SYSTEM_PROMPT <- paste(
  "You settle disagreements about the canonical name of a clinical-trial sponsor.",
  "",
  "Five independent attempts named the organisation behind some raw sponsor strings, and",
  "they did not agree. You get the strings and a numbered list of candidate names: the names",
  "the attempts proposed, and names already in use for other strings in the same registry.",
  "Choose the ONE candidate that is the correct canonical name for ALL the listed strings.",
  "Reply with its number, or 0 if no candidate is right for all of them. You can only",
  "choose; never invent a name.",
  "",
  "WHAT THE CANONICAL NAME IS",
  "",
  "- The organisation a reader would recognise on a chart of trial sponsors: for companies",
  "  the GROUP or BRAND ('Novartis', not 'Novartis Pharma AG'); for hospitals, universities",
  "  and public bodies the institution itself.",
  "- A renamed or merged organisation is ONE organisation under its CURRENT name",
  "  ('Ospedali Riuniti di Bergamo' -> 'ASST Papa Giovanni XXIII').",
  "- MSD / Merck Sharp & Dohme / Merck & Co. (US) is 'MSD'; Merck KGaA (Darmstadt) is",
  "  'Merck KGaA'. They are different companies.",
  "- A university and its university hospital are DIFFERENT organisations.",
  "- A department, clinic or person resolves to its parent institution.",
  "- 'missing' is right only when a string names no organisation at all.",
  "- Keep the organisation's own language; an invented English translation is wrong.",
  "",
  "HOW TO CHOOSE",
  "",
  "- When a name already in use is the same organisation, prefer it: one organisation",
  "  should have one name across the whole registry.",
  "- The number of attempts behind a name is a hint, not a rule.",
  "- Answer 0 when the strings could be different organisations (for example a bare name",
  "  that fits institutions in two cities), or when no candidate is correct.",
  "",
  "confidence is 0-1: how sure you are of the number you chose (also when you choose 0).",
  sep = "\n"
)

adj_content <- function(strings, trials, cands) {
  s_lines <- sprintf("  - %s%s", strings,
                     ifelse(is.na(trials), "", sprintf("  [%s trial%s]", trials,
                                                     ifelse(trials %in% "1", "", "s"))))
  c_lines <- sprintf("%d. %s  (%s)", seq_len(nrow(cands)), cands$label, cands$note)
  list(list(type = "text", text = paste0(
    "Raw sponsor strings (they all get the same name):\n", paste(s_lines, collapse = "\n"),
    "\n\nCandidate names:\n", paste(c_lines, collapse = "\n"),
    "\n\nWhich number is the correct canonical name for these strings? 0 if none."
  )))
}

# ── Work list ─────────────────────────────────────────────────────────────────

if (!is.na(hpc$import)) {
  job  <- llm_hpc_job(hpc$import, pass = "sponsor_B2_adjudicate")
  work <- job$items
} else {
  if (!file.exists(MINT_PATH))  stop("No mint clusters at ", MINT_PATH, call. = FALSE)
  if (!file.exists(VOTES_PATH)) stop("No mint run votes at ", VOTES_PATH,
                                     " — they are written by B_mint.R --hpc-import.", call. = FALSE)
  clusters <- read_csv(MINT_PATH, show_col_types = FALSE, progress = FALSE,
                       col_types = cols(.default = "c"))
  votes <- read_csv(VOTES_PATH, show_col_types = FALSE, progress = FALSE,
                    col_types = cols(.default = "c"))
  disputed <- sponsor_disputed(clusters, votes)
  only_path <- arg_value("--only")
  if (!is.na(only_path)) {
    keep <- read_csv(only_path, show_col_types = FALSE, col_types = cols(.default = "c"))
    if (!"raw_sponsor" %in% names(keep)) stop("--only file needs a raw_sponsor column", call. = FALSE)
    disputed <- disputed |> filter(raw_sponsor %in% keep$raw_sponsor)
  }
  message(sprintf("disputed mint strings: %d", nrow(disputed)))
  if (!nrow(disputed)) { message("Nothing to adjudicate."); quit(save = "no", status = 0L) }

  trials <- if (file.exists(BLOCKS_PATH)) {
    read_csv(BLOCKS_PATH, show_col_types = FALSE, progress = FALSE,
             col_types = cols(.default = "c")) |> distinct(raw_sponsor, n_trials)
  } else tibble(raw_sponsor = character(), n_trials = character())
  disputed <- disputed |> left_join(trials, by = "raw_sponsor")

  # Names already in use: undisputed mint rows of the newest version, plus the
  # live registry. Each name is indexed by itself and by the strings it covers,
  # so a disputed string finds it the way C_assign finds an entity.
  newest <- max(stats::na.omit(clusters$prompt_version))
  settled <- clusters |>
    filter(prompt_version == newest, !is.na(canonical), canonical != "missing") |>
    anti_join(disputed, by = c("cache_key", "raw_sponsor"))
  reg <- registry_read(REG_PATH); asg <- assignments_read(ASG_PATH)
  live <- registry_live(reg)
  from_reg <- if (nrow(live)) {
    registry_surface_forms(reg, asg) |>
      inner_join(live |> select(entity_id, name = canonical, entity_type, parent), by = "entity_id") |>
      transmute(name, label, entity_type, parent)
  } else tibble(name = character(), label = character(), entity_type = character(), parent = character())
  pool <- bind_rows(
    settled |> transmute(name = canonical, label = canonical, entity_type, parent),
    settled |> transmute(name = canonical, label = raw_sponsor, entity_type, parent),
    from_reg
  ) |>
    filter(!is.na(name), nzchar(name), !is.na(label), nzchar(label)) |>
    distinct(name, label, .keep_all = TRUE)
  names_tbl <- pool |> group_by(name) |>
    summarise(entity_type = first(na.omit(entity_type)) %||% NA_character_,
              parent = first(na.omit(parent)) %||% NA_character_,
              example = first(label[label != name]) %||% NA_character_,
              n_strings = n_distinct(label[label != name]), .groups = "drop")
  idx <- build_index(pool$label, ids = match(pool$name, names_tbl$name))
  message(sprintf("names in use: %d (from %d settled mint rows and %d live registry entities)",
                  nrow(names_tbl), nrow(settled), nrow(live)))

  # One question per (block, run -> name pattern): strings the runs named
  # identically get one answer.
  groups <- disputed |>
    group_by(block_id, pattern) |>
    summarise(mint_cache_key = first(cache_key),
              strings = list(raw_sponsor[order(-suppressWarnings(as.numeric(n_trials)))]),
              trials  = list(n_trials[order(-suppressWarnings(as.numeric(n_trials)))]),
              names = list(first(names)),
              mint_canonical = first(mint_canonical),
              mint_prompt_version = first(mint_prompt_version),
              .groups = "drop") |>
    mutate(n_trials = map_dbl(trials, ~ sum(suppressWarnings(as.numeric(.x)), na.rm = TRUE))) |>
    arrange(desc(n_trials))

  cands_for <- function(strings, run_names) {
    rn <- run_names |> head(MAX_RUN_NAMES)
    rk <- sponsor_fold_key(rn$name)
    run_c <- tibble(label = rn$name,
                    note = sprintf("proposed by %d of %d attempts%s", rn$votes, LLM_HPC_RUNS,
                                   ifelse(rn$name %in% names_tbl$name,
                                          "; also already in use", "")),
                    source = "run",
                    entity_type = names_tbl$entity_type[match(rn$name, names_tbl$name)],
                    parent = names_tbl$parent[match(rn$name, names_tbl$name)])
    hits <- bind_rows(lapply(head(strings, MAX_STRINGS), function(s) retrieve(s, idx, k = 10L)))
    est <- if (nrow(hits)) {
      hits |> arrange(desc(score)) |> distinct(label_id) |>
        transmute(name = names_tbl$name[label_id]) |>
        distinct(name) |>
        filter(!sponsor_fold_key(name) %in% rk) |>
        head(MAX_ESTABLISHED) |>
        left_join(names_tbl, by = "name")
    } else tibble()
    est_c <- if (nrow(est)) tibble(
      label = est$name,
      note = ifelse(is.na(est$example), "already in use",
                    sprintf("already in use, e.g. for '%s'%s", est$example,
                            ifelse(est$n_strings > 1L, sprintf(" and %d more", est$n_strings - 1L), ""))),
      source = "in_use", entity_type = est$entity_type, parent = est$parent) else tibble()
    bind_rows(run_c, est_c)
  }

  work <- groups |>
    mutate(cands = map2(strings, names, cands_for),
           content = pmap(list(strings, trials, cands), function(s, t, c)
             adj_content(head(s, MAX_STRINGS), head(t, MAX_STRINGS), c)),
           # The mint answer is part of the key, so a re-mint asks again.
           key = pmap_chr(list(strings, cands, mint_cache_key), function(s, c, m) llm_cache_key(
             paste(sort(s), collapse = "\n"), paste(c$label, collapse = "\n"), m,
             PROMPT_VERSION, MODEL_ID)))

  cache <- llm_cache_read(CACHE_PATH)
  # Decided: same key, or every string answered for the same mint answer
  # (the candidate list in the key grows with the registry; see adjudicate_apply.R).
  decided <- sponsor_adjudicate_decided(work$key, work$mint_cache_key, work$strings, cache)
  message(sprintf("groups to ask: %d (%d strings, %.0f trials); %d already decided",
                  nrow(work), sum(lengths(work$strings)), sum(work$n_trials), sum(decided)))
  work <- work[!decided, ]
  if (!is.na(limit) && limit > 0L) work <- head(work, limit)
  if (!nrow(work)) { message("Nothing to adjudicate."); quit(save = "no", status = 0L) }
}

# ── Parse ─────────────────────────────────────────────────────────────────────
# One row per string of the group. chosen_index 0 (none, or no majority) keeps
# the mint's answer; only a chosen candidate names a canonical.

parse_adj <- function(outcome, item, batch_id = NA_character_) {
  cands <- item$cands[[1L]]
  strings <- item$strings[[1L]]
  base <- tibble(
    cache_key = item$key[[1L]], mint_cache_key = item$mint_cache_key[[1L]],
    block_id = item$block_id[[1L]], raw_sponsor = strings,
    mint_canonical = item$mint_canonical[[1L]],
    chosen_index = NA_integer_, n_candidates = nrow(cands),
    canonical = NA_character_, entity_type = NA_character_, parent = NA_character_,
    confidence = NA_real_, reason = NA_character_,
    model_id = MODEL_ID, prompt_version = PROMPT_VERSION,
    mint_prompt_version = item$mint_prompt_version[[1L]],
    decided_at_utc = utc_now(), batch_id = batch_id)
  if (!isTRUE(outcome$ok)) { base$reason <- outcome$error %||% "failed"; return(base) }
  i <- suppressWarnings(as.integer(unlist(outcome$value$chosen_index)))
  if (length(i) != 1L || is.na(i) || i < 0L || i > nrow(cands)) {
    base$reason <- "chosen_index out of range"; return(base)
  }
  base$chosen_index <- i
  base$confidence <- suppressWarnings(as.numeric(unlist(outcome$value$confidence)))[1] %||% NA_real_
  base$reason <- as.character(unlist(outcome$value$reason))[1] %||% NA_character_
  if (i > 0L) {
    base$canonical   <- cands$label[[i]]
    base$entity_type <- cands$entity_type[[i]] %||% NA_character_
    base$parent      <- cands$parent[[i]] %||% NA_character_
  }
  base
}

CACHE_COLS <- c("cache_key", "mint_cache_key", "block_id", "raw_sponsor", "mint_canonical",
                "chosen_index", "n_candidates", "canonical", "entity_type", "parent",
                "confidence", "reason", "model_id", "prompt_version", "mint_prompt_version",
                "decided_at_utc", "batch_id")

save_rows <- function(rows) {
  old <- llm_cache_read(CACHE_PATH)
  # A group's rows share one cache_key, so merge by (key, string).
  if (!is.null(old) && nrow(old)) {
    old <- old |> anti_join(rows |> distinct(cache_key, raw_sponsor), by = c("cache_key", "raw_sponsor"))
    rows <- bind_rows(old |> mutate(across(everything(), as.character)),
                      rows |> mutate(across(everything(), as.character)))
  }
  llm_cache_write(rows[, CACHE_COLS], CACHE_PATH, sort_by = c("block_id", "raw_sponsor"))
}

report <- function(rows) {
  ok <- rows |> filter(!is.na(chosen_index))
  chosen <- ok |> filter(chosen_index > 0L)
  renamed <- chosen |> filter(canonical != mint_canonical)
  message(sprintf("wrote %d string(s) to %s: %d named (%d of them renamed), %d left to the mint's answer, %d failed",
                  nrow(rows), basename(CACHE_PATH), nrow(chosen), nrow(renamed),
                  sum(ok$chosen_index == 0L), sum(is.na(rows$chosen_index))))
  ex <- rows |> distinct(cache_key, .keep_all = TRUE)
  for (i in seq_len(min(20L, nrow(ex)))) {
    r <- ex[i, ]
    message(sprintf("  %-45s %s -> %s  %s", substr(r$raw_sponsor, 1, 45), r$mint_canonical,
                    if (is.na(r$chosen_index)) "FAILED" else if (r$chosen_index == 0L) "(kept)" else r$canonical,
                    substr(r$reason %||% "", 1, 60)))
  }
}

spec <- llm_spec(MODEL_ID, PROMPT_VERSION, SYSTEM_PROMPT, ADJ_SCHEMA,
                 effort = "low", max_tokens = MAX_TOKENS)

# ── Modes ─────────────────────────────────────────────────────────────────────

if (dry_run) {
  for (i in seq_len(min(nrow(work), if (!is.na(limit) && limit > 0L) limit else 20L))) {
    cat(sprintf("\n## %s  (%d string%s, %.0f trials)\n", work$block_id[[i]], length(work$strings[[i]]),
                if (length(work$strings[[i]]) == 1L) "" else "s", work$n_trials[[i]]))
    cat(work$content[[i]][[1L]]$text, "\n")
  }
  quit(save = "no", status = 0L)
}
if (!is.na(hpc$export)) {
  llm_hpc_export(spec, work, hpc$export, pass = "sponsor_B2_adjudicate", thinking = THINKING)
  quit(save = "no", status = 0L)
}
if (!is.na(hpc$import)) {
  rows <- llm_hpc_import(job, consensus = function(a, it) consensus_choice(a, it, lo = 0L,
                                                                          confidence = "agreement"),
                         parse = function(o, it, bid) parse_adj(o, it, bid))
  if (nrow(rows)) { save_rows(rows); report(rows) }
  message("Run C_assign.R (any mode) to apply the decisions to the registry.")
  quit(save = "no", status = 0L)
}
