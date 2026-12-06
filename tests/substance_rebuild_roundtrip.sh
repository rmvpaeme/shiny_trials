#!/bin/bash
# The substance FULL REBUILD recipe, end to end, on a trimmed copy, with
# simulated HPC answers that try to break the registry-first rule:
#
#   tests/with_scratch_v2.sh tests/substance_rebuild_roundtrip.sh
#
# fresh state -> A_resolve -> restore human pins -> snapshot -> B_assign ->
# lists -> C_mint (adversarial names) -> C2 -> materialise -> rollup -> D -> E_emit
#
# Asserted: check_priority.R passes after every import; a frozen B_assign answer
# for a string that became deterministic after export does not replace it; the
# planted synonyms (Acetaminophen, Metformin hydrochloride, Rifampin, Paracetamol
# 500 mg ...) end up on registry entities, not new ones; human pins survive; the
# cache and label files keep their columns. with_scratch_v2.sh proves config/
# and data/ are untouched.
set -euo pipefail
: "${SCRATCH_ROOT:?run me through tests/with_scratch_v2.sh}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
U=helper_scripts/substance_norm_pipeline_v2
export LLM_HPC_DIR="$SCRATCH_ROOT/hpc"
N_RES="${N_RESIDUE:-40}"; N_REG="${N_REGISTRY:-300}"
say() { echo; echo "=== $*"; }
fake() { python3 tests/llm_hpc_fake_answers.py "$LLM_HPC_DIR/jobs/$1"; }

RB="$SCRATCH_ROOT/rb"; RBD="$SCRATCH_ROOT/rbdata"; mkdir -p "$RBD"
say "fresh state from the scratch copy, trimmed corpus ($N_RES residue + $N_REG registry strings)"
cp "$DATA_DIR/substance_rejected.csv" "$RBD/"
Rscript helper_scripts/llm_norm/hpc_fresh_state.R --domain=substance --from="$SUBSTANCE_V2_DIR" --to="$RB"
Rscript --vanilla - "$N_RES" "$N_REG" "$DATA_DIR" "$RBD" "$SUBSTANCE_V2_DIR" <<'EOF'
suppressMessages({ library(dplyr); library(readr) })
a <- commandArgs(TRUE); nres <- as.integer(a[1]); nreg <- as.integer(a[2])
raw <- read_csv(file.path(a[3], "trial_substances_raw.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
asg <- read_csv(file.path(a[5], "assignments.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
res <- read_csv(file.path(ROOT <- getwd(), "data", "substance_residue.csv"), show_col_types = FALSE)
# Vaccine strings are placed by A_resolve's vaccine step now, so they would leave
# the model nothing to cluster; the model segment needs ordinary residue.
source(file.path(ROOT, "helper_scripts", "substance_norm_pipeline_v2", "substance_common.R"))
res <- res[!is_vaccine_text(res$raw_substance), ]
# Strings that share a first word ("VELCADE 1 mg", "Velcade", ...) so C_mint gets
# multi-member blocks to name.
res$tok <- tolower(sub("[^A-Za-z].*$", "", res$raw_substance))
res <- res |> filter(nchar(tok) >= 4) |> group_by(tok) |> filter(n() >= 3) |>
  mutate(tn = sum(n_trials)) |> ungroup() |> arrange(desc(tn), tok, desc(n_trials))
keep <- c(head(res$raw_substance, nres),
          head(asg$raw_substance[asg$decided_by %in% "registry"], nreg),
          asg$raw_substance[asg$decided_by %in% "human"])
write_csv(raw |> filter(raw_substance %in% keep), file.path(a[4], "trial_substances_raw.csv"))
cat(n_distinct(raw$raw_substance[raw$raw_substance %in% keep]), "strings kept\n")
EOF
export SUBSTANCE_V2_DIR="$RB" DATA_DIR="$RBD"
SNAP="$RB/A_snapshot.csv"
chk() { Rscript $U/check_priority.R --against="$SNAP"; }

say "deterministic step"
Rscript $U/A_resolve.R > "$SCRATCH_ROOT/A_resolve.log" 2>&1 || { tail -30 "$SCRATCH_ROOT/A_resolve.log"; exit 1; }
grep -E "EU names|INN rename|registry:|substance_residue" "$SCRATCH_ROOT/A_resolve.log" | head -8
Rscript helper_scripts/llm_norm/hpc_fresh_state.R --domain=substance --restore-human --to="$RB"
Rscript $U/check_priority.R --snapshot="$SNAP"

say "B_assign (and a string that turns deterministic between export and import)"
Rscript $U/B_assign.R --hpc-export=t-assign
fake t-assign
Rscript --vanilla - "$LLM_HPC_DIR/jobs/t-assign/items.rds" "$RB" <<'EOF'
suppressMessages({ library(readr) })
a <- commandArgs(TRUE); it <- readRDS(a[1])$items
# Pick a string the fake answer MATCHES (pick 1): its custom_id starts with an even hex byte.
k <- it$key[strtoi(substr(it$key, 1, 2), 16L) %% 2 == 0][1]
raw <- it$raw_substance[it$key == k]
asg <- read_csv(file.path(a[2], "assignments.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
reg <- read_csv(file.path(a[2], "registry.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
ent <- reg$entity_id[reg$decided_by %in% "registry" & is.na(reg$merged_into)][1]
row <- asg[1, ]; row[1, ] <- NA
row$raw_substance <- raw; row$entity_id <- ent; row$decided_by <- "registry"; row$channel <- "registry"
row$confidence <- "1"; row$reason <- "test: placed after export"
write_csv(rbind(asg, row), file.path(a[2], "assignments.csv"), na = "")
writeLines(c(raw, ent), file.path(Sys.getenv("SCRATCH_ROOT"), "frozen.txt"))
EOF
Rscript $U/B_assign.R --hpc-import=t-assign
Rscript $U/B_assign.R --rebuild-lists

say "C_mint with adversarial names, then C2"
FAKE_ADVERSARIAL=1 Rscript $U/C_mint.R --hpc-export=t-mint
FAKE_ADVERSARIAL=1 fake t-mint
Rscript $U/C_mint.R --hpc-import=t-mint
if Rscript $U/C_mint.R --singletons --hpc-export=t-single; then
  FAKE_ADVERSARIAL=1 fake t-single || true
  [ -f "$LLM_HPC_DIR/jobs/t-single/requests.jsonl" ] && Rscript $U/C_mint.R --hpc-import=t-single
fi
if Rscript $U/C2_adjudicate.R --hpc-export=t-adj && [ -f "$LLM_HPC_DIR/jobs/t-adj/requests.jsonl" ]; then
  fake t-adj
  Rscript $U/C2_adjudicate.R --hpc-import=t-adj
fi

say "materialise (C2 decisions + snap), rollup"
Rscript $U/C_mint.R --materialise
chk
Rscript $U/D_consolidate.R --rollup --apply
chk

say "D_consolidate (model partition, guards)"
if Rscript $U/D_consolidate.R --hpc-export=t-merge --limit=5 && [ -f "$LLM_HPC_DIR/jobs/t-merge/requests.jsonl" ]; then
  fake t-merge
  Rscript $U/D_consolidate.R --hpc-import=t-merge
  Rscript $U/D_consolidate.R --apply
fi
chk

say "audit + emit"
Rscript $U/audit_synonyms.R --no-retrieval
Rscript $U/E_emit.R > "$SCRATCH_ROOT/E_emit.log" 2>&1 || { tail -30 "$SCRATCH_ROOT/E_emit.log"; exit 1; }

say "assertions"
Rscript --vanilla - <<'EOF'
suppressMessages({ library(dplyr); library(readr) })
source("helper_scripts/llm_norm/registry.R")
su <- Sys.getenv("SUBSTANCE_V2_DIR"); d <- Sys.getenv("DATA_DIR"); s <- Sys.getenv("SCRATCH_ROOT")
fails <- 0L
check <- function(label, ok) { cat(if (isTRUE(ok)) "  ok    " else "  FAIL  ", label, "\n"); if (!isTRUE(ok)) fails <<- fails + 1L }
reg <- registry_read(file.path(su, "registry.csv")); asg <- assignments_read(file.path(su, "assignments.csv"), "raw_substance")
live <- registry_live(reg)
fz <- readLines(file.path(s, "frozen.txt"))
r <- asg[asg$raw_substance == fz[1], ]
check("a frozen B_assign answer did not replace the string placed after export",
      nrow(r) == 1 && r$decided_by == "registry" && r$entity_id == fz[2])
planted <- c("acetaminophen", "metformin hydrochloride", "rifampin", "paracetamol 500 mg film-coated tablets")
check("no planted synonym is a live MODEL entity",
      !any(tolower(live$canonical[live$decided_by %in% "model"]) %in% planted))
mint <- read_csv(file.path(su, "C_mint_clusters.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
ms <- unique(mint$raw_substance[tolower(mint$canonical) %in% planted])
on <- asg |> filter(raw_substance %in% ms) |> mutate(e = resolve_entity(reg, entity_id)) |>
  left_join(reg |> select(e = entity_id, dec = decided_by, canon = canonical), by = "e")
check(sprintf("the %d string(s) minted under a planted synonym sit on registry entities", length(ms)),
      length(ms) > 0 && all(on$dec %in% c("registry", "human")))
cat("    landed on:", paste(sort(unique(on$canon)), collapse = ", "), "\n")
check("EU names: Paracetamol is a live canonical, Acetaminophen is not",
      "Paracetamol" %in% live$canonical && !"Acetaminophen" %in% live$canonical)
check("EU names: Rifampicin, not Rifampin", "Rifampicin" %in% live$canonical && !"Rifampin" %in% live$canonical)
au <- read_csv(file.path(su, "audit_synonyms.csv"), show_col_types = FALSE)
check("no deterministic registry synonym among model entities", !any(au$class %in% "deterministic"))
hdr <- function(p) paste(names(read_csv(p, n_max = 0, show_col_types = FALSE)), collapse = ",")
check("C_mint_clusters keeps its columns", hdr(file.path(su, "C_mint_clusters.csv")) ==
      "cache_key,block_id,model_id,prompt_version,cluster_no,canonical,salt_form,brand,substance_type,raw_substance,confidence,reason,decided_at_utc,batch_id")
check("B_assign_decisions keeps its columns", hdr(file.path(su, "B_assign_decisions.csv")) ==
      "cache_key,raw_substance,model_id,prompt_version,candidates_sha256,n_candidates,chosen_index,entity_id,confidence,channel,reason,decided_at_utc,batch_id")
check("labels written with the app's columns", file.exists(file.path(d, "trial_substance_labels.csv")) &&
      startsWith(hdr(file.path(d, "trial_substance_labels.csv")), "_id,substance_label"))
check("review queue keeps its columns", hdr(file.path(su, "E_review_queue.csv")) ==
      "raw_substance,proposed,confidence,n_trials,review_reason,reason,channel,model_id")
cat("\n"); if (fails) { cat(fails, "check(s) failed\n"); quit(status = 1L) }
cat("substance rebuild round trip OK\n")
EOF
