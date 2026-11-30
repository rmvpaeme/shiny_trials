# Substance normalisation pipeline (v2)

Turns raw product and substance strings ("KEYTRUDA 25 mg/ml", "metotrexato
sódico", "BNT-162b2") into one canonical substance per molecule, written to
`data/trial_substance_labels.csv`. The canonical is the **INN base**:
`Methotrexate` covers `methotrexate sodium`, `Metoject` and `Methotrexat 10mg
Tabletten`; salt and brand go in their own registry columns. Where ChEMBL uses
a USAN that differs from the INN, the INN wins (this is an EU corpus):
`Paracetamol`, not `Acetaminophen`.

Unlike sponsors, substances have a reference vocabulary, so the order is
inverted: **resolve against ChEMBL and the EMA medicines report first**, and ask
a model only about what those cannot place. About 69% of trial-substance pairs
resolve with no model at all. The model passes can run on the Anthropic API or
on the UGent HPC; see [`../llm_norm/README.md`](../llm_norm/README.md).

---

## Passes

| Step | Script | Model | What it does |
|---|---|---|---|
| 1 | `1_export_trial_substances.R` | — | `DIMP_inn_name` (else product name), split on ` / ` → `data/trial_substances_raw.csv` |
| A | `A_resolve.R` | — | ChEMBL + EPAR exact match, placebo rule, junk filter, `manual_overrides.csv`, `inn_names.csv`. Writes the registry, `data/substance_residue.csv` (for the model) and `data/substance_rejected.csv` (not a substance). |
| B | `B_assign.R` | yes | Pick-from-list over retrieved candidates: an index, `0` = none, `-1` = not a substance |
| C | `C_mint.R` | yes | Names what B could not place, block by block; `--materialise` folds the clusters into the registry (re-joining to existing entities by name and alias first) |
| D | `D_consolidate.R` | partly | `--rollup`: deterministic salt rollup. Then a model partition of look-alike groups; `--apply` behind a guard that never merges two ChEMBL/EPAR preferred names |
| E | `E_emit.R` | — | Per-trial labels (`" / "`-joined), review queue, per-string log, regression gate |
| N | `N_nightly_resolve.R` | — / yes | `A_resolve --incremental`, then new strings are queued for the weekly HPC cycle |

## Outputs

| File | Purpose |
|---|---|
| `data/trial_substance_labels.csv` | `_id, substance_label` — **read by `app.R`** |
| `data/substance_normalisation_log_v2.csv` | per-string log; `app.R` also reads it for the filter's raw-string search |
| `data/substance_rejected.csv` | strings judged not to be a substance — auditable, not dropped |
| `$SUBSTANCE_V2_DIR/registry.csv`, `assignments.csv` | the registry and raw string → entity |
| `$SUBSTANCE_V2_DIR/registry_aliases.csv` | ChEMBL/EPAR aliases per entity (retrieval index) |
| `$SUBSTANCE_V2_DIR/chembl_cache.csv`, `epar_cache.csv` | reference INPUTS, committed so the pipeline runs offline |
| `$SUBSTANCE_V2_DIR/E_review_queue.csv` | **read by the curation app** |
| `B_assign_decisions.csv`, `C_mint_clusters.csv`, `D_consolidate_merges.csv`, `D_salt_rollups.csv` | decision caches |

## Running it

```bash
U=helper_scripts/substance_norm_pipeline_v2

# free, offline, re-runnable — look before running any model
Rscript $U/A_resolve.R --incremental
Rscript $U/B_assign.R --candidates-only
Rscript $U/C_mint.R --blocks-only
Rscript $U/D_consolidate.R --rollup

# model passes on the HPC (export -> HPC/push_and_submit.sh -> fetch -> import)
Rscript $U/B_assign.R --hpc-export=<tag>     ;  Rscript $U/B_assign.R --hpc-import=<tag>
Rscript $U/B_assign.R --rebuild-lists
Rscript $U/C_mint.R --hpc-export=<tag>       ;  Rscript $U/C_mint.R --hpc-import=<tag>
Rscript $U/C_mint.R --singletons --hpc-export=<tag2>   # and import
Rscript $U/C_mint.R --materialise
Rscript $U/D_consolidate.R --rollup --apply
Rscript $U/D_consolidate.R --hpc-export=<tag>   # import, READ the merges, then --apply

# emit, with the regression gate
Rscript $U/E_emit.R --diff-only
Rscript $U/E_emit.R
```

The same passes accept `--sync --limit=N` / `--batch` for the Anthropic API.

**`A_resolve.R` with no flags refuses** once model or human assignments exist:
a full rebuild writes the registry from the reference tables alone. Use
`--incremental` to add new strings, `--apply-overrides` to pin the hand-made
files, or `--force` (or `hpc_fresh_state.R`, which keeps human pins) to rebuild
on purpose.

## New strings

The nightly runs `A_resolve --incremental` (free; on a typical night it places
close to half the new strings) and queues the rest in `N_backlog.csv`. The
weekly HPC cycle then runs `B_assign` → `C_mint` → `--materialise` on them. See
[`../llm_norm/README.md`](../llm_norm/README.md#weekly-cycle-for-new-strings).
`D_consolidate` is never run unattended.

## Hand-maintained files

- `manual_overrides.csv` — strings a model cannot process (the Anthropic API's
  bio-safety classifier refuses some vaccine, toxin and poliovirus names), and
  drug-class names that name no substance.
- `inn_names.csv` — ChEMBL USAN → INN renames.

Both are meant to stay short. If either grows past a few dozen rows, something
systematic is missing.

## Rules the prompts encode

- The INN base is the canonical; salts, strengths and forms join it.
- A development code with a published INN uses the INN (JNJ-54767414 →
  daratumumab); the code goes in `brand`.
- Combinations are written `a|b`, alphabetically.
- Vaccine strains, antigens and flu strain names are substances.
- Look-alike INNs stay apart (vinblastine/vincristine, cisplatin/carboplatin),
  as do enantiomers and racemates, and different code numbers.
