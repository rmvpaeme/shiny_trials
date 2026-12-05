#!/usr/bin/env Rscript
# Invariant checker for the substance rebuild: the deterministic step beats the
# model, and a human beats both. Read-only apart from --snapshot's own file.
#
#   --snapshot=<csv>   right after A_resolve + hpc_fresh_state --restore-human:
#                      record every deterministic and human string (entity id,
#                      canonical, channel, decided_by) and every rejected string.
#   --against=<csv>    check the current state against that snapshot. Exit 1 on:
#     1. a deterministic or human string that lost its row, changed decided_by,
#        or now resolves to a different entity than its snapshot entity resolves
#        to (a merge into a registry/human survivor, e.g. the salt rollup, is
#        fine; a survivor that is a MODEL entity is not);
#     2. a rejected string that gained an assignment;
#     3. a model row for a string that is not in substance_residue.csv;
#     4. a live model entity that the snap ladder resolves to a registry entity
#        (a synonym C_mint --materialise should have caught).
#   Combination renames and ambiguous matches are reported, not failed.
#
# Usage
#   Rscript .../check_priority.R --snapshot=$SUBSTANCE_V2_DIR/A_snapshot.csv
#   Rscript .../check_priority.R --against=$SUBSTANCE_V2_DIR/A_snapshot.csv

suppressPackageStartupMessages({ library(dplyr); library(readr); library(tibble); library(purrr) })
script_path <- local({
  a <- commandArgs(FALSE); hit <- a[grepl("^--file=", a)]
  if (length(hit)) normalizePath(sub("^--file=", "", hit[[1L]]), mustWork = TRUE) else NA_character_
})
project_root <- normalizePath(file.path(dirname(script_path), "..", ".."), mustWork = TRUE)
pp <- function(...) file.path(project_root, ...)
source(pp("helper_scripts", "llm_norm", "registry.R"))
source(pp("helper_scripts", "substance_norm_pipeline_v2", "substance_common.R"))

args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag) {
  hit <- args[startsWith(args, paste0(flag, "="))]
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else NA_character_
}
V2       <- Sys.getenv("SUBSTANCE_V2_DIR", unset = pp("config", "substance_norm_v2"))
DATA_DIR <- Sys.getenv("DATA_DIR", unset = pp("data"))
snap_out <- arg_value("--snapshot")
against  <- arg_value("--against")
if (is.na(snap_out) == is.na(against)) stop("use exactly one of --snapshot=<csv> or --against=<csv>", call. = FALSE)

reg <- registry_read(file.path(V2, "registry.csv"))
asg <- assignments_read(file.path(V2, "assignments.csv"), "raw_substance")
canon_of <- setNames(reg$canonical, reg$entity_id)
dec_of   <- setNames(reg$decided_by, reg$entity_id)
rej_path <- file.path(DATA_DIR, "substance_rejected.csv")
rejected <- if (file.exists(rej_path)) read_csv(rej_path, show_col_types = FALSE, progress = FALSE,
                                                col_types = cols(.default = "c"))$raw_substance else character()

if (!is.na(snap_out)) {
  det <- asg |> filter(decided_by %in% c("registry", "human")) |>
    transmute(raw_substance, kind = decided_by, entity_id, decided_by, channel,
              canonical = unname(canon_of[resolve_entity(reg, entity_id)]))
  rej <- tibble(raw_substance = setdiff(rejected, det$raw_substance), kind = "rejected",
                entity_id = NA_character_, decided_by = NA_character_, channel = NA_character_,
                canonical = NA_character_)
  out <- bind_rows(det, rej) |> arrange(kind, raw_substance)
  write_csv(out, snap_out, na = "", eol = "\n")
  cat(sprintf("snapshot: %d registry, %d human, %d rejected -> %s\n",
              sum(out$kind == "registry"), sum(out$kind == "human"), sum(out$kind == "rejected"), snap_out))
  quit(save = "no", status = 0L)
}

snap <- read_csv(against, show_col_types = FALSE, progress = FALSE, col_types = cols(.default = "c"))
fail <- list()
add <- function(what, rows) if (nrow(rows)) fail[[what]] <<- rows

# 1. deterministic and human strings
d <- snap |> filter(kind %in% c("registry", "human")) |>
  left_join(asg |> select(raw_substance, cur_entity = entity_id, cur_decided = decided_by),
            by = "raw_substance") |>
  mutate(want = resolve_entity(reg, entity_id),
         got  = ifelse(is.na(cur_entity), NA_character_, resolve_entity(reg, cur_entity)),
         got_dec = unname(dec_of[got]))
add("deterministic/human row missing", d |> filter(is.na(cur_entity) & !is.na(entity_id)))
add("decided_by changed", d |> filter(!is.na(cur_decided), cur_decided != decided_by))
add("resolves to another entity", d |> filter(!is.na(got), !is.na(want), got != want))
add("survivor is a model entity", d |> filter(kind == "registry", !is.na(got),
                                             !got_dec %in% c("registry", "human")))

# 2. rejected strings
add("rejected string assigned", asg |> filter(raw_substance %in% snap$raw_substance[snap$kind == "rejected"],
                                              !is.na(entity_id)))

# 3. model rows outside the residue
res_path <- file.path(DATA_DIR, "substance_residue.csv")
if (file.exists(res_path)) {
  residue <- read_csv(res_path, show_col_types = FALSE, progress = FALSE, col_types = cols(.default = "c"))$raw_substance
  add("model row for a non-residue string", asg |> filter(decided_by %in% "model", !raw_substance %in% residue))
} else message("NOTE: no substance_residue.csv; check 3 skipped")

# 4. deterministic synonyms among live model entities
au <- synonym_audit(reg, asg, file.path(V2, "registry_aliases.csv"),
                    pp("helper_scripts", "substance_norm_pipeline_v2", "inn_names.csv"))
add("model entity is a registry synonym", au |> filter(rule %in% SYNONYM_DETERMINISTIC))
soft <- au |> filter(!rule %in% SYNONYM_DETERMINISTIC)

cat(sprintf("checked %d registry + %d human + %d rejected snapshot strings; %d assignments now (%s)\n",
            sum(snap$kind == "registry"), sum(snap$kind == "human"), sum(snap$kind == "rejected"),
            nrow(asg), paste(names(table(asg$decided_by)), table(asg$decided_by), sep = " ", collapse = ", ")))
if (nrow(soft)) {
  cat(sprintf("reported (not failed): %s\n",
              paste(names(table(soft$rule)), table(soft$rule), sep = " ", collapse = ", ")))
}
if (!length(fail)) { cat("PRIORITY CHECK PASSED\n"); quit(save = "no", status = 0L) }
cat("PRIORITY CHECK FAILED\n")
for (w in names(fail)) {
  x <- fail[[w]]
  cat(sprintf("  %-36s %d\n", w, nrow(x)))
  print(as.data.frame(head(x, 5)), row.names = FALSE)
}
quit(save = "no", status = 1L)
