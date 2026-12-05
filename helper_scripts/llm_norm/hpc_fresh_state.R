#!/usr/bin/env Rscript
# Prepare a FRESH pipeline state for a full rebuild on the HPC, keeping every
# human decision and nothing a model decided.
#
# Never writes to the source state. The rebuild runs in the new directory (via
# SPONSOR_V2_DIR / SUBSTANCE_V2_DIR / DATA_DIR) and is promoted by hand only
# after E_emit --diff-only has been read. See helper_scripts/llm_norm/README.md, "Full rebuild on the HPC".
#
# Usage
#   Rscript .../hpc_fresh_state.R --domain=sponsor   --from=<v2 dir> --to=<new v2 dir>
#   Rscript .../hpc_fresh_state.R --domain=substance --from=<v2 dir> --to=<new v2 dir>
#       then, with SUBSTANCE_V2_DIR=<new> and DATA_DIR=<new data dir>:
#         Rscript .../A_resolve.R
#         Rscript .../hpc_fresh_state.R --domain=substance --restore-human --to=<new v2 dir>
#
# Sponsors: the registry keeps human-decided entities and every entity a human
# assignment points at (so their ids stay valid); assignments keep human rows.
#
# Substances: A_resolve rebuilds the registry from ChEMBL/EPAR with NEW entity
# ids, so human pins are saved by CANONICAL NAME and re-attached afterwards the
# way curation_app/export.R does it (case- and accent-insensitive lookup, a new
# human entity if the name is missing). Human "not a substance" decisions in
# substance_rejected.csv are saved and restored too, because a full A_resolve
# rewrites that file.

suppressPackageStartupMessages({ library(dplyr); library(readr); library(tibble) })

script_path <- local({
  a <- commandArgs(FALSE); hit <- a[grepl("^--file=", a)]
  if (length(hit)) normalizePath(sub("^--file=", "", hit[[1L]]), mustWork = TRUE) else NA_character_
})
script_dir   <- if (!is.na(script_path)) dirname(script_path) else getwd()
project_root <- normalizePath(file.path(script_dir, "..", ".."), mustWork = TRUE)
pp <- function(...) file.path(project_root, ...)
source(pp("helper_scripts", "llm_norm", "client.R"))
source(pp("helper_scripts", "llm_norm", "registry.R"))

args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag) {
  hit <- args[startsWith(args, paste0(flag, "="))]
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else NA_character_
}
domain  <- arg_value("--domain")
from    <- arg_value("--from")
to      <- arg_value("--to")
restore <- "--restore-human" %in% args
if (!domain %in% c("sponsor", "substance") || is.na(to)) {
  stop("usage: --domain=sponsor|substance --from=<dir> --to=<dir> [--restore-human]", call. = FALSE)
}
DATA_DIR <- Sys.getenv("DATA_DIR", unset = pp("data"))
fold <- function(x) tolower(trimws(iconv(x, to = "ASCII//TRANSLIT")))

# ── Substance: re-attach after A_resolve ──────────────────────────────────────
if (restore) {
  stopifnot(domain == "substance")
  pins <- read_csv(file.path(to, "human_pins.csv"), show_col_types = FALSE,
                   col_types = cols(.default = "c"))
  reg <- registry_read(file.path(to, "registry.csv"))
  asg <- assignments_read(file.path(to, "assignments.csv"), "raw_substance")
  live <- registry_live(reg)
  n_new <- 0L
  # Human > deterministic: the pin wins, but every pin that contradicts what
  # A_resolve decided from ChEMBL/EPAR is listed for review before promotion.
  canon_of <- setNames(reg$canonical, reg$entity_id)
  conflicts <- list()
  for (i in seq_len(nrow(pins))) {
    p <- pins[i, ]
    det <- asg |> filter(raw_substance == p$raw_substance, decided_by %in% "registry")
    if (nrow(det)) {
      det_canon <- unname(canon_of[resolve_entity(reg, det$entity_id[[1]])])
      if (is.na(p$canonical) || !identical(fold(det_canon), fold(p$canonical))) {
        conflicts[[length(conflicts) + 1L]] <- tibble(
          raw_substance = p$raw_substance, pin_canonical = p$canonical,
          registry_canonical = det_canon, registry_channel = det$channel[[1]],
          registry_reason = det$reason[[1]])
      }
    }
    ent <- NA_character_
    if (!is.na(p$canonical) && nzchar(p$canonical)) {
      hit <- which(fold(live$canonical) == fold(p$canonical))
      if (length(hit)) ent <- live$entity_id[hit[1]] else {
        added <- registry_add(reg, canonical = p$canonical, entity_type = p$entity_type,
                              salt_form = p$salt_form, brand = p$brand, confidence = 1,
                              decided_by = "human", model_id = "curation", note = p$note)
        reg <- added$registry; live <- registry_live(reg)
        ent <- added$entity_ids[[1]]; n_new <- n_new + 1L
      }
    }
    row <- tibble(raw_substance = p$raw_substance, entity_id = ent, confidence = 1,
                  channel = p$channel, reason = p$reason, decided_by = "human",
                  decided_at_utc = p$decided_at_utc, model_id = p$model_id,
                  prompt_version = p$prompt_version)
    asg <- bind_rows(asg |> filter(raw_substance != p$raw_substance), row)
  }
  registry_write(reg, file.path(to, "registry.csv"))
  assignments_write(asg, file.path(to, "assignments.csv"), "raw_substance")
  conflicts <- bind_rows(conflicts, tibble(raw_substance = character(), pin_canonical = character(),
                                           registry_canonical = character(),
                                           registry_channel = character(), registry_reason = character()))
  write_csv(conflicts, file.path(to, "human_pin_conflicts.csv"), na = "", eol = "\n")
  message(sprintf("%d human pin(s) contradict a ChEMBL/EPAR match (the pin wins) -> human_pin_conflicts.csv",
                  nrow(conflicts)))
  rj <- file.path(to, "human_rejected.csv")
  if (file.exists(rj)) {
    keep <- read_csv(rj, show_col_types = FALSE, col_types = cols(.default = "c"))
    cur <- read_csv(file.path(DATA_DIR, "substance_rejected.csv"), show_col_types = FALSE,
                    col_types = cols(.default = "c"))
    out <- bind_rows(cur, keep) |> distinct(raw_substance, .keep_all = TRUE) |> arrange(raw_substance)
    write_csv(out, file.path(DATA_DIR, "substance_rejected.csv"), na = "", eol = "\n")
  }
  message(sprintf("restored %d human pin(s) (%d new human entit%s) into %s",
                  nrow(pins), n_new, if (n_new == 1L) "y" else "ies", to))
  quit(save = "no", status = 0L)
}

# ── Create the fresh directory ────────────────────────────────────────────────
if (is.na(from)) stop("--from is required", call. = FALSE)
from <- normalizePath(from, mustWork = TRUE)
if (dir.exists(to) && length(list.files(to))) stop("--to must be a new or empty directory: ", to, call. = FALSE)
dir.create(to, recursive = TRUE, showWarnings = FALSE)
to <- normalizePath(to)
if (identical(from, to)) stop("--from and --to are the same directory", call. = FALSE)

# Reference data and the spend log carry over; every model cache does not.
carry <- c("llm_spend.csv", "chembl_cache.csv", "epar_cache.csv", "chembl_inn_cache.csv")
for (f in carry) if (file.exists(file.path(from, f))) file.copy(file.path(from, f), file.path(to, f))

raw_col <- if (domain == "sponsor") "raw_sponsor" else "raw_substance"
reg <- registry_read(file.path(from, "registry.csv"))
asg <- assignments_read(file.path(from, "assignments.csv"), raw_col)
human <- asg |> filter(decided_by %in% "human")

if (domain == "sponsor") {
  keep_ids <- unique(c(reg$entity_id[reg$decided_by %in% "human"],
                       resolve_entity(reg, human$entity_id[!is.na(human$entity_id)])))
  reg2 <- reg |> filter(entity_id %in% keep_ids) |> mutate(merged_into = NA_character_)
  # Kept entities keep their ids; new ones are numbered after them. Nothing
  # outside registry/assignments stores an entity id (the curation app and its
  # export refer to canonical NAMES), so a fresh numbering is safe.
  human <- human |> mutate(entity_id = ifelse(is.na(entity_id), NA, resolve_entity(reg, entity_id)))
  registry_write(reg2, file.path(to, "registry.csv"))
  assignments_write(human, file.path(to, "assignments.csv"), raw_col)
  message(sprintf("sponsor: fresh state in %s — %d entit%s and %d human assignment(s) kept",
                  to, nrow(reg2), if (nrow(reg2) == 1L) "y" else "ies", nrow(human)))
} else {
  pins <- human |>
    mutate(entity_id = ifelse(is.na(entity_id), NA, resolve_entity(reg, entity_id))) |>
    left_join(registry_live(reg) |> select(entity_id, canonical, entity_type, salt_form, brand, note),
              by = "entity_id")
  write_csv(pins, file.path(to, "human_pins.csv"), na = "", eol = "\n")
  rej <- file.path(DATA_DIR, "substance_rejected.csv")
  if (file.exists(rej)) {
    hr <- read_csv(rej, show_col_types = FALSE) |> filter(grepl("^human review", reason))
    write_csv(hr, file.path(to, "human_rejected.csv"), na = "", eol = "\n")
  }
  message(sprintf("substance: %d human pin(s) saved to %s/human_pins.csv", nrow(pins), to))
  message("next: SUBSTANCE_V2_DIR=", to, " Rscript .../A_resolve.R")
  message("then: Rscript .../hpc_fresh_state.R --domain=substance --restore-human --to=", to)
}
