#!/usr/bin/env Rscript
# Read-only audit: live MODEL entities that are synonyms of a registry (ChEMBL/
# EPAR) or human entity — two entities for one substance.
#
#   deterministic  the snap ladder (snap_to_registry(), substance_common.R)
#                  resolves the model name to a registry entity: C_mint
#                  --materialise should have caught it. After a rebuild this
#                  must be 0 (check_priority.R fails on it).
#   combo_rename   a combination whose components have registry names
#   ambiguous_*    several registry entities match; needs a human
#   retrieval      retrieval on the name scores >= --min-score against a
#                  registry entity (a suspect, not a fact)
#
# Writes $SUBSTANCE_V2_DIR/audit_synonyms.csv (or --out=), which E_emit adds
# to the review queue as "possible registry synonym".
#
# Usage
#   Rscript .../audit_synonyms.R [--min-score=0.8] [--no-retrieval] [--out=<csv>]

suppressPackageStartupMessages({ library(dplyr); library(readr); library(tibble); library(purrr) })
script_path <- local({
  a <- commandArgs(FALSE); hit <- a[grepl("^--file=", a)]
  if (length(hit)) normalizePath(sub("^--file=", "", hit[[1L]]), mustWork = TRUE) else NA_character_
})
project_root <- normalizePath(file.path(dirname(script_path), "..", ".."), mustWork = TRUE)
pp <- function(...) file.path(project_root, ...)
source(pp("helper_scripts", "llm_norm", "registry.R"))
source(pp("helper_scripts", "llm_norm", "retrieve.R"))
source(pp("helper_scripts", "substance_norm_pipeline_v2", "substance_common.R"))

args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag, default = NA_character_) {
  hit <- args[startsWith(args, paste0(flag, "="))]
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else default
}
V2       <- Sys.getenv("SUBSTANCE_V2_DIR", unset = pp("config", "substance_norm_v2"))
DATA_DIR <- Sys.getenv("DATA_DIR", unset = pp("data"))
OUT      <- arg_value("--out", file.path(V2, "audit_synonyms.csv"))
MIN      <- as.numeric(arg_value("--min-score", "0.8"))

reg <- registry_read(file.path(V2, "registry.csv"))
asg <- assignments_read(file.path(V2, "assignments.csv"), "raw_substance")
alias_path <- file.path(V2, "registry_aliases.csv")
ri <- if ("--no-retrieval" %in% args) NULL else substance_retrieval_index(reg, asg, alias_path)
au <- synonym_audit(reg, asg, alias_path, pp("helper_scripts", "substance_norm_pipeline_v2", "inn_names.csv"),
                    ri = ri, min_score = MIN)

# Trials per entity, when the raw export is there.
raw_path <- file.path(DATA_DIR, "trial_substances_raw.csv")
if (file.exists(raw_path) && nrow(au)) {
  raw <- read_csv(raw_path, show_col_types = FALSE, progress = FALSE, col_types = cols(.default = "c"))
  tr <- raw |> inner_join(asg |> filter(!is.na(entity_id)) |>
                            transmute(raw_substance, e = resolve_entity(reg, entity_id)),
                          by = "raw_substance") |>
    distinct(`_id`, e) |> count(e, name = "n_trials")
  au <- au |> left_join(tr, by = c("entity_id" = "e")) |> mutate(n_trials = coalesce(n_trials, 0L))
} else au$n_trials <- NA_integer_

au <- au |> mutate(class = case_when(rule %in% SYNONYM_DETERMINISTIC ~ "deterministic",
                                     TRUE ~ rule))
write_csv(au, OUT, na = "", eol = "\n")
n_model <- sum(registry_live(reg)$decided_by %in% "model")
cat(sprintf("\nmodel entities: %d live; with a registry counterpart: %d\n", n_model, nrow(au)))
print(as.data.frame(au |> group_by(class) |>
                      summarise(entities = n(), strings = sum(n_strings),
                                trials = sum(n_trials), .groups = "drop") |>
                      mutate(per_100_model_entities = round(100 * entities / max(n_model, 1L), 2))))
cat("\ntop by trials:\n")
top <- au |> arrange(desc(coalesce(n_trials, n_strings))) |> head(25)
for (i in seq_len(nrow(top))) {
  cat(sprintf("  %-13s %-38s -> %-34s %s\n", top$class[[i]], substr(top$canonical[[i]], 1, 38),
              substr(top$target[[i]], 1, 34), coalesce(top$n_trials[[i]], top$n_strings[[i]])))
}
cat(sprintf("\nwrote %s\n", OUT))
