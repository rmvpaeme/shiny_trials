# Sponsor normalisation pipeline (v2)

Turns the raw sponsor strings the registers carry ("Novartis Pharma AG",
"Novartis Farma S.p.A.", "NOVARTIS") into one canonical sponsor per
organisation, written to `data/trial_sponsor_labels.csv`. The app reads that
file at startup; nothing is normalised at runtime.

There is no reference list of sponsors, so the pipeline builds its own: a model
names clusters of variants (**mint**), the remaining strings are matched to
those names (**assign**), and duplicates are merged (**consolidate**). The
model can run on the Anthropic API or on the UGent HPC; see
[`../llm_norm/README.md`](../llm_norm/README.md) for both backends, the 5-run
consensus, and the full-rebuild recipe.

Current state: 16,594 distinct raw strings, 50,359 trial rows, 6,954 canonical
sponsors.

---

## Passes

| Step | Script | Model | What it does |
|---|---|---|---|
| 1 | `1_export_trial_sponsors.R` | — | `trials_cache.rds` → `data/trial_sponsors_raw.csv` (`_id, raw_sponsor, is_commercial, raw_sponsor_full`). Applies the joint-sponsor splits in `S_split.csv`: a split trial gets one row per sponsor, `raw_sponsor` = the part, `raw_sponsor_full` = the original string. `is_commercial` is the register's own flag for the trial's **first** sponsor (CTIS `isCommercial`, else CTIS `commercial`, else EUCTR B.3.1/B.3.2 status; `TRUE`/`FALSE` or "Commercial"/"Non-Commercial", NA otherwise); every split row of a trial carries it. `E_emit.R` lets it win over the model's type: `TRUE` → industry, `FALSE` turns a model "industry" into academic |
| S | `S_split.R` | yes | Strings that may name several sponsors ("University of Edinburgh / NHS Lothian"): the model returns one verbatim part per organisation, 5-run vote on the HPC, no majority = kept whole → `$SPONSOR_V2_DIR/S_split.csv`. Re-run step 1 afterwards. Subsidiaries of one company and a department with its hospital stay whole |
| A | `A_block.R` | — | Groups similar strings into blocks (canopy over a token/n-gram graph) → `data/sponsor_blocks.csv` |
| B | `B_mint.R` | yes | Names each block's clusters: canonical (the **brand**: "Novartis", not "Novartis Pharma AG"), legal entity, parent, type |
| B2 | `B2_adjudicate.R` | yes (HPC) | Strings whose HPC mint name had fewer than 3 of 5 votes or a tie: the model **chooses** (thinking off, 5-run vote) among the names the runs proposed and the nearest names already in use, or 0 = keep the mint's answer → `$SPONSOR_V2_DIR/B2_adjudicate.csv`. Strings the runs named identically are one question. C_assign applies the decisions before building the registry |
| C | `C_assign.R` | yes | Matches every remaining string to one of ≤10 retrieved registry entries, or 0 = none. Also materialises the mint cache into the registry (`--materialise`), after applying `B2_adjudicate.csv`. |
| D | `D_consolidate.R` | yes | `--translate`: English name per high-impact entity (catches "UZ Gent" / "Ghent University Hospital"). Then partitions candidate duplicate groups; `--apply` writes the merges behind a mis-index guard. |
| D2 | `D_native_names.R` | — / yes | Runs after `D_consolidate --apply`, before `E_emit`. Renames an entity to its native-language name ("Aarhus Universitetshospital", not "Aarhus University Hospital") only when that name already exists for it (other mint runs, merged rows, `--names-from` labels, or the model's answer from `--ask`, kept at 4/5 runs); `registry_rename()` merges the English row into the native one. Dry run writes `D_native_names.csv`; `--apply` renames; `D_native_overrides.csv` is a person's word. The weekly HPC cycle runs it only on the entities behind the cycle's new strings (`--only-strings=`): `--apply --no-merge` after the mint, `--ask` for those still without a native name, and `--apply --no-merge` again after the import |
| E | `E_emit.R` | — | Per-trial labels, the review queue, the per-string log, and the regression gate |
| N | `N_nightly_resolve.R` | — / yes | New strings only. Default: queue them for the weekly HPC cycle. |

The model never writes a free-text label where it can choose instead: assign
and consolidate return **indices** into a numbered list, and R bounds-checks
every answer before it is stored.

## Outputs

| File | Columns / purpose |
|---|---|
| `data/trial_sponsor_labels.csv` | `_id, raw_sponsor, sponsor_clean, sponsor_parent, sponsor_type, match_status, raw_sponsor_full` — one row per (trial, sponsor), **read by `app.R`**, which joins a trial's sponsors with "; " and counts the trial once per sponsor in sponsor charts |
| `$SPONSOR_V2_DIR/S_split.csv` | joint-sponsor decisions: raw string → parts |
| `$SPONSOR_V2_DIR/B2_adjudicate.csv` | disputed mint names: raw string → chosen canonical (tied to the mint answer it was asked about) |
| `data/sponsor_normalisation_log_v2.csv` | per-string audit log for the preprocessing report |
| `$SPONSOR_V2_DIR/registry.csv` | entities: `entity_id, canonical, legal_entity, parent, entity_type, …, merged_into` |
| `$SPONSOR_V2_DIR/assignments.csv` | raw string → entity, with confidence, channel, `decided_by` (`model` / `human`) |
| `$SPONSOR_V2_DIR/E_review_queue.csv` | low-confidence and unassigned rows — **read by the curation app** |
| `$SPONSOR_V2_DIR/B_mint_clusters.csv`, `C_assign_decisions.csv`, `D_consolidate_merges.csv`, `D_translate.csv` | decision caches, keyed by content hash + prompt version + model |

`SPONSOR_V2_DIR` defaults to `config/sponsor_norm_v2`. On the server it points
outside the work tree, because the deploy runs `git reset --hard` every night.

## The display label: human curation first

```text
1. human curation   decided_by = "human" rows, and config/review_ledger/review_decisions.csv if present
2. pipeline label   data/trial_sponsor_labels.csv (sponsor_clean)
3. raw sponsor      sponsor_name
```

`config/review_ledger/review_decisions.csv` is an optional legacy input: the
retired v1 reviewer app wrote it, it is not in the repo, and the dashboard
(`read_human_sponsor_decisions()` in `R/labels.R`, path `REVIEW_LEDGER_PATH`)
and the preprocessing report still read it when it exists. The latest row per
raw string wins. Current curation decisions reach the pipeline as
`decided_by = "human"` rows through the curation app's export.

Human rows are never overwritten by a re-run, a human entity is never merged
away, and `route_for_review()` leaves decided strings out of the queue. A
`reject` clears the pipeline label rather than replacing it, so the display
falls back to the raw name. See [`curation_app/`](../../curation_app/README.md).

## Running it

A cache rebuild (`rebuild_cache.R`) runs only `1_export`, `N_nightly_resolve`,
the curation export and `E_emit` — no model call. To re-emit by hand:

```bash
Rscript helper_scripts/sponsor_norm_pipeline/1_export_trial_sponsors.R
Rscript helper_scripts/sponsor_norm_pipeline/E_emit.R --diff-only   # read before writing
Rscript helper_scripts/sponsor_norm_pipeline/E_emit.R
```

**The regression gate.** `--diff-only` compares every trial with the frozen
baseline `data/trial_sponsor_labels_baseline.csv` and writes nothing.
`accepted → unknown` must be zero; `--assert-no-regressions` exits 1 if it is
not, and the nightly then keeps yesterday's labels. A human unassignment is not
counted as a regression.

The model passes are manual. On the HPC (export → run → import, see
[llm_norm](../llm_norm/README.md#full-rebuild-on-the-hpc) for the full order):

```bash
Rscript helper_scripts/sponsor_norm_pipeline/C_assign.R --hpc-export=<tag>
Rscript helper_scripts/sponsor_norm_pipeline/C_assign.R --hpc-import=<tag>
```

On the Anthropic API, always gate with `--sync --limit=N` before any `--batch`
(it has caught five faults that would each have wasted a batch). Spend is
capped at USD 60 in code and logged in `llm_spend.csv`:

```bash
Rscript helper_scripts/sponsor_norm_pipeline/A_block.R
Rscript helper_scripts/sponsor_norm_pipeline/B_mint.R --batch
Rscript helper_scripts/sponsor_norm_pipeline/B_mint.R --batch --singletons
Rscript helper_scripts/sponsor_norm_pipeline/C_assign.R --batch
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --translate --batch
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --batch
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --apply
```

## New strings: nightly queue, weekly HPC cycle

The database changes every night, so new sponsor strings appear. Order matters:
offering a new string to the **existing** registry before minting is what stops
a new Novartis variant becoming a second Novartis.

- **Nightly** (`N_nightly_resolve.R`, via `rebuild_cache.R`): finds strings with
  no assignment. With the default `LLM_BACKEND=hpc` it writes them to
  `N_backlog.csv`, logs `queued_for_hpc` in `N_nightly_runs.csv` and exits 0.
  They show their raw name until resolved.
- **Weekly** (`helper_scripts/llm_norm/hpc_cycle.R`, driven by
  `nightly_update/hpc_cycle.sh`): `C_assign` against the registry, then
  `B_mint` on what abstained, then materialise just those strings, inside a
  snapshot with safety assertions.

With `LLM_BACKEND=claude` the nightly resolves synchronously on the API instead
(exit codes 10–14 in the script header; `SPONSOR_NIGHTLY_*` variables cap it).

Neither ever runs `A_block` (it would rewrite `sponsor_blocks.csv`, the input of
`B_mint`'s cache keys) or `D_consolidate`.

## Consolidating: the one recurring manual step

Nothing merges unattended. A wrong merge silently relabels every trial of two
organisations, and on the first live batch 1 in 8 proposed merges was wrong.
New canonicals accumulate and some are duplicates — usually a translation
("Gent" / "Ghent") or an abbreviation that no lexical channel can reach.

Measure before running: `D_consolidate.R --dry-run` (API) or an
`--hpc-export=<tag>` (it prints `N groups to ask (M cached)`). The original build
merged ~3.7% of entities, so expect 2–3 real duplicates per ~70 new canonicals.
Then:

```bash
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --hpc-import=<tag>   # or --sync
# READ D_consolidate_merges.csv before applying
Rscript helper_scripts/sponsor_norm_pipeline/D_consolidate.R --apply
```

`--apply` keeps merges at confidence ≥ 0.8. It holds back suspected
mis-indexes: a different entity type **and** dissimilar names. Look at those by
hand. Afterwards the gate reports `label changed` rows. That is expected; it
blocks only on `accepted → unknown`.

## Rules the prompts encode

- A university and its university hospital are different organisations.
- MSD / Merck Sharp & Dohme (US) and Merck KGaA (Darmstadt) are different companies.
- A department resolves to its parent institution; a person alone is `individual`.
- The canonical is the brand; legal suffixes go in `legal_entity`. Exceptions
  with their own brand (Genentech, Genzyme, MedImmune, Sandoz) keep their name
  and set `parent`.
- Accents deleted by the source register are restored in the canonical.

## Other files

`audit_splits.R` lists live registry entities that are probably one
organisation split over several entities (GSK / GlaxoSmithKline, MSD / Merck
Sharp & Dohme). It is read-only and uses no model. Signals: an acronym, a
prefix, or the same distinctive words, all within one entity type. Shared
words alone, university/hospital pairs (rule 1) and Merck & Co. / Merck KGaA
are listed apart and never form a family. It writes
`$DATA_DIR/sponsor_registry_splits.csv` with trial counts per family, as input
for a fixed canonical list in the mint prompt. Review it; do not apply it
blindly.

The v1 matcher (`normalise_sponsors.R`, `derive_sponsor_canonical.R`), its
config (`config/sponsor_norm_pipeline/`) and `tests/derivation/` were retired
to `LEGACY/` (gitignored) on 2026-12-19. They are recoverable from git history
with `git show 2ceabf6:<path>`.
