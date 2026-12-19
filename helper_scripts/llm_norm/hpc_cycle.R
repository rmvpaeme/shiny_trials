#!/usr/bin/env Rscript
# Weekly HPC normalisation cycle for NEW sponsor and substance strings.
#
# The nightly no longer calls a model: with LLM_BACKEND=hpc (its default) it
# runs the deterministic steps and leaves new strings in N_backlog.csv. This
# script resolves them on the UGent HPC (Qwen, LLM_HPC_RUNS runs + consensus) in
# the same order the nightly used:
#
#   stage "assign"   new sponsor strings that may name several sponsors are
#                    split (S_split), and in the same submission every new string
#                    is offered to the EXISTING registry first (sponsor
#                    C_assign, substance B_assign), pick-from-list
#   stage "mint"     only what abstained is given a canonical of its own
#                    (sponsor B_mint singletons, substance C_mint)
#   stage "adjudicate"  in one submission: the sponsor mint's disputed names are
#                    settled (B2_adjudicate), and the new entities still named in
#                    English are asked for their native name (D_native_names)
#   stage "done"     E_emit runs in the nightly as usual
#
# Each stage with work is one HPC submission (all its jobs in one qsub), so a
# cycle takes at most three round trips; a stage with nothing to ask is passed
# the same night. Every sponsor pass works on this cycle's strings only (the
# native step also on last cycle's: see native_scope()). It is driven by
# nightly_update/hpc_cycle.sh on the server HOST, which owns everything that
# touches the network (rsync, ssh, qsub). This script runs in the container and
# never needs credentials: it only reads and writes files under LLM_HPC_DIR and
# the *_V2_DIR state.
#
# Like the nightly it never runs D_consolidate. A wrong merge is the most
# expensive error the pipeline can make; merges stay a reviewed, manual step.
# For the same reason D_native_names runs with --no-merge: a native name that is
# already live on another entity is listed in the log, not merged.
#
# Usage (inside the container)
#   Rscript .../hpc_cycle.R --start=<cycle>     exports stage "assign"
#   Rscript .../hpc_cycle.R --advance=<cycle>   imports the current stage, exports the next
#   Rscript .../hpc_cycle.R --status=<cycle>
#
# After --start and --advance, $LLM_HPC_DIR/cycles/<cycle>.jobs lists the job
# tags to run on the HPC (one per line; empty = nothing to run, advance again).
#
# Exit codes: 0 ok, 2 usage, 3 import incomplete (re-fetch and retry),
#             4 safety assertion failed (state restored from the snapshot).

suppressPackageStartupMessages({
  library(dplyr); library(readr); library(tibble); library(jsonlite)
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
source(pp("helper_scripts", "llm_norm", "hpc.R"))
source(pp("helper_scripts", "llm_norm", "consensus.R"))
source(pp("helper_scripts", "sponsor_norm_pipeline", "split_apply.R"))
source(pp("helper_scripts", "sponsor_norm_pipeline", "adjudicate_apply.R"))

args <- commandArgs(trailingOnly = TRUE)
arg_value <- function(flag) {
  hit <- args[startsWith(args, paste0(flag, "="))]
  if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else NA_character_
}
start   <- arg_value("--start")
advance <- arg_value("--advance")
status  <- arg_value("--status")
cycle   <- c(start, advance, status)[!is.na(c(start, advance, status))]
if (length(cycle) != 1L) {
  message("Usage: hpc_cycle.R --start=<cycle> | --advance=<cycle> | --status=<cycle>")
  quit(save = "no", status = 2L)
}
invisible(llm_hpc_job_dir(cycle))   # validates the name

SP_V2    <- Sys.getenv("SPONSOR_V2_DIR",   unset = pp("config", "sponsor_norm_v2"))
SU_V2    <- Sys.getenv("SUBSTANCE_V2_DIR", unset = pp("config", "substance_norm_v2"))
DATA_DIR <- Sys.getenv("DATA_DIR",         unset = pp("data"))
CYC_DIR  <- file.path(llm_hpc_dir(), "cycles")
STATE    <- file.path(CYC_DIR, paste0(cycle, ".json"))
JOBS     <- file.path(CYC_DIR, paste0(cycle, ".jobs"))
SP_BLOCKS  <- file.path(SP_V2, sprintf("hpc_%s_blocks.csv", cycle))
SP_ABSTAIN <- file.path(SP_V2, sprintf("hpc_%s_abstained.csv", cycle))
SP_SPLIT   <- file.path(SP_V2, sprintf("hpc_%s_split.csv", cycle))
dir.create(CYC_DIR, recursive = TRUE, showWarnings = FALSE)

RSCRIPT <- file.path(R.home("bin"), "Rscript")
if (!file.exists(RSCRIPT)) RSCRIPT <- "Rscript"
sp_script <- function(f) pp("helper_scripts", "sponsor_norm_pipeline", f)
su_script <- function(f) pp("helper_scripts", "substance_norm_pipeline_v2", f)

run <- function(script, ...) {
  a <- c(...)
  message(sprintf("\n--> %s %s", basename(script), paste(a, collapse = " ")))
  st <- system2(RSCRIPT, c(script, a), env = "LLM_BACKEND=hpc")
  if (!identical(st, 0L)) stop(sprintf("%s exited %s", basename(script), st), call. = FALSE)
  invisible(st)
}

state_read <- function() {
  if (!file.exists(STATE)) return(NULL)
  jsonlite::fromJSON(STATE, simplifyVector = TRUE)
}
state_write <- function(stage, jobs) {
  prev <- state_read()
  s <- list(cycle = cycle, stage = stage, jobs = as.list(jobs),
            started_utc = prev$started_utc %||% utc_now(), updated_utc = utc_now(),
            model_id = LLM_HPC_MODEL_ID, runs = LLM_HPC_RUNS)
  writeLines(jsonlite::toJSON(s, auto_unbox = TRUE, pretty = TRUE), STATE)
  writeLines(as.character(jobs), JOBS)
  message(sprintf("\ncycle %s: stage %s, %d HPC job(s) to run%s", cycle, stage, length(jobs),
                  if (length(jobs)) paste0(": ", paste(jobs, collapse = ", ")) else ""))
}
# A tag "exists" only if the pass actually exported something; a pass with no
# work exits 0 without creating the folder.
exported <- function(tags) {
  tags[file.exists(file.path(llm_hpc_dir(), "jobs", tags, "requests.jsonl"))]
}

# ── Snapshot + assertions (the sponsor nightly's guarantees, for both domains) ─

STATE_FILES <- c("registry.csv", "assignments.csv", "B_mint_clusters.csv",
                 "C_assign_decisions.csv", "B_assign_decisions.csv", "C_mint_clusters.csv",
                 "B_abstained.csv", "B_not_substance.csv", "C_not_substance.csv")
snap_dir <- function(v2) file.path(v2, ".snapshot_hpc")
snapshot_take <- function(v2) {
  d <- snap_dir(v2); dir.create(d, showWarnings = FALSE)
  for (f in STATE_FILES) if (file.exists(file.path(v2, f)))
    file.copy(file.path(v2, f), file.path(d, f), overwrite = TRUE)
}
snapshot_restore <- function(v2) {
  for (f in STATE_FILES) if (file.exists(file.path(snap_dir(v2), f)))
    file.copy(file.path(snap_dir(v2), f), file.path(v2, f), overwrite = TRUE)
  message("state restored from snapshot in ", v2)
}
assert_safe <- function(v2, raw_col, reg0, asg0) {
  reg1 <- registry_read(file.path(v2, "registry.csv"))
  asg1 <- assignments_read(file.path(v2, "assignments.csv"), raw_col)
  bad <- character()
  if (nrow(reg1) < nrow(reg0)) bad <- c(bad, "registry shrank")
  pins <- function(a) {
    h <- a[a$decided_by %in% "human", , drop = FALSE]
    sort(paste(h[[raw_col]], h$entity_id, sep = "\t"))
  }
  if (!identical(pins(asg0), pins(asg1))) bad <- c(bad, "human pins changed")
  # A string that already had an entity must keep it (a merge may re-point it to
  # the survivor, so compare terminal entities).
  old <- asg0 |> filter(!is.na(entity_id)) |>
    transmute(r = .data[[raw_col]], e0 = resolve_entity(reg1, entity_id))
  new <- asg1 |> transmute(r = .data[[raw_col]], e1 = resolve_entity(reg1, entity_id))
  moved <- old |> inner_join(new, by = "r") |> filter(is.na(e1) | e0 != e1)
  if (nrow(moved)) bad <- c(bad, sprintf("%d existing assignment(s) re-pointed", nrow(moved)))
  # Deterministic (ChEMBL/EPAR) rows are never replaced by a model answer.
  det <- function(a) sort(a[[raw_col]][a$decided_by %in% "registry"])
  lost <- setdiff(det(asg0), det(asg1))
  if (length(lost)) bad <- c(bad, sprintf("%d registry (deterministic) assignment(s) lost", length(lost)))
  bad
}
guarded <- function(v2, raw_col, expr) {
  reg0 <- registry_read(file.path(v2, "registry.csv"))
  asg0 <- assignments_read(file.path(v2, "assignments.csv"), raw_col)
  snapshot_take(v2)
  ok <- tryCatch({ force(expr); TRUE }, error = function(e) {
    message("*** ", conditionMessage(e), " ***"); FALSE })
  bad <- if (ok) assert_safe(v2, raw_col, reg0, asg0) else "a pass failed"
  if (length(bad)) {
    snapshot_restore(v2)
    message("*** SAFETY ASSERTION FAILED (", paste(bad, collapse = "; "), ") ***")
    quit(save = "no", status = 4L)
  }
  n_new <- nrow(registry_read(file.path(v2, "registry.csv"))) - nrow(reg0)
  n_asg <- nrow(assignments_read(file.path(v2, "assignments.csv"), raw_col)) - nrow(asg0)
  message(sprintf("  %s: +%d entities, +%d assignments", basename(v2), n_new, n_asg))
}

# All runs of every job must be in before anything is imported: a partial import
# would mint from a half-answered stage.
assert_complete <- function(tags) {
  for (t in tags) {
    items <- readRDS(file.path(llm_hpc_job_dir(t), "items.rds"))$items
    res <- llm_hpc_read_runs(t)
    have <- res |> count(custom_id) |> filter(n >= LLM_HPC_RUNS)
    miss <- sum(!items$key %in% have$custom_id)
    if (miss) {
      message(sprintf("*** job %s: %d of %d request(s) do not have all %d runs yet ***",
                      t, miss, nrow(items), LLM_HPC_RUNS))
      quit(save = "no", status = 3L)
    }
  }
}

# ── Status ────────────────────────────────────────────────────────────────────

if (!is.na(status)) {
  s <- state_read()
  if (is.null(s)) cat("no cycle", cycle, "\n") else str(s)
  quit(save = "no", status = 0L)
}

# Sponsor strings in trial_sponsors_raw.csv with no assignment yet, with their
# trial counts.
new_sponsor_strings <- function() {
  raw <- read_csv(file.path(DATA_DIR, "trial_sponsors_raw.csv"),
                  show_col_types = FALSE, progress = FALSE)
  asg <- assignments_read(file.path(SP_V2, "assignments.csv"))
  raw |>
    filter(!is.na(raw_sponsor), nzchar(trimws(raw_sponsor))) |>
    count(raw_sponsor, name = "n_trials") |>
    filter(!raw_sponsor %in% asg$raw_sponsor) |>
    arrange(desc(n_trials))
}

# Strings whose sponsor entity may still need a native name: this cycle's and
# the previous cycle's (its disputed names were settled after its native ask).
native_scope <- function() {
  files <- list.files(SP_V2, pattern = "^hpc_.*_blocks\\.csv$", full.names = TRUE)
  prev <- setdiff(files, SP_BLOCKS)
  prev <- if (length(prev)) prev[which.max(file.mtime(prev))] else character()
  out <- file.path(SP_V2, sprintf("hpc_%s_native_scope.csv", cycle))
  strings <- unlist(lapply(c(SP_BLOCKS[file.exists(SP_BLOCKS)], prev), function(f)
    read_csv(f, show_col_types = FALSE, progress = FALSE, col_types = cols(.default = "c"))$raw_sponsor))
  write_csv(tibble(raw_sponsor = unique(strings)), out, na = "", eol = "\n")
  out
}

# Materialise THIS cycle's minted strings (a subset), as the nightly does: a
# full re-materialisation would rewrite decided_at_utc on every assignment row.
# Settled disputes replace the mint's plurality name first.
materialise_mint <- function(strings) {
  if (!length(strings)) return(invisible(0L))
  mint <- llm_cache_read(file.path(SP_V2, "B_mint_clusters.csv"))
  fresh <- if (is.null(mint)) NULL else mint |>
    filter(raw_sponsor %in% strings, !is.na(canonical), model_id == LLM_HPC_MODEL_ID)
  if (is.null(fresh) || !nrow(fresh)) return(invisible(0L))
  fresh <- sponsor_adjudicate_apply(fresh, sponsor_adjudicate_read(sponsor_adjudicate_path(SP_V2)))
  reg <- registry_read(file.path(SP_V2, "registry.csv"))
  fresh <- sponsor_rejoin_canonicals(fresh, reg)
  built <- registry_from_clusters(fresh, reg, assignments_read(file.path(SP_V2, "assignments.csv")))
  registry_write(built$registry, file.path(SP_V2, "registry.csv"))
  assignments_write(built$assignments, file.path(SP_V2, "assignments.csv"))
  invisible(nrow(fresh))
}

# ── Start: export stage "assign" (with the split) ─────────────────────────────
# S_split and C_assign go in ONE submission: every new string is offered to the
# registry whole, joint candidates included. On import a string that was split
# loses its whole-string assignment; its parts that are already known are
# assigned already, and a part never seen before becomes an ordinary new string
# once the nightly's 1_export applies the split, so next week's cycle takes it.

if (!is.na(start)) {
  if (!is.null(state_read())) {
    message("cycle ", cycle, " already exists — use --advance=", cycle)
    quit(save = "no", status = 2L)
  }
  todo <- new_sponsor_strings()
  message(sprintf("sponsor: %d new string(s)", nrow(todo)))
  # Split: only strings with a separator, and never one S_split already answered.
  done <- if (file.exists(sponsor_split_path(SP_V2)))
    read_csv(sponsor_split_path(SP_V2), show_col_types = FALSE, progress = FALSE,
             col_types = cols(.default = "c"))$raw_sponsor else character()
  cand <- todo |> filter(sponsor_split_candidate(raw_sponsor), !raw_sponsor %in% done)
  message(sprintf("sponsor: %d of them may name several sponsors", nrow(cand)))
  write_csv(cand |> select(raw_sponsor), SP_SPLIT, na = "", eol = "\n")
  if (nrow(cand)) {
    run(sp_script("S_split.R"), paste0("--only=", SP_SPLIT), paste0("--hpc-export=", cycle, "-sp-split"))
  }
  # Assign: every new string as one singleton block each, exactly the nightly's
  # work list (it never touches sponsor_blocks.csv).
  todo |>
    mutate(block_id = sprintf("hb_%05d", row_number()), block_size = 1L) |>
    select(raw_sponsor, block_id, n_trials, block_size) |>
    write_csv(SP_BLOCKS, na = "", eol = "\n")
  if (nrow(todo)) {
    run(sp_script("C_assign.R"), paste0("--blocks=", SP_BLOCKS),
        paste0("--hpc-export=", cycle, "-sp-assign"))
  }

  # Substances: the free deterministic pass first, then whatever it left.
  run(su_script("A_resolve.R"), "--incremental")
  run(su_script("B_assign.R"), paste0("--hpc-export=", cycle, "-su-assign"))

  state_write("assign", exported(paste0(cycle, c("-sp-split", "-sp-assign", "-su-assign"))))
  quit(save = "no", status = 0L)
}

# ── Advance ───────────────────────────────────────────────────────────────────

s <- state_read()
if (is.null(s)) {
  message("no cycle ", cycle, " — start it with --start=", cycle)
  quit(save = "no", status = 2L)
}
jobs <- unlist(s$jobs)

if (identical(s$stage, "assign")) {
  assert_complete(jobs)
  if (paste0(cycle, "-sp-split") %in% jobs) {
    run(sp_script("S_split.R"), paste0("--hpc-import=", cycle, "-sp-split"))
  }
  sp <- sponsor_split_read(sponsor_split_path(SP_V2))
  split_now <- if (is.null(sp)) character() else sp$raw_sponsor
  guarded(SP_V2, "raw_sponsor", {
    if (paste0(cycle, "-sp-assign") %in% jobs) {
      run(sp_script("C_assign.R"), paste0("--hpc-import=", cycle, "-sp-assign"))
    }
    # A string split this cycle is not one organisation: drop the whole-string
    # assignment C_assign just made (it was not there before this stage, so the
    # safety check does not see it as an existing assignment).
    asg <- assignments_read(file.path(SP_V2, "assignments.csv"))
    drop <- asg$raw_sponsor %in% split_now & !asg$decided_by %in% "human"
    if (any(drop)) {
      message(sprintf("split strings: %d whole-string assignment(s) dropped", sum(drop)))
      assignments_write(asg[!drop, , drop = FALSE], file.path(SP_V2, "assignments.csv"))
    }
  })
  if (paste0(cycle, "-su-assign") %in% jobs) {
    guarded(SU_V2, "raw_substance",
            run(su_script("B_assign.R"), paste0("--hpc-import=", cycle, "-su-assign")))
  }
  run(su_script("B_assign.R"), "--rebuild-lists")

  # What abstained is computed from the registry, not read from C_abstained.csv:
  # C_assign does not rewrite that file when it has nothing to ask, so it can be
  # stale exactly when every new string lacked candidates. Split strings are not
  # minted whole.
  blocks <- if (file.exists(SP_BLOCKS)) read_csv(SP_BLOCKS, show_col_types = FALSE, progress = FALSE) else NULL
  if (!is.null(blocks) && nrow(blocks)) {
    asg <- assignments_read(file.path(SP_V2, "assignments.csv"))
    ab <- blocks |> filter(!raw_sponsor %in% asg$raw_sponsor, !raw_sponsor %in% split_now) |>
      select(raw_sponsor)
    write_csv(ab, SP_ABSTAIN, na = "", eol = "\n")
    if (nrow(ab)) {
      run(sp_script("B_mint.R"), "--singletons", paste0("--blocks=", SP_BLOCKS),
          paste0("--only=", SP_ABSTAIN), paste0("--hpc-export=", cycle, "-sp-mint"))
    }
  }
  # Substance abstentions: multi-member blocks so variants are named together,
  # then the singletons.
  su_ab <- file.path(SU_V2, "B_abstained.csv")
  if (file.exists(su_ab) &&
      nrow(read_csv(su_ab, show_col_types = FALSE, progress = FALSE))) {
    # Vaccine strings get their own prompt and one family per block (C_mint --vaccines).
    run(su_script("C_mint.R"), "--no-vaccines", paste0("--hpc-export=", cycle, "-su-mint"))
    run(su_script("C_mint.R"), "--no-vaccines", "--singletons", paste0("--hpc-export=", cycle, "-su-mint1"))
    run(su_script("C_mint.R"), "--vaccines", paste0("--hpc-export=", cycle, "-su-mintvax"))
    run(su_script("C_mint.R"), "--vaccines", "--singletons", paste0("--hpc-export=", cycle, "-su-mintvax1"))
  }

  state_write("mint", exported(paste0(cycle, c("-sp-mint", "-su-mint", "-su-mint1", "-su-mintvax", "-su-mintvax1"))))
  quit(save = "no", status = 0L)
}

# ── Mint imported: adjudication and native names go in ONE submission ─────────
# The undisputed new entities are materialised now and asked for their native
# name; the disputed strings are asked to B2 in the same submission and
# materialised after it. Their entities get native names from existing names
# at once, and the model's answer in next week's ask (native_scope()).

if (identical(s$stage, "mint")) {
  assert_complete(jobs)
  disputed <- character()
  if (paste0(cycle, "-sp-mint") %in% jobs) {
    guarded(SP_V2, "raw_sponsor", run(sp_script("B_mint.R"), paste0("--hpc-import=", cycle, "-sp-mint")))
    ab <- read_csv(SP_ABSTAIN, show_col_types = FALSE, progress = FALSE)$raw_sponsor
    votes_path <- file.path(SP_V2, "B_mint_votes.csv")
    if (file.exists(votes_path)) {
      d <- sponsor_disputed(read_csv(file.path(SP_V2, "B_mint_clusters.csv"), show_col_types = FALSE,
                                     progress = FALSE, col_types = cols(.default = "c")),
                            read_csv(votes_path, show_col_types = FALSE, progress = FALSE,
                                     col_types = cols(.default = "c")))
      disputed <- intersect(d$raw_sponsor, ab)
    }
    message(sprintf("sponsor mint: %d string(s), %d disputed", length(ab), length(disputed)))
    guarded(SP_V2, "raw_sponsor", materialise_mint(setdiff(ab, disputed)))
    if (length(disputed)) {
      run(sp_script("B2_adjudicate.R"), paste0("--only=", SP_ABSTAIN), paste0("--blocks=", SP_BLOCKS),
          paste0("--hpc-export=", cycle, "-sp-adj"))
    }
  }
  su_mint <- intersect(paste0(cycle, c("-su-mint", "-su-mint1", "-su-mintvax", "-su-mintvax1")), jobs)
  if (length(su_mint)) {
    guarded(SU_V2, "raw_substance", {
      for (t in su_mint) run(su_script("C_mint.R"), paste0("--hpc-import=", t))
      run(su_script("C_mint.R"), "--materialise")
    })
  }
  # New mints come in English ('University of X'). Rename from names that
  # already exist for the entity, then ask the model about the rest. Only the
  # entities behind this and last cycle's strings: existing, reviewed entities
  # are never renamed or asked about unattended.
  if (file.exists(SP_BLOCKS)) {
    only <- paste0("--only-strings=", native_scope())
    guarded(SP_V2, "raw_sponsor", run(sp_script("D_native_names.R"), "--apply", "--no-merge", only))
    run(sp_script("D_native_names.R"), "--ask", only, paste0("--hpc-export=", cycle, "-sp-native"))
  }
  writeLines(disputed, file.path(SP_V2, sprintf("hpc_%s_disputed.txt", cycle)))
  state_write("adjudicate", exported(paste0(cycle, c("-sp-adj", "-sp-native"))))
  quit(save = "no", status = 0L)
}

if (identical(s$stage, "adjudicate")) {
  assert_complete(jobs)
  dis_path <- file.path(SP_V2, sprintf("hpc_%s_disputed.txt", cycle))
  disputed <- if (file.exists(dis_path)) readLines(dis_path) else character()
  guarded(SP_V2, "raw_sponsor", {
    if (paste0(cycle, "-sp-adj") %in% jobs) {
      run(sp_script("B2_adjudicate.R"), paste0("--hpc-import=", cycle, "-sp-adj"))
    }
    materialise_mint(disputed)
    if (paste0(cycle, "-sp-native") %in% jobs) {
      run(sp_script("D_native_names.R"), "--ask", paste0("--hpc-import=", cycle, "-sp-native"))
    }
    if (file.exists(SP_BLOCKS)) {
      run(sp_script("D_native_names.R"), "--apply", "--no-merge",
          paste0("--only-strings=", file.path(SP_V2, sprintf("hpc_%s_native_scope.csv", cycle))))
    }
  })
  state_write("done", character())
  message("cycle ", cycle, " done. The nightly's E_emit turns these into labels.")
  quit(save = "no", status = 0L)
}

message("cycle ", cycle, " is already done.")
quit(save = "no", status = 0L)
