# llm_norm — shared model layer for sponsor and substance normalisation

The sponsor and substance pipelines share everything that is not domain
knowledge. This folder holds that layer: the registry data model, candidate
retrieval, and the two ways of asking a model a question — the Anthropic API,
or a local Qwen model on the UGent HPC asked five times with a vote.

| File | What it is |
|---|---|
| `registry.R` | The data model: `registry.csv` (entities) and `assignments.csv` (raw string → entity). Materialising mint output, merge chains, human-pin protection, review routing, the sponsor fold key. |
| `retrieve.R` | Deterministic candidate retrieval (exact, token IDF, n-gram, acronym channels) and blocking. Proposes; never decides. |
| `client.R` | Anthropic client: one schema per pass, prompt caching, sync and Batches API, dry run, budget guard, the content-addressed decision cache. |
| `hpc.R` | HPC backend: `--hpc-export` / `--hpc-import` for every pass. |
| `consensus.R` | Turns the repeated HPC answers to one request into one answer. |
| `hpc_cycle.R` | Weekly cycle that resolves new strings on the HPC (runs in the container). |
| `hpc_fresh_state.R` | Prepares a fresh state, human decisions only, for a full rebuild. |
| `batch_status.R` | Lists and inspects Anthropic batches. |

Each pipeline's own README covers its passes:
[sponsors](../sponsor_norm_pipeline/README.md),
[substances](../substance_norm_pipeline_v2/README.md).

---

## Two backends, one pipeline

Every model pass (sponsor `B_mint`, `C_assign`, `D_consolidate`; substance
`B_assign`, `C_mint`, `D_consolidate`) builds a work list, sends it, and parses
each answer with its own `parse_*` function into its own cache CSV. Only the
"send" step differs:

| | Anthropic API | UGent HPC |
|---|---|---|
| Model | Opus 5 / Sonnet 5 | Qwen3.8-Flash-Next (IQ4_NL GGUF, llama.cpp) |
| Flags | `--sync`, `--batch`, `--batch --poll=<id>` | `--hpc-export=<tag>`, then `--hpc-import=<tag>` |
| Answers per request | 1 | 5, combined by a vote (`consensus.R`) |
| Cost | per token, capped at USD 60 in code | GPU hours on the VSC account |
| Turnaround | seconds (sync) to an hour (batch) | one HPC job (model load ~4 min, then minutes to hours) |

**Everything deterministic is shared and unchanged:** blocking, retrieval, the
ChEMBL/EPAR resolve, materialising, the merge guards, the regression gate,
`E_emit`. Imported answers go through the same `parse_*` validators (index
bounds, member coverage, union-find) into caches with **the same columns**, so
nothing downstream — the app, the curation app, the preprocessing report — can
tell which backend produced a row except by its `model_id`
(`qwen3.8-flash-next-iq4nl-x5`) and `batch_id` (`hpc:<tag>`).

The model id is part of every cache key, so Qwen decisions never collide with
cached Claude decisions, and the "newest prompt version wins" logic needs no
change.

### Export → HPC → import

```bash
# 1. export: same selection flags as --batch would take
Rscript helper_scripts/sponsor_norm_pipeline/C_assign.R --hpc-export=sp-assign-1

# 2. run it with ugent-hpc-llm (github.ugent.be/SPARC/ugent-hpc-llm), from the Mac
hpcllm -C HPC submit sp-assign-1           # CLUSTER=accelgor, SHARDS=4, WALLTIME=72:00:00
hpcllm -C HPC status
hpcllm -C HPC fetch  sp-assign-1           # when the job has ended

# 3. import: consensus + the pass's own parser, into the usual cache CSV
Rscript helper_scripts/sponsor_norm_pipeline/C_assign.R --hpc-import=sp-assign-1
```

An export writes `HPC/jobs/<tag>/` (or `$LLM_HPC_DIR/jobs/<tag>/`):

| File | Contents |
|---|---|
| `job.json` | pass name, model id, prompt version, system prompt, JSON schema, `max_tokens` — once per job |
| `requests.jsonl` | `{custom_id, user}` per request; `custom_id` is the pass's cache key |
| `items.rds` | the exact work list sent — stays local, never pushed |
| `results/run<k>.jsonl` | written on the HPC: one line per (request, run) |

**The work list is frozen at export.** Import parses against `items.rds`, never
against a work list rebuilt from today's registry. Candidate slates are
retrieved from a registry that grows, and index 3 on Monday's slate is not
index 3 on Friday's; rebuilding would attach answers to the wrong entities. So
import needs no selection flags, and a tag can be imported days later.

A request is imported only once **every** run has a line (answered or failed).
Re-importing is idempotent: rows are merged by cache key.

---

## Consensus (`consensus.R`)

A local model is sampled, not greedy — at temperature 0 the five runs would be
one run five times. Each request is answered five times with five seeds, and
each pass's answer shape gets its own vote:

| Pass | Vote | No majority |
|---|---|---|
| assign (`chosen_index`) | the index itself | `0` — abstain; the string goes to minting |
| mint (`clusters`) | per member, on its canonical name | plurality name, own low-confidence cluster |
| consolidate (`merge_into`) | per pair of entries: "same family in this run" | the entries stay apart |
| translate (`english_name`) | the name | echo the input at confidence 0 |

Rules shared by all four:

- **≥ 3 of 5 runs** must agree, with no tie. (`LLM_HPC_MIN_VOTES`, `LLM_HPC_RUNS`.)
- A run that failed, was cut off at `max_tokens`, or returned something invalid
  (an index out of range, a partition missing a member) is a **no-vote**. The
  denominator stays 5: 3 agreeing out of 3 valid is reported as 3/5, not 3/3.
- **confidence = mean model confidence of the agreeing runs × votes / 5.** A
  3/5 answer therefore lands at ≤ 0.6, below `route_for_review()`'s 0.75, so a
  split decision reaches a human through the existing review queue. A 5/5
  answer keeps the model's own confidence. Exception: sponsor **mint** rows
  with 3+ agreeing runs route on the model's confidence (< 0.95, or < 0.90 at
  5/5), because against the reference labels that predicts quality and the
  vote count barely does (3/5 at model > 0.95: 94% agreement; 4/5 at
  0.90–0.95: 75%). See `SPONSOR_MINT_ROUTING` in `registry.R`.
- `reason` starts with the vote, e.g. `[4/5] …`, so the curation app shows it.
- Merges are **complete-link**: every loser must have ≥ 3 direct votes with its
  survivor. A=B and B=C at 3 votes each does not merge A with C unless three
  runs put A and C together. A wrong merge is the most expensive error in the
  pipeline.

### Spelling differs between runs

Five samples of one name rarely agree byte for byte ("Universitätsklinikum
Köln" / "Universitatsklinikum Koln", "BNT162b2" / "BNT-162b2", "Novartis" /
"Novartis AG"). Counting those as different answers would turn a unanimous
decision into five 1/5 votes. Two layers make them one vote:

1. **Fold** — case, accents, punctuation and spacing (`fold_name()`); for
   sponsors also trailing legal-form tokens (`sponsor_fold_key()`).
2. **Near-match** — a folded name within a small edit distance (≤ 12% of its
   length, at least 8 characters) of a more-voted one joins it: a dropped or
   doubled letter, "sulphate"/"sulfate". **Never across different digits**
   (BNT162b1 ≠ BNT162b2, AZD1222 ≠ AZD7442), and never on short names, where
   one letter is a different drug.

The name written is the most frequent **exact** spelling among the votes. The
near-match only decides which answers count as the same vote inside one
request; it never merges registry entities.

`tests/llm_hpc_consensus.R` pins all of the above, including the cases that
must NOT merge (cisplatin/carboplatin, Merck KGaA/Merck & Co.).

---

## One entity per organisation or substance, across batches

The goal is still to collapse as many synonyms as possible into one entity.
Minting happens per block and per batch, so the same organisation can be named
twice. Five layers stop that, cheapest first:

1. **Assign before mint.** New strings are first offered to the existing
   registry as a pick-from-list. A string is minted only when nothing fits.
   (Substances get this for free: ChEMBL/EPAR is the registry.)
2. **Two-wave sponsor rebuild.** The high-impact blocks are minted first, so
   every later string is assigned against a registry that already holds the
   big sponsors (see [Full rebuild](#full-rebuild-on-the-hpc)).
3. **Consensus fold.** Spelling variants inside one request are one vote.
4. **Fold-key re-join at materialise** (`sponsor_rejoin_canonicals()`). A minted
   sponsor canonical whose fold key matches exactly **one** live entity joins
   it ("Novartis Pharma AG" → "Novartis"); new variants in one batch unify on
   their most used spelling. A key matching several entities is left alone. A
   canonical the registry already holds — live or merged away — is never
   touched, so merge chains keep resolving to their survivor. Substances have
   `snap_to_registry()`, which resolves a minted name the way A_resolve
   resolves a raw string (exact, alias, identity, strength/form, salt, USAN →
   INN, punctuation) and puts it on the registry entity; see the substance
   README.
5. **`D_consolidate`** catches the rest (translations, abbreviations). It is
   cheap on the HPC but stays a **reviewed, manual** step: read the proposals,
   then `--apply`.

"Merck KGaA" and "Merck & Co." deliberately fold differently: they are the one
pair the prompts single out as different companies.

---

## Weekly cycle for new strings

The nightly no longer calls a model. With `LLM_BACKEND=hpc` — **the default** —
both `N_nightly_resolve.R` scripts run the deterministic steps, write new strings
to `N_backlog.csv`, log `queued_for_hpc`, and exit 0. New strings show their raw
name until the weekly cycle resolves them. `LLM_BACKEND=claude` restores the
old synchronous API path.

The cycle has two HPC round trips, in the order the nightly always used:

```text
--start     sponsor: unassigned strings -> C_assign export (singleton blocks)
            substance: A_resolve --incremental -> B_assign export
--advance   import both (snapshot + safety assertions)
            abstentions -> sponsor B_mint export, substance C_mint export
--advance   import, materialise this cycle's clusters only
            -> done; the nightly's E_emit turns them into labels
```

It is driven from the server host by
[`nightly_update/hpc_cycle.sh`](../../nightly_update/README.md#weekly-hpc-normalisation-cycle),
which the nightly deploy calls before `rebuild_cache.R` (a no-op unless
`HPC_CYCLE_ENABLED=1`). Each night it advances by at most one step, so a cycle
takes about three nights. The container side (`hpc_cycle.R`) only touches files;
the host side alone talks to the HPC.

**Guarantees** (as the sponsor nightly had): every import runs inside a
snapshot. If the registry shrinks, a human pin changes, or an existing
assignment is re-pointed, the state is restored and the cycle stops with exit 4.
Like the nightly, it **never runs `D_consolidate`**.

---

## Full rebuild on the HPC

Re-runs every model pass on Qwen, keeping all human decisions. Work in scratch
directories and promote only after reading the regression diff.

```bash
NEW=/path/to/rebuild; mkdir -p $NEW/data      # e.g. HPC/rebuild/<date> (gitignored)
cp data/substance_rejected.csv $NEW/data/
Rscript helper_scripts/llm_norm/hpc_fresh_state.R --domain=sponsor   --from=config/sponsor_norm_v2   --to=$NEW/sponsor
Rscript helper_scripts/llm_norm/hpc_fresh_state.R --domain=substance --from=config/substance_norm_v2 --to=$NEW/substance
export SPONSOR_V2_DIR=$NEW/sponsor SUBSTANCE_V2_DIR=$NEW/substance DATA_DIR=$NEW/data
S=helper_scripts/sponsor_norm_pipeline; U=helper_scripts/substance_norm_pipeline_v2
# Fresh raw exports from trials_cache.rds (data/*_raw.csv can lag the cache).
Rscript $S/1_export_trial_sponsors.R
Rscript $U/1_export_trial_substances.R

# A reference built from the CURRENT (Claude) state with THIS branch's code and
# the same raw files, so the final diffs show only what the rebuild changed and
# not code differences between branches. E_emit writes a review queue into its
# state dir, so it gets COPIES of config/.
REF=$NEW/reference; mkdir -p $REF/data
cp -a config/sponsor_norm_v2 $REF/sponsor; cp -a config/substance_norm_v2 $REF/substance
cp $DATA_DIR/trial_sponsors_raw.csv $DATA_DIR/trial_substances_raw.csv $DATA_DIR/substance_rejected.csv $REF/data/
SPONSOR_V2_DIR=$REF/sponsor     DATA_DIR=$REF/data Rscript $S/E_emit.R   # -> $REF/data/trial_sponsor_labels.csv
SUBSTANCE_V2_DIR=$REF/substance DATA_DIR=$REF/data Rscript $U/E_emit.R   # -> $REF/data/trial_substance_labels.csv
```

Sponsors — each `export` is followed by `hpcllm -C HPC submit`, `hpcllm -C HPC fetch`
and the matching `--hpc-import`:

```bash
Rscript $S/S_split.R --hpc-export=sp-split                  # joint sponsors (thinking on)
Rscript $S/1_export_trial_sponsors.R                        # applies the splits to $DATA_DIR
Rscript $S/A_block.R
Rscript $S/B_mint.R --head-only --hpc-export=sp-head        # wave 1: top 500 blocks (thinking off)
Rscript $S/B2_adjudicate.R --hpc-export=sp-adj1             # disputed names, BEFORE materialising
Rscript $S/C_assign.R --materialise
Rscript $S/C_assign.R --hpc-export=sp-assign                # wave 2: everything else vs the registry
Rscript $S/A_block.R --threshold=0.30 --only=$SPONSOR_V2_DIR/C_abstained.csv   # round-2 re-block -> rblk_* ids
RB=$DATA_DIR/sponsor_blocks_reblock.csv
Rscript $S/B_mint.R --blocks=$RB --only=$SPONSOR_V2_DIR/C_abstained.csv --hpc-export=sp-tail
Rscript $S/B_mint.R --singletons --blocks=$RB --only=$SPONSOR_V2_DIR/C_abstained.csv --hpc-export=sp-single
Rscript $S/B2_adjudicate.R --blocks=$RB --hpc-export=sp-adj2   # only the new disputes are asked
Rscript $S/C_assign.R --materialise
Rscript $S/D_consolidate.R --translate --hpc-export=sp-tr
Rscript $S/D_consolidate.R --hpc-export=sp-merge            # read the merges, then:
Rscript $S/D_consolidate.R --apply                         # D_merge_overrides.csv: a person's veto / accept
Rscript $S/D_native_names.R --names-from=$REF/data/trial_sponsor_labels.csv          # dry run, read D_native_names.csv, then:
Rscript $S/D_native_names.R --names-from=$REF/data/trial_sponsor_labels.csv --apply  # native names (user decision 2026-12-18)
Rscript $S/D_native_names.R --names-from=$REF/data/trial_sponsor_labels.csv --ask --hpc-export=sp-native  # the rest: model names them
# ... --ask --hpc-import=sp-native, then the dry run and --apply again (model answers at >= 4/5 runs)
Rscript $S/E_emit.R --diff-only --baseline=$REF/data/trial_sponsor_labels.csv   # vs the reference, not main's baseline
```

Substances. The deterministic answer (ChEMBL/EPAR) beats the model, and a human
beats both; `check_priority.R` proves it after every import, against a snapshot
taken right after A_resolve:

```bash
Rscript $U/A_resolve.R --refresh-chembl-inn                 # EU names: USAN -> ChEMBL INN (network once)
Rscript helper_scripts/llm_norm/hpc_fresh_state.R --domain=substance --restore-human --to=$SUBSTANCE_V2_DIR
Rscript $U/D_consolidate.R --rollup --apply                 # deterministic: before any model sees a slate
Rscript $U/check_priority.R --snapshot=$SUBSTANCE_V2_DIR/A_snapshot.csv   # read human_pin_conflicts.csv
CHK="Rscript $U/check_priority.R --against=$SUBSTANCE_V2_DIR/A_snapshot.csv"
Rscript $U/audit_synonyms.R   # on $REF/substance first: the Claude baseline to beat
Rscript $U/B_assign.R --hpc-export=su-assign                ; $CHK
Rscript $U/B_assign.R --rebuild-lists
Rscript $U/C_mint.R --no-vaccines --hpc-export=su-mint     ; $CHK   # v4: reference list + ref_index
Rscript $U/C_mint.R --no-vaccines --singletons --hpc-export=su-single ; $CHK
Rscript $U/C_mint.R --vaccines --hpc-export=su-mintvax      ; $CHK   # vaccine prompt, one family per block
Rscript $U/C_mint.R --vaccines --singletons --hpc-export=su-mintvax1 ; $CHK
Rscript $U/C2_adjudicate.R --hpc-export=su-adj              ; $CHK   # disputes + suspected synonyms
Rscript $U/C_mint.R --materialise                           ; $CHK   # C2 choices, then the snap
Rscript $U/D_consolidate.R --rollup --apply                 ; $CHK
Rscript $U/D_consolidate.R --hpc-export=su-merge            # read the merges, then:
Rscript $U/D_consolidate.R --apply                          ; $CHK
Rscript $U/audit_synonyms.R
Rscript $U/E_emit.R --diff-only --baseline=$REF/data/trial_substance_labels.csv
```

`hpc_fresh_state.R` keeps sponsor entities that a human decided or a human
assignment points at. For substances it saves human pins **by name** and
re-attaches them after `A_resolve` rebuilds the registry with new ids, as
`curation_app/export.R` does. It also saves "not a substance" decisions, which
a full `A_resolve` would otherwise overwrite.

**Before promoting:** start with a pilot (`--limit=200` on the assign passes,
a few dozen mint blocks), and compare agreement with the current Claude
decisions. Check the valid-JSON rate, the vote distribution printed at import,
and throughput. For mint passes, read the **per-string** table
(`5/5 : n strings, m trials`) rather than the per-request one. A request's
agreement is its weakest string, so one disputed string makes a 40-string block
look disputed. Every string below `LLM_HPC_MIN_VOTES` or tied is written to
`HPC/jobs/<tag>/disputed.csv`, with the name each run gave, and settle `THINKING` in
`HPC/hpcllm.conf`. Then run the full rebuild. Read both `E_emit --diff-only`
reports and the review-queue size. Promote by copying the scratch state over
`config/*_norm_v2` and the server's `*_norm_v2`. Re-freeze the baselines only
after reading the diff.

---

## Environment

| Variable | Default | Meaning |
|---|---|---|
| `LLM_BACKEND` | `hpc` in the nightlies | `claude` restores synchronous API resolution in the nightlies |
| `LLM_HPC_DIR` | `<repo>/HPC` | where exports are written and results are read |
| `LLM_HPC_MODEL_ID` | `qwen3.8-flash-next-iq4nl-x5` | model id written to every cache row and key |
| `LLM_HPC_RUNS` | `5` | runs per request; written into `job.json`, which the HPC runner follows |
| `LLM_HPC_MIN_VOTES` | `3` | votes needed to accept an answer |
| `ANTHROPIC_API_KEY`, `LLM_REQUIRE_API_KEY` | — | Anthropic backend only |

## Tests

```bash
Rscript tests/llm_hpc_consensus.R                           # votes, folds, re-join (offline)
tests/with_scratch_v2.sh tests/llm_hpc_roundtrip.sh         # weekly cycle + D passes + E_emit on a copy
```

The round trip runs the real scripts on scratch copies of the live state, with
simulated answers (one failed run and one respelled answer per request). It
checks that every cache and label file keeps its exact columns, that new
strings get assigned, and that human pins survive. `with_scratch_v2.sh`
hash-checks that nothing outside the copies was touched.
