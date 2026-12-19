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
| C | `C_mint.R` | yes | Names what B could not place, block by block, with a numbered list of reference substances per block (`ref_index`); `--materialise` applies C2's choices, snaps every minted name to the registry (`snap_to_registry()`), then folds the clusters into the registry |
| C2 | `C2_adjudicate.R` | yes (HPC) | Disputed mint names, and minted names that are new but resemble a registry entity: the model chooses a reference substance or 0, never invents |
| D | `D_consolidate.R` | partly | `--rollup`: deterministic salt rollup. Then a model partition of look-alike groups (including a model entity next to a registry entity's aliases); `--apply` behind a guard that never merges two ChEMBL/EPAR preferred names, and a registry entity always survives |
| E | `E_emit.R` | — | Per-trial labels (`" / "`-joined), review queue, per-string log, regression gate |
| N | `N_nightly_resolve.R` | — / yes | `A_resolve --incremental`, then new strings are queued for the weekly HPC cycle |

Read-only checks: `check_priority.R` (`--snapshot` after A_resolve, `--against`
after every import) and `audit_synonyms.R` (model entities with a registry
counterpart; E_emit queues them for review).

## The registry comes first

**Human > deterministic > model.** A string A_resolve placed from ChEMBL/EPAR
(or the placebo rule, `manual_overrides.csv`) is `decided_by = "registry"`:

- no model pass replaces it (`assignments_protect()` in `llm_norm/registry.R`);
- its entity never loses a merge to a model-minted entity;
- a human pin still wins over it, and `hpc_fresh_state.R --restore-human`
  lists every pin that contradicts a ChEMBL/EPAR match.

**One substance, one name.** A model name for a substance the registry already
knows ("Acetaminophen", "Metformin HCl", "Paracetamol 500 mg", "BI-894999") would
otherwise become a second entity. Four layers stop that:

1. C_mint shows the registry candidates and accepts `ref_index`.
2. `snap_to_registry()` (`substance_common.R`) resolves every minted name at
   materialise, trying in order: exact name, alias, identity rule,
   strength/form stripped, salt stripped, USAN → INN, punctuation and spacing.
   It snaps only on an unambiguous hit, and never by edit distance, because
   INN stems differ by one letter by design.
3. C2 asks the model about what is left (a spelling slip, a brand missing from
   the alias table).
4. D_consolidate pairs model entities with registry aliases.

`check_priority.R` fails if a model entity is still a deterministic synonym.

**EU names.** This is an EU corpus: the canonical is the INN as used in the EU.
A_resolve renames a ChEMBL USAN canonical to ChEMBL's INN synonym
(`chembl_inn_cache.csv`, fetched with `--refresh-chembl-inn`): Rifampin →
Rifampicin, Albuterol → Salbutamol. Salts follow their base (Albuterol sulfate →
Salbutamol sulfate), and combination components are renamed too.
`inn_names.csv` has the last word. Not the BAN: older BANs are not the INN
(Ribavirin → Tribavirin, Deferoxamine → Desferrioxamine). The USAN stays an
alias, so a minted "Rifampin" still snaps.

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
| `B_assign_decisions.csv`, `C_mint_clusters.csv`, `D_consolidate_merges.csv` | decision caches |
| `D_salt_rollups.csv` | salt/ester rollup proposals written by `D_consolidate.R --rollup`, for a person to review; nothing reads it back (`--rollup --apply` recomputes the proposals), so it is not a decision cache |

## Running it

```bash
U=helper_scripts/substance_norm_pipeline_v2

# free, offline, re-runnable — look before running any model
Rscript $U/A_resolve.R --incremental
Rscript $U/B_assign.R --candidates-only
Rscript $U/C_mint.R --blocks-only
Rscript $U/D_consolidate.R --rollup

# model passes on the HPC (export -> hpcllm submit -> hpcllm fetch -> import)
Rscript $U/B_assign.R --hpc-export=<tag>     ;  Rscript $U/B_assign.R --hpc-import=<tag>
#   a match needs all runs to agree (--min-agreement=N); a weaker one abstains
Rscript $U/B_assign.R --rebuild-lists
Rscript $U/C_mint.R --no-vaccines --hpc-export=<tag>   ;  Rscript $U/C_mint.R --hpc-import=<tag>
Rscript $U/C_mint.R --no-vaccines --singletons --hpc-export=<tag2>   # and import
Rscript $U/C_mint.R --vaccines --hpc-export=<tagv>     # and import (vaccine prompt)
Rscript $U/C_mint.R --vaccines --singletons --hpc-export=<tagv1>     # and import
Rscript $U/C2_adjudicate.R --hpc-export=<tag3>         # and import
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

## Vaccines

Vaccines get their own deterministic step in A_resolve (`vaccine.R`), after the
exact ChEMBL/EPAR match and before anything reaches a model. It has the same
standing as a registry hit (`decided_by = "registry"`, channel `vaccine_rule` /
`vaccine_product`):

- `vaccine_products.csv`: brand → one entity per product and valency
  (Gardasil ≠ Gardasil 9, Prevenar 13 ≠ 20; `epar:<alias>` names EPAR's entity).
- `vaccine_rules.csv`: component patterns → one entity per component
  ("Pneumococcal polysaccharide serotype 19A", "Poliovirus type 2 (inactivated)",
  "Influenza b virus hemagglutinin"). The carrier protein is dropped. A rule
  names the registry's existing entity whenever there is one ("Diphtheria
  toxoid", "Bordetella pertussis pertactin autotransporter"), so it never mints
  a synonym.
- Lists: a string that lists serotypes or HPV types ("PS-PD for serotypes 1, 4,
  5, 6B, 7F, 9V, 14, 23F", "type 6, 11, 16 and 18 L1 protein") becomes exactly
  the components it lists (`{list:pneumo}` / `{list:hpv}`, `VACCINE_LISTS`);
  doses, valencies, CRM197 and product codes are not read as serotypes. A list
  that is exactly a product's set in a "vaccine" string is that product
  (types 6/11/16/18 → Gardasil). An N-valent conjugate without a brand is its
  product (13-valent → Prevenar 13). A string naming only the family ("COVID-19
  vaccine", "Meningococcal vaccine") gets the family's generic entity, and "3
  strain" / "B strain" are rejected.
- DTP-family combinations without a brand ("DIPHTHERIA, TETANUS, PERTUSSIS
  ACELLULAR, COMPONENT, HEPATITIS B RDNA, POLIOMYELITIS INACT. AND HAEMOPHILUS
  TYPE B CONJUGATE VACCINE", "Tdap") become the combination of the components
  they name (`{combo:dtp}`): Diphtheria toxoid, Tetanus toxoid, the pertussis
  antigens when named (otherwise "Pertussis vaccine"), Poliovirus vaccine
  inactivated, Hepatitis b surface antigen, Haemophilus influenzae type b
  polysaccharide. A brand still goes to its product first.
- Combination components take the registry's own spelling, here and when a
  minted combination is snapped.
- Influenza context: a bare strain place ("California") or reassortant code is
  the influenza vaccine when every trial carrying it also carries an influenza
  string; a bare year cut out of a strain is rejected.
- `vaccine_families.csv` (in the state dir) tags each vaccine entity with its
  family ("Pneumococcal vaccine"; several for a combination product).

What the rules cannot place goes to the model, but not with the general prompt:
`C_mint --vaccines` mints only vaccine strings (`is_vaccine_text()`) with a
vaccine prompt (one component is not the vaccine; serotype/type/strain letters
decide the antigen; the carrier is dropped; a product only when the string names
one) whose name patterns are generated from `vaccine_rules.csv`, and blocks
never mix families (`vaccine_family_hint()`). `--no-vaccines` mints the rest.
Without either flag every string goes to the general prompt (the nightly). The
two prompt lines live side by side in `C_mint_clusters.csv`; each line's newest
version counts (`newest_prompt_versions()`), and the vaccine line wins a string
both minted.

E_emit writes `data/substance_families.csv` (`substance_label,family`) for every
label in a vaccine family, so the app can group components; an exact EPAR
product match or a model-named vaccine gets its family from the same rules.

The registry-hit side has a guard too: a hit that puts ONE component on a whole
combination (`names_one_component()`) goes through the vaccine rules instead.
`tests/substance_vaccines.R` holds the must-map, must-stay-apart and
must-not-place lists; add a case there with every rule change.

## Hand-maintained files

- `manual_overrides.csv` — strings a model cannot process (the Anthropic API's
  bio-safety classifier refuses some vaccine, toxin and poliovirus names), and
  drug-class names that name no substance.
- `inn_names.csv` — ChEMBL pref_name → INN renames the ChEMBL INN rule does not
  cover, or gets wrong (it overrides it; e.g. ChEMBL's former INN "tomoxetine").

- `vaccine_rules.csv`, `vaccine_products.csv` — see Vaccines above. These grow
  with the vaccine landscape; the first two are the ones meant to stay short.

The first two are meant to stay short. If either grows past a few dozen rows, something
systematic is missing.

## Rules the prompts encode

- The INN base is the canonical; salts, strengths and forms join it. EU INN,
  not USAN (Paracetamol, not Acetaminophen).
- A reference substance offered in the request wins over the model's own
  spelling of the same substance (`ref_index`).
- A development code with a published INN uses the INN (JNJ-54767414 →
  daratumumab); the code goes in `brand`.
- Combinations are written `a|b`, alphabetically.
- Vaccine strains, antigens and flu strain names are substances.
- Look-alike INNs stay apart (vinblastine/vincristine, cisplatin/carboplatin),
  as do enantiomers and racemates, and different code numbers.
