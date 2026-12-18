#!/usr/bin/env Rscript
# D_native_names.R — give sponsor entities their native name (deterministic).
#
# User decision 2026-12-18: an organisation is named in its own language. The
# mint and merge passes often chose an English name ('Aarhus University
# Hospital'). This step renames an entity only to a name that already exists
# for it (see native_names.R for the checks), by registry_rename(): the native
# name becomes the live row and the English row is merged into it, so a later
# mint of the English name still lands on the same entity.
#
# Candidates, best tier first:
#   1  other mint runs' names for the entity's strings (B_mint_votes), mint
#      cluster names, and rows already merged into the entity
#   2  labels from an earlier emit (--names-from=<trial_sponsor_labels.csv>),
#      e.g. the Claude reference during the rebuild
# Run after D_consolidate --apply and before E_emit.
#
#   Rscript .../D_native_names.R [--names-from=<labels.csv>]          # dry run: writes the table
#   Rscript .../D_native_names.R [--names-from=<labels.csv>] --apply  # renames
#
# D_native_overrides.csv beside the registry (canonical, native, note) is a
# person's word: native = 'keep' never renames that entity; any other value is
# used as its native name even without a candidate.
#
# Writes D_native_names.csv beside the registry: every live non-industry entity
# with an English name, the native name chosen (or why not), trials and the
# main EUCTR country. Entities without a candidate are left for a person.

suppressPackageStartupMessages({ library(dplyr); library(readr); library(stringr) })
pp <- function(...) file.path(getwd(), ...)
source(pp("helper_scripts", "llm_norm", "registry.R"))
source(pp("helper_scripts", "sponsor_norm_pipeline", "native_names.R"))

args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag, default = NA_character_) {
  hit <- grep(paste0("^", flag, "="), args, value = TRUE)
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else default
}
do_apply <- "--apply" %in% args
names_from <- arg_value("--names-from")

V2 <- Sys.getenv("SPONSOR_V2_DIR", unset = pp("config", "sponsor_norm_v2"))
DATA_DIR <- Sys.getenv("DATA_DIR", unset = pp("data"))
REG_PATH <- file.path(V2, "registry.csv"); ASG_PATH <- file.path(V2, "assignments.csv")
OUT_PATH <- file.path(V2, "D_native_names.csv")
OVR_PATH <- file.path(V2, "D_native_overrides.csv")
ENGLISH_COUNTRIES <- c("GB", "IE", "MT", "US", "CA", "AU", "NZ")

reg <- registry_read(REG_PATH); asg <- assignments_read(ASG_PATH)
live <- registry_live(reg)
a <- asg |> select(raw_sponsor, entity_id)

# Trials and main EUCTR country (the _id suffix) per entity.
raw <- read_csv(file.path(DATA_DIR, "trial_sponsors_raw.csv"), show_col_types = FALSE,
                col_types = cols(.default = "c")) |> select(`_id`, raw_sponsor)
tr <- raw |> inner_join(a, by = "raw_sponsor") |>
  mutate(cc = str_match(`_id`, "-([A-Z]{2,3})$")[, 2])
n_tr <- tr |> count(entity_id, name = "trials")
main_cc <- tr |> filter(!is.na(cc)) |> count(entity_id, cc) |> group_by(entity_id) |>
  slice_max(n, n = 1L, with_ties = FALSE) |> ungroup() |> select(entity_id, country = cc)

todo <- live |>
  filter(!entity_type %in% c("industry", "individual"), !canonical %in% "missing",
         name_is_english(canonical)) |>
  select(entity_id, canonical, entity_type) |>
  left_join(n_tr, by = "entity_id") |> left_join(main_cc, by = "entity_id") |>
  mutate(trials = coalesce(trials, 0L))
message(sprintf("live non-industry entities with an English name: %d", nrow(todo)))

# Candidate pool.
term <- tibble(entity_id = resolve_entity(reg, reg$entity_id), name = reg$canonical)
pool <- list(term |> mutate(tier = 1L))
for (f in c("B_mint_votes.csv", "B_mint_clusters.csv")) {
  p <- file.path(V2, f)
  if (!file.exists(p)) next
  x <- read_csv(p, show_col_types = FALSE, col_types = cols(.default = "c"))
  col <- if ("name" %in% names(x)) "name" else "canonical"
  pool[[length(pool) + 1L]] <- x |> inner_join(a, by = "raw_sponsor") |>
    transmute(entity_id, name = .data[[col]], tier = 1L)
}
if (!is.na(names_from)) {
  if (!file.exists(names_from)) stop("--names-from: no file ", names_from, call. = FALSE)
  lab <- read_csv(names_from, show_col_types = FALSE, col_types = cols(.default = "c"))
  if ("match_status" %in% names(lab)) lab <- lab |> filter(match_status == "accepted")
  pool[[length(pool) + 1L]] <- lab |> inner_join(a, by = "raw_sponsor") |>
    transmute(entity_id, name = sponsor_clean, tier = 2L)
}
pool <- bind_rows(pool) |> filter(entity_id %in% todo$entity_id, !is.na(name)) |>
  count(entity_id, name, tier)

ovr <- if (file.exists(OVR_PATH)) read_csv(OVR_PATH, show_col_types = FALSE,
                                           col_types = cols(.default = "c")) else
  tibble(canonical = character(), native = character(), note = character())

res <- todo |> rowwise() |> mutate(pick = list(native_pick(
  canonical, pool[pool$entity_id == entity_id, c("name", "n", "tier"), drop = FALSE]))) |>
  ungroup() |>
  mutate(native = vapply(pick, `[[`, character(1), "name"),
         why = vapply(pick, `[[`, character(1), "why")) |>
  select(-pick) |>
  mutate(source = ifelse(is.na(native), NA_character_, "candidate"),
         why = ifelse(!is.na(native) & country %in% ENGLISH_COUNTRIES,
                      "English-speaking country", why),
         native = ifelse(country %in% ENGLISH_COUNTRIES, NA_character_, native))
o <- match(res$canonical, ovr$canonical)
hit <- !is.na(o)
res$native[hit] <- ifelse(ovr$native[o[hit]] == "keep", NA_character_, ovr$native[o[hit]])
res$why[hit] <- ifelse(ovr$native[o[hit]] == "keep", "override: keep", NA_character_)
res$source[hit] <- ifelse(ovr$native[o[hit]] == "keep", NA_character_, "override")
res <- res |> arrange(is.na(native), desc(trials))
write_csv(res, OUT_PATH, na = "")

go <- res |> filter(!is.na(native), native != canonical)
message(sprintf("native name found: %d entities (%d trials); none: %d (%d trials) -> %s",
                nrow(go), sum(go$trials), sum(is.na(res$native)),
                sum(res$trials[is.na(res$native)]), basename(OUT_PATH)))
print(res |> count(why = coalesce(why, "renamed")) |> arrange(desc(n)) |> as.data.frame(), row.names = FALSE)
for (i in seq_len(min(25L, nrow(go))))
  message(sprintf("  %5d  %-45s -> %s", go$trials[[i]], substr(go$canonical[[i]], 1, 45), go$native[[i]]))

if (!do_apply) { message("Dry run. Read ", basename(OUT_PATH), ", then --apply."); quit(save = "no") }

out <- registry_rename(reg, asg, go |> transmute(entity_id, canonical = native,
                                                note = paste0("native name (", source, ")")))
message(sprintf("renamed %d; refused %d", out$renamed, nrow(out$refused)))
# The native name already live on ANOTHER entity is a duplicate the merge pass
# missed (UZ Antwerpen next to Antwerp University Hospital). It passed the same
# checks as a rename (same kind, every distinctive word matched), so the
# English entity is merged into the native one.
dup <- out$refused |> filter(why == "name belongs to another entity")
live2 <- registry_live(out$registry)
dup <- dup |> mutate(winner_id = live2$entity_id[match(canonical, live2$canonical)]) |>
  filter(!is.na(winner_id), winner_id != entity_id)
if (nrow(dup)) {
  mg <- registry_apply_merges(out$registry, out$assignments,
                              dup |> transmute(loser_id = entity_id, winner_id,
                                               reason = "native name of the same organisation (D_native_names)"))
  out$registry <- mg$registry; out$assignments <- mg$assignments
  message(sprintf("merged %d English duplicate(s) into the live native entity:", mg$applied))
  for (i in seq_len(nrow(dup)))
    message(sprintf("  %s <- %s", dup$canonical[[i]],
                    reg$canonical[match(dup$entity_id[[i]], reg$entity_id)]))
}
rest <- out$refused |> anti_join(dup, by = "entity_id")
for (i in seq_len(nrow(rest)))
  message(sprintf("  refused %s -> %s: %s", rest$entity_id[[i]], rest$canonical[[i]], rest$why[[i]]))
registry_write(out$registry, REG_PATH)
assignments_write(out$assignments, ASG_PATH)
message(sprintf("registry now %d live entities", nrow(registry_live(out$registry))))
