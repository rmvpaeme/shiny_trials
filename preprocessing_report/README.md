# preprocessing_report — Pipeline Transparency & Audit Generator

Generates the self-contained `www/preprocessing.html` report served from the dashboard's **About** tab, without R Markdown, Pandoc, or external CDN dependencies.

## Architecture

| File | Role |
|---|---|
| `collect_data.R` | Pure read-only R collector. Reads `trials_cache.rds`, optional `data/trials.sqlite` (`SQLITE_RO`), `data/pipeline_build_stats.json`, normalisation logs, v2 sponsor/substance registries, vaccine/override rules, curation outputs, and `curation_app/R/field_spec.R`. Compresses the five full normalisation logs and both review queues with standard RFC 1952 gzip (`gzfile()`) + base64. |
| `build.R` | CLI and callable entrypoint (`build_preprocessing_report()`). Serialises the collected audit list to JSON and inlines `styles.css`, `app.js`, and the JSON payload into `template.html`. |
| `template.html` | Semantic HTML5 layout with left navigation rail, provenance bar, nine audit sections, print header, and Print/JSON actions. |
| `styles.css` | Nord Light theme matching `R/theme.R`, responsive layout, and `@media print` stylesheet. |
| `app.js` | Vanilla ES6 renderer: interactive SVG architecture diagrams, vector SVG charts with hover tooltips, worked trial trace viewer, client-side searchable/sortable/CSV-exportable tables, and lazy `DecompressionStream("gzip")` decoder for the full mapping explorers. |

## Usage

```bash
# Standard build (full embedded gzipped logs, ~2 MB self-contained HTML)
Rscript preprocessing_report/build.R

# Custom output path or compact build (omits full gzipped lookup logs)
Rscript preprocessing_report/build.R --output=www/preprocessing.html
Rscript preprocessing_report/build.R --compact --output=/tmp/preprocessing_compact.html

# Also emit machine-readable audit summary JSON
Rscript preprocessing_report/build.R --json-out=/tmp/audit_summary.json
```

## Environment Variables

All paths respect the same environment overrides used by `app.R`, `rebuild_cache.R`, and the v2 pipelines:

- `CACHE_PATH` (default `trials_cache.rds`)
- `DB_PATH` (default `data/trials.sqlite`)
- `DATA_DIR` (default `dirname(DB_PATH)` or `data`)
- `SPONSOR_V2_DIR` (default `config/sponsor_norm_v2`)
- `SUBSTANCE_V2_DIR` (default `config/substance_norm_v2`)
- `TRIAL_OVERRIDES_PATH` (default `<DATA_DIR>/trial_overrides.csv`)
- `REVIEW_LEDGER_PATH` (default `config/review_ledger/review_decisions.csv`)
- `PIP_DECISIONS_PATH` (default `config/pip_decisions.csv`)
- `POPULATION_BY_YEAR_PATH` (default `config/population_by_year.csv`)
- `FIELD_SPEC_PATH` (default `curation_app/R/field_spec.R`)

## Tests

```bash
Rscript tests/preprocessing_report.R
```
