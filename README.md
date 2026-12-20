# EU Paediatric Trial Monitor

**v0.25.0-beta** | R Shiny | EUCTR + CTIS | 51,311 deduplicated trials in the current local cache | MIT

Authors: Ruben Van Paemel and Levi Hoste

An R Shiny dashboard for exploring clinical trials registered in the European
Union, with a focus on paediatric development. The database covers all age
groups so paediatric and adult landscapes can be compared directly; the Age
Group filter defaults to `< 18 years`.

Records from the EU Clinical Trials Register (EUCTR) and the Clinical Trials
Information System (CTIS) are merged, deduplicated and normalised **before** the
app starts, and exposed through charts, maps, tables, comparison views and
downloadable reports.

![Dashboard overview](overview.png)

## Contents

- [What it does](#what-it-does)
- [Quick start](#quick-start)
- [How the data flows](#how-the-data-flows)
- [Sponsor and substance normalisation](#sponsor-and-substance-normalisation)
- [Configuration](#configuration)
- [How the dashboard code is organised](#how-the-dashboard-code-is-organised)
- [Repository map](#repository-map)
- [Tests](#tests)
- [Known limitations](#known-limitations)

---

## What it does

- Track trial activity by year, country, sponsor, phase, status, therapeutic
  area, MedDRA term, active substance, PIP status, orphan designation and
  result reporting.
- Compare paediatric and adult trials under the same filters, and 2–3 countries
  or sponsors side by side.
- Find completed trials with and without registry results.
- Explore PIP decisions and waivers using EMA decision data.
- Browse and export filtered trial records with full trial detail.
- Audit the preprocessing in a generated report (About tab).

| Area | Purpose |
|---|---|
| Overview | KPI cards, recent trials, shortcuts into the main workflows |
| Chart Builder | Custom bar, line, grouped and stacked charts |
| Map / Geography | Country distribution, with per-million normalisation by age |
| Data Explorer | Searchable trial table, CSV/Excel export, trial-detail modal |
| General Statistics | Volume, completion, participant counts, duration |
| Active Substances, Therapeutic Areas | Normalised substances; MedDRA organ class and condition |
| PIP Status | PIP identifiers, EMA decision matches, waiver/deferral evidence |
| Trial Phases, Result Reporting | Phase, status and sponsor type; results reported or not |
| Country / Sponsor Comparison | Side-by-side comparison across every dimension |
| About | Data sources, preprocessing audit, definitions, changelog |

Most views respond to the same sidebar filters: age group, submission date,
free text, country, sponsor, status, register, phase, PIP and waiver status,
orphan designation, MedDRA terms, and substance. The sponsor and substance
filters show normalised names but also match the raw strings the registers
carry (`KEYTRUDA 25 mg` finds `Pembrolizumab`). Filter state is encoded in the
URL (`?f=`), so a filtered view can be bookmarked and shared.

### Source data

Retrieved with [`ctrdata`](https://cran.r-project.org/package=ctrdata), no age
filter, from [EUCTR](https://www.clinicaltrialsregister.eu) and
[CTIS](https://euclinicaltrials.eu). The default update refreshes CTIS only.
EUCTR is opt-in: it is large and changes slowly. It loads in quarterly chunks
that resume from `data/done_chunks.txt`. EUCTR result documents are a further
opt-in.

---

## Quick start

Requirements: R ≥ 4.3, Pandoc (for the preprocessing report), a browser
`ctrdata` can drive (for CTIS), and `xelatex` for PDF reports
(`tinytex::install_tinytex()` is enough).

```r
install.packages(c(
  "shiny", "shinydashboard", "fresh", "shinycssloaders", "htmltools",
  "ctrdata", "nodbi", "RSQLite", "DBI", "jqr",
  "dplyr", "tidyr", "purrr", "tibble", "stringr", "stringi", "stringdist",
  "lubridate", "forcats", "ggplot2", "plotly", "leaflet", "scales", "eulerr",
  "DT", "jsonlite", "base64enc", "readr", "readxl", "writexl",
  "httr2", "rvest", "xml2", "openssl", "rmarkdown", "knitr", "kableExtra"
))
```

```bash
Rscript -e "shiny::runApp(port = 3838)"      # with an existing trials_cache.rds

Rscript update_data.R                        # refresh CTIS
Rscript update_data.R --euctr                # ... and EUCTR (slow)
Rscript update_data.R --euctr-results        # ... and EUCTR result documents (slower)
Rscript rebuild_cache.R                      # cache, labels, report

Rscript helper_scripts/update_pip_decisions.R && Rscript rebuild_cache.R   # EMA PIP decisions
```

The app rebuilds the cache itself when the cache is missing, older than the
database, or built with another `DATA_PROCESSING_VERSION`. A rebuild changes the
database: it deletes the records `ctrdata` cannot deduplicate (UUID ids,
`-3RD` records, `meta-info`). On a development machine the database is usually
newer than the cache, so starting the app there rebuilds; see
[Tests](#tests) for how to load the app without that. For a faster local copy:

```bash
Rscript helper_scripts/create_local_test_db.R --target-gb=4 --output=./data/trials_local.sqlite
DB_PATH=./data/trials_local.sqlite CACHE_PATH=trials_cache_local.rds Rscript rebuild_cache.R
```

**Docker.** `Dockerfile` and `docker-compose.yml` are included
(`docker compose up -d`, then `docker compose exec app Rscript /app/update_data.R`
and `... rebuild_cache.R`). The Compose defaults still use the older
`pediatric_trials.*` file names; set `DB_PATH` and `CACHE_PATH` for the all-ages
dataset.

---

## How the data flows

Expensive cleaning happens before any Shiny session starts.

```text
update_data.R      registers -> data/trials.sqlite
rebuild_cache.R    trials.sqlite -> R/ data layer (no Shiny) -> trials_cache.rds
                   curation decisions (curation_app/export.R)
                   sponsor labels    1_export -> nightly queue -> gate -> E_emit
                   substance labels  1_export -> A_resolve -> nightly queue -> gate -> E_emit
                   PIP helper columns, www/preprocessing.html
app.R startup      trials_cache.rds + label CSVs -> UI
                   sponsor label = human curation > pipeline label > raw name
```

| Generated file | Purpose |
|---|---|
| `data/trials.sqlite` | Local document store populated by `ctrdata` |
| `trials_cache.rds` | Processed app cache |
| `data/trial_sponsor_labels.csv`, `data/trial_substance_labels.csv` | App-facing labels, written only by the `E_emit.R` passes |
| `data/*_normalisation_log*.csv` | Audit inputs for the preprocessing report (the substance log also feeds the filter's raw-string search) |
| `data/trial_*_labels_baseline.csv` | Frozen labels the regression gate compares against |
| `www/preprocessing.html` | The audit report shown in the About tab (`rmarkdown/preprocessing.Rmd`) |

The nightly deploy (`nightly_update/`) runs this every night and publishes to
Posit Connect Cloud. See [nightly_update/README.md](nightly_update/README.md).

---

## Sponsor and substance normalisation

Registers spell the same sponsor and the same drug in hundreds of ways. Two
pipelines reduce them to one canonical name each, through a registry of entities
that a model helps build, and that humans can correct:

| | Sponsors | Substances |
|---|---|---|
| Reference vocabulary | none, so the pipeline mints its own | ChEMBL + EMA medicines report (~69% resolved with no model) |
| Canonical | the brand ("Novartis") | the INN base ("Methotrexate") |
| Details | [sponsor_norm_pipeline/README.md](helper_scripts/sponsor_norm_pipeline/README.md) | [substance_norm_pipeline_v2/README.md](helper_scripts/substance_norm_pipeline_v2/README.md) |

The model passes run on the **UGent HPC** (Qwen, llama.cpp). Each request is
answered **five times** and the answers are combined by a vote. A split vote
lands in the review queue. The Anthropic API remains available as a second
backend. Everything deterministic (blocking, retrieval, the ChEMBL/EPAR resolve,
merge guards, the regression gate) is shared by both backends, so the output
files are identical in shape. See
[helper_scripts/llm_norm/README.md](helper_scripts/llm_norm/README.md).

- **Every night:** the free deterministic steps run, labels are re-emitted, and
  new strings are queued.
- **Every week:** the queued strings are resolved on the HPC, driven from the
  server.
- **By hand:** consolidating duplicates (always reviewed before `--apply`) and
  full rebuilds.

**Human decisions win.** Reviewers correct labels in the
[curation app](curation_app/README.md). Their decisions are pinned
(`decided_by = "human"`): no re-run overwrites them and no merge removes them.
**A regression gate** compares every trial with a frozen baseline before labels
are written. If any trial would go from labelled to unlabelled, yesterday's
labels are kept.

---

## Configuration

| Variable | Default | Description |
|---|---|---|
| `DB_PATH` | `./data/trials.sqlite` | SQLite database |
| `DB_COLLECTION` | `trials` | Collection inside the document store |
| `CACHE_PATH` | `trials_cache.rds` | Processed app cache |
| `REFRESH_EUCTR` / `REFRESH_EUCTR_RESULTS` | `false` | Include EUCTR / its result documents in `update_data.R` |
| `SKIP_CTIS` | `false` | Skip the CTIS refresh |
| `RENDER_PREPROCESSING` | `auto` | Render the preprocessing report after a rebuild |
| `DATA_DIR` | `./data` | Where pipeline inputs and label files live |
| `SPONSOR_V2_DIR`, `SUBSTANCE_V2_DIR` | `config/*_norm_v2` | Mutable registries. On the server, outside the git work tree. |
| `LLM_BACKEND` | `hpc` (nightlies) | `claude` makes the nightlies call the Anthropic API again |
| `ANTHROPIC_API_KEY`, `LLM_REQUIRE_API_KEY` | unset | Anthropic backend only |
| `HPC_CYCLE_ENABLED`, `HPC_SSH_HOST`, … | unset | Weekly HPC cycle on the server: [nightly_update/README.md](nightly_update/README.md#variables-host) |

Pipeline-specific variables are listed in each pipeline's README.

---

## How the dashboard code is organised

`app.R` is short: it attaches the packages, loads the files in `R/`, runs the
startup load, and wires the page together (`ui` and `server`). The code is in
`R/`, in three groups that `R/load_all.R` lists in load order:

| Group | Files | Loaded by |
|---|---|---|
| Data layer (`DATA_LAYER_FILES`), no Shiny | `config.R` (paths, constants, `DATA_PROCESSING_VERSION`), `derive.R`, `meddra.R`, `pip.R`, `countries.R`, `labels.R` (sponsor labels, overrides), `choices.R` (filter choices, aliases), `filters.R` (filter state, `?f=` encoding), `data_prep.R` (`prepare_trial_data()`), `cache.R` (`load_trial_data()`), `startup.R` (`load_app_state()`) | `app.R`, `rebuild_cache.R`, tests |
| App layer (`APP_LAYER_FILES`) | `theme.R` (palette, fresh AdminLTE theme, chart helpers), `trial_modal.R`, `ui_assets.R` (`APP_CSS`, the one stylesheet, and the inline JS), `ui_helpers.R` (`dash_box()`, `plot_out()`, `table_out()`, `download_btn()`, `help_box()`, `empty_plotly()`, `kpi_card()`, ...), `sidebar.R` (`sidebar_ui()`, `filters_server()`, `nav_server()`), `reports.R` (PDF downloads) | `app.R` |
| Tab modules (also `APP_LAYER_FILES`) | `mod_<tab>.R`, each with `<tab>_ui(id)` and `<tab>_server(id, ...)`; the Sponsor and Country Comparison tabs are two instances of `mod_compare.R` | `app.R` |

Rules that keep this working:

- **Functions in `R/` get what they need as arguments.** `R/load_all.R` loads
  each file with plain `source()` into globalenv, but `app.R`'s own top level
  is not globalenv (Shiny and Posit evaluate it in an environment of its own).
  A function in `R/` therefore cannot see `trials_data`, the alias tables or
  anything else `app.R` assigns. `tests/app_deploy_scope.R` checks this.
- **Only `R/load_all.R` loads `R/`.** `R/_disable_autoload.R` stops Shiny from
  sourcing every `R/*.R` file by itself. A file in neither list is not loaded.
- **Every `R/` file is in `manifest.json`** with its current checksum, or Posit
  does not bundle it (`tests/manifest_lists_sources.R`). The dev-only test
  packages shinytest2 and chromote never go in `manifest.json`.
- **Module ids go through `ns()`** (`session$ns` for ids made in `renderUI`).
  The sidebar filter inputs and the four inputs the header JavaScript sets
  (`vb_click`, `nav_to_tab`, `preset_click`, `tabs`) are not namespaced: shared
  `?f=` links and saved filter files depend on their ids.
  `tests/module_namespacing.R` checks this.

To add a tab: write `R/mod_<tab>.R`, add it to `APP_LAYER_FILES`, add it to
`manifest.json` with its md5 checksum, call `<tab>_ui("<id>")` in a `tabItem()`
and `<tab>_server("<id>", ...)` in `server` with the same id, and list any input
that moved into the module in `tests/fixtures/app_input_namespaces.csv`.

`rebuild_cache.R` does not source `app.R`: it attaches ctrdata, dplyr, tidyr,
stringr and lubridate and loads only the data layer, then runs
`load_trial_data()`. The nightly therefore does not load Shiny or build the UI.

---

## Repository map

```text
.
├── app.R                    Dashboard entry point: loads R/, builds ui and server
├── R/                       Dashboard code: data layer, app layer, one module
│                            per tab (mod_*.R); load order in R/load_all.R
├── update_data.R            Register ingestion into SQLite
├── rebuild_cache.R          Cache rebuild (data layer only), labels, report
├── manifest.json            What Posit bundles for the dashboard
├── CHANGELOG.md             Release history
├── config/
│   ├── pip_decisions.csv
│   ├── sponsor_norm_v2/     Sponsor registry, assignments, decision caches
│   └── substance_norm_v2/   Substance registry, assignments, ChEMBL/EPAR caches
├── curation_app/            Reviewer app, separate deployment        -> README
├── helper_scripts/
│   ├── llm_norm/            Shared model layer, HPC backend, consensus -> README
│   ├── sponsor_norm_pipeline/      1_export, A_block ... E_emit, nightly -> README
│   ├── substance_norm_pipeline_v2/ 1_export, A_resolve ... E_emit, nightly -> README
│   ├── update_pip_decisions.R, create_local_test_db.R
├── nightly_update/          Nightly deploy and the weekly HPC cycle  -> README
├── rmarkdown/               Report templates and the preprocessing audit
├── tests/                   See below; e2e/ holds the browser tests
└── www/                     favicon, rendered preprocessing report
```

Not in git: `data/` outputs, `HPC/` (`hpcllm.conf` and the job files for the
ugent-hpc-llm package; the repo is public), and the local notes in `AGENTS/`, `PLANS/` and `LEGACY/` (retired
scripts).

---

## Tests

```bash
Rscript tests/sponsor_v2_idempotence.R          # re-materialising changes nothing
Rscript tests/substance_v2_idempotence.R        # + junk filter, retrieval recall
Rscript tests/llm_hpc_consensus.R               # 5-run votes, spelling folds, re-join
tests/with_scratch_v2.sh Rscript tests/emit_human_unassign.R
tests/with_scratch_v2.sh tests/llm_hpc_roundtrip.sh   # weekly HPC cycle end to end, simulated answers
tests/nightly_scripts_agree.sh                  # the two nightly copies have not drifted
tests/no_secrets.sh                             # run before every push
Rscript tests/sponsor_joint_split.R             # joint sponsor strings split into two sponsor lines
Rscript tests/sponsor_adjudicate.R              # disputed mint names: find, read, apply decisions
Rscript tests/sponsor_native_names.R            # native sponsor names and registry renames
Rscript tests/review_routing.R                  # sponsor mint review routing rule
Rscript tests/merge_overrides.R                 # merge overrides read at D_consolidate --apply
Rscript tests/substance_priority.R              # registry vocabulary beats model answers; snap ladder
Rscript tests/substance_vaccines.R              # influenza strains and slash names kept whole; EPAR vaccines
tests/with_scratch_v2.sh tests/substance_rebuild_roundtrip.sh   # substance full rebuild end to end, simulated answers
tests/nightly_publish.sh                        # publish_live() in the deploy script copies the live registry
Rscript tests/curation_deploy_scope.R           # curation modules find their constants when run as Posit runs them
Rscript tests/field_spec_matches_cache.R        # curation_app/R/field_spec.R names columns the cache has
# tests/curation_*.R: see curation_app/README.md (round trip via with_scratch_v2.sh)
Rscript tests/app_deploy_scope.R                # R/ needs nothing app.R assigns; no Shiny in the data layer
Rscript tests/manifest_lists_sources.R          # manifest.json lists every sourced file, current checksums
Rscript tests/module_namespacing.R              # module ids go through ns(); CSS/JS selectors name real ids
Rscript tests/app_startup_order.R               # nothing app.R runs at load time is defined too late
Rscript tests/filter_state.R                    # recorded ?f= links and filter files still decode
Rscript tests/trial_filters.R                   # and tests/sponsor_type.R, plt_layout.R, map_legend.R, derive.R
tests/with_scratch_app.sh Rscript tests/app_load_equivalence.R      # startup load vs the pinned baseline
tests/with_scratch_app.sh Rscript tests/app_outputs_equivalence.R   # every output vs the pinned baseline
tests/with_scratch_app.sh Rscript tests/app_update_messages.R       # input update messages vs the pinned baseline
tests/with_scratch_app.sh Rscript tests/e2e/smoke.R                 # browser: every tab, links, downloads, modal
tests/with_scratch_app.sh Rscript tests/e2e/walkthrough.R           # browser: one screenshot per tab, to compare by eye
tests/with_scratch_app.sh Rscript tests/trial_overrides.R           # per-trial overrides applied, collisions refused
APP_REBUILD_EQUIV=1 tests/with_scratch_app.sh Rscript tests/app_rebuild_equivalence.R   # slow: cache rebuild vs baseline
```

**Anything that loads the dashboard runs only through
`tests/with_scratch_app.sh`.** That covers `source("app.R")`, `runApp()`, the
equivalence tests, the browser tests and `tests/trial_overrides.R`. The reason:
`app.R` loads its data while it is sourced, and when the real database is newer
than the cache (the normal state on a development machine) it rebuilds the
cache, which deletes rows from `data/trials.sqlite`, rewrites the logs in
`data/` and overwrites `trials_cache.rds`, without saying so. The wrapper points
the app at copies, then fails if any real file changed. Do not run it in a
shell that sourced a rebuild `env.sh` (it refuses when `SPONSOR_V2_DIR`,
`SUBSTANCE_V2_DIR` or `DATA_DIR` is set).

The equivalence tests compare the working tree with the commit in
`tests/fixtures/app_baseline_ref.txt`: the startup load, every output, and every
input update the server sends. A change that is meant to alter an output goes
into `tests/fixtures/app_outputs_allowlist.txt`. They map module ids back to
the old ids (`tests/fixtures/app_input_namespaces.csv`), so a forgotten `ns()`
shows up only in `tests/module_namespacing.R` and the browser smoke test.

The browser tests (`tests/e2e/smoke.R`, and `tests/e2e/walkthrough.R` for one
screenshot per tab) need the dev-only packages shinytest2 and chromote, Chrome
and a free local port. They cannot run inside the Claude Code sandbox (processx
is blocked there; the error wrongly says shinytest2 is not installed). They are
the only tests that exercise the PDF reports and the Excel download.

`tests/with_scratch_v2.sh` runs a command against copies of the registries and
`data/`, then fails if anything real changed. Use it for any pipeline script
you are not sure about.

---

## Known limitations

- EUCTR refreshes are slow: the first full load takes hours, result documents
  longer.
- CTIS country fields arrive as nested JSON, numeric ids or ISO-like strings;
  edge cases can still lose a country.
- EUCTR and CTIS can disagree on MedDRA for migrated trials; CTIS is preferred
  when a trial is in both.
- Multi-phase trials keep values like `Phase I / Phase II`; split them when
  analysing exports.
- Cross-register deduplication uses identifiers, then normalised titles. Very
  short or heavily changed titles can still be missed or wrongly merged.
- Cache invalidation depends on timestamps and `DATA_PROCESSING_VERSION`. Delete
  `trials_cache.rds` when testing data-prep changes without a version bump.
- The regression baselines only fit the corpus vintage they were frozen from.
  Re-freeze them when the raw export is regenerated, or the gate reports phantom
  regressions.
- New sponsor and substance strings show their raw name for up to a week, until
  the HPC cycle resolves them.
- The Anthropic API refuses some vaccine, toxin and poliovirus names (bio-safety
  classifier); these are mapped by hand in `manual_overrides.csv`.

---

## Acknowledgements

Trial records come from the [EU Clinical Trials Register](https://www.clinicaltrialsregister.eu)
and the [Clinical Trials Information System](https://euclinicaltrials.eu), both
operated by the European Medicines Agency, retrieved with
[`ctrdata`](https://cran.r-project.org/package=ctrdata).

MedDRA terminology is the property of the International Council for
Harmonisation of Technical Requirements for Pharmaceuticals for Human Use (ICH).
Use of MedDRA terminology requires a licence; this dashboard uses MedDRA codes
and terms as provided by the registries under their public data policies.

Released under the MIT License. See [LICENSE](LICENSE).
