# Filter-state fixtures

Real filter states recorded from the dashboard in headless Chrome by
`tests/e2e/smoke.R` (section 10), for backward-compatibility tests: after the
refactor, old shared links and old saved filter files must still restore.

Recorded 2026-12-15 at commit `5e10404` (branch `refactor-app`, before Phase 1;
app.R is the same at `54cd004`), with `trials_cache.rds` (50,506 trials) through
`tests/with_scratch_app.sh`.

Each state has two files:

- `<name>.url.txt`: the `?f=` query string the app wrote into the address bar
  (base64 of the filter JSON, 1 s after the last filter change);
- `<name>.json`: the file the sidebar's Tools > Save button (`dl_filters`)
  downloaded in the same session.

Both are keyed on the sidebar input ids. Empty selections appear as `{}`.

| name | what was set | trials then |
|---|---|---|
| `multi_sponsor` | Sponsor: GSK, Novartis, Roche | 174 |
| `countries` | Country: Belgium, Netherlands, Croatia | 2,215 |
| `date_text` | First registration 2015-01-01 to 2020-12-31, free text "leukaemia" | 66 |
| `adult_ctis` | Age group "≥ 18 years", register CTIS only | 10,592 |

Every other filter is at its default. Note that a default `date_range` holds the
recording day (`2026-12-15`) as its end date, not "today".

Re-record (overwrites these files) with:

    RECORD_FILTER_FIXTURES=1 tests/with_scratch_app.sh Rscript tests/e2e/smoke.R

Only re-record on purpose: the point of the files is that they are old.
