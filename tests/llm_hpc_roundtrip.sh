#!/bin/bash
# End-to-end check of the HPC backend on a COPY of the live state:
# weekly cycle (start -> assign+split -> mint -> adjudicate+native -> done) and both D_consolidate passes,
# with simulated answers instead of the HPC, then E_emit for both domains.
#
#   tests/with_scratch_v2.sh tests/llm_hpc_roundtrip.sh
#
# Checks that the output files keep their exact columns (the app and the
# curation app read them), that new strings get assigned, that human pins
# survive, and that nothing outside the scratch copies is touched (the wrapper
# hash-checks config/*_norm_v2 and data/).
set -euo pipefail
: "${SCRATCH_ROOT:?run me through tests/with_scratch_v2.sh}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
export LLM_HPC_DIR="$SCRATCH_ROOT/hpc"
N="${N_STRINGS:-6}"

say() { echo; echo "=== $*"; }
fake_stage() {   # answer every job the cycle listed for its current stage
    while read -r t; do
        [ -n "$t" ] && python3 tests/llm_hpc_fake_answers.py "$LLM_HPC_DIR/jobs/$t"
    done < "$LLM_HPC_DIR/cycles/$1.jobs"
}

say "trim the corpus to $N unresolved strings per domain (keeps the test fast)"
cp data/sponsor_blocks.csv data/substance_residue.csv "$DATA_DIR/"
for f in trial_sponsor_labels.csv trial_substance_labels.csv; do
    head -1 "$DATA_DIR/$f" > "$SCRATCH_ROOT/header_$f"
done
# Human pins before anything runs (A_resolve may ADD pins from
# manual_overrides.csv for new strings; none may change or disappear).
Rscript --vanilla -e 'a <- read.csv(file.path(Sys.getenv("SUBSTANCE_V2_DIR"), "assignments.csv"));
  h <- a[a$decided_by %in% "human", ]; writeLines(sort(paste(h$raw_substance, h$entity_id, sep = "\t")),
  file.path(Sys.getenv("SCRATCH_ROOT"), "human_pins.txt"))'
Rscript --vanilla - "$N" <<'EOF'
suppressMessages({ library(dplyr); library(readr) })
n <- as.integer(commandArgs(TRUE)[1]); d <- Sys.getenv("DATA_DIR")
sp <- Sys.getenv("SPONSOR_V2_DIR"); su <- Sys.getenv("SUBSTANCE_V2_DIR")
raw <- read_csv(file.path(d, "trial_sponsors_raw.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
a <- read_csv(file.path(sp, "assignments.csv"), show_col_types = FALSE)
new <- head(setdiff(unique(na.omit(raw$raw_sponsor)), a$raw_sponsor), n)
# plus one joint string ('A / B') so the split stage has work
spl <- file.path(sp, "S_split.csv")
asked <- if (file.exists(spl)) read_csv(spl, show_col_types = FALSE)$raw_sponsor else character()
joint <- setdiff(grep("^[^/]{4,} / [^/]{4,}$", unique(na.omit(raw$raw_sponsor)), value = TRUE),
                 c(a$raw_sponsor, asked))
stopifnot(length(joint) > 0L)
new <- unique(c(new, joint[[1]]))
writeLines(joint[[1]], file.path(Sys.getenv("SCRATCH_ROOT"), "joint_sponsor.txt"))
write_csv(raw |> filter(raw_sponsor %in% c(a$raw_sponsor, new)), file.path(d, "trial_sponsors_raw.csv"))
rs <- read_csv(file.path(d, "trial_substances_raw.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
sa <- read_csv(file.path(su, "assignments.csv"), show_col_types = FALSE)
res <- read_csv(file.path(d, "substance_residue.csv"), show_col_types = FALSE)
seen <- c(sa$raw_substance,
          read_csv(file.path(d, "substance_rejected.csv"), show_col_types = FALSE)$raw_substance)
for (f in c("B_not_substance.csv", "C_not_substance.csv"))
  if (file.exists(file.path(su, f))) seen <- c(seen, read_csv(file.path(su, f), show_col_types = FALSE)$raw_substance)
newsub <- head(setdiff(res$raw_substance, seen), n)
write_csv(rs |> filter(raw_substance %in% c(seen, newsub)), file.path(d, "trial_substances_raw.csv"))
write_csv(res |> filter(raw_substance %in% newsub), file.path(d, "substance_residue.csv"))
# B_abstained.csv is derived state; start the cycle from these strings only.
write_csv(tibble(raw_substance = character(), n_trials = integer()), file.path(su, "B_abstained.csv"))
writeLines(new, file.path(Sys.getenv("SCRATCH_ROOT"), "new_sponsors.txt"))
writeLines(newsub, file.path(Sys.getenv("SCRATCH_ROOT"), "new_substances.txt"))
cat(length(new), "sponsor and", length(newsub), "substance strings to resolve\n")
EOF

stage_is() { grep -q "\"stage\": \"$1\"" "$LLM_HPC_DIR/cycles/t1.json" || { echo "expected stage $1"; cat "$LLM_HPC_DIR/cycles/t1.json"; exit 1; }; }
has_job() { grep -qx "t1-$1" "$LLM_HPC_DIR/cycles/t1.jobs" || { echo "stage lists no t1-$1 job"; exit 1; }; }
say "cycle: start (exports stage assign: split + assign in one submission)"
Rscript helper_scripts/llm_norm/hpc_cycle.R --start=t1
stage_is assign; has_job sp-split; has_job sp-assign
fake_stage t1
say "cycle: advance (imports split + assign, exports mint)"
Rscript helper_scripts/llm_norm/hpc_cycle.R --advance=t1
stage_is mint
fake_stage t1
say "cycle: advance (imports mint, materialises the undisputed, exports adjudication + native names)"
Rscript helper_scripts/llm_norm/hpc_cycle.R --advance=t1
stage_is adjudicate; has_job sp-adj; has_job sp-native
fake_stage t1
say "cycle: advance (imports adjudication + native names, materialises the disputed, renames)"
Rscript helper_scripts/llm_norm/hpc_cycle.R --advance=t1
stage_is done
Rscript --vanilla -e 'sp <- Sys.getenv("SPONSOR_V2_DIR"); root <- Sys.getenv("SCRATCH_ROOT")
  joint <- readLines(file.path(root, "joint_sponsor.txt"))
  a <- read.csv(file.path(sp, "assignments.csv"))
  if (joint %in% a$raw_sponsor) stop("the joint string kept its whole-string assignment: ", joint)
  ab <- read.csv(file.path(sp, "hpc_t1_abstained.csv"))
  if (joint %in% ab$raw_sponsor) stop("the joint string was minted whole: ", joint)
  adj <- read.csv(file.path(sp, "B2_adjudicate.csv"))
  n_adj <- sum(adj$batch_id == "hpc:t1-sp-adj")
  if (!n_adj) stop("no adjudication from this cycle")
  dis <- readLines(file.path(sp, "hpc_t1_disputed.txt"))
  if (!all(dis %in% a$raw_sponsor)) stop("a disputed string was not materialised after adjudication")
  cat("split: whole string dropped (", joint, "); adjudicated:", n_adj, "string(s), all materialised\n")'
[ -s "$LLM_HPC_DIR/cycles/t1.jobs" ] && { echo "done stage lists jobs"; exit 1; }
Rscript --vanilla -e 'r <- read.csv(file.path(Sys.getenv("SPONSOR_V2_DIR"), "registry.csv"))
  live <- r[is.na(r$merged_into) | r$merged_into == "", ]
  n <- sum(grepl("^Fake Universiteit of ", live$canonical))
  left <- sum(grepl("^Fake University of ", live$canonical))
  cat("native stage:", n, "renamed,", left, "still English\n")
  if (!n) { print(read.csv(file.path(Sys.getenv("SPONSOR_V2_DIR"), "D_native_model.csv")))
            print(read.csv(file.path(Sys.getenv("SPONSOR_V2_DIR"), "D_native_names.csv")))
            stop("the native stage renamed nothing") }'

say "D_consolidate round trips (3 groups each)"
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --hpc-export=d-sp --limit=3
python3 tests/llm_hpc_fake_answers.py "$LLM_HPC_DIR/jobs/d-sp"
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --hpc-import=d-sp
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --translate --hpc-export=tr-sp --limit=3
python3 tests/llm_hpc_fake_answers.py "$LLM_HPC_DIR/jobs/tr-sp"
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --translate --hpc-import=tr-sp
Rscript helper_scripts/substance_norm_pipeline_v2/D_consolidate.R --hpc-export=d-su --limit=3
python3 tests/llm_hpc_fake_answers.py "$LLM_HPC_DIR/jobs/d-su"
Rscript helper_scripts/substance_norm_pipeline_v2/D_consolidate.R --hpc-import=d-su

say "re-import is idempotent (nothing re-written twice)"
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --hpc-import=d-sp

say "emit labels"
Rscript helper_scripts/sponsor_norm_pipeline/E_emit.R
Rscript helper_scripts/substance_norm_pipeline_v2/E_emit.R

say "assertions"
Rscript --vanilla - <<'EOF'
suppressMessages({ library(dplyr); library(readr) })
sp <- Sys.getenv("SPONSOR_V2_DIR"); su <- Sys.getenv("SUBSTANCE_V2_DIR"); d <- Sys.getenv("DATA_DIR")
s <- Sys.getenv("SCRATCH_ROOT"); qwen <- "qwen3.8-flash-next-iq4nl-x5"
fails <- 0L
check <- function(label, ok) { cat(if (isTRUE(ok)) "  ok    " else "  FAIL  ", label, "\n"); if (!isTRUE(ok)) fails <<- fails + 1L }
hdr <- function(p) names(read_csv(p, n_max = 0, show_col_types = FALSE))
rd  <- function(p) read_csv(p, show_col_types = FALSE, col_types = cols(.default = "c"))

cols <- list(
  "sponsor C_assign_decisions" = c(file.path(sp, "C_assign_decisions.csv"),
    "cache_key,raw_sponsor,model_id,prompt_version,candidates_sha256,n_candidates,chosen_index,entity_id,confidence,channel,reason,decided_at_utc,batch_id"),
  "sponsor B_mint_clusters" = c(file.path(sp, "B_mint_clusters.csv"),
    "cache_key,block_id,model_id,prompt_version,cluster_no,canonical,legal_entity,parent,entity_type,raw_sponsor,confidence,reason,decided_at_utc,batch_id"),
  "sponsor D_consolidate_merges" = c(file.path(sp, "D_consolidate_merges.csv"),
    "cache_key,component,model_id,prompt_version,same_organisation,winner_id,loser_id,winner_canonical,loser_canonical,confidence,reason,decided_at_utc,batch_id"),
  "sponsor D_translate" = c(file.path(sp, "D_translate.csv"),
    "cache_key,entity_id,canonical,model_id,prompt_version,english_name,confidence,decided_at_utc,batch_id"),
  "substance B_assign_decisions" = c(file.path(su, "B_assign_decisions.csv"),
    "cache_key,raw_substance,model_id,prompt_version,candidates_sha256,n_candidates,chosen_index,entity_id,confidence,channel,reason,decided_at_utc,batch_id"),
  "substance C_mint_clusters" = c(file.path(su, "C_mint_clusters.csv"),
    "cache_key,block_id,model_id,prompt_version,cluster_no,canonical,salt_form,brand,substance_type,raw_substance,confidence,reason,decided_at_utc,batch_id"),
  "substance D_consolidate_merges" = c(file.path(su, "D_consolidate_merges.csv"),
    "cache_key,group_key,loser_id,winner_id,confidence,model_id,prompt_version,reason,decided_at_utc,batch_id")
)
for (nm in names(cols)) {
  p <- cols[[nm]][1]
  check(paste(nm, "keeps its exact columns"), identical(paste(hdr(p), collapse = ","), cols[[nm]][2]))
  check(paste(nm, "holds Qwen rows"), any(rd(p)$model_id == qwen, na.rm = TRUE))
}
for (f in c("trial_sponsor_labels.csv", "trial_substance_labels.csv")) {
  old <- readLines(file.path(s, paste0("header_", f)))
  # raw_sponsor_full (joint-sponsor splits, 2026-12-02) is the one allowed
  # addition, at the end; the app reads columns by name.
  new <- sub(",raw_sponsor_full$", "", readLines(file.path(d, f), n = 1L))
  check(paste(f, "header unchanged"), identical(new, sub(",raw_sponsor_full$", "", old)))
}

# The joint string is split, so it is not assigned whole; its unseen parts are
# new strings for the next cycle (the nightly's 1_export applies the split).
joint <- readLines(file.path(s, "joint_sponsor.txt"))
new_sp <- setdiff(readLines(file.path(s, "new_sponsors.txt")), joint)
a <- rd(file.path(sp, "assignments.csv"))
check(sprintf("all %d new (unsplit) sponsor strings are assigned", length(new_sp)),
      all(new_sp %in% a$raw_sponsor[!is.na(a$entity_id)]))
check("the split string is not assigned whole", !joint %in% a$raw_sponsor)
q <- a |> filter(raw_sponsor %in% new_sp)
adj <- grepl("^\\[adjudicated\\]", q$reason)
check("minted confidence reflects 4/5 agreement (<= 0.8 x model confidence)",
      all(as.numeric(q$confidence[!adj]) <= 0.9 * 4 / 5 + 1e-9))
check("an adjudicated string's confidence is the agreement only (3 of 4 answered = 0.75)",
      any(adj) && all(abs(as.numeric(q$confidence[adj]) - 0.75) < 1e-9))
new_su <- readLines(file.path(s, "new_substances.txt"))
sa <- rd(file.path(su, "assignments.csv"))
check(sprintf("all %d new substance strings are assigned", length(new_su)),
      all(new_su %in% sa$raw_substance[!is.na(sa$entity_id)]))
h <- sa[sa$decided_by %in% "human", ]
now <- paste(h$raw_substance, h$entity_id, sep = "\t")
pins <- readLines(file.path(s, "human_pins.txt"))
check(sprintf("all %d substance human pins survive unchanged", length(pins)), all(pins %in% now))
check("snapshot dirs were left for inspection", dir.exists(file.path(sp, ".snapshot_hpc")))

# Thinking per pass: everything off (own max_tokens) except S_split.
jobs <- lapply(Sys.glob(file.path(Sys.getenv("LLM_HPC_DIR"), "jobs", "*", "job.json")),
               jsonlite::fromJSON)
by_pass <- function(p) Filter(function(j) identical(j$pass, p), jobs)
for (p in c("sponsor_B_mint", "substance_C_mint")) {
  j <- by_pass(p)
  check(sprintf("%s job(s) have thinking off, top_p 0.8, max_tokens 8192", p),
        length(j) > 0 && all(vapply(j, function(x)
          identical(x$sampling$thinking, "off") && identical(x$sampling$top_p, 0.8) &&
          identical(as.integer(x$max_tokens), 8192L), logical(1))))
}
for (p in c("sponsor_C_assign", "substance_B_assign", "sponsor_D_consolidate",
            "sponsor_D_translate", "substance_D_consolidate")) {
  j <- by_pass(p)
  check(sprintf("%s job(s) have thinking off and their own max_tokens", p),
        length(j) > 0 && all(vapply(j, function(x)
          identical(x$sampling$thinking, "off") && x$max_tokens < 16384, logical(1))))
}
cat("\n"); if (fails) { cat(fails, "check(s) failed\n"); quit(status = 1L) }
cat("round trip OK\n")
EOF
