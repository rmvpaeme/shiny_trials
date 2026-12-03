#!/usr/bin/env Rscript
# Audit: which live registry entities are probably ONE organisation split in
# two or more? Read-only; no model.
#
# Why: the mint prompt leaves some names open (MSD / Merck & Co. / Merck Sharp
# & Dohme, GSK / GlaxoSmithKline, UZ Leuven / University Hospitals Leuven), so
# different batches chose different canonicals and the registry holds several
# entities for one sponsor. This lists them, with trial counts, so the fixed
# canonical list for prompt v3 can take each family's most used name.
#
# A pair of live entities is a candidate when at least one signal holds:
#   block     their strings share an A_block block (similar raw strings)
#   acronym   one canonical is the acronym of the other ("GSK" / "Glaxo Smith Kline",
#             "MSD" / "Merck Sharp & Dohme", "AP-HP" / "Assistance Publique - Hopitaux de Paris")
#   prefix    one fold key starts with the other (>= 4 characters), same type
#   same_words  both names reduce to the SAME distinctive words (not generic
#             words like hospital, university, or the legal forms), same type:
#             "Maastricht UMC+" / "Maastricht Universitair Medisch Centrum"
#   subset    one name's distinctive words are all in the other's, same type.
#             WEAK: listed, but not used to build families
#             ("University of Oxford" / "Oxford Brookes University").
# Sharing ONE word is not enough: a city name links Bristol Myers Squibb to the
# Bristol hospitals, and Heidelberg's to Tuebingen's Universitaetsklinikum.
# Sharing a block alone is not enough either (blocking over-groups on purpose).
# A parent link (one is the other's `parent`) is reported but never makes a
# pair: brand exceptions such as Genentech (parent Roche) are separate on purpose.
#
# Not every pair is a split. Rule 1 of the prompt keeps a university and its
# hospital apart: those pairs are listed (academic_vs_hospital = TRUE) but kept
# out of families. Merck & Co./MSD vs Merck KGaA/Serono is marked never_merge.
# Read, decide.
#
# Usage
#   Rscript helper_scripts/sponsor_norm_pipeline/audit_splits.R [--out=<csv>] [--min-trials=5]
# Output: <out> (default $DATA_DIR/sponsor_registry_splits.csv), one row per
# candidate pair, with family = connected group of pairs.

suppressPackageStartupMessages({ library(dplyr); library(readr); library(tibble) })
args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag, default = NA_character_) {
  hit <- grep(paste0("^", flag, "="), args, value = TRUE)
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else default
}
here <- function() {
  f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])
  normalizePath(file.path(dirname(f), "..", ".."))
}
project_root <- here()
source(file.path(project_root, "helper_scripts", "llm_norm", "registry.R"))

V2_DIR   <- Sys.getenv("SPONSOR_V2_DIR", unset = file.path(project_root, "config", "sponsor_norm_v2"))
DATA_DIR <- Sys.getenv("DATA_DIR", unset = file.path(project_root, "data"))
OUT      <- arg_value("--out", file.path(DATA_DIR, "sponsor_registry_splits.csv"))
MIN_TR   <- as.numeric(arg_value("--min-trials", "5"))

reg    <- read_csv(file.path(V2_DIR, "registry.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
asg    <- read_csv(file.path(V2_DIR, "assignments.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
blocks <- read_csv(file.path(DATA_DIR, "sponsor_blocks.csv"), show_col_types = FALSE)

# Follow merge chains to the live survivor.
nxt <- setNames(reg$merged_into, reg$entity_id)
live_of <- function(id) {
  for (i in seq_len(20L)) {
    m <- nxt[id]
    step <- !is.na(m) & nzchar(m)
    if (!any(step)) break
    id[step] <- m[step]
  }
  unname(id)
}
live <- reg |> filter(is.na(merged_into) | !nzchar(merged_into), !is.na(canonical))
strings <- asg |>
  filter(!is.na(entity_id)) |>
  mutate(entity_id = live_of(entity_id)) |>
  left_join(blocks |> select(raw_sponsor, block_id, n_trials), by = "raw_sponsor") |>
  mutate(n_trials = coalesce(as.numeric(n_trials), 0))
ent <- strings |>
  group_by(entity_id) |>
  summarise(trials = sum(n_trials), n_strings = n(), .groups = "drop") |>
  right_join(live |> select(entity_id, canonical, entity_type, parent), by = "entity_id") |>
  mutate(trials = coalesce(trials, 0), n_strings = coalesce(n_strings, 0L))

# ── Signals ──────────────────────────────────────────────────────────────────
GENERIC <- c("university", "universitat", "universitaet", "universite", "universita", "universidad",
             "universiteit", "universitair", "universitario", "universitaria", "universitetet", "universitets",
             "hospital", "hospitals", "hopital", "hopitaux", "hospitalier", "ospedale", "ospedaliera",
             "krankenhaus", "ziekenhuis", "sjukhuset", "medical", "medicine", "medicina", "medizinische",
             "center", "centre", "centrum", "centro", "clinic", "clinica", "klinik", "klinikum", "clinical",
             "institute", "institut", "istituto", "instituto", "fondazione", "fundacion", "foundation", "stiftung",
             "irccs", "nazionale", "national", "research", "ricerca", "group", "groupe", "gruppo", "health",
             "healthcare", "sciences", "science", "pharma", "pharmaceuticals", "pharmaceutical", "therapeutics",
             "biotech", "laboratories", "laboratoires", "studies", "study", "trials", "cancer", "oncology",
             "general", "public", "publique", "assistance", "azienda", "sanitaria", "regional", "college",
             "school", "faculty", "department", "society", "association", "council", "agency", "ministry",
             "universitatsklinikum", "universitaetsklinikum", "universitetshospital", "universitetssjukhuset",
             "universitetssykehus", "sygehus", "sjukhus", "universitatsmedizin", "universitair", "academisch",
             "ziekenhuizen", "trust", "foundation", "biomedica", "biomedical", "recerca", "investigacion",
             "investigacio", "ospedaliero", "universitaria", "policlinico", "hospitalario", "hospitalier",
             "biologics", "therapies", "therapy", "bio", "biosciences", "vaccines", "diagnostics",
             "the", "and", "for", "von", "van", "der", "des", "del", "della", "degli", "per", "und", "fur")
# One pair the prompt singles out: never a split, whatever the signals say.
NEVER <- list(c("msd", "merckco", "mercksharpdohme", "merck"), c("merckkgaa", "merckserono"))
STOP_ACR <- c("de", "of", "the", "and", "di", "la", "le", "les", "des", "du", "van", "der", "fur", "fuer",
              "y", "e", "et", "per", "a", "al", "il", "lo")
fold1 <- function(x) tolower(stringi::stri_trans_general(x, "Latin-ASCII"))
words <- function(x) {
  # split on non-letters and on CamelCase ("GlaxoSmithKline" -> Glaxo Smith Kline)
  x <- gsub("([a-z])([A-Z])", "\\1 \\2", stringi::stri_trans_general(x, "Latin-ASCII"))
  w <- strsplit(tolower(x), "[^a-z0-9]+")
  lapply(w, function(v) v[nzchar(v)])
}
acronym <- function(x) vapply(words(x), function(w) {
  w <- w[!w %in% c(STOP_ACR, SPONSOR_LEGAL_TOKENS) & nchar(w) > 1L]   # "S.L." -> "s", "l": not words
  if (length(w) < 2L) NA_character_ else paste(substr(w, 1L, 1L), collapse = "")
}, character(1))
tokens <- function(x) lapply(strsplit(fold1(x), "[^a-z0-9]+"), function(v) {
  v <- v[nchar(v) >= 4L & !v %in% GENERIC & !v %in% SPONSOR_LEGAL_TOKENS]
  unique(v)
})

ent$key  <- sponsor_fold_key(ent$canonical)
ent$acr  <- acronym(ent$canonical)
ent$self <- gsub("[^a-z0-9]", "", fold1(ent$canonical))
ent$tok  <- tokens(ent$canonical)
ent <- ent |> filter(trials >= MIN_TR | n_strings > 0)

# Candidate pairs: (1) entities sharing a block; (2) acronym hits anywhere.
by_block <- strings |>
  filter(!is.na(block_id)) |>
  distinct(block_id, entity_id) |>
  group_by(block_id) |> filter(n() > 1L) |> ungroup()
pairs_block <- by_block |>
  inner_join(by_block, by = "block_id", relationship = "many-to-many") |>
  filter(entity_id.x < entity_id.y) |>
  distinct(a = entity_id.x, b = entity_id.y) |>
  mutate(block = TRUE)
acr_hits <- ent |>
  filter(!is.na(acr), nchar(acr) >= 2L) |>
  select(b = entity_id, acr) |>
  inner_join(ent |> select(a = entity_id, self), by = c("acr" = "self"), relationship = "many-to-many") |>
  filter(a != b) |>
  transmute(lo = pmin(a, b), hi = pmax(a, b)) |>   # not a = pmin(), b = pmax(): b would see the new a
  distinct(a = lo, b = hi)
pairs <- full_join(pairs_block, acr_hits |> mutate(acr_pair = TRUE), by = c("a", "b")) |>
  mutate(block = coalesce(block, FALSE), acr_pair = coalesce(acr_pair, FALSE))
if (!nrow(pairs)) { message("no candidate pairs"); quit(save = "no") }

A <- ent[match(pairs$a, ent$entity_id), ]
B <- ent[match(pairs$b, ent$entity_id), ]
pref <- function(x, y) nchar(x) >= 4L & nchar(y) >= 4L & (startsWith(x, y) | startsWith(y, x))
same_type <- is.na(A$entity_type) | is.na(B$entity_type) | A$entity_type == B$entity_type
subset_tok <- mapply(function(x, y) length(x) > 0L && length(y) > 0L &&
                       (all(x %in% y) || all(y %in% x)), A$tok, B$tok)
equal_tok <- mapply(function(x, y) length(x) > 0L && setequal(x, y), A$tok, B$tok)
shared <- mapply(function(x, y) paste(intersect(x, y), collapse = " "), A$tok, B$tok)
never_group <- function(k) { g <- which(vapply(NEVER, function(s) k %in% s, logical(1))); if (length(g)) g[1] else 0L }
na <- vapply(A$key, never_group, integer(1)); nb <- vapply(B$key, never_group, integer(1))
sig <- tibble(
  acronym = pairs$acr_pair | (!is.na(A$acr) & A$acr == B$self) | (!is.na(B$acr) & B$acr == A$self),
  prefix  = pref(A$key, B$key) & same_type,
  same_words = equal_tok & same_type,
  subset  = subset_tok & !equal_tok & same_type,
  parent  = (!is.na(A$parent) & A$parent == B$canonical) | (!is.na(B$parent) & B$parent == A$canonical)
)
keep <- sig$acronym | sig$prefix | sig$same_words | sig$subset
strong <- sig$acronym | sig$prefix | sig$same_words
out <- tibble(
  a_id = A$entity_id, a_canonical = A$canonical, a_type = A$entity_type, a_trials = A$trials, a_strings = A$n_strings,
  b_id = B$entity_id, b_canonical = B$canonical, b_type = B$entity_type, b_trials = B$trials, b_strings = B$n_strings,
  signals = trimws(paste(ifelse(pairs$block, "block", ""), ifelse(sig$acronym, "acronym", ""),
                         ifelse(sig$prefix, "prefix", ""), ifelse(sig$same_words, paste0("same_words:", shared), ""),
                         ifelse(sig$subset, paste0("subset:", shared), ""),
                         ifelse(sig$parent, "parent-link", ""))),
  academic_vs_hospital = (A$entity_type %in% "academic" & B$entity_type %in% "hospital") |
    (B$entity_type %in% "academic" & A$entity_type %in% "hospital"),
  never_merge = na > 0L & nb > 0L & na != nb,
  strength = ifelse(strong, "strong", "weak")
)[keep, ]
out$signals <- gsub(" +", " ", out$signals)

# Families: connected components over the kept pairs, without the pairs that
# are separate on purpose (university vs its hospital, Merck vs Merck KGaA), so
# a family is a set of entities that probably should be ONE.
fam_pairs <- out[out$strength == "strong" & !out$academic_vs_hospital & !out$never_merge, ]
ids <- unique(c(out$a_id, out$b_id))
fam <- setNames(seq_along(ids), ids)
find <- function(x) { while (fam[[x]] != fam[[names(fam)[fam[[x]]]]]) x <- names(fam)[fam[[x]]]; fam[[x]] }
for (i in seq_len(nrow(fam_pairs))) {
  ra <- find(fam_pairs$a_id[i]); rb <- find(fam_pairs$b_id[i])
  if (ra != rb) fam[fam == max(ra, rb)] <- min(ra, rb)
}
out$family <- ifelse(out$strength == "weak" | out$academic_vs_hospital | out$never_merge,
                     NA_integer_, unname(fam[out$a_id]))
fam_trials <- out |>
  filter(!is.na(family)) |>
  tidyr::pivot_longer(c(a_id, b_id), values_to = "id") |>
  distinct(family, id) |>
  left_join(ent |> select(id = entity_id, trials, canonical), by = "id") |>
  group_by(family) |>
  summarise(family_trials = sum(trials), family_size = n(),
            largest = canonical[which.max(trials)], .groups = "drop")
out <- out |>
  left_join(fam_trials, by = "family") |>
  arrange(is.na(family), desc(family_trials), family, desc(a_trials + b_trials))
rank_of <- setNames(seq_along(unique(na.omit(out$family))), unique(na.omit(out$family)))
out$family <- unname(rank_of[as.character(out$family)])
out <- out |> relocate(family, family_trials, family_size, largest)

dir.create(dirname(OUT), showWarnings = FALSE, recursive = TRUE)
write_csv(out, OUT, na = "")
message(sprintf("%d candidate pair(s): %d famil(ies) of probable splits (strong signals); listed apart: %d weak, %d university/hospital, %d never-merge -> %s",
                nrow(out), length(na.omit(unique(out$family))), sum(out$strength == "weak"),
                sum(out$academic_vs_hospital), sum(out$never_merge), OUT))
top <- out |> filter(!is.na(family)) |> distinct(family, family_trials, family_size, largest) |> head(30)
message("largest families (entities : trials : most used canonical):")
for (i in seq_len(nrow(top))) {
  m <- out[out$family == top$family[i], ]
  names_ <- unique(na.omit(c(rbind(m$a_canonical, m$b_canonical))))
  message(sprintf("  %3d  %2d : %6.0f : %-34s  {%s}", top$family[i], top$family_size[i], top$family_trials[i],
                  substr(top$largest[i], 1, 34), substr(paste(names_, collapse = " | "), 1, 120)))
}
