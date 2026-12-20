# EU Paediatric Trial Monitor

**v0.25.1-beta** | R Shiny | EUCTR + CTIS (all ages, default `< 18 years`) | MIT
Authors: Ruben Van Paemel, Levi Hoste

R Shiny dashboard for EU clinical trials from [EUCTR](https://www.clinicaltrialsregister.eu) and [CTIS](https://euclinicaltrials.eu). Records are ingested with [`ctrdata`](https://cran.r-project.org/package=ctrdata), merged, deduplicated, and normalised offline before app startup. Full pipeline details, field lineage, worked trial traces, mapping logs, and quality checks live in the self-contained **preprocessing report** (`www/preprocessing.html`, opened from the **About** tab).

![Dashboard overview](overview.png)

## Views

| View | Scope |
|---|---|
| Overview | KPI cards, recent trials, workflow presets |
| Chart Builder | Custom bar, line, grouped, and stacked charts |
| Map / Geography | Country distribution with age-stratified per-million rates |
| Data Explorer | Searchable table, CSV/Excel export, trial-detail modal |
| General Statistics | Volume, completion, participant counts, duration |
| Active Substances, Therapeutic Areas | Normalised INN substances; MedDRA organ class and term |
| Trial Phases, Sponsors, Register Migration | Phase, status, sponsor type, and EUCTR → CTIS transitions |
| PIP Status, Result Reporting | EMA PIP/waiver decisions; results reported on completed trials |
| Country / Sponsor Comparison | Side-by-side comparison across dimensions; paediatric vs adult PDF |
| About | Sources, preprocessing report, status definitions, [CHANGELOG.md](CHANGELOG.md) |

- **Shared sidebar filters:** age group (`< 18 years` default), registration date, free text, substance, country, sponsor, status (`Not Authorised` excluded by default), register, phase, PIP, orphan, COVID-19, and MedDRA. Substance and sponsor filters match both normalised names and raw registry strings. Filter state is encoded in `?f=` URLs and JSON save/load.
- **Registry refresh:** default `update_data.R` updates CTIS only; EUCTR (quarterly resumable chunks via `data/done_chunks.txt`) and EUCTR result documents are opt-in.

## Quick start

Requires R ≥ 4.3, a browser `ctrdata` can drive (CTIS), and Pandoc + `xelatex` for PDF reports (`tinytex::install_tinytex()`). `www/preprocessing.html` has no Pandoc/Rmd dependency.

```r
install.packages(c(
  "shiny", "shinydashboard", "fresh", "shinycssloaders", "htmltools",
  "ctrdata", "nodbi", "RSQLite", "DBI", "jqr",
  "dplyr", "tidyr", "purrr", "tibble", "stringr", "stringi", "stringdist",
  "lubridate", "forcats", "ggplot2", "plotly", "leaflet", "scales", "eulerr",
  "DT", "jsonlite", "base64enc", "readr", "readxl", "writexl",
  "httr2", "rvest", "xml2", "openssl", "rmarkdown", "knitr"
))
```

```bash
Rscript -e "shiny::runApp(port = 3838)"      # serve existing trials_cache.rds

Rscript update_data.R                        # refresh CTIS
Rscript update_data.R --euctr                # + EUCTR (slow)
Rscript update_data.R --euctr-results        # + EUCTR result documents (slower)
Rscript rebuild_cache.R                      # cache, labels, www/preprocessing.html
Rscript helper_scripts/update_pip_decisions.R && Rscript rebuild_cache.R

# Smaller local dev database (~4 GB)
Rscript helper_scripts/create_local_test_db.R --target-gb=4 --output=./data/trials_local.sqlite
DB_PATH=./data/trials_local.sqlite CACHE_PATH=trials_cache_local.rds Rscript rebuild_cache.R
```

> **Dev safety:** `app.R` auto-rebuilds when `data/trials.sqlite` is newer than `trials_cache.rds`, mutating SQLite and logs in `data/`. On a dev machine, run the app or app tests via `tests/with_scratch_app.sh`.

**Docker:** `docker compose up -d`, then `docker compose exec app Rscript /app/update_data.R` and `... rebuild_cache.R`. Override `DB_PATH` / `CACHE_PATH` in `docker-compose.yml` for the all-ages dataset (Compose defaults still point at `pediatric_trials.*`).

## Data & normalisation

```text
update_data.R      EUCTR + CTIS -> data/trials.sqlite
rebuild_cache.R    trials.sqlite -> R/ data layer (no Shiny) -> trials_cache.rds
                   curation export -> sponsor & substance labels (regression-gated)
                   PIP helpers -> www/preprocessing.html
app.R startup      trials_cache.rds + label CSVs + live curation ledger -> UI
```

- **Normalisation:** Sponsors (canonical brand) and substances (canonical INN base; ~69% deterministic via ChEMBL + EMA EPAR) are resolved by 5-run consensus on UGent HPC (Qwen/llama.cpp; Anthropic API secondary). Nightlies run deterministic passes and queue new strings; a weekly HPC cycle resolves the queue.
- **Human precedence & regression gate:** Curation decisions (`decided_by = "human"`) always outrank pipeline labels and raw strings. Before writing label CSVs, a regression gate compares against frozen baselines and retains prior labels on any regression.
- **Detailed docs:**
  - Pipeline audit & field lineage: [preprocessing_report/README.md](preprocessing_report/README.md) (`www/preprocessing.html`)
  - Sponsor pipeline: [helper_scripts/sponsor_norm_pipeline/README.md](helper_scripts/sponsor_norm_pipeline/README.md)
  - Substance pipeline: [helper_scripts/substance_norm_pipeline_v2/README.md](helper_scripts/substance_norm_pipeline_v2/README.md)
  - Shared LLM / HPC layer: [helper_scripts/llm_norm/README.md](helper_scripts/llm_norm/README.md)
  - Human curation app: [curation_app/README.md](curation_app/README.md)
  - Nightly deploy & weekly HPC cycle: [nightly_update/README.md](nightly_update/README.md)

## Configuration

| Variable | Default | Purpose |
|---|---|---|
| `DB_PATH` / `DB_COLLECTION` | `./data/trials.sqlite` / `trials` | SQLite document store |
| `CACHE_PATH` | `trials_cache.rds` | Processed app cache |
| `DATA_DIR` | `./data` | Pipeline inputs and emitted label CSVs |
| `REFRESH_EUCTR` / `REFRESH_EUCTR_RESULTS` / `SKIP_CTIS` | `false` | `update_data.R` scope toggles |
| `RENDER_PREPROCESSING` | `auto` | Build `www/preprocessing.html` after cache rebuild |
| `SPONSOR_V2_DIR` / `SUBSTANCE_V2_DIR` | `config/*_norm_v2` | Mutable registries (outside git tree on server) |
| `LLM_BACKEND` | `hpc` (nightlies) | Set `claude` (+ `ANTHROPIC_API_KEY`) for Anthropic API |
| `HPC_CYCLE_ENABLED`, `HPC_SSH_HOST`, … | unset | Weekly HPC cycle ([nightly_update/README.md](nightly_update/README.md#variables-host)) |

Additional path overrides live in [R/config.R](R/config.R) and each pipeline's README.

## Code layout

```text
app.R                    Entry point: attaches packages, sources R/, wires ui & server
R/                       Dashboard code (explicit load order in R/load_all.R)
update_data.R            EUCTR/CTIS ingestion into SQLite
rebuild_cache.R          Offline cache build (data layer only), labels, preprocessing report
manifest.json            Posit Connect bundle manifest (MD5 checksums)
config/                  pip_decisions.csv, population_by_year.csv, sponsor/substance_norm_v2/
curation_app/            Separate reviewer Shiny app
helper_scripts/          llm_norm/, sponsor_norm_pipeline/, substance_norm_pipeline_v2/, helpers
nightly_update/          Nightly Posit deploy & weekly HPC cycle scripts
preprocessing_report/    Self-contained HTML audit generator (www/preprocessing.html)
rmarkdown/               PDF report templates (report.Rmd, comparison_report.Rmd)
tests/                   Unit, pipeline, curation, equivalence, and e2e tests
www/                     favicon.svg, generated preprocessing.html
```

Untracked/local: `data/` outputs, `HPC/` job configs, and local notes (`AGENTS/`, `PLANS/`, `LEGACY/`).

| `R/` group (`R/load_all.R`) | Role | Loaded by |
|---|---|---|
| `DATA_LAYER_FILES` (no Shiny) | Config, derivation, MedDRA, PIP, countries, labels, filter state, cache/startup | `app.R`, `rebuild_cache.R`, tests |
| `APP_LAYER_FILES` (core) | Theme (`Nord Light`), `APP_CSS`/JS, UI helpers, modal, sidebar, PDF reports | `app.R` |
| `APP_LAYER_FILES` (`mod_*.R`) | One module per tab (`<tab>_ui` / `<tab>_server`; `mod_compare.R` serves both comparisons) | `app.R` |

**Invariants:**
- `R/_disable_autoload.R` disables Shiny autoloading; `R/load_all.R` is the only loader.
- `R/` files load into `globalenv()`, while `app.R` evaluates in its own environment — pass data/tables as arguments (`tests/app_deploy_scope.R`).
- Every sourced file in `R/` must be listed in `manifest.json` with its current MD5; never add `shinytest2` or `chromote` (`tests/manifest_lists_sources.R`).
- Namespace all module IDs via `ns()`; keep sidebar filters and header JS inputs (`vb_click`, `nav_to_tab`, `preset_click`, `tabs`) un-namespaced for `?f=` compatibility (`tests/module_namespacing.R`).
- **Add a tab:** create `R/mod_<tab>.R` → register in `R/load_all.R` and `manifest.json` → wire in `app.R` → record moved IDs in `tests/fixtures/app_input_namespaces.csv`.

## Tests

| Suite | Entry points |
|---|---|
| Pre-push & static checks | `tests/no_secrets.sh`, `Rscript tests/app_deploy_scope.R`, `manifest_lists_sources.R`, `module_namespacing.R`, `app_startup_order.R` |
| Unit & report | `Rscript tests/filter_state.R`, `trial_filters.R`, `derive.R`, `sponsor_type.R`, `plt_layout.R`, `map_legend.R`, `preprocessing_report.R` |
| Normalisation & nightly | `Rscript tests/sponsor_*.R`, `substance_*.R`, `llm_hpc_consensus.R`, `tests/nightly_*.sh`, `tests/with_scratch_v2.sh tests/llm_hpc_roundtrip.sh` |
| Curation app | `Rscript tests/curation_*.R`, `field_spec_matches_cache.R` (see [curation_app/README.md](curation_app/README.md)) |
| App equivalence (scratch) | `tests/with_scratch_app.sh Rscript tests/app_load_equivalence.R`, `app_outputs_equivalence.R`, `app_update_messages.R` (plus opt-in `APP_REBUILD_EQUIV=1 ... app_rebuild_equivalence.R`) |
| Browser e2e (scratch) | `tests/with_scratch_app.sh Rscript tests/e2e/smoke.R` and `walkthrough.R` |

- **Scratch wrappers:** Run anything that loads `app.R` through `tests/with_scratch_app.sh` (and mutating pipeline checks through `tests/with_scratch_v2.sh`). Both run on copies and fail if real files change. Do not run with `SPONSOR_V2_DIR`, `SUBSTANCE_V2_DIR`, or `DATA_DIR` exported.
- **Equivalence baseline:** Compares against the commit in `tests/fixtures/app_baseline_ref.txt`; intentional output diffs go in `tests/fixtures/app_outputs_allowlist.txt`.
- **Browser e2e:** Requires dev-only `shinytest2`, `chromote`, Chrome, and a free local port (outside sandbox); only `smoke.R` exercises PDF/Excel exports.

## Known limitations

- Initial full EUCTR ingestion takes hours (longer with result documents).
- Cache invalidation uses file timestamps and `DATA_PROCESSING_VERSION`; delete `trials_cache.rds` when testing data-prep edits without bumping the version.
- Regression baselines are tied to the corpus vintage they were frozen from; re-freeze after regenerating raw exports.
- Newly seen sponsor/substance strings display raw names for up to a week until the HPC cycle runs.
- Data-quality and register-harmonisation caveats (CTIS country parsing, EUCTR/CTIS MedDRA conflicts, multi-phase strings, title deduplication, Anthropic bio-safety overrides) are documented in `www/preprocessing.html`.

## Attribution & licence

Trial data from EMA's [EUCTR](https://www.clinicaltrialsregister.eu) and [CTIS](https://euclinicaltrials.eu) via [`ctrdata`](https://cran.r-project.org/package=ctrdata). MedDRA terminology is property of ICH and used as provided by the registries under their public data policies. Released under the [MIT License](LICENSE).
