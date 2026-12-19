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
#   3  the model's answer to "what is this organisation's official native
#      name" (D_native_model.csv, from --ask), kept at 4/5 runs or better
# Run after D_consolidate --apply and before E_emit.
#
#   Rscript .../D_native_names.R [--names-from=<labels.csv>]          # dry run: writes the table
#   Rscript .../D_native_names.R [--names-from=<labels.csv>] --apply  # renames
#   ... --apply --no-merge   renames only; an English entity whose native name is
#       live on another entity is listed, not merged (the HPC cycle: merges stay
#       a reviewed, manual step)
#   ... --only-strings=<csv with raw_sponsor>   only the entities those strings
#       are assigned to (the HPC cycle: this cycle's new strings, so existing,
#       reviewed entities are never renamed or asked about unattended)
#   Rscript .../D_native_names.R [--names-from=...] --ask --hpc-export=<tag>
#       asks the model about the entities still without a native name (not in
#       an English-speaking country); then --hpc-import=<tag> writes
#       D_native_model.csv, and the dry run / --apply use it as tier 3
#
# D_native_overrides.csv beside the registry (canonical, native, note) is a
# person's word: native = 'keep' never renames that entity; any other value is
# used as its native name even without a candidate.
#
# Writes D_native_names.csv beside the registry: every live non-industry entity
# with an English name, the native name chosen (or why not), trials and the
# main EUCTR country. Entities without a candidate are left for a person.

suppressPackageStartupMessages({ library(dplyr); library(readr); library(stringr); library(purrr) })
# Paths from the script's own location, so it runs from any working directory
# (the HPC cycle calls it inside the container).
script_path <- local({
  a <- commandArgs(FALSE); hit <- a[grepl("^--file=", a)]
  if (length(hit)) normalizePath(sub("^--file=", "", hit[[1L]]), mustWork = TRUE) else NA_character_
})
project_root <- if (!is.na(script_path)) normalizePath(file.path(dirname(script_path), "..", "..")) else getwd()
pp <- function(...) file.path(project_root, ...)
source(pp("helper_scripts", "llm_norm", "client.R"))
source(pp("helper_scripts", "llm_norm", "registry.R"))
source(pp("helper_scripts", "llm_norm", "hpc.R"))
source(pp("helper_scripts", "llm_norm", "consensus.R"))
source(pp("helper_scripts", "sponsor_norm_pipeline", "native_names.R"))

args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag, default = NA_character_) {
  hit <- grep(paste0("^", flag, "="), args, value = TRUE)
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else default
}
do_apply <- "--apply" %in% args
do_ask <- "--ask" %in% args
no_merge <- "--no-merge" %in% args
names_from <- arg_value("--names-from")
only_strings <- arg_value("--only-strings")
hpc <- llm_hpc_flags(args)
if (hpc$any && !do_ask) stop("--hpc-export / --hpc-import go with --ask.", call. = FALSE)
if (do_ask && do_apply) stop("--ask and --apply are separate steps.", call. = FALSE)

V2 <- Sys.getenv("SPONSOR_V2_DIR", unset = pp("config", "sponsor_norm_v2"))
DATA_DIR <- Sys.getenv("DATA_DIR", unset = pp("data"))
REG_PATH <- file.path(V2, "registry.csv"); ASG_PATH <- file.path(V2, "assignments.csv")
OUT_PATH <- file.path(V2, "D_native_names.csv")
OVR_PATH <- file.path(V2, "D_native_overrides.csv")
MODEL_PATH <- file.path(V2, "D_native_model.csv")
NATIVE_VERSION <- "sponsor-native-v1"
NATIVE_MIN_AGREE <- 4L
ENGLISH_COUNTRIES <- c("GB", "IE", "MT", "US", "CA", "AU", "NZ")

# ── --ask: the model names what the candidates could not ─────────────────────
NATIVE_SCHEMA <- list(
  type = "object", additionalProperties = FALSE,
  required = list("native_name", "confidence"),
  properties = list(native_name = list(type = "string"), confidence = list(type = "number")))

NATIVE_PROMPT <- paste(
  "You give the OFFICIAL name of a clinical-trial sponsor organisation in its OWN",
  "language: the name the organisation itself uses at home, with correct accents.",
  "You get its current English name, its type, the country most of its trials were",
  "registered in, and raw sponsor strings as they were entered (the raw strings",
  "can have lost their accents: 'Universittsklinikum' is 'Universitätsklinikum').",
  "",
  "  'University of Cologne'              -> 'Universität zu Köln'",
  "  'Turku University Hospital'          -> 'Turun yliopistollinen keskussairaala'",
  "  'Medical University of Warsaw'       -> 'Warszawski Uniwersytet Medyczny'",
  "  'Netherlands Cancer Institute'       -> 'Nederlands Kanker Instituut'",
  "",
  "ECHO THE INPUT EXACTLY when the organisation's own name is already this one:",
  "  - its own name is English (an English-speaking country; an international body",
  "    such as 'European Myeloma Network'; an organisation that officially uses an",
  "    English name, such as 'Steno Diabetes Center Copenhagen');",
  "  - its native name is spelled the same ('Bispebjerg Hospital', 'Rigshospitalet');",
  "  - you are not sure. A wrong name is worse than an English one.",
  "",
  "It must be the SAME organisation at the SAME level. A university and its",
  "university hospital are different organisations: never answer the hospital for",
  "the university or the other way round. A department is not its hospital. Do not",
  "add a legal form, a city or a country that is not part of the official name. Use",
  "the current name of a renamed organisation. Never translate a company name.",
  "",
  "confidence is 0-1: how sure you are that this is the official native name.",
  sep = "\n")

native_content <- function(canonical, entity_type, country, raws) {
  list(list(type = "text", text = paste0(
    "English name: ", canonical,
    "\nType: ", ifelse(is.na(entity_type), "unknown", entity_type),
    "\nCountry of most of its trials: ", ifelse(is.na(country), "unknown", country),
    "\nRaw sponsor strings:\n", paste0("  - ", raws, collapse = "\n"),
    "\n\nIts official name in its own language, or the English name echoed exactly?")))
}

ask_native <- function(res) {
  model_id <- LLM_HPC_MODEL_ID
  spec <- llm_spec(model_id, NATIVE_VERSION, NATIVE_PROMPT, NATIVE_SCHEMA,
                   effort = "low", max_tokens = 512L)
  cache <- llm_cache_read(MODEL_PATH)
  if (!is.na(hpc$import)) {
    job <- llm_hpc_job(hpc$import, pass = "sponsor_D_native")
    # Word bag: word order does not split votes. An answer with no Latin
    # letters folds to "", which cannot be a lookup key: keep it verbatim.
    bag <- function(x) {
      k <- vapply(strsplit(native_fold(x), " +"),
                  function(w) paste(sort(unique(w[nzchar(w)])), collapse = ""), character(1))
      ifelse(nzchar(k), k, paste0("~", tolower(x)))
    }
    parse <- function(o, it, bid) tibble(
      cache_key = it$key[[1L]], entity_id = it$entity_id[[1L]], canonical = it$canonical[[1L]],
      model_id = model_id, prompt_version = NATIVE_VERSION,
      native_name = if (isTRUE(o$ok)) (o$value$native_name %||% NA_character_) else NA_character_,
      agreement = as.integer(o$agreement %||% 0L),
      confidence = suppressWarnings(as.numeric(o$value$confidence %||% NA_real_)),
      decided_at_utc = utc_now(), batch_id = bid)
    rows <- llm_hpc_import(job, consensus = function(a, it) consensus_text(
      a, it, field = "native_name", fallback = it$canonical[[1L]], fold = bag), parse = parse)
    cols <- c("cache_key", "entity_id", "canonical", "model_id", "prompt_version", "native_name",
              "agreement", "confidence", "decided_at_utc", "batch_id")
    llm_cache_write(llm_cache_merge(cache, rows, "cache_key")[, cols], MODEL_PATH, sort_by = "canonical")
    named <- rows |> filter(agreement >= NATIVE_MIN_AGREE,
                            sponsor_fold_key(native_name) != sponsor_fold_key(canonical))
    message(sprintf("wrote %d rows to %s: %d native names at >= %d/5 runs, %d echoed or below %d/5",
                    nrow(rows), basename(MODEL_PATH), nrow(named), NATIVE_MIN_AGREE,
                    nrow(rows) - nrow(named), NATIVE_MIN_AGREE))
    message("Next: the dry run (same --names-from), read ", basename(OUT_PATH), ", then --apply.")
    quit(save = "no", status = 0L)
  }
  if (is.na(hpc$export)) stop("--ask needs --hpc-export=<tag> or --hpc-import=<tag>.", call. = FALSE)
  ask_why <- c("no native candidate", "candidates do not name the same place / unit",
               "candidates are another kind (university vs hospital)")
  raws <- tr |> count(entity_id, raw_sponsor, sort = TRUE) |> group_by(entity_id) |>
    slice_head(n = 6L) |> summarise(raws = list(raw_sponsor), .groups = "drop")
  w <- res |>
    filter(is.na(native), why %in% ask_why, !country %in% ENGLISH_COUNTRIES) |>
    left_join(raws, by = "entity_id") |>
    mutate(key = map_chr(canonical, ~ llm_cache_key(.x, NATIVE_VERSION, model_id)))
  done <- if (is.null(cache)) character() else unique(cache$cache_key[!is.na(cache$native_name)])
  w <- w |> filter(!key %in% done)
  message(sprintf("asking %d entities (%d trials); %d already answered", nrow(w), sum(w$trials),
                  length(done)))
  if (!nrow(w)) { message("Nothing to ask."); quit(save = "no", status = 0L) }
  w <- w |> mutate(content = pmap(list(canonical, entity_type, country, raws), native_content))
  llm_hpc_export(spec, w, hpc$export, pass = "sponsor_D_native", thinking = "off")
  quit(save = "no", status = 0L)
}

# The import needs only the job and the model cache.
if (do_ask && !is.na(hpc$import)) ask_native(NULL)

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
if (!is.na(only_strings)) {
  if (!file.exists(only_strings)) stop("--only-strings: no file ", only_strings, call. = FALSE)
  os <- read_csv(only_strings, show_col_types = FALSE, col_types = cols(.default = "c"))
  ents <- unique(resolve_entity(reg, asg$entity_id[asg$raw_sponsor %in% os$raw_sponsor]))
  todo <- todo |> filter(entity_id %in% ents)
  message(sprintf("--only-strings: %d string(s) -> %d entit(ies) considered",
                  nrow(os), length(ents)))
}
message(sprintf("live non-industry entities with an English name: %d", nrow(todo)))
if (!nrow(todo)) { message("Nothing to rename or ask."); quit(save = "no", status = 0L) }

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
model_names <- if (file.exists(MODEL_PATH)) read_csv(MODEL_PATH, show_col_types = FALSE,
                                                     col_types = cols(.default = "c")) else NULL
if (!is.null(model_names) && nrow(model_names)) {
  # Keyed on the canonical asked about, not the entity id: ids move on a merge.
  m3 <- model_names |>
    filter(prompt_version == NATIVE_VERSION, !is.na(native_name),
           suppressWarnings(as.integer(agreement)) >= NATIVE_MIN_AGREE) |>
    inner_join(todo |> select(entity_id, canonical), by = "canonical")
  pool[[length(pool) + 1L]] <- m3 |> transmute(entity_id = entity_id.y, name = native_name, tier = 3L)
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
         why = vapply(pick, `[[`, character(1), "why"),
         tier = vapply(pick, function(p) as.numeric(p$tier %||% NA_real_), numeric(1))) |>
  select(-pick) |>
  mutate(source = case_when(is.na(native) ~ NA_character_, tier >= 3 ~ "model", TRUE ~ "candidate"),
         why = ifelse(!is.na(native) & country %in% ENGLISH_COUNTRIES,
                      "English-speaking country", why),
         native = ifelse(country %in% ENGLISH_COUNTRIES, NA_character_, native))
o <- match(res$canonical, ovr$canonical)
hit <- !is.na(o)
res$native[hit] <- ifelse(ovr$native[o[hit]] == "keep", NA_character_, ovr$native[o[hit]])
res$why[hit] <- ifelse(ovr$native[o[hit]] == "keep", "override: keep", NA_character_)
res$source[hit] <- ifelse(ovr$native[o[hit]] == "keep", NA_character_, "override")
res <- res |> select(-tier) |> arrange(is.na(native), desc(trials))

if (do_ask) {
  ask_native(res)          # exports or imports, then quits
}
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
dup <- dup |> mutate(winner_id = live2$entity_id[match(name_accent_key(canonical), name_accent_key(live2$canonical))]) |>
  filter(!is.na(winner_id), winner_id != entity_id)
if (nrow(dup) && no_merge) {
  message(sprintf("--no-merge: %d English entit%s whose native name is live on another entity, left for a person:",
                  nrow(dup), if (nrow(dup) == 1L) "y" else "ies"))
  for (i in seq_len(nrow(dup)))
    message(sprintf("  %s ?<- %s", dup$canonical[[i]], reg$canonical[match(dup$entity_id[[i]], reg$entity_id)]))
} else if (nrow(dup)) {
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
