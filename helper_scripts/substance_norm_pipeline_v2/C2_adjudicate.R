#!/usr/bin/env Rscript
# Pass C2 — adjudicate minted substance names: disputes and suspected synonyms.
#
# The substance counterpart of sponsor_norm_pipeline/B2_adjudicate.R, with one
# extra job. Two kinds of question, both "choose, never invent":
#
#   disputed  a mint string whose name had fewer than 3 of 5 votes, or a tie
#             (C_mint_votes.csv). Candidates: the names the runs proposed, and
#             the nearest registry entities.
#   synonym   a minted cluster whose name is still NEW after the deterministic
#             snap (snap_to_registry(), substance_common.R), but which a
#             registry/human entity resembles: retrieval on the name or a member
#             string scores >= --min-score, or the snap found the name ambiguous.
#             Candidates: those registry entities. This is where spelling slips
#             ("Paracalcitol") and brands missing from the alias table get mapped
#             onto the ChEMBL/EPAR entity instead of becoming a second entity.
#
# THE REGISTRY COMES FIRST. A reference (ChEMBL/EMA) candidate that is the same
# substance is preferred over any name the runs proposed. 0 = none of the
# candidates; the mint's name stands. Five runs, thinking off (the decision of
# 2026-12-05 for every pass but S_split), a choice needs 3 of 5 and no tie, and
# confidence is AGREEMENT ONLY (as in B2). A choice whose code digits differ
# from the minted name (BNT162b1 / BNT162b2) is refused when applied.
#
# WHERE IT SITS. After C_mint's HPC import(s), before C_mint --materialise,
# which applies the decisions (adjudicate_apply.R) and then snaps the result.
#
# Usage
#   Rscript .../C2_adjudicate.R --dry-run [--limit=N] [--min-score=0.5]
#   Rscript .../C2_adjudicate.R --hpc-export=<tag> [--limit=N]
#   Rscript .../C2_adjudicate.R --hpc-import=<tag>
#   then: Rscript .../C_mint.R --materialise
#
# Output: $SUBSTANCE_V2_DIR/C2_adjudicate.csv, one row per string asked.

suppressPackageStartupMessages({
  library(dplyr); library(readr); library(tibble); library(purrr); library(stringr)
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
source(pp("helper_scripts", "substance_norm_pipeline_v2", "substance_common.R"))
source(pp("helper_scripts", "substance_norm_pipeline_v2", "adjudicate_apply.R"))

args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag, default = NA_character_) {
  hit <- args[startsWith(args, paste0(flag, "="))]
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else default
}
dry_run   <- "--dry-run" %in% args
limit     <- suppressWarnings(as.integer(arg_value("--limit")))
MIN_SCORE <- as.numeric(arg_value("--min-score", "0.5"))
hpc       <- llm_hpc_flags(args)
if (!dry_run && !hpc$any) {
  stop("Pick a mode: --dry-run, --hpc-export=<tag> or --hpc-import=<tag>", call. = FALSE)
}

MODEL_ID        <- LLM_HPC_MODEL_ID
PROMPT_VERSION  <- "substance-adjudicate-v2"
MAX_TOKENS      <- 2048L
MAX_STRINGS     <- 15L
MAX_RUN_NAMES   <- 6L
MAX_REFS        <- 8L

V2         <- Sys.getenv("SUBSTANCE_V2_DIR", unset = pp("config", "substance_norm_v2"))
MINT_PATH  <- file.path(V2, "C_mint_clusters.csv")
VOTES_PATH <- file.path(V2, "C_mint_votes.csv")
REG_PATH   <- file.path(V2, "registry.csv")
ASG_PATH   <- file.path(V2, "assignments.csv")
ALIAS_PATH <- file.path(V2, "registry_aliases.csv")
INN_PATH   <- pp("helper_scripts", "substance_norm_pipeline_v2", "inn_names.csv")
BLOCK_PATH <- file.path(V2, "C_blocks.csv")
CACHE_PATH <- substance_adjudicate_path(V2)

# ── Schema and prompt ─────────────────────────────────────────────────────────

ADJ_SCHEMA <- list(
  type = "object", additionalProperties = FALSE,
  required = list("chosen_index", "confidence", "reason"),
  properties = list(chosen_index = list(type = "integer"),
                    confidence   = list(type = "number"),
                    reason       = list(type = "string"))
)

SYSTEM_PROMPT <- paste(
  "You are curating the active-substance field of a public clinical-trial registry.",
  "Every string is a product or substance name from an EU trial submission (EUCTR/CTIS);",
  "vaccines and their antigens, therapeutic toxins, blood products and",
  "radiopharmaceuticals are ordinary licensed medicines here.",
  "",
  "A minting step named the substance behind some raw strings. Either its five attempts",
  "disagreed, or the name it chose looks like a substance that is already in the",
  "reference registry. You get the strings, the current name, and a numbered list of",
  "candidates: REFERENCE substances from ChEMBL and the EMA medicines report, and (for a",
  "disagreement) the names the attempts proposed. Choose the ONE candidate that is the",
  "correct canonical substance for ALL the listed strings, or 0 if none is. You can only",
  "choose; never invent a name.",
  "",
  "RULES",
  "",
  "- The canonical is the INN base: salts, esters, strengths, forms and brands belong to",
  "  the base substance ('metformin hydrochloride', 'Glucophage 500 mg' -> Metformin).",
  "- EU names: the INN as used in the EU, not the US adopted name ('Paracetamol', not",
  "  'Acetaminophen'). Between two candidates for the same substance, choose the EU name.",
  "- If a REFERENCE candidate is the same substance, choose it, even when it is spelled",
  "  differently from the current name, is the INN for a code or brand, or is the English",
  "  name for a translated one. One substance must have one name in the whole registry.",
  "- DRUGS WITH SIMILAR NAMES ARE DIFFERENT DRUGS: vinblastine / vincristine, cisplatin /",
  "  carboplatin, linoleic / linolenic acid, onabotulinumtoxinA / abobotulinumtoxinA.",
  "  Never choose a look-alike.",
  "- A code matches only the same code: BNT162b1 and BNT162b2 are different compounds.",
  "- A combination ('a|b') matches only the same combination.",
  "- A serotype, serogroup, subtype or type matches only the same one: meningococcal",
  "  group C is not group A, H5N1 haemagglutinin is not generic influenza A",
  "  haemagglutinin, HPV type 16 is not type 18.",
  "- A DESCRIPTION OR GENERIC NAME IS NOT A PRODUCT. 'Autologous T cells expressing a",
  "  CD19 chimeric antigen receptor', 'RSV vaccine', 'dendritic cell vaccine' match a",
  "  specific product or INN (Tisagenlecleucel, a bivalent RSV vaccine) ONLY when a",
  "  string names that product by brand, code or INN. Otherwise choose the generic",
  "  candidate, or 0.",
  "- A BRAND IS ITS ACTIVE SUBSTANCE. Work out which substance the brand contains, then",
  "  choose the candidate that IS that substance. A candidate that shares letters or a",
  "  syllable with the brand is not evidence: Cerubidin is daunorubicin, not esorubicin",
  "  or 'rubicin'.",
  "- The current name can itself be wrong. If none of the candidates is the substance",
  "  the strings name, answer 0 with a LOW confidence, so a person checks it.",
  "- Answer 0 when no candidate is the same substance, or when you are not sure: a new",
  "  substance is a correct outcome, a wrong match is not.",
  "",
  "confidence is 0-1: how sure you are of the number you chose (also when you choose 0).",
  sep = "\n"
)

adj_content <- function(kind, strings, mint_canonical, cands) {
  s_lines <- sprintf("  - %s", head(strings, MAX_STRINGS))
  c_lines <- sprintf("%d. %s  (%s)", seq_len(nrow(cands)), cands$label, cands$note)
  head_txt <- if (kind == "disputed") {
    "The minting attempts disagreed on the name of these strings."
  } else {
    sprintf("The minting step named these strings '%s', which is not in the reference registry.",
            mint_canonical)
  }
  list(list(type = "text", text = paste0(
    head_txt, "\n\nRaw substance strings (they all get the same name):\n",
    paste(s_lines, collapse = "\n"),
    "\n\nCandidates:\n", paste(c_lines, collapse = "\n"),
    "\n\nWhich number is the correct canonical substance for these strings? 0 if none."
  )))
}

ref_cands <- function(hits) {
  if (is.null(hits) || !nrow(hits)) return(tibble())
  tibble(label = hits$label, entity_id = hits$entity_id, source = "reference",
         note = ifelse(is.na(hits$matched) | tolower(hits$matched) == tolower(hits$label),
                       "reference substance",
                       sprintf("reference substance, also known as '%s'", hits$matched)))
}

# ── Work list ─────────────────────────────────────────────────────────────────

if (!is.na(hpc$import)) {
  job  <- llm_hpc_job(hpc$import, pass = "substance_C2_adjudicate")
  work <- job$items
} else {
  if (!file.exists(MINT_PATH)) stop("No mint clusters at ", MINT_PATH, call. = FALSE)
  clusters <- read_csv(MINT_PATH, show_col_types = FALSE, progress = FALSE,
                       col_types = cols(.default = "c"))
  votes <- if (file.exists(VOTES_PATH)) {
    read_csv(VOTES_PATH, show_col_types = FALSE, progress = FALSE, col_types = cols(.default = "c"))
  } else {
    message("NOTE: no ", basename(VOTES_PATH), " (written by C_mint --hpc-import): no disputes asked.")
    NULL
  }
  reg <- registry_read(REG_PATH)
  asg <- assignments_read(ASG_PATH, raw_col = "raw_substance")
  message("building the registry index...")
  # Registry/human entities only: a minted name that already exists as a MODEL
  # entity (an earlier materialise, the weekly cycle) is still a suspect.
  ix <- snap_index(reg, ALIAS_PATH, INN_PATH, only_protected = TRUE)
  ri <- substance_retrieval_index(reg, asg, ALIAS_PATH)

  # Trial counts from both mints' block files (general and vaccine).
  bp <- c(BLOCK_PATH, file.path(V2, "C_blocks_vaccine.csv"))
  bp <- bp[file.exists(bp)]
  trials <- if (length(bp)) {
    bind_rows(lapply(bp, read_csv, show_col_types = FALSE, progress = FALSE,
                     col_types = cols(.default = "c"))) |> distinct(raw_substance, .keep_all = TRUE) |>
      select(raw_substance, n_trials)
  } else tibble(raw_substance = character(), n_trials = character())
  n_tr <- function(s) sum(suppressWarnings(as.numeric(trials$n_trials[match(s, trials$raw_substance)])), na.rm = TRUE)

  disputed <- substance_disputed(clusters, votes)
  message(sprintf("disputed mint strings: %d", nrow(disputed)))
  dq <- if (nrow(disputed)) {
    disputed |>
      group_by(cache_key, block_id, pattern) |>
      summarise(strings = list(raw_substance), names = list(first(names)),
                mint_canonical = first(mint_canonical),
                mint_prompt_version = first(mint_prompt_version), .groups = "drop") |>
      mutate(kind = "disputed",
             cands = map2(strings, names, function(s, rn) {
               rn <- head(rn, MAX_RUN_NAMES)
               run_c <- tibble(label = rn$name, entity_id = NA_character_, source = "run",
                               note = sprintf("proposed by %d of %d attempts", rn$votes, LLM_HPC_RUNS))
               hits <- bind_rows(lapply(head(s, MAX_STRINGS), function(x) substance_candidates(x, ri, k = 5L))) |>
                 filter(decided_by %in% c("registry", "human"))
               if (nrow(hits)) hits <- hits |> arrange(desc(score)) |> distinct(entity_id, .keep_all = TRUE) |>
                 filter(!fold_name(label) %in% fold_name(rn$name)) |> head(MAX_REFS)
               bind_rows(ref_cands(hits), run_c)
             })) |>
      select(-pattern, -names)
  } else tibble()

  suspects <- substance_suspects(clusters, disputed, ix, ri, min_score = MIN_SCORE,
                                 max_strings = MAX_STRINGS, max_refs = MAX_REFS)
  message(sprintf("suspected registry synonyms (new names a registry entity resembles): %d cluster(s)",
                  nrow(suspects)))
  sq <- if (nrow(suspects)) {
    suspects |>
      transmute(cache_key, block_id, strings, mint_canonical, mint_prompt_version,
                kind = "synonym", cands = map(refs, ref_cands))
  } else tibble()

  work <- bind_rows(dq, sq)
  if (!nrow(work)) { message("Nothing to adjudicate."); quit(save = "no", status = 0L) }
  work <- work |>
    mutate(mint_cache_key = cache_key,
           n_trials = map_dbl(strings, n_tr),
           content = pmap(list(kind, strings, mint_canonical, cands), adj_content),
           key = pmap_chr(list(strings, cands, mint_cache_key, kind), function(s, c, m, k) llm_cache_key(
             paste(sort(s), collapse = "\n"), paste(c$label, collapse = "\n"), m, k,
             PROMPT_VERSION, MODEL_ID))) |>
    select(-cache_key) |>
    arrange(desc(n_trials))
  cache <- llm_cache_read(CACHE_PATH)
  done  <- if (is.null(cache)) character() else unique(cache$cache_key[!is.na(cache$chosen_index)])
  message(sprintf("questions: %d disputed + %d synonym (%d strings, %.0f trials); %d already decided",
                  sum(work$kind == "disputed"), sum(work$kind == "synonym"),
                  sum(lengths(work$strings)), sum(work$n_trials), sum(work$key %in% done)))
  work <- work |> filter(!key %in% done)
  if (!is.na(limit) && limit > 0L) work <- head(work, limit)
  if (!nrow(work)) { message("Nothing to adjudicate."); quit(save = "no", status = 0L) }
}

# ── Parse ─────────────────────────────────────────────────────────────────────

parse_adj <- function(outcome, item, batch_id = NA_character_) {
  cands <- item$cands[[1L]]
  base <- tibble(
    cache_key = item$key[[1L]], mint_cache_key = item$mint_cache_key[[1L]],
    block_id = item$block_id[[1L]], raw_substance = item$strings[[1L]],
    kind = item$kind[[1L]], mint_canonical = item$mint_canonical[[1L]],
    chosen_index = NA_integer_, n_candidates = nrow(cands),
    canonical = NA_character_, entity_id = NA_character_, source = NA_character_,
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
    base$canonical <- cands$label[[i]]
    base$entity_id <- cands$entity_id[[i]] %||% NA_character_
    base$source    <- cands$source[[i]]
  }
  base
}

CACHE_COLS <- c("cache_key", "mint_cache_key", "block_id", "raw_substance", "kind",
                "mint_canonical", "chosen_index", "n_candidates", "canonical", "entity_id",
                "source", "confidence", "reason", "model_id", "prompt_version",
                "mint_prompt_version", "decided_at_utc", "batch_id")

save_rows <- function(rows) {
  old <- llm_cache_read(CACHE_PATH)
  if (!is.null(old) && nrow(old)) {
    old <- old |> anti_join(rows |> distinct(cache_key, raw_substance), by = c("cache_key", "raw_substance"))
    rows <- bind_rows(old |> mutate(across(everything(), as.character)),
                      rows |> mutate(across(everything(), as.character)))
  }
  llm_cache_write(rows[, CACHE_COLS], CACHE_PATH, sort_by = c("block_id", "raw_substance"))
}

report <- function(rows) {
  rows <- rows |> mutate(ci = suppressWarnings(as.integer(chosen_index)))
  q <- rows |> distinct(cache_key, .keep_all = TRUE)
  for (k in c("disputed", "synonym")) {
    x <- q |> filter(kind == k)
    if (!nrow(x)) next
    message(sprintf("%-8s %d question(s): %d chose a reference, %d chose a run name, %d kept the mint (0), %d failed",
                    k, nrow(x), sum(x$source %in% "reference"), sum(x$source %in% "run"),
                    sum(x$ci %in% 0L), sum(is.na(x$ci))))
  }
  for (i in seq_len(min(25L, nrow(q)))) {
    r <- q[i, ]
    message(sprintf("  [%s] %-40s %s -> %s  %s", substr(r$kind, 1, 3), substr(r$raw_substance, 1, 40),
                    r$mint_canonical,
                    if (is.na(r$ci)) "FAILED" else if (r$ci == 0L) "(kept)" else r$canonical,
                    substr(r$reason %||% "", 1, 50)))
  }
}

spec <- llm_spec(MODEL_ID, PROMPT_VERSION, SYSTEM_PROMPT, ADJ_SCHEMA,
                 effort = "low", max_tokens = MAX_TOKENS)

# ── Modes ─────────────────────────────────────────────────────────────────────

if (dry_run) {
  for (i in seq_len(min(nrow(work), if (!is.na(limit) && limit > 0L) limit else 20L))) {
    cat(sprintf("\n## %s %s  (%d string%s, %.0f trials)\n", work$kind[[i]], work$block_id[[i]],
                length(work$strings[[i]]), if (length(work$strings[[i]]) == 1L) "" else "s",
                work$n_trials[[i]]))
    cat(work$content[[i]][[1L]]$text, "\n")
  }
  quit(save = "no", status = 0L)
}
if (!is.na(hpc$export)) {
  llm_hpc_export(spec, work, hpc$export, pass = "substance_C2_adjudicate", thinking = "off")
  quit(save = "no", status = 0L)
}
if (!is.na(hpc$import)) {
  rows <- llm_hpc_import(job, consensus = function(a, it) consensus_choice(a, it, lo = 0L,
                                                                          confidence = "agreement"),
                         parse = function(o, it, bid) parse_adj(o, it, bid))
  if (nrow(rows)) { save_rows(rows); report(rows) }
  message("Run C_mint.R --materialise to apply the decisions to the registry.")
  quit(save = "no", status = 0L)
}
