# Changelog

## Unreleased — 2026-12-20 (preprocessing & PDF report rework)

`www/preprocessing.html` was rebuilt from the ground up as a self-contained
interactive pipeline transparency and audit report, replacing
`rmarkdown/preprocessing.Rmd` (moved with `sponsor_normalisation_pipeline.dot`
and `.png` to `LEGACY/2026-12-20_preprocessing_rmd/`). Generating the HTML
report no longer depends on R Markdown, Pandoc, or `kableExtra`, and adds no
new R package dependencies. Both PDF report templates (`rmarkdown/report.Rmd`
and `rmarkdown/comparison_report.Rmd`) were also reworked in R Markdown
(XeLaTeX) with shared layout/helper partials (`rmarkdown/preamble.tex`,
`rmarkdown/_common.R`) and aligned to the v0.25 dashboard data definitions.

### For users

- **Reworked PDF summary and comparison reports (`report.Rmd`, `comparison_report.Rmd`).**
  - Fixed six-category trial status handling (`Ongoing`, `Completed`, `Withdrawn`,
    `Not Authorised`, `Administrative`, `Unknown`), preventing `Withdrawn`,
    `Not Authorised`, and `Administrative` from dropping to `NA` in
    `comparison_report.Rmd` or rendering uncoloured in `report.Rmd`.
  - Switched Top Sponsors charts and tables in both reports from raw
    `sponsor_name` to v2 normalised `sponsor_label` via `sponsor_long()`
    (multi-sponsor trials counted once per sponsor), retained `Unknown` in
    three-group sponsor type charts (`Industry`, `Non-commercial`, `Unknown`)
    matching `R/theme.R`, aligned `report.Rmd`'s annual registration bar chart
    to `analysis_register`, and aligned `comparison_report.Rmd`'s decision-lag
    trend to `analysis_year`.
  - Added executive KPI callout strips, a publication-style **Table 1** in
    `comparison_report.Rmd` (Paediatric vs. Adult with absolute percentage-point
    and median/ratio differences plus a `Paediatric & Adult` reference column,
    no p-values), Eurostat year-matched population-normalised country rates,
    non-EEA footprint (`has_non_eea_sites`), decision time by sponsor type, and
    CTIS multinational decision spread (`decision_date_spread_days`).
  - Added `Age Group` and `COVID-19` to the wrapped Applied Filters table,
    removed the stale paediatric-only footer claim in `report.Rmd`, fixed
    double-escaped LaTeX `\&`/`\%` caption artifacts, and added Nord-styled
    running headers/footers and section headings.
- **End-to-end pipeline transparency (`preprocessing.html`).** The report now
  documents and audits every stage from registry ingestion (`update_data.R`)
  through SQLite cleanup, multi-pass deduplication, deterministic field
  harmonisation, sponsor v2 and substance v2 + vaccine normalisation, human
  curation (`curation_app/`), and runtime label attachment, with clickable
  inline SVG architecture diagrams (overall pipeline, sponsor v2, substance v2).
- **Field lineage matrix and worked trial traces.** A searchable lineage table
  driven directly from `curation_app/R/field_spec.R` pairs every dashboard
  field with its EUCTR/CTIS raw columns, transformation rule, curation route,
  and per-register completeness. Five representative trials from the live cache
  can be inspected side-by-side from raw registry values to final dashboard
  output with direct registry links.
- **Full searchable mapping explorers in a smaller file.** All five full
  normalisation logs (`sponsor`, `substance`, `country`, `meddra_term`,
  `organ_class`) and both review queues (75,823 rows total) are embedded using
  standard RFC 1952 gzip + base64 and lazily decoded in-browser via
  `DecompressionStream("gzip")`, with instant search, filtering, sorting, and
  CSV export. Replacing base64 ggplot PNGs and DataTables bundles with vector
  SVG charts and vanilla JS reduced `www/preprocessing.html` from 11.0 MB to
  2.1 MB with zero external CDN requests and a print/PDF stylesheet.
- **Rebuilt data quality scorecard.** Fixed stale and duplicate checks (removed
  the duplicate `canonical_trial_id` row and obsolete `status == "Other"` check,
  coloured all six status categories, separated corroborated residual duplicates
  via `find_residual_duplicates()` from benign title-only overlaps, and added
  checks for cache freshness, nightly/HPC failure sentinels, negative decision
  lags, and sponsor/substance backlogs).

### For maintainers

- **Shared PDF report layer (`rmarkdown/_common.R`, `rmarkdown/preamble.tex`).**
  Removed ~300 lines of duplicated palette, theme, table, and LaTeX boilerplate
  across `report.Rmd` and `comparison_report.Rmd`; bridged directly to
  `R/labels.R`, `R/choices.R`, `R/derive.R`, and `R/countries.R` inside the
  isolated knit environment; replaced `rowwise()` string counting with
  vectorised `split_count()`. Updated `R/filters.R` (`age_group` in
  `report_filter_values()`), `R/ui_helpers.R` and `R/reports.R` (`xelatex`
  engine check matching the `.Rmd` headers), `Dockerfile` (`texlive-xetex`),
  `manifest.json`, and added `tests/rmd_reports.R`.

- **New `preprocessing_report/` module:** `collect_data.R` (read-only collector
  honouring `CACHE_PATH`, `DB_PATH`, `DATA_DIR`, `SPONSOR_V2_DIR`,
  `SUBSTANCE_V2_DIR`, `TRIAL_OVERRIDES_PATH`, `REVIEW_LEDGER_PATH`,
  `PIP_DECISIONS_PATH`, `POPULATION_BY_YEAR_PATH`, and `FIELD_SPEC_PATH` —
  fixing the server-side bug where `preprocessing.Rmd` read `main`'s frozen
  `config/` instead of live `$SPONSOR_V2_DIR` / `$SUBSTANCE_V2_DIR`),
  `build.R` (supports `--output=`, `--compact`, `--json-out=`),
  `template.html`, `styles.css`, `app.js`, and `README.md`.
- **Exact deduplication build counters.** `prepare_trial_data()` in
  `R/data_prep.R` now writes a `data/pipeline_build_stats.json` sidecar with
  per-pass cleanup, swap, and drop counts without changing `trials_cache.rds`.
  Added `data/pipeline_build_stats.json` to `GENERATED_FILES` in both
  `nightly_update/nightly_deploy_posit.sh` and
  `nightly_update/nightly_deploy_posit_local.sh`, wired `preprocessing_report/`
  into `rebuild_cache.R` and `Dockerfile`, and added `tests/preprocessing_report.R`.

---

## Unreleased — 2026-12-20 (UI revision, version stays v0.25.0-beta)

A revision of every UI element of the dashboard, to make it consistent and to
remove the layers of styling that had built up. The data, filters and numbers
are unchanged.

### For users

- **One look across all tabs.** Every box has the same header colour (box
  colours used to vary at random between blue, teal, orange and green without
  meaning anything); plots have two standard heights (half and full width);
  boxes in one row are equally tall; intro lines, empty states ("No ... for the
  current filters."), axis titles ("Number of trials"), hover labels and
  legends (below each chart) follow one pattern. The spinner uses the theme
  colour.
- **Colours.** The AdminLTE blue that was left in the filter chips, badges,
  sidebar tabs, section headers and the single-country toggle is replaced by
  the Nord palette. The About tab's status table now uses the same status
  colours as the charts (Completed was blue there, yellow in every chart).
- **Sidebar.** One "Compare paediatric vs adult" button (the Tools tab had a
  second copy); the one-option Appearance picker is gone; filter groups have
  a chevron instead of "(click to expand)"; the age group sits in the first
  group, "Age, Search & Date", and counts in its badge; labels are sentence
  case. Menu: "Phase Analytics" is now "Trial Phases", "PIP Analysis" is "PIP
  Status", and every item has its own icon.
- **Data Explorer** opens sorted by decision date, newest first, with a wide
  Title column (the sort and the width pointed at the PIP and Transition
  EudraCT columns).
- **Top-N charts** (organ classes, conditions, substances, sponsors, first year
  of a substance) grow with the number of bars shown, up to 50 (27 for organ
  classes, the number of MedDRA classes); the slider is "Number shown" on
  every tab.
- **Smaller fixes.** Phase completion uses the phase colours; Geography says
  it shows the top 30 countries; the PIP decision table says to pick a
  compound instead of staying blank; the Overview has an Active Substances
  card; the About tab lists the current filters and only the latest changelog
  entry; trial lists drop an empty DataTables toolbar slot.

### For maintainers

- `APP_CSS` (`R/ui_assets.R`) is the one stylesheet. It replaces
  `PRE_THEME_CSS`, `KPI_PRESET_CSS`, `FILTER_SIDEBAR_CSS`,
  `LOADING_OVERLAY_CSS`, `generate_supplement_css()`, `SIDEBAR_SUBMENU_CSS`
  and `NORD_LIGHT_SUPPLEMENT`; its colours are `--nord-*` custom properties
  written from `THEMES[["Nord Light"]]`. The fresh theme and `APP_CSS` load
  statically in `<head>`; `active_theme_ui()`, `output$active_theme`,
  `input$theme_select`, the sidebar-pinning script and the `app-theme-ready`
  event are removed.
- New helpers in `R/ui_helpers.R`: `dash_box()`, `plot_out()`, `table_out()`,
  `map_out()`, `download_btn()`, `section_header()`, `bar_height()`,
  `alpha_col()`. `help_box()` takes `size`/`warn`; `empty_plotly()` uses theme
  colours. `plt_layout_args()` gives every chart a horizontal legend below it
  by default; `plt_layout()` sets `responsive = TRUE`.
- `output$dl_comparison_report` is removed (the sidebar's
  `dl_comparison_report_sidebar` stays). The Therapeutic Areas and Active
  Substances charts are created in `renderUI` (`plot_organ_ui`,
  `plot_term_ui`, `plot_top_substances_ui`, `plot_substance_debut_ui`).
- `tests/module_namespacing.R` checks the new output wrappers' ids;
  `tests/plt_layout.R` checks the default legend; the equivalence-test
  baseline moves to the UI-revision commit.

---

## v0.25.0-beta — 2026-12-17 (dashboard refactor)

`app.R` was one file of about 7,500 lines (7,260 once dead code was removed).
It is now a 262-line file that attaches the packages, loads `R/`, and wires the
page together. The code lives in `R/`: a data layer (no Shiny) that
`rebuild_cache.R` also uses, an app layer (theme, sidebar, reports, shared UI
helpers), and one Shiny module per tab. Apart from the fixes listed first, the
dashboard behaves as before: its startup load, every output and every input
update it sends were compared with the pinned commit 536e325 (after the fixes)
and are identical.

This ships together with the HPC normalisation work (next entry) as v0.25. It
is a beta: the branch has not reached `main`. The version lines in the app,
the About tab and the README read v0.25.0-beta. `DATA_PROCESSING_VERSION` is
unchanged, so no cache rebuild.

### For users

- **Sponsor-type charts show Industry / Non-commercial / Unknown.**
  `sponsor_type` holds the sponsor pipeline's ten lowercase types (plus
  missing, and title-case "Academic"/"Industry" in a legacy cache), but six
  charts assumed the two title-case values: palettes matched nothing, bars
  were empty and legends listed raw types. `sponsor_type_group()`
  (case-insensitive; `industry` → Industry; missing, blank and `unknown` →
  Unknown; anything else → Non-commercial) now feeds Trial Phase, Completion
  Rate and Days to Decision by Sponsor Type, the Country Comparison sponsor
  chart, Result Reporting by Sponsor Type and Top Sponsors. Missing types are
  shown as Unknown instead of being dropped, and Top Sponsors takes each
  sponsor's most common group (it used a colour that did not exist for
  Unknown). Chart Builder, the Data Explorer and the compliance tables show
  readable labels for the ten types ("Cooperative group"); every download keeps
  the raw value. The compliance KPI cards use the same rule.
  `tests/sponsor_type.R`.
- **Chart axis titles, tick spacing, ranges and legend positions show.** The
  theme helper `plt_layout()` passed its own `xaxis`/`yaxis`/`legend` to
  `plotly::layout()` next to the chart's, and plotly keeps the first of two
  same-named arguments, so every chart lost its axis titles, `dtick`,
  `tickformat`, `range` and horizontal legend. The chart's settings are now
  merged over the theme's (`utils::modifyList`). With legends below the charts,
  the "provisional" year label sits inside the shaded band (it ran into the
  mode bar) and Migration Timeline keeps room for its right axis.
  `tests/plt_layout.R`.
- **Sidebar filters match the chosen values literally.** The organ class,
  condition, country and phase filters built a regex from the selections, so
  "Neoplasms benign, malignant and unspecified (incl cysts and polyps)"
  matched no trial (the parentheses are a regex group) and "Ireland" also
  matched "Northern Ireland". A selection is now matched as a whole value
  against the " / "-separated values of its column (`matches_any_value()`).
  `tests/trial_filters.R`.
- **A free-text search that is not a valid pattern no longer empties the
  dashboard.** The search box takes a case-insensitive regular expression, as
  before: `asthma|eczema` finds either word. Text that is not a valid
  expression, such as an unmatched "(" or "[" or a leading "+", used to stop
  the filter with a regex error; it is now searched as plain text
  (`text_search_pattern()` in `R/filters.R`). A valid expression is always
  read as one, so `[x]` means "an x", not the three characters.
- **Chart Builder's per-million checkbox stays ticked.** It is rendered again
  whenever the X axis, grouping or age group changes, and always came back
  unticked; it now keeps its current value.
- **Sponsors and products come back from a shared link or a filter file.** The
  six data-driven sidebar boxes search their choices on the server; each update
  clears the box and replaces the server's copy of the choices, and returns the
  selection only if it was passed in that same update (otherwise only the
  first 1,000 choices). Restoring re-ran the choices observer once with the
  selection and once more without it, so the sponsor and product boxes
  (thousands of choices) came back empty; the same observer also re-ran when
  Chart Builder's axes were first set, wiping selections and the date range.
  The observer now runs once per data load, and a restore sends each box its
  choices and selection in one update, including a sponsor that is only the
  second sponsor of a joint trial.
- **A restored date range stays.** The default range (earliest registration to
  today) was set by the choices observer, which ran again after a restore and
  overwrote the restored range. The default is now set once, in the same
  observer as the link restore and before it; a link recorded on an earlier
  day keeps its end date.
- **"Download PDF" works again.** The report's active-substance chart selected
  a `year` column that the cache no longer has (since v0.22.4 it carries only
  `analysis_year`), so the render stopped and the download answered 404. Its
  Top Sponsors table counted (sponsor, type) pairs, so a sponsor whose trials
  carry more than one type appeared twice and the chart's factor levels
  clashed; it now has one row per sponsor with the most common known type.
- **The "Search & Date" badge is empty with default filters.** It compared the
  start date with 2004-01-01, while the default start is the earliest
  registration date in the data, so it always showed 1. The badge, the
  active-filter chips and "Reset all" now use one `default_date_range()`. The
  `?f=` and saved-filter format is unchanged.
- **The map legend shows ranges ("500 – 1,000").** leaflet's continuous legend
  right-aligns its labels with widths measured before the legend gets its own
  wider font, so longer labels slid over the tick marks and read "-1,000". The
  map now draws a binned legend: rounded ranges, each with the circle palette's
  colour for its midpoint. `tests/map_legend.R`.

Also on this branch, before any refactoring: the dashboard started with no
data. `SPONSOR_SEP` was defined below the data load that needs it, so the load
failed inside its `tryCatch` (and a cache rebuild failed the same way). The
constant now sits with the other configuration; `tests/app_startup_order.R`
checks, without running the app, that nothing `app.R` executes while it is
sourced uses a name assigned further down.

### Removed

- **Ten charts that no tab displayed.** `plot_cumulative`, `plot_status_pie`,
  `plot_yearly`, `plot_register`, `plot_substance_register`,
  `plot_substance_age`, `plot_substance_condition`, `plot_timeline_q`,
  `plot_sponsor_top` and `plot_sponsor` had a server output but no element in
  the UI. They are deleted, with `gg_theme()`, which only `plot_cumulative`
  used.
- **The "lazy tab rendering" block.** It set `suspendWhenHidden = TRUE` on a
  hard-coded list of about 80 output ids. That is Shiny's default, so it
  changed nothing, and `outputOptions()` stops with an error for an id that is
  not a defined output, so removing or renaming any listed output broke every
  session.
- **Code that could never run.** The theme selector offers only "Nord Light"
  and neither a `?f=` link nor a saved filter file carries a theme, so the
  "Nord" and "Default" palettes, their `fresh` theme and supplement CSS, and
  the "Nord" branch of the theme switch are gone; "Nord Light" renders
  byte-identically. Also removed: `generate_css_DELETED()`, a commented-out
  `normalize_sponsor_name_legacy()`, and `library(stringdist)`, which had no
  call site in the dashboard. `stringdist` stays in `manifest.json` because
  `ctrdata` imports it.
- **Retired files (repo cleanup, 2026-12-19).** Nothing live read any of
  these; local copies are in the gitignored `LEGACY/2026-12-19/`, and each is
  recoverable with `git show 2ceabf6:<path>`. The v1 sponsor matcher
  (`helper_scripts/sponsor_norm_pipeline/normalise_sponsors.R`,
  `derive_sponsor_canonical.R`), its config `config/sponsor_norm_pipeline/`,
  and `tests/derivation/` (already broken: it sourced v1 substance scripts that
  no longer exist). `helper_scripts/clean_db.R`: do not run it from history, it
  deletes EUCTR `-3RD` rows without recording their ids, which
  `prepare_trial_data()` now does safely on every rebuild (its fourth step,
  deleting records without a `ctrname`, is retired with it). The unused map
  geometry `data/world_countries.rds`, the old mint-cache copy
  `config/sponsor_norm_v2/archive/B_mint_clusters_v1.csv` (every row is in the
  live cache), and the two v1 gold fixtures
  `tests/fixtures/{sponsor,substance}_normalisation_gold.csv`.
  `trials_cache_small.rds` and `config/substance_norm_v2/N_nightly_runs.csv`
  are no longer tracked (local files, now gitignored). `rebuild_cache.R` loses
  its unused `run_pipeline()`, `manifest.json` no longer lists
  `pediatric_trials_cache.rds` (a file that exists nowhere), and comments and
  messages that named v1 scripts now name the current ones.

### How the code is organised

- **One load path.** `R/load_all.R` lists the data-layer files
  (`DATA_LAYER_FILES`) and the app-layer files (`APP_LAYER_FILES`) in load
  order, and `source_files()` loads them with plain `source()` into globalenv.
  `R/_disable_autoload.R` stops Shiny from also sourcing `R/*.R`
  alphabetically before `app.R` has attached its packages; `R/derive.R` is
  now loaded once (it was loaded by Shiny and again by `app.R`). A file in
  `R/` that is in neither list is not loaded.
- **The scoping rule.** `app.R`'s own top level is not globalenv (Shiny and
  Posit evaluate it in an environment of its own), so a function in `R/`
  cannot see what `app.R` assigns. `load_app_state()` (`R/startup.R`) runs the
  trial load, the review queue and the two alias tables with the same messages
  and fallbacks and returns them as a list; `app.R` keeps them as
  `trials_data`, `sponsor_review_queue`, `SPONSOR_ALIASES` and
  `SUBSTANCE_ALIASES` and passes them on. `chart_dimension_choices()`,
  `sponsor_filter_choices()` and `substance_filter_choices()` take the data and
  the alias lookup as required arguments instead of defaulting to those
  globals.
- **Data layer, moved verbatim.** `R/config.R` (paths, status choices,
  `DATA_PROCESSING_VERSION`, `SPONSOR_SEP`, the field spec), `R/derive.R`,
  `R/meddra.R` (CTIS organ-class lookup, MedDRA term cleaning), `R/pip.R`
  (PIP substance matching and indexes), `R/countries.R` (country lookup,
  coordinates, population tables, member-state cleaning), `R/labels.R`
  (sponsor-label precedence, sponsor-type groups, per-trial overrides and
  their deny list, review queue), `R/choices.R` (filter choices, literal value
  matching, `sponsor_long()`, search aliases, Chart Builder dimensions),
  `R/filters.R`, `R/data_prep.R` (`prepare_trial_data()` and its helpers),
  `R/cache.R` (`cache_is_valid()`, `load_trial_data()` with the stale-cache
  path) and `R/startup.R`.
- **The filter state.** `R/filters.R` holds the pure functions moved out of
  `server`: `has_filter_values()`, `first_filter_value()`,
  `apply_trial_filters()`, `report_filter_values()`. New: `FILTER_KEYS` (the
  sidebar input ids a filter state is keyed on) and `encode_filter_state()` /
  `decode_filter_state()`, the `?f=` link's base64 JSON, taken from the server
  code without changing the format.
- **App layer.**
  - `R/theme.R`: the palette (`THEMES`), the fresh AdminLTE theme and
    supplement CSS, the sponsor-type palettes, `map_legend_bins()`,
    `plt_layout_args()`, plus `active_theme_ui()` (what
    `output$active_theme` renders) and `chart_helpers(tc)`, which builds the
    per-theme plot helpers (`plt_layout`, `provisional_shape`/`_note`, status,
    register and phase palettes) as one list that every tab receives as `th`.
    The root server no longer copies six of these out of `th` for itself.
  - `R/trial_modal.R`: `trial_detail_ct()`, `trial_value_table()`,
    `trial_status_table()`, `trial_detail_modal()` and the dashboard's field
    list (`DASHBOARD_FIELD_SPEC`).
  - `R/ui_assets.R`: the six inline CSS and JavaScript blocks of the page
    (first-paint colours, KPI and preset cards, the header click handlers, the
    loading overlay's CSS and script, the sidebar filter styles) as constants.
  - `R/sidebar.R`: `sidebar_ui()` (filter input ids unchanged, not
    namespaced); `filters_server()`, a plain function on the root session that
    owns the sidebar filters (single-country toggle, data-driven choices,
    `?f=` restore and rewrite, the trial count bar and "Include them", badges,
    chips, "Reset all", `data_info`) and returns `filt`, the filter state,
    `restore()`, `reset()`, a new `set_filters()` for partial updates, and the
    age-group, sponsor and country selections; `nav_server()` for the KPI
    cards, quick-start cards and presets, which changes filters only through
    `reset()`/`set_filters()` and the tab only through `go_to_tab()`. The
    filter file Save/Load handlers stay in `server`, so no observer registers
    ahead of the ones it used to follow.
  - `R/reports.R`: `reports_server()` defines `dl_report` and the two
    comparison-report downloads. It gets the trial table, the filters and the
    Chart Builder's data and chart type as arguments, read only when a report
    is downloaded.
  - `R/ui_helpers.R`, shared by several tabs: `help_box()` (the "select
    something first" panels), `kpi_card()` (Overview and Result Reporting KPI
    cards; literal DOM ids kept), `ct_link_html()` (register links in five
    trial tables; downloads still write the plain `CT_number`),
    `empty_plotly()` (15 "no data" charts; the two Result Reporting ones are
    left as they were), `dt_compact()` (row names off and the compact striped
    class for the twelve DT tables) and `find_pdflatex()` (both PDF reports;
    the PATH is restored on exit).
- **One Shiny module per tab,** `R/mod_<tab>.R` with `<tab>_ui(id)` and
  `<tab>_server(id, ...)`: About, Therapeutic Areas, Geography, Phase
  Analytics, PIP Analysis, Active Substances, General Statistics, Register
  Migration, Result Reporting (`compliance`), Data Explorer, Overview, Map,
  Chart Builder and Sponsors, each moved verbatim. What a tab needs from
  outside is an argument: `filt`, `th`, and where needed the trial table as
  `data()`, the age group, the sponsor selection or the open tab (these were
  `rv$data`, `input$age_group_filter`, `input$sponsor_filter` and
  `input$tabs`). Redundant `req(rv$data)` guards were dropped (`filt()`
  already requires the data). Chart Builder now sends the update of its two
  axis menus itself (the sidebar's choices observer used to), with the same
  messages in the same order, and returns its data and chart type for the PDF
  report.
- **The two comparison tabs are one module,** `R/mod_compare.R`, called as
  `"sponsor_compare"` and `"country_compare"`. What differs between them is
  data in `COMPARE_SPECS`: the column the selection is matched in and how the
  selected trials are found (sponsors through `sponsor_long()`, countries by
  splitting `Member_state`), texts and icon, the one plot only each tab has,
  the box layout and the old output ids.
- **Ids.** Every module input and output id now carries its tab's prefix
  (`overview-recent_trials_table`, `map-eu_map`,
  `sponsor_compare-compare_pct`); ids made in `renderUI` or a DT callback use
  `session$ns`, and a module `conditionalPanel()` passes `ns = ns`. The
  sidebar filters and the four root inputs the header JavaScript sets
  (`vb_click`, `nav_to_tab`, `preset_click`, `tabs`) stay un-namespaced, so
  `?f=` links and saved filter files are unchanged. The KPI, quick-start and
  example-question cards keep their DOM ids; the small-screen CSS names the
  new KPI strip ids (`overview-kpi_strip`,
  `compliance-kpi_strip_compliance`). Downloads keep their file names,
  columns and raw values.

### For operators

- **`rebuild_cache.R` no longer sources `app.R`.** It attaches ctrdata,
  dplyr, tidyr, stringr and lubridate, loads the data layer
  (`source_files(DATA_LAYER_FILES)`) and runs `load_trial_data()` in the same
  `tryCatch`, so the nightly no longer loads Shiny, plotly and leaflet or
  builds the UI and server. The decision tree (current cache, stale cache
  without a database, rebuild, no data) and every file written are unchanged.
  The nightly log loses the review-queue and alias-count lines, which only
  the app needs.
- **`manifest.json` lists every file `app.R` sources:** each `R/` file,
  `R/_disable_autoload.R` and `config/population_by_year.csv` (its stale
  `R/derive.R` checksum was refreshed). A new `R/` file that is not listed
  there is not bundled by Posit. shinytest2 and chromote are dev-only and stay
  out of it.
- **The Docker image carries what `app.R` sources.** The `Dockerfile` copies
  `R/`, `curation_app/R/field_spec.R` (missing before, so the image could not
  start the app) and `config/population_by_year.csv` (without it per-million
  rates fell back to the static `EU_CHILD_POP` snapshot).
- **The old shinyapps.io deploy scripts are archived.** `nightly_deploy.sh`
  and `nightly_deploy_docker.sh` moved to `nightly_update/archive/` and the
  Dockerfile no longer copies the first into the image. They copy only
  `app.R`, the report templates and the caches into `deploy/`, so they cannot
  deploy this code (they were incomplete before as well). The dashboard is
  deployed by `nightly_deploy_posit.sh`, which publishes the `deploy` branch
  that Posit Connect Cloud deploys from.

### Tests

- **`tests/with_scratch_app.sh`** runs anything that loads the dashboard
  against copies of its data and fails if real files changed. A plain
  `source("app.R")` or `runApp()` next to a database newer than the cache
  rebuilds the cache and deletes rows from the database.
- **Equivalence with a pinned commit** (`tests/fixtures/app_baseline_ref.txt`,
  536e325), run through the wrapper with `APP_EQUIV_SET=quick|full`:
  `tests/app_load_equivalence.R` compares the startup load (trial table, alias
  tables, review queue, load messages) in data scenarios from "no sidecar
  files" to ledger, override and legacy-cache variants;
  `tests/app_outputs_equivalence.R` runs both servers under
  `shiny::testServer` for a set of filter fixtures and compares every output
  (plotly/leaflet JSON, HTML, text downloads) and the data frames and
  `selection` handed to `DT::datatable()`; `tests/app_update_messages.R`
  compares every input update the server sends at startup, from each recorded
  `?f=` link, after the KPI cards, presets, "Include them", "Reset all" and
  each recorded filter file. Module ids are mapped back to the old ids through
  `tests/fixtures/app_input_namespaces.csv`. Intended differences go into
  `tests/fixtures/app_outputs_allowlist.txt`, which fails when an entry stops
  differing; it is empty.
- **`tests/app_rebuild_equivalence.R`** (slow, opt-in with
  `APP_REBUILD_EQUIV=1`, only through the wrapper) rebuilds the cache from
  scratch copies of `data/trials_small.sqlite` twice with the baseline and
  once with the working tree's `rebuild_cache.R`, and compares caches and logs
  (values, not row positions, which shift with the trial set).
- **Browser tests** (dev-only shinytest2 + chromote, Chrome, outside the Claude
  Code sandbox, through the wrapper): `tests/e2e/smoke.R` drives every tab,
  filter links, saved filters, both compare tabs, the trial modal, the click
  handlers and the downloads, finding elements by tab name, text, class or id
  suffix; `tests/e2e/walkthrough.R` saves one screenshot per tab.
  `tests/fixtures/filter_state/` holds links and filter files written before
  the refactor, which must keep restoring.
- **Static checks that load no app:** `tests/app_deploy_scope.R` (every `R/`
  file is in a layer list, no `R/` function reads a name assigned only in
  `app.R` or inside `server()`, the data layer works from a scope that is not
  globalenv and loads without Shiny, `rebuild_cache.R` does not source
  `app.R`); `tests/manifest_lists_sources.R` (every sourced file in
  `manifest.json` with its current checksum, no shinytest2/chromote);
  `tests/module_namespacing.R` (every module id goes through `ns()` /
  `session$ns`, module `conditionalPanel()`s pass `ns = ns`, JavaScript sets no
  un-namespaced input but the four root ones, `app.R` gives each module's UI
  and server the same id, and every `#id` selector in `R/ui_assets.R` and
  `R/theme.R` names an existing id); `tests/filter_state.R` (recorded links
  and files decode to the same state and re-encode byte for byte, an old link
  without the newer keys still decodes, `FILTER_KEYS` is what the server
  writes); and the unit tests named with each fix above. The tests that parsed
  `app.R` for definitions read `R/` too
  (`tests/helpers/app_defs.R::app_source_files()`), and
  `tests/trial_overrides.R` refuses to run when it cannot find
  `DATA_PROCESSING_VERSION`.

### Verified, and not

All static and unit tests, the full load, output and update-message
equivalence (zero differences against 536e325, empty allowlist) and the browser
smoke test pass. The rebuild comparison was run on scratch copies of
`data/trials_small.sqlite`: values match the baseline on every trial where two
baseline rebuilds agree; the trial set itself differs by 3–4 trials between
any two rebuilds, baseline or not (the rebuild was already not deterministic).
Not verified: the nightly inside the server's Docker container, and the Posit
publish.

### Known open issues

- Chart Builder with the same variable for X and Group: its summary table fails
  with "Names must be unique" (also before the refactor).
- About 11,900 trials have no sponsor type and show as Unknown; some
  well-known sponsors appear as Unknown under unnormalised name variants. This
  is for the normalisation (HPC rebuild), not the dashboard.
- No browser check covers restoring a link whose sponsor is only the second
  sponsor of a joint trial: the current labels file has no split sponsors.
- The equivalence tests map module ids back to the old ids, so a forgotten
  `ns()` is caught only by `tests/module_namespacing.R` and the browser smoke
  test. The PDF reports and the Excel download are exercised only by the smoke
  test.
- `tests/curation_trials.R` fails by default on the old
  `trials_cache_local.rds`; it passes with `CACHE_TEST=trials_cache.rds`.
- The `manifest.json` checksums of `app.R`, the Rmd templates and the generated
  files are stale and not checked (as before the refactor).
- The browser tests cannot run inside the Claude Code sandbox: processx is
  blocked there, and the error says, misleadingly, that shinytest2 is not
  installed.

## v0.25.0-beta — 2026-12-17 (normalisation on the UGent HPC)

- **The model passes can run on the UGent HPC.** Every sponsor and substance
  pass gains `--hpc-export=<tag>` / `--hpc-import=<tag>`. Qwen3.8-Flash-Next
  (llama.cpp) answers each request five times; `consensus.R` combines the
  answers by a vote (at least 3 of 5) and feeds one answer to the pass's own
  parser. Cache, registry and label files keep their exact columns. A split
  vote has confidence ≤ 0.6, so it lands in the review queue.
- **Sponsors are named in their own language.** New step
  `D_native_names.R` (after D --apply): an entity with an English name
  ('Aarhus University Hospital') takes a native name only when one already
  exists for it (other mint runs, merged rows, earlier labels) and passes three
  checks: native wording, same kind (a university is not its hospital), every
  distinctive word matched (exonyms such as Munich / München). A rename is a
  merge into the native row, so a later mint of the English name still lands
  on it; an English twin that is already live is merged. `D_native_overrides.csv`
  holds a person's word (a name, or 'keep'). Rebuild: 64 renamed, 7 duplicates
  merged; same label as the Claude reference 77.2% -> 80.1% of trial rows.
- **A person can veto or accept a proposed sponsor merge.** `--apply` reads
  `D_merge_overrides.csv` beside the registry (loser, winner, veto/accept,
  note; keyed on canonical names, so it survives a rebuild). A veto drops the
  proposal at any confidence; an accept lets it past the 0.8 gate and the
  mis-index guard, but never creates a merge the model did not propose. First
  use on the rebuild: 5 vetoes (CMC Ambroise Paré, Blue Earth, a bare
  "Centre Hospitalier Régional Universitaire", St Vincent, IDIVAL) and 23
  accepts (IRST, GOTEL, Janssen Biologics, H. Lundbeck, ...).
- **A settled sponsor dispute is not asked again when the registry grows.**
  The adjudication key includes the candidate names, so after the round-2 mint
  the export re-asked 104 groups adjudicated in round 1 and would have left two
  answers per string. A group now counts as decided when every string has an
  answer for the same mint answer; a re-mint is still asked again.
- **Sponsor mint strings go to review on the model's confidence, not the vote
  count.** Once 3 of 5 runs agree, a string is queued when the model's own
  confidence is below 0.95 (0.90 when all 5 agree); the high-impact rule
  (20+ trials) is unchanged. Measured against the reference labels on the head
  mint, the vote count barely predicted quality (3/5 at model > 0.95 agreed
  94%, as good as 5/5) while the model confidence did (4/5 at 0.90–0.95: 75%).
  The rebuild's queue so far drops from 1,485 to 609 strings; the new rows say
  "low model confidence" so the curation stats can check the band.
- **Spelling differences between runs are one vote:** case, accents,
  punctuation, sponsor legal suffixes and one-letter variants. Names with
  different digits (BNT162b1 vs BNT162b2) are never merged. For substances,
  names that differ in a short word are never merged either ("serotype 19A" vs
  "19F", "Haemagglutinin from A" vs "from B", "serogroup Y" vs "C").
- **Vaccines are placed deterministically before the model.** A new step in
  A_resolve (`vaccine.R`, `vaccine_rules.csv`, `vaccine_products.csv`) puts a
  vaccine brand on its one product entity and a component on its one component
  entity (pneumococcal serotypes, meningococcal serogroups and MenB proteins,
  pertussis antigens, D/T, HBsAg, polio types, Hib, HPV types, influenza A/B,
  MMR-V, COVID-19, botulinum toxins), with registry standing. Rules reuse the
  registry's existing names. On the current corpus: 1,489 strings / 3,390 trial
  pairs, 87% of the vaccine-like residue; the model's residue drops from 14,148
  to 12,643 strings. Each vaccine entity gets a family tag
  (`vaccine_families.csv`).
- **Vaccine lists are read, not guessed (pilot 2026-12-07).** The pilot showed
  the model naming a whole cluster with one serotype set, so the 23-valent
  strings got 20 serotypes (2, 9N, 17F and 20 missing, 6A added). The vaccine
  step now reads serotype and HPV type lists into exactly the listed
  components, sends brand-less N-valent conjugates to their product (13-valent →
  Prevenar 13), gives family-only strings a generic entity ("COVID-19 vaccine",
  not the mRNA one) and rejects "3 strain" / "B strain". The vaccine prompt (v2)
  adds: a list is exactly its components, generic stays generic, no virus guessed
  from a strain name, a cell-therapy description is no brand. Now 1,574 strings /
  3,487 trial pairs; residue 12,721 strings.
- **More EU names.** A ChEMBL name without a USAN tag is renamed to its INN too
  (Penicillin g → Benzylpenicillin, Meperidine → Pethidine, Leuprolide →
  Leuprorelin, development codes → their INN), except where ChEMBL's "INN" is a
  preparation or adds/drops a word (estriol → estriol succinate). Every rename is
  written to `eu_renames.csv`; `inn_names.csv` pins the exceptions (Menthol,
  Inamrinone, Carmellose calcium). 655 renames, 45 merges.
- **Code names no longer retrieve every entity with the same prefix.** The
  retrieval indexes drop numbers, so "MK-4830" searched on "mk" alone and
  scored 1 against Abamectin (any "MK-…" alias). A code-shaped query now keeps
  only hits with the same digits, in the C_mint reference lists, C2 questions,
  the synonym audit and D's registry-alias pairs. Pilot 2026-12-09: audit
  suspects 51 → 14 (one real), D alias pairs 317 → 133.
- **Packaging fragments no longer reach the model.** Strings such as "ml
  solución inyectable y para perfusión EFG", "ml, roztwór do infuzji" or "ml
  concentrato per soluzione per infusione" (what is left when a product name is
  split from its form) were minted and then called not_a_substance. The junk
  filter now knows the form words of the EU languages in the corpus, with
  explicit endings so brands survive (SOLUMEDROL, Soluvit, Perfusalgan, TIL,
  C.E.R.A.), and still judges code names (ET-700, IM-101) on the old list. 339
  residue strings (744 trial pairs) are rejected before the model.
- **DTP-family combinations without a brand are placed by rule** (vaccine rules
  v3, vaccine prompt v3): the components the string names, in the registry's
  names; pertussis is "Pertussis vaccine" unless its antigens are named. The
  hexavalent "DIPHTHERIA, TETANUS, PERTUSSIS ACELLULAR, COMPONENT, HEPATITIS B
  RDNA, …" was minted with six free-text components. "Tdap"/"DTaP" count; DTPA
  (a chelator) does not.
- **An echoed "[N trials]" is stripped from minted names** before the vote (13 of
  3,020 pilot votes carried the prompt's annotation).
- **A B_assign match needs all 5 runs to agree** (`--min-agreement`, default
  all runs). On `rb-su-assign` (9,200 requests), matches with 3/5 or 4/5 runs
  agreeing differed from the Claude reference 70% of the time and were mostly
  wrong (Holoxan → Cefotaxime, Albyl-E → Diclofenac): the model picks a nearby
  candidate when the right one is not on the slate. 5/5 matches were wrong
  about 6% of the time. A weaker match is now an abstention and goes to
  C_mint, which sees the same registry names. 709 of 3,834 matches moved;
  abstentions and not-a-substance answers keep the normal consensus rule.
- **Merges never cross a serotype, subtype or derivative (pilot 2026-12-18).**
  Of 50 merges the model proposed, 5 were wrong: H5N1 / H5N8 / H9N2
  haemagglutinin into the generic influenza A antigen, bimatoprost grenod into
  bimatoprost, gemcitabine elaidate into gemcitabine. D_consolidate now holds a
  merge back when the single-letter words differ (group A / C), when a word with
  a digit is on one side only (H5N1, 19A), or when one name is the other plus a
  word that is not a salt, hydrate, ester or form word (grenod, elaidate).
  Strain-named influenza strings may still join the generic influenza vaccine.
  On the pilot: 10 held (the 5 wrong ones and 5 unusual esters / strain names for
  review), every salt rollup and reordering still merges.
- **Adjudication prompt v2.** C2 chose a product for a description (CD19 CAR-T
  cells -> Brexucabtagene autoleucel, "RSV vaccines" -> the bivalent product) and
  a look-alike for a brand (Cerubidin -> Esorubicin). New rules: a description or
  generic name is not a product unless a string names it; a brand is its active
  substance, shared letters are not evidence; a subtype or serogroup matches only
  itself; a wrong current name with no right candidate gets 0 at low confidence.
- `D_consolidate.R --with-model` asks only groups holding a model-minted entity
  (a plain `--limit` took the first groups by id, all registry entities).
- **C2 asks about every new name the registry resembles,** also when an earlier
  materialise already made it a model entity (it compared against model
  entities too, so a materialised pilot got 0 synonym questions; now 24).
- **Vaccines the rules cannot place get their own prompt.** `C_mint --vaccines`
  mints only vaccine strings, with a vaccine prompt whose name patterns come
  from `vaccine_rules.csv` and one vaccine family per block; `--no-vaccines`
  mints the rest. The weekly HPC cycle exports both. The mint cache now keeps
  the newest version of each prompt line (it compared version strings as text,
  so a vaccine version would have discarded every general cluster).
- **Vaccine families for the app.** E_emit writes `data/substance_families.csv`
  (`substance_label,family`), e.g. every pneumococcal serotype under
  "Pneumococcal vaccine". The app does not read it yet.
- **Influenza strains no longer fall apart into place names.** The trial export
  split substance fields on " / ", and the cache has spaces around every slash,
  so "Haemagglutinin A / California / 7 / 2004 / H3N2" became the substances
  California, 7, 2004 and H3N2 (533 trial pairs). Strains, isolates ("NZ98/254",
  "RA 27/3") and ratios ("HES 130/0.4", "Insulin 30/70") are now re-joined
  before the split; 18 fragment pairs remain.
- **A slash inside a name is not a combination separator.** `clean_substance()`
  turned "a/victoria/4897/2022" and "strain nz 98/254" into fake multi-part
  combinations. Those slashes are kept, and reference caches cleaned before the
  fix are repaired on load.
- **Gardasil and Gardasil 9 are two products.** Where EPAR names a vaccine
  product, ChEMBL's trade-name row for that brand (which files several
  valencies under one molecule) is dropped: 53 rows. Small-molecule brands are
  unchanged.
- **A string that names one component is not the combination.** B_assign
  abstains and C_mint drops the name when a single serotype, antigen or drug
  would land on a multi-component substance ("serotype 8" on the 20-valent
  pneumococcal vaccine, "measles virus" on MMR). Brands and codes that name no
  component can still be the combination.
- **Minted sponsor names re-join existing entities by fold key**
  ("Novartis Pharma AG" → "Novartis") at materialise time, instead of waiting
  for `D_consolidate`.
- **The nightlies queue new strings instead of calling the API.**
  `LLM_BACKEND=hpc` is the default; `LLM_BACKEND=claude` restores the old
  path. A weekly cycle (`hpc_cycle.R`, driven by `nightly_update/hpc_cycle.sh`
  on the server, off unless `HPC_CYCLE_ENABLED=1`) resolves them on the HPC.
  The cycle assigns first and mints only what abstains, inside a snapshot with
  safety assertions. It never merges.
- `hpc_fresh_state.R` prepares a full rebuild that keeps every human decision.
- The sponsor scripts honour `DATA_DIR`. `C_assign.R --materialise` folds the
  mint cache into the registry without asking a model.
- The README is rewritten. Pipeline detail now lives in per-folder READMEs
  (`helper_scripts/llm_norm`, `sponsor_norm_pipeline`,
  `substance_norm_pipeline_v2`, `nightly_update`).
- Tests: `tests/llm_hpc_consensus.R` and `tests/llm_hpc_roundtrip.sh`.
  `tests/no_secrets.sh` now checks that SSH-key-shaped files are ignored.
- **The HPC side is now the shared ugent-hpc-llm package**
  (github.ugent.be/SPARC/ugent-hpc-llm, `hpcllm`), replacing the project's own
  job scripts. `HPC/` holds only `hpcllm.conf` and the jobs; the job format is
  unchanged. `hpc_cycle.sh` keeps its key checks and does all HPC traffic
  through `hpcllm` (`submit`, `complete`, `running`, `fetch`). It needs
  `$SHINY_ROOT/hpc_norm/hpcllm.conf` and `hpcllm` on the server host. Runs per
  request now follow `job.json`, so `LLM_HPC_RUNS` no longer has to match a
  setting on the HPC.
- **HPC import reports agreement per string.** Mint passes print agreement per
  string and per trial, next to the per-request table, and write
  `HPC/jobs/<tag>/disputed.csv`: each string below the vote threshold or tied,
  with every run's name. On the first 20 sponsor blocks, 21.5% of strings
  (21.9% of trials) were below 3/5. That was hidden by the per-request view
  ("10 of 20 blocks unanimous").
- `helper_scripts/sponsor_norm_pipeline/audit_splits.R` (read-only) lists
  registry entities that are probably one organisation split in several (GSK /
  GlaxoSmithKline, MSD / Merck Sharp & Dohme, …), as input for fixed canonicals
  in the next mint prompt.
- **Thinking is set per HPC pass** (`llm_hpc_export(thinking = )`, written to
  job.json `sampling`): on for the split only; off for both mints, the
  adjudication, both assign passes and both consolidations, each set in the
  pass itself so no conf copy can turn it back on. On the same 20 sponsor mint
  blocks, thinking took 13× longer, cut off 62 of 144 answers and left the 3
  hardest blocks (MSD, London, the Italian cancer institutes) without an
  answer, with no better agreement. The split was right on all 21 test strings
  with thinking on. A pass that may think asks for at least 16,384 output
  tokens (`LLM_HPC_MIN_MAX_TOKENS`) and the context per slot is doubled to
  16,384; top_p is the model card's value per mode (0.95 on, 0.8 off);
  temperature stays 0.7.
- **Sponsor mint prompt v3** (`sponsor-mint-v3`), from the disputes in the
  500-block run: the US company is always "MSD" and the German one "Merck
  KGaA"; a renamed organisation is one entity under its current name; a string
  that names no organisation gets "missing". It ships with the full Qwen
  rebuild, not as a patch.
- **A trial can have several sponsors.** New pass `S_split.R` asks the model
  whether a string names more than one sponsor ("University of Edinburgh /
  NHS Lothian") and stores verbatim parts, by a 5-run vote; without a majority
  the string stays whole. `1_export_trial_sponsors.R` applies the splits, so
  every later pass still sees one organisation per string. The labels file now
  has one row per (trial, sponsor) and a `raw_sponsor_full` column. In the app,
  the trial table shows both sponsors in one cell ("University of Edinburgh;
  NHS Lothian"), the sponsor filter finds the trial under either, and Top
  Sponsors and the sponsor comparisons count it for each, while trial totals
  stay the same. Human curation applies per sponsor; a decision made earlier on
  the whole string still wins. `E_emit`'s regression gate compares per trial,
  and a trial counts as unknown if any of its sponsors is. Test:
  `tests/sponsor_joint_split.R`.
- **Disputed mint names are adjudicated by the model.** New pass
  `B2_adjudicate.R` (HPC) takes the strings whose mint name had fewer than 3 of
  5 votes or a tie and asks the model to choose, with thinking off, among the
  names the runs proposed and the nearest names already in use (or 0 to keep
  the mint's answer). Strings the runs named identically are one question: the
  15 disputed strings of the 20 largest blocks are 9 questions, the 366 of the
  500-block run 162. `C_assign.R` applies the choices before building the
  registry, and a decision is tied to the mint answer it was asked about. A
  choice needs 3 of 5 votes; only a clear majority lifts a string out of the
  review queue. Test: `tests/sponsor_adjudicate.R`.
- **Substances: the ChEMBL/EPAR answer always beats the model.** Order is
  human > deterministic (`decided_by = "registry"`) > model. No model pass may
  replace a registry row (`assignments_protect()`, used by B_assign's import
  and by materialise), and a registry entity never loses a merge to a
  model-minted one (`registry_apply_merges()`, D_consolidate's survivor
  rule, A_resolve's dedup). `hpc_fresh_state.R --restore-human` lists every
  human pin that contradicts a ChEMBL/EPAR match (`human_pin_conflicts.csv`);
  the pin still wins.
- **A minted substance name snaps to the registry name** at `C_mint
  --materialise` (`snap_to_registry()`, replacing `rejoin_minted_canonicals()`).
  It tries, in order: exact name, ChEMBL/EPAR alias, the identity rule,
  strength/form stripped, salt stripped, USAN → INN, and punctuation/spacing
  only. Combinations are snapped per component. There is no edit-distance rule:
  on the Claude state even one edit joined different drugs (linolenic /
  linoleic acid, Pertactin / Periactin). On the current Claude state, 40
  model entities (54 strings) were synonyms of registry entities by these
  rules, and 109 combinations differed only in component names.
- **C_mint prompt v4** (`substance-mint-v4`) shows each block a numbered list
  of reference substances, and a cluster that is one of them answers
  `ref_index`. The registry name then votes exactly.
- **New pass `C2_adjudicate.R`** (HPC, thinking off). It asks about disputed
  mint names, and about minted names that are still new but resemble a
  registry entity. The model chooses among reference substances (and the run
  names), never invents; a choice whose code digits differ is refused.
  `C_mint --materialise` applies the choices before the snap.
- **D_consolidate (substances)** also pairs a model entity with a registry
  entity's aliases ("Dafalgan" → Paracetamol).
- **EU names win.** A_resolve renames a ChEMBL USAN canonical to ChEMBL's INN
  synonym (new `chembl_inn_cache.csv`, `--refresh-chembl-inn`): Rifampin →
  Rifampicin, Albuterol → Salbutamol, Thioguanine → Tioguanine; 348 entities on
  the rebuild corpus. Salts follow their base, and combination components are
  renamed too. The BAN was tried first and dropped, because older BANs are not
  the INN (Ribavirin → Tribavirin). `inn_names.csv` keeps the last word (new
  row: Atomoxetine hydrochloride → Atomoxetine). The mint and adjudication
  prompts ask for the EU INN.
- The substance rebuild recipe applies the deterministic salt rollup right
  after A_resolve, so model slates show the INN base.
- New read-only tools: `check_priority.R` (snapshot after A_resolve; fails
  if a deterministic or human string moved, a rejected string got assigned, or
  a model entity is a registry synonym) and `audit_synonyms.R` (model entities
  with a registry counterpart; E_emit adds them to the review queue as
  "possible registry synonym"). Tests: `tests/substance_priority.R`,
  `tests/substance_rebuild_roundtrip.sh`. `tests/substance_v2_idempotence.R`
  now checks that a second materialise changes nothing.

## v0.22.7 — 2026-12-02

### Say when the default status filter hides trials

Since v0.22.5 the status filter leaves out Not Authorised (refused)
applications by default. "Reset all" restores that default and no chip showed
it, so a user who cleared every filter and set Age to All saw 51,847 / 52,007
trials and could not tell why 160 were missing from the export.

- **The trial count says what is hidden.** Under the count in the sidebar:
  "160 not-authorised applications hidden by default. Include them", shown
  whenever Not Authorised is not selected. The link adds it to the status
  filter.
- **A chip for the default status filter.** Active filters now shows a dashed
  "Status: default (excl. Not Authorised)" chip when the status filter is at
  its default, styled apart from the chips of filters the user set.

UI only; `DATA_PROCESSING_VERSION` is unchanged, so no cache rebuild.

## v0.22.6 — 2026-11-30

### Year-specific population denominators, and flags for the 2021 peak

Phase C of the preprocessing audit (items 14, 19, 20).

- **Per-million rates use the population of each trial's own year.** They
  divided by one snapshot (Eurostat 2023) whatever the trial's year. Each
  trial now counts 1 / population(country, registration year), from Eurostat
  `demo_pjan` 2004–2025 (`config/population_by_year.csv`, built by
  `helper_scripts/build_population_by_year.R`; children = ages 0–17).
  Later years use the latest Eurostat year; countries outside the EU/EEA
  keep the single UN-based estimate. The map sums the per-trial weights; the
  Explore tab uses each year's population when the year is an axis, and
  otherwise the trial-weighted harmonic mean of the yearly populations (the
  same total). Paediatric rates 2004–2025: Belgium +5.7%, Germany +9.6%,
  Bulgaria −13.9%, Lithuania −12.1%.
- **Two flags for the 2021 peak in EudraCT** (a registry pattern, not a
  pipeline artefact):
  - `is_covid19`: COVID-19 / SARS-CoV-2 in the title or MedDRA term (425
    EudraCT-era trials in 2020, 215 in 2021); a sidebar filter
    (All / Exclude / Only) and a chart dimension;
  - `late_first_eea_record`: first EEA record ≥ 3 years after the year in the
    EudraCT number (359 trials in 2021, against 89 in 2019). Cache column
    only, not shown in the dashboard: the EudraCT number year it compares
    against is not visible anywhere in the app.

  Without both, EudraCT-era trials in 2021 fall from 2,853 to 2,279 (2019:
  1,998; 2020: 1,957).
- **EudraCT status also reads the trial's CTIS record.** The set of
  statuses behind an EudraCT trial includes its CTIS record's when the trial
  moved to CTIS but dedup kept the EudraCT record (~650 trials). The v0.22.5
  rule ignored those statuses: CTIS "Ended" now counts as an end, and a CTIS
  status saying the trial runs (Authorised, In progress, Under evaluation,
  Suspended) makes it Ongoing. "Suspended by CA" is stale like Ongoing;
  Revoked / Expired / Cancelled are Not Authorised (CTIS "Revoked" too).
  EudraCT: Ongoing 0 → 411, Unknown 4,812 → 4,416, Completed 34,049 →
  34,035.
- **About tab status table rewritten** for the six categories, with the
  EudraCT and CTIS statuses that lead to each, in the order they are applied.
- **Transitioned trials always keep their CTIS record.** ctrdata's dedup
  prefers EUCTR over CTIS, and the swap back to CTIS only ran when the kept
  EudraCT record itself said "transitioned". When dedup had kept another
  country's record, the trial stayed EudraCT and its CTIS record was lost
  (665 trials). Now any kept EudraCT record whose number a CTIS record names
  as its transition number is replaced by that CTIS record's latest version,
  whatever the status (`ctis_twins_for_euctr()`; a trial split into two CTIS
  trials keeps both, +5 rows). Years do not change (they already came from
  the EudraCT first entry); Belgian per-year counts move by at most 1.
- `config/population_by_year.csv` is added to `manifest.json`.

**Cache:** `DATA_PROCESSING_VERSION` bumped to
`2026-12-v0.22.6-population-by-year` (new flag columns).

## v0.22.5 — 2026-11-30

### Counts that no longer depend on which country record was kept

Phase B of the preprocessing audit (`preprocessing_flaws.md`, items 5–11).

- **Refused countries are not counted.** A CTIS Member State whose own status
  is Not authorised, Expired or Cancelled is left out of `Member_state` and
  `n_countries` (185 trials lose a country, 12 of them Belgium). The status
  per country is kept in `member_state_status_ctis`, the register's full list
  in `Member_state_raw`. EudraCT country records with a refusal status are
  left out the same way (111 records). The UK stays on EudraCT trials: it was
  a Member State when they ran.
- **Not Authorised trials are off by default.** They stay in the cache; the
  status filter no longer selects them by default.
- **"Unknown" status.** A status the pipeline does not recognise is now
  Unknown instead of Not Authorised.
- **EudraCT status comes from all country records.** Completed if any country
  declared Completed or Prematurely Ended; otherwise Unknown if any country
  still says Ongoing / Restarted / Temporarily halted — EudraCT closed in 2023
  and running trials had to move to CTIS by 30 January 2025, so for a trial
  that never moved that is stale; then Not Authorised, Withdrawn,
  Administrative. A missing status is no longer filled in as Ongoing. On the
  local database: EudraCT Ongoing 5,144 → 0, Unknown 4,805, Completed
  33,696 → 34,055.
- **One rule for which EudraCT record represents a trial.** ctrdata kept the
  Belgian record or a random one (`sample()`, no seed), so rebuilds were not
  reproducible and Belgian trials took their fields from a different record
  than all others. Now: the first-entered record, lowest `_id` on ties
  (10,893 trials re-pointed). It runs after the transitioned-trial swaps,
  which read "transitioned" from the record ctrdata kept.
- **Age flags are the union over country records** (162 trials gain a
  paediatric or adult flag; 37 Unknown resolved).
- **`has_non_eea_sites`** (Yes / No / Unknown): EudraCT E.8.6.1/E.8.6.2 on any
  record, or CTIS rest-of-world planned participants > 0. Available as a
  chart dimension. "Mononational only" is now "Single EEA country only", and
  "Trial Scope" says "# EEA Countries".
- **Year charts shade the last two years as provisional:** countries join a
  trial after its first registration (90th percentile 9 months for Belgium).
- **Residual cross-register duplicates:** an EudraCT record re-registered in
  CTIS without a transition link is dropped when the long title matches, the
  first sponsor or an INN matches, and EudraCT declared no end (2 records).
- **Sponsor commercial flag (sponsor pipeline).** `1_export_trial_sponsors.R`
  read the CTIS "Commercial" / "Non-Commercial" text with `as.logical()`,
  which gave NA, so CTIS sponsor types came from the model alone. It now
  parses the first sponsor's flag in every register, and `E_emit.R` (already
  flag-first) applies it: 187 CTIS trials change type, and flag and type no
  longer disagree. Takes effect on the next nightly pipeline run.

**Cache:** `DATA_PROCESSING_VERSION` bumped to
`2026-12-v0.22.5-authorised-countries`.

## v0.22.4 — 2026-11-30

### One definition per variable across EUCTR and CTIS

An independent reanalysis of the manuscript
(`manuscript/reanalysis/preprocessing_flaws.md`) found that several cache
columns meant different things depending on the register. This release fixes
the four that change published numbers, plus the quick dashboard bugs. The
definitions now live in `R/derive.R`, tested by `tests/derive.R` (37 checks,
runs in seconds without loading the cache).

- **The year is the year of first registration.** It used to be taken from
  three different sources: the entry date of whichever EudraCT country record
  dedup kept (usually Belgium's, often added later), the year printed in the
  EudraCT number for transitioned trials, or the CTIS submission. Now:
  - EUCTR: the earliest "first entered" date over *all* country records;
  - transitioned to CTIS: the same, through the transition EudraCT number;
  - CTIS-native: the first CTIS submission;
  - no first-entry date in the database: the EudraCT-number year, and
    `first_registration_source` says so.

  New columns are `first_registration_date`, `analysis_year` (redefined) and
  `first_registration_source`. The `year` column is gone. Every year axis, the
  date filter ("First Registration Date") and its slider now use the same
  variable; before, the filter used a different date from the chart axis.
  On the local database 8.3% of trials change year. Belgian adult trials
  2021 → 2022 go from 337 → 195 (−42%) to 336 → 275 (−18%): most of the
  "2022 drop" was this artefact.
- **Planned participants are worldwide in both registers.** CTIS used the EEA
  planned number only (`totalNumberEnrolled`, which despite its name is the
  sum of planned recruitment per Member State). Now `participants_planned` =
  EEA planned + rest of world for CTIS, and the whole-trial number for EUCTR;
  `participants_planned_eea` keeps the CTIS EEA part. The column was renamed
  from `participants_n`; curation overrides stored under the old name still
  apply. Median planned participants of Belgian paediatric trials in
  2023–2025: 72 before, 144 now.
- **CTIS combined phases are kept.** "Phase I and Phase II (Integrated)" was
  mapped to Phase I, "Phase II and Phase III" to Phase III, and so on. They
  are now "Phase I / Phase II" etc., as in EUCTR (947, 355 and 198 CTIS
  trials respectively).
- **Orphan and PIP "No" mean the same in both registers.** CTIS orphan status
  could only be Yes or Unknown; products listed without a designation number
  are now "No" (7,434 CTIS trials). The PIP placeholder number
  `EMEA-000000-PIP00-00` counts as "No". EUCTR PIP can still be "Unknown" and
  CTIS cannot; the sidebar says so.

### Dashboard fixes

- **The results-reporting cards showed 0 for academic and industry.** They
  compared `sponsor_type` with "Academic"/"Industry", but it holds the sponsor
  pipeline's lowercase entity type (industry, hospital, academic, …). The
  cards now split industry from all other known types ("Non-commercial"), and
  the percentage is of completed trials of that kind, not of all trials. The
  two R Markdown reports use the same split.
- **The phase filter matched substrings:** "Phase I" also selected Phase II,
  III and IV. It is now anchored.
- Start date takes the earliest candidate date, not the latest (no trial has
  more than one today, so nothing changes yet).
- `unite()` calls join with " / " instead of `_`.

### Pipeline

- `prepare_trial_data()` still deletes `-3RD` EudraCT records (ctrdata's dedup
  fails on them), but first appends their IDs to
  `data/euctr_third_country_ids.csv` (gitignored), the only lasting trace
  that a trial has non-EEA sites. v0.22.5 uses it.
- Per-Member-State planned counts are summed from the raw list before
  `deep_flatten_col()`, which drops numeric values and de-duplicates.
- `R/derive.R` is added to `manifest.json`.

**Cache:** `DATA_PROCESSING_VERSION` bumped to
`2026-12-v0.22.4-consistent-definitions`, so the next nightly does a full
rebuild (about 19 minutes on the full database). Published manuscript figures
can only be reproduced from the archived `e0527d9` cache in
`manuscript/reanalysis/data/`.

## v0.22.3 — 2026-11-04 (curation app)

- **"Other strings on this canonical" lists strings, not drug regimens.** The
  v0.22.2 highlighting still showed each trial's whole substance list, and for
  a drug like carboplatin those are long oncology regimens where the
  highlighted word got lost. The panel now lists only the matching strings,
  capitals merged, with how many trials use each: "Carboplatin — 222 trials",
  "CARBOPLATINO — 23 trials". Sponsors get the same counts.
- **"Only rows flagged for review" includes your own flags.** Rows you flag
  still leave your normal queue, but this list hid them too, so it looked
  empty to whoever had just flagged something.

## v0.22.2 — 2026-11-04 (curation app)

### Second round of reviewer feedback

- **Flagged trials can be found.** "Flag for another reviewer" on Trial
  validation fed nothing a reviewer could see. The Show dropdown has a new
  "Flagged for review" list: every trial whose latest sign-off is a flag, with
  who flagged it and why. A flagged trial also shows the flag and comment on
  its card wherever it is opened from. Validating it takes it off the list.
- **One button for "nothing fits".** Normalisation review had "Reject" and "No
  canonical fits", which recorded exactly the same thing; reviewers asked what
  the difference was. Reject is gone. "No canonical fits" now requires a
  comment with the right name, because those comments are the list of
  canonicals to add.
- **The molecule is highlighted in "Other strings on this canonical".** For
  substances each line there is a trial's WHOLE substance list, so reviewers
  read the other drugs as strings mapped to this canonical. The matching part
  is now highlighted and the rest greyed out, with influenza A and B strains
  told apart. Also fixes a case-sensitive match that showed nothing for e.g.
  "Influenza A haemagglutinin". Still approximate: a list of strains joined by
  commas is highlighted as one part. Exact per-string siblings, with the
  option to reject individual ones, need assignments.csv published to the app
  and wait for more feedback.

## v0.22.1 — 2026-11-04 (curation app)

### No more redraw on a timer, and flagging on Normalisation review

- **The "refresh every 30 seconds" is gone.** Trial validation re-read the
  reviewer's assignment every 20 s and Normalisation review its decisions every
  60 s, and each read redrew the table even when nothing had changed — which
  dropped the selected row, the detail panel and any half-typed comment. The
  reads still happen (`poll_changes()` in `R/util.R`) but only a real change
  reaches the screen. Normalisation review also keeps its selection by the raw
  string, so even a real change elsewhere in the queue no longer clears it.
- **"Flag for another reviewer" on Normalisation review**, as on Trial
  validation. It saves the comment (required) and
  hands the row on without deciding it: the flagger stops seeing it, everyone
  else sees it marked with the comment, and "Only rows flagged for review" in
  the sidebar is the second-look queue.
- A flag is **not a decision**. The latest-wins views exclude it, so it never
  reaches `export.R` (which would otherwise write it as a human unassignment)
  or the statistics. `export.R` also drops flags itself, as a second guard.
- **A sign-off could land on the wrong trial.** Trial validation remembered
  the selection as a row NUMBER. Signing a trial off removes it from the list,
  so the same number then pointed at the next trial, with the comment still in
  the box, and a quick second click recorded it there. The review log shows it
  twice (one comment on 3–4 adjacent trials within two seconds). The selection
  is now the trial ID and is cleared after every sign-off.
- **"Hide trials I have reviewed" means the reviewer, and respects reopening.**
  It hid any trial ANYONE had signed off, so a trial assigned to two reviewers
  for the agreement figures vanished from the second one's list. A
  `reopened` entry also still counted as reviewed, so reopening could not put
  a trial back. Now `my_reviewed_trials()`: this reviewer's sign-offs, newer
  than any reopen.
- **The decisions CSV (Admin) now covers Trial validation.** Whole-trial
  sign-offs — validated / flagged, with the reviewer's comment — were never
  exported, so a finished validation round downloaded as nothing. New
  `kind = trial_signoff` rows, plus: CT number and title on every trial row,
  `is_current` (whether this entry is the one that counts, since a changed mind
  leaves the earlier one behind), the register's raw value on field edits, the
  app version, a byte-order mark so Excel shows accents correctly, and an
  error instead of a silently empty file when the database read fails.
- **Deploying no longer wipes `CURATION_DB_URL`.** Connect Cloud replaces an
  app's secret variables on every update, and a deploy that names none sends
  an empty list. `deploy.R` now sends it every time, from
  `CURATION_DEPLOY_DB_URL` in `curation_app/.Renviron` (the `curation_app`
  role), and refuses a superuser URL. Deploy with
  `Rscript curation_app/deploy.R --deploy`, never a bare `deployApp()`.
- **Needs a schema migration** before deploy: `norm_decisions.action` gains
  `'flag'`. Run `Rscript curation_app/apply_app_role.R` with the superuser
  `CURATION_DB_URL`; it applies `schema.sql`, which is idempotent.

## v0.22.0 — 2026-08-25

### A curation app, and the writer the pipeline had been waiting for

`helper_scripts/llm_norm/registry.R` has honoured `decided_by = "human"` since
v0.20 in three places — pinned assignments survive a re-run, merges of human
entities are refused, and `route_for_review()` drops human rows so a decided
string leaves the queue by construction. **Nothing wrote it.** 2,128 sponsor and
4,717 substance rows were re-proposed every night to nobody, and the ~40 other
recoded fields had no correction path at all.

`curation_app/` is a separate multi-user Shiny app, deployed by hand to Posit
Connect Cloud, that closes the loop:

- **Trial validation** — what the register said beside what the app shows, with
  the differing rows highlighted. Click a row to correct it.
- **Normalisation review** — the sponsor and substance queues, with a
  server-side picker over the live registry and a warning before a new
  canonical is minted.
- **Changes & statistics** — per-field change rate, reviewer disagreements,
  throughput, and how many decisions are recorded but not yet live.
- **Admin** — accounts, passwords, review rounds, snapshot refresh, exports.

Decisions go to Postgres. `curation_app/export.R` runs inside the nightly, is
the single writer, and materialises them into `assignments.csv`, `registry.csv`
and `data/trial_overrides.csv`. The app never touches those files: there is no
shared filesystem, and a second writer racing `N_nightly_resolve.R` is the
read-modify-write collision that retired the v1 reviewer app.

### A human reject would have frozen sponsor labels permanently

Both `E_emit.R` files classified `entity_id = NA` as `REGRESSION: -> unknown`.
Under `--assert-no-regressions` that exits 1, and `rebuild_cache.R` then keeps
yesterday's labels **forever**, reported as a pipeline fault. One reviewer
rejecting one string would have done it.

`match_status` gains a third value, `human_unassigned`, tested before the
unknown branch. The class is deliberately not asserted on, so both files now
**print** the strings that took it — otherwise a mistaken reject of a 500-trial
sponsor passes in silence, which is the failure these files already warn about
twice.

### The nightly published a stale review queue, silently

`git add -f` stages the **work tree** copy, and after `git reset --hard
origin/main` that is main's frozen version — not the live file in
`$SPONSOR_V2_DIR`. `config/substance_norm_v2/E_review_queue.csv` had been listed
in `GENERATED_FILES` since 2026-08-22 and published a file that never changed.

The nightly now copies the live registries and queues into the work tree before
staging, and warns loudly when a source is missing rather than skipping.

### One trial-detail modal, from a shared catalogue

`app.R` carried two byte-identical 123-line copies of the trial-detail modal.
The field list moves to `curation_app/R/field_spec.R`, sourced by **both** apps,
so a field cannot be added to one and forgotten in the other. Net −157 lines,
and proven behaviour-preserving by rendering 28 trials before and after and
diffing the HTML.

The dashboard's modal inherits every display fix made for the curation app: the
sponsor cell no longer reads `GlaxoSmithKline AB (final label: GlaxoSmithKline)`
when the raw column beside it already says the first half, and status no longer
reads `Completed (category: Completed)`.

### The register's own words are kept for five more fields

`phase_raw`, `Member_state_raw`, `age_group_raw`, `is_orphan_raw` and
`participants_n_raw` are now retained, built from vectors the normalisation logs
already computed. Without them the curation app cannot show what the register
sent for phase, country, age group, orphan status or participant count — there
is no SQLite on Posit to fall back to.

**Measured cost: +1.55 MB on a 16.7 MB cache (+9.3%)**, about three times what a
per-column estimate suggested, because `saveRDS` compresses the frame as a
whole. `DATA_PROCESSING_VERSION` is bumped accordingly.

A stale cache now beats no dashboard: `load_trial_data()` used to return `NULL`
when the cache was invalid and no database was present — exactly Posit's
situation — serving an empty dashboard over what is usually a cosmetic version
mismatch.

### Per-trial overrides

`data/trial_overrides.csv`, applied on every cache load, corrects the fields
that have no registry to generalise through. Sponsor and substance corrections
still go to the registries, keyed on the raw string, so they fix every trial
carrying it.

That split is enforced in three independent places: the field spec gives
registry-routed fields no override column, `attach_trial_overrides()` refuses
those columns again, and a test fails if the two disagree. Loosening any of them
makes the app lie to the reviewer about whether their edit affects one trial or
four hundred.

### Review rounds

51,311 trials will never all be validated. An admin draws a **named** round,
stratified by register and era and allocated proportionally — measured at N=300,
every stratum within 0.31 percentage points of its true share. About 10% is
double-assigned, always to a different reviewer, because without overlap no two
people ever see the same trial and inter-rater agreement is unmeasurable.

Rounds are reproducible from their id, reviewers switch between them, and a
round with sign-offs behind it cannot be retired.

### Also

- `helper_scripts/sponsor_norm_pipeline/E_emit.R` honours `DATA_DIR`, which it
  never has. Every "scratch directory" test of the sponsor gate had been
  overwriting the production labels it was meant to leave alone.
- The repo copy of the nightly tested `$SUBSTANCE_SENTINEL` without ever
  assigning it, so substance failures were never reported from it.
  `tests/nightly_scripts_agree.sh` now fails if the two copies drift.
- `tests/no_secrets.sh` guards a public repo against the app's new credentials,
  in five parts, verified by planting leaks.
- `sql/app_role.sql` creates a least-privilege database role: no `DELETE` or
  `TRUNCATE` anywhere, a column-scoped `UPDATE` on `reviewers`, and no rights on
  tables added later.

## v0.21.1 — 2026-08-23

### The substance and sponsor filters search the raw register strings

Normalisation gave the filters one entry per substance and per sponsor, but it
also took away the strings people actually search with. Someone looking for the
Keytruda trials typed `KEYTRUDA` and found nothing, because the entry is
`Pembrolizumab`. Both filters now match on every raw string the pipeline folded
into a label, while continuing to display and apply the normalised name only.

- **Hidden alias matching.** Each choice carries an `alias` field holding the raw
  variants behind its label, and the filters name that field in selectize's
  `searchField`. Selectize renders `labelField` only, so the aliases are matched
  but never shown: the dropdown, the filter chips and the URL filter state stay
  normalised, and `value` is still the label every downstream filter joins on.
- **What now resolves.** `KEYTRUDA 25 mg` → Pembrolizumab, `OPDIVO 10 mg` →
  Nivolumab, `CALCIUM FOLINATE` → Leucovorin, `DOXORUBICIN HYDROCHLORIDE` →
  Doxorubicin; `GlaxoSmithKline AB` → GlaxoSmithKline, `Wyeth Consumer
  Healthcare` → Wyeth, `Biogen Idec Ltd.` → Biogen. Searching the normalised
  name behaves exactly as before.
- **5,649 substance labels and 5,168 sponsor labels carry aliases**, about 1 MB
  of strings held in memory and built once at app start (0.07s), not per session.
- **Two sources, for a reason.** Substance aliases come from
  `data/substance_normalisation_log_v2.csv`, the pipeline's own raw → clean
  decision, one row per raw string. The trial rows cannot supply them: a trial
  with three substances carries three raw strings and a single combined label,
  so nothing there says which raw became which label. Sponsor aliases come from
  the trial rows instead (`sponsor_name_raw` beside `sponsor_label`), because
  that is the only place a human-curated or raw-fallback label appears at all —
  the pipeline log does not know about either.
- **Capped at 200 variants per label**, ordered by trial count. `Placebo` alone
  folds in 1,747 raw strings and the whole blob would otherwise ship to the
  browser.
- Choices for these two inputs must now go through `sponsor_filter_choices()` /
  `substance_filter_choices()`. Shiny's server-side search greps
  `data[["alias"]]`; when the column is missing that grep returns a zero-length
  result that wipes the match vector, so the box would return **nothing** rather
  than falling back to the label. All three call sites, including the two
  comparison presets, were updated.

`DATA_PROCESSING_VERSION` is deliberately unchanged: this release adds no column
and alters no cached value, so it must not invalidate `trials_cache.rds`.

## v0.21.0 — 2026-08-22

### Substance normalisation rebuilt on a chemistry registry

Replaces the rule-based substance matcher and its 111,000-row alias index with a
pipeline that consults ChEMBL and the EMA medicines report **before** any model
is involved, and asks a model only about what those cannot identify.

- **69% of trial-substance pairs resolve deterministically**, with no API call:
  16,627 distinct strings matched exactly against ChEMBL `pref_name` or an EMA
  product name. The model sees 14,205 strings rather than 33,529.
- **91.9% of pairs now carry a substance** (89,688 of 97,620); 44 remain unknown.
  The previous pipeline left 7,003 distinct strings unmatched and fell back to
  showing raw text for 4,418 trials.
- **Canonical names are the INN base.** Salts, esters, brands and pack labels
  fold into one entry — 1,602 salt forms were rolled up deterministically
  (`Fluticasone propionate` → `Fluticasone`), and the app shows one `Metoprolol`
  rather than succinate and tartrate as separate substances.
- **INN rather than USAN**, since this is an EU trial corpus: Paracetamol,
  Adrenaline, Noradrenaline, Salbutamol, Ciclosporin, Colecalciferol, Glucose.
- **Non-substances are recognised and excluded** rather than displayed. Dosage
  language, registry placeholders and ATC drug-class names no longer reach the
  substance filter; the previous pipeline showed them via a raw-string fallback.
- **New substances are resolved nightly**, against the existing registry first so
  a new spelling does not become a second entity.
- Regression gate against the previous pipeline: **zero `accepted -> unknown`**
  across 43,360 trials.

### Preprocessing report

- The substance audit reads the v2 artefacts and reports who resolved each
  substance — registry, model or human — which is the clearest measure of how
  much of the corpus needs a model at all.

## v0.20.0 — 2026-08-16

The sponsor normalisation engine is replaced, a human curation app is added, and
the pipeline now resolves new sponsors automatically every night. This entry
covers everything since v0.12.4; the intermediate work was never released
separately.

### Sponsor normalisation — rebuilt on a model-built registry

The deterministic matcher (~4,200 lines of R plus 16,545 committed alias rows) is
replaced by a five-pass pipeline that mints canonical names with an LLM and keeps
every decision in a content-addressed cache.

Two measurements motivated it. The old "curated" asset was never curated — zero
`manual` rows, against 11,122 `llm_reviewed`, 1,373 `llm_curated` and 3,495
mechanical `self_alias` — so the rule layer existed to protect what was itself
older model output. And the corpus is small: whole-corpus resolution costs about
$35 via the Batches API.

- **A_block** — offline canopy blocking, seeded by trial impact.
- **B_mint** — names each cluster once with every variant visible, so `UZ Gent`,
  `Ghent University Hospital` and `Universitair Ziekenhuis Gent` cannot become
  three canonicals. Opus 5 on the highest-impact blocks, Sonnet 5 on the tail.
- **C_assign** — the model returns an integer index into a candidate list and R
  bounds-checks it, so it can choose but never name.
- **D_consolidate** — partitions each candidate group into organisations rather
  than judging the group as a whole, and reaches cross-language duplicates by
  asking for an English name and using it as a blocking key.
- **E_emit** — writes the app-facing labels, the review queue, and the regression
  diff that gates the whole rewrite.

Results: **16,594 / 16,594** distinct raw strings assigned, **50,359 / 50,359**
trial rows labelled with 0 unknown, **6,954** canonical sponsors, **zero**
`accepted -> unknown` regressions against the old pipeline and 234 improvements,
built for **$10.31** against a $60 cap enforced in code.

`Novartis` is one canonical where an earlier entity-level cut produced 28.

### Sponsor display — human curation outranks the pipeline

`app.R` now resolves the label through an explicit chain: human curation, then
the pipeline canonical, then the raw string. The review ledger is read on every
app load and never enters `trials_cache.rds`, so a curator's decision is live on
the next start without a cache rebuild. `sponsor_label_source` records which tier
supplied each label.

### New: nightly incremental resolution

The A–E passes are a one-shot batch over a frozen corpus, but the database
updates nightly. `N_nightly_resolve.R` now runs inside `rebuild_cache.R`: strings
already assigned are ignored, genuinely new ones are offered to the existing
registry first and minted only if that fails, and low-confidence results reach the
review queue. On a normal night it exits in under a second having made no API call
and without needing a key. Above a configurable ceiling or per-run cost cap it
makes no calls at all, writes a backlog, and exits non-zero.

### New: curation reviewer app

`curation_app/` is a standalone Shiny app for confirming low-confidence
normalisations. Each row shows raw versus proposed plus the evidence and every
sibling alias resolving to the same canonical — context the CLI loop never
showed. The proposed value is a server-side selectize over the existing canonical
pool rather than free text; typing an unknown name warns and records
`created_new_canonical`, because uncontrolled canonical creation is what produced
the near-duplicate canonicals already in the data.

The two `llm_reviewed` tiers hold 22,149 rows, which is not reviewable and mostly
not worth reviewing: 4,428 sponsor rows resolve zero trials and 4,866 more resolve
exactly one. Both tiers default to an impact threshold and expose a slider, and
the excluded tail is sampled rather than ignored — a fixed 200-row sample seeded
on the tier id, reported with a Wilson interval, because a sample that moves is
not an audit.

### Substance normalisation

- Pruned `substance_llm_overrides.csv` from **9,625 rows to 636**. Overrides are
  checked ahead of every other tier, so redundant ones shadowed tiers that already
  agreed with them. Labels and the review queue are byte-identical after the
  rebuild; gold fixtures unchanged at 105/111.
- Added conflict review tiers and deduplicated the substance config.

### Derivation layer

`derive_sponsor_canonical()` and `derive_substance_canonical()` resolve the part
of an unseen string that is genuine string reduction and decline the part that is
entity resolution. The replay harness in `tests/derivation/` is the point: it
replays each rule against every `(raw, final)` pair the committed config holds and
**rejected three of the five rules originally drafted**, with the reasons
recorded.

### Provenance and naming

- Corrected provenance: LLM curation had been labelled `manual`. `manual_*` files
  are renamed `*_llm_*`; `source: manual` now means human-verified and is written
  only by the reviewer app.
- Pipeline scripts numbered/lettered by execution order; every config CSV
  documented.
- Six unused sponsor-curation CSVs and the superseded matcher scripts retired to
  `LEGACY/`.

### Fixes

- Fixed URL filter-state restore for dynamic selectize inputs.
- Fixed a `plot_phase_cols` crash caused by a nonexistent theme field.
- Compare tabs: added a Trial Scope caption, removed Top Active Substances from
  both comparisons, and switched percentage mode to stacked bars.
- Added a testing-phase disclaimer banner to the header.
- Retry failed resolver rows instead of caching the failure forever; keep the real
  batch error message instead of the envelope type; fix a duplicate `custom_id` in
  batch submission.

### Two latent bugs found while building the nightly

- **Re-materialising the registry resurrected merged-away entities.** Measured on
  the real registry: **+284 entities and 527 re-pointed assignments per run**, so
  any re-run of `C_assign` silently undid every consolidation. Fixed, and pinned by
  `tests/sponsor_v2_idempotence.R`.
- **The `--sync` path was unbudgeted and unmetered** — 373 real requests left no
  row in the spend ledger, so the budget cap could never bind.

### Cache

`DATA_PROCESSING_VERSION` is bumped, so caches rebuild automatically.

## v0.12.4 — 2026-05-31

### Compare tabs — UX improvements

- **Trial Scope caption**: both Country Comparison and Sponsor Comparison now show an explanatory caption beneath the Trial Scope chart clarifying that the categories reflect the number of EEA countries a trial is registered in (1 = national only through 10+ = multinational).
- **Top Active Substances removed**: the Top Active Substances chart has been removed from both comparison tabs — cross-country/cross-sponsor substance comparison was not meaningful at this level of aggregation.
- **Percentage mode — stacked bar layout**: switching to Percentage flips the Phase Distribution and Trial Status charts so that the compared entities (countries or sponsors) sit on the x-axis and the categorical variable (phase or status) becomes the stacked fill colour. Sponsor Type (country comparison) also switches from grouped to stacked in percentage mode. Top Organ Classes and Trials by Country (sponsor comparison) keep their existing layout regardless of mode.

### UI

- **5 Most Recently Authorized Trials**: clicking a trial now shows the same detailed modal as the Data Explorer (raw vs normalised values, full dates/status/results section).

### Sponsor normalisation — deep queue curation + pipeline fixes

**Queue reduced from 553 → 102 rows (81%); accepted rate 93.4% (15,532 / 16,594).**

#### Config changes

- **`final_sponsor_canonical_map.csv`** (+73 entries): collapsed multi-canonical hospital clusters to single authoritative forms — Erasme variants → `Hôpital Erasme`, Rijnstate → `Rijnstate`, Catharina → `Catharina Ziekenhuis`, Erlangen → `Universitätsklinikum Erlangen`, Essen hospital → `Universitätsklinikum Essen`, Münster → `Universitätsklinikum Münster`, University of Essen → `University of Duisburg-Essen`, Kliniken Essen-Mitte; plus 44 subsidiary/variant→parent collapses (AGI Therapeutics Research, BioNTech Cell & Gene Therapies, Fresenius Kabi Deutschland → Fresenius Kabi, McNeil → Johnson & Johnson, Mereo BioPharma 1–4 → Group, South Manchester → Manchester University NHS Foundation Trust, Stealth Peptides → Stealth BioTherapeutics, etc.).
- **`final_sponsor_family_map.csv`**: updated 15 stale `sponsor_clean_to` entries to match the new canonical forms, resolving false entity-key ambiguities.
- **`sponsor_llm_reviewed.csv`** (+129 entries): explicit canonical assignments for `final_family_map` review queue entries (Cologne, Saint-Luc, Erlangen, Erasme, Essen, Münster, Rijnstate, Catharina, CHU de Liège, Herlev og Gentofte, Bispebjerg, Parker Institute, IIB Sant Pau, etc.); department→parent mappings for Rigshospitalet, Charité, MUW/AKH Wien → Medical University of Vienna, Erasmus MC, VUmc → Amsterdam UMC, and 30+ other institutions; pharma alias confirmations (CHIESI, GENMAB, Galapagos, etc.); 40 additional entries for small pharma/typos/institutions (GEMCAD, Pifzer→Pfizer, AGI Therapeutics typo, Hospital Universitario de Rennes, etc.).
- **`sponsor_negative_aliases.csv`** (+340 entries): ~130 person names (individual investigators listed as sponsor), ~200 generic/irresolvable department labels without parent context, combined multi-entity sponsor strings.
- **`sponsor_ambiguous_aliases.csv`**: cleared; 3 entries (Air Liquide Santé International, Bracco Imaging, Recordati Rare Diseases) are regenerated by the EPAR MAH tier on each rebuild — structurally unavoidable without an EPAR-level override.
- **`manual_sponsor_aliases.csv`**: raised `confidence_prior` 0.9→1.0 for 7 unambiguous short-form pharma aliases (chiesi, galapagos, genmab, teva, abbott, astellas, biomarin).

#### Pipeline fixes

- **`normalise_sponsors.R`**: swapped `check_alias` before `check_family_entity` in `normalise_one()`. Exact alias matches now always take priority; the family entity check is a fallback only. This fixed ~36 entries showing as `final_family_map` ambiguous despite having exact alias matches.
- **`build_sponsor_labels.R`**: (1) Added guard for missing `decision`/`canonical_sponsor`/`comment` columns when reading an existing queue file — fixes crash on second run. Queue output now always writes all 11 columns. (2) Added filter to exclude `"generic department label without parent institution"` entries from the review queue — these 155 irresolvable entries were cluttering the queue with no actionable information.

### Normalisation pipeline — raw-value fallback for unmatched trials

- **Sponsor pipeline**: `build_sponsor_labels.R` now includes a raw-value fallback for trials whose sponsor resolves to `unknown` (no alias/family/fuzzy match). Those trials are added to `trial_sponsor_labels.csv` with `sponsor_clean = raw_sponsor` and `match_status = "unknown"`, so the app always shows something (e.g. 2025-522469-31-00) rather than a blank.
- **Substance pipeline**: `build_substance_labels.R` applies the same logic — trials with no accepted substance label receive a fallback `substance_label` built from their raw substance strings (filtered through the existing `is_exploratory_substance()` guard). Both scripts report the fallback row count in their console output.

## v0.12.3 — 2026-05-31

### Substance normalisation — queue curation + label gap analysis

- **Queue curation (high-n entries)**: worked through all queue entries with n_occurrences ≥ 4. Added 99 new `negative_aliases.csv` entries covering junk strings, Scandinavian/Finnish infusion-fluid translations, influenza vaccine strain codes, cell-therapy categories without INNs (MSC, CAR-T, TIL, DC vaccines), PET imaging agents, diagnostic prick-test materials, and FMT procedure descriptions. Added 15 new `substance_llm_reviewed.csv` brand→INN entries: Boostrix → diphtheria toxoid/pertussis vaccine/tetanus toxoid, Zelvina → drospirenone, Vyxeos Liposomal → cytarabine/daunorubicin, ASTX727 → cedazuridine/decitabine, TQJ230 → pelacarsen, ARO-APOC3 → olezarsen, AMG 133 → maridebart cafraglutide, JNJ-77242113 → icotrokinra, [68Ga]Ga-PentixaFor → pentixafor, Pred Forte → prednisolone, Genoxal → cyclophosphamide, DARAXONRASIB (RMC-6236) → daraxonrasib. Queue reduced from 1,437 → **1,317 rows**; accepted rate 73% (22,881 / 31,229); trial labels 39,025 → **39,065**.
- **Label gap analysis**: diagnosed the 11,483 trials (22%) without substance labels — 4,924 have no substance data in the registry (device/behavioural/non-drug trials), 5,054 have substance strings that are all rejected/unknown by the pipeline, and 1,505 have review/unknown candidates awaiting curation.
- **Phase 5 (final canonical map) removed from roadmap**: `canonical_substances.csv` + direct-to-INN curation in `substance_llm_reviewed.csv` + `str_to_sentence()` normalisation already cover the same ground; a separate redirect layer is not needed.

## v0.12.2 — 2026-05-22

### Substance normalisation pipeline — major curation session

- **Full queue curation**: worked through all 8,765 substance review-queue entries in 11 chunks (500–800 rows each), hand-accepting, overriding, or skipping every entry. All decisions exported to `substance_llm_reviewed.csv` (6,325+ new alias→INN mappings).
- **ChEMBL index integration**: rebuilt `substance_alias_index.csv` with the full ChEMBL REST API (16,754 Phase ≥1 molecules, 108k+ alias pairs). Accepted rate rose from ~50% to **72%** (22,463 accepted / 31,108 unique substances). Review queue reduced from 8,765 to **1,660 rows**.
- **ChEMBL cache**: ChEMBL data is now cached to `config/substance_norm_pipeline/chembl_cache.csv` and committed to the repository. The new `--use-chembl-cache` flag on `build_substance_index.R` enables fast (~5 s), reproducible rebuilds without network access — the recommended mode for CI/CD and everyday use.
- **Ambiguous alias resolution**: 1,898 ambiguous aliases (one alias → multiple substances) were triaged: 1,001 salt/hydrate pairs auto-resolved to the free-base INN; 200 EPAR vs ChEMBL conflicts resolved in favour of EPAR (authoritative EU source); 70 ChEMBL-only conflicts resolved manually; 23 truly ambiguous entries (radioisotope codes, code↔code conflicts) retained in `ambiguous_needs_review.csv`.
- **`manual_brand_to_substance.csv` expanded**: grew from 150 to **1,380 entries** covering brand-to-INN mappings for EPAR products, salt/hydrate resolutions, and ChEMBL conflict overrides.
- **`build_substance_index.R` flags**: added `--use-chembl-cache` (use committed cache), `--refresh-chembl` (force re-download and update cache), `--no-chembl` (skip ChEMBL). Default (no flag) fetches live and saves cache.
- **Pipeline tier documentation**: README updated to describe all four priority tiers (manual brands → llm_reviewed → EPAR → ChEMBL), the ChEMBL cache workflow, and the ambiguous alias resolution process.

## v0.12.1 — 2026-05-20

- **Startup performance fix**: removed redundant PIP substance index rebuild from the cache-load path. The `pip_active_substances` / `pip_substance_tokens` columns are already persisted in the cache; the substance match indices are now built lazily on first access of the PIP Analysis tab rather than on every app start. Restores pre-v0.11 startup speed.
- **CTIS status code mapping corrected**: the `ctis_status_map` used an incorrect numeric-to-label mapping for `ctStatus` / `ctPublicStatusCode`. Critically, code `4` was mapped to `"Terminated"` when the authoritative mapping (from ctrdata's `f.statusRecruitment`) defines it as `"Ongoing, recruiting"`. This caused the majority of active CTIS trials — 3,771 records (33%) with code 4, plus 2,088 (18%) with code 5 — to be misclassified. Full corrected mapping: 1=Under evaluation, 2=Authorised recruitment pending, 3=Authorised recruiting, 4=Ongoing recruiting, 5=Ongoing recruitment ended, 6=Temporarily halted, 7=Suspended, 8=Ended, 9=Expired, 10=Revoked, 11=Not authorised, 12=Cancelled.
- **Status grouping updated**: `Suspended` moved from Not Authorised to Ongoing (per ctrdata; trial may resume). `Halted` (shorthand in `applicationInfo.trialStatus` text) added to Ongoing alongside `Temporarily halted`. Display recode extended with canonical labels for `Suspended`, `Under evaluation`, and `Revoked`. Cache invalidated via updated `DATA_PROCESSING_VERSION`.
- **App/report parity refresh**: Chart Builder now uses a shared dimension registry and exposes orphan designation, result-reporting status, active substance, analysis register, trial-scope bins, participant-size bins, and CTIS decision-spread bins when available.
- **Data Explorer audit detail**: trial-detail modals now show retained registry raw/source values next to normalised sponsor, substance, MedDRA, status, date, and result-reporting values to make curation errors easier to spot.
- **Filter state consistency**: URL state, JSON save/load, and PDF report filters now use the same filter-state object, including product/substance, orphan designation, and mononational filters; stale PIP waiver display is hidden unless matching cache columns exist.
- **Report coverage expanded**: the main PDF now includes General Statistics participant distribution, completion by sponsor type/cohort, Register Migration, and Active Substances figures. The paediatric-vs-adult PDF now includes participant-size, completion-cohort, and active-substance comparisons.
- **UI cleanup**: moved Completion Rate by Authorization Cohort into General Statistics, fixed the participant-count Plotly layout to fill its box, added a CTIS results-source audit table, and hid the visible dark-theme option while retaining the dark theme code.
- **Trial duration added and corrected**: completed-trial duration is now exposed as a Chart Builder dimension, shown in General Statistics, included in trial-detail modals, and carried into both main and paediatric-vs-adult reports. Duration now uses real EUCTR global end dates and CTIS estimated start/end dates instead of falling back to authorization dates, preventing zero-duration artifacts.

## v0.12.0 — 2026-05-19

- **Major navigation rework**: Analysis now starts with General Statistics, and country/sponsor comparisons live under a dedicated Compare Data section.
- **General Statistics tab**: added filtered trial counts by year, completion rate by sponsor type, and participant-count distribution with participant-scale axis labels.
- **Streamlined analytics**: Active Substances now focuses on top substances and yearly evolution; Phase Analytics removes the funnel and keeps phase/status/sponsor and completion views.
- **Sponsor portfolio cleanup**: keeps the readable swimlane and therapeutic-area bubble views, enlarges bubbles, shortens swimlane labels, and removes event strip/cumulative growth views.
- **Sponsor normalisation workflow**: root documentation now covers `helper_scripts/sponsor_norm_pipeline/`, including raw sponsor export, alias-index rebuild, app-facing label generation, review-queue curation, LLM-reviewed cleanup, final canonical maps, and app/cache integration via `data/trial_sponsor_labels.csv`.
- **Result Reporting denominator fix**: Academic and Industry no-results KPIs use sponsor-type denominators under the active filters.
- **Filtered map language**: Map titles and drill-down table now explicitly state that sidebar filters are applied.
- **Rebuild resilience**: cache rebuilds have a local deduplication fallback if `ctrdata::dbFindIdsUniqueTrials()` fails on malformed registry identifiers.

## v0.11.0 — 2026-05-06

- **EUCTR A.8 extraction**: EUCTR records now extract `a8_ema_decision_number_of_paediatric_investigation_plan`, clean noisy suffix text, and normalise EMA decision numbers such as `P/026/2010` and `P/26/2010` to the same canonical form.
- **CTIS PIP procedure identifiers**: CTIS `paediatricInvestigationPlan` records are parsed for EMA PIP procedure numbers such as `EMEA-001090-PIP02-21`, giving both registers a matchable PIP identifier path.
- **Official EMA PIP lookup**: added `helper_scripts/update_pip_decisions.R`, which refreshes `config/pip_decisions.csv` from EMA's official JSON data feed instead of live-scraping pages during app startup.
- **PIP waiver enrichment**: cache rows now carry `pip_decision_number`, `pip_procedure_number`, `pip_lookup_match`, `pip_ema_url`, `pip_decision_type_code`, `pip_decision_type`, `pip_decision_date`, `pip_waiver_status`, `has_pip_waiver`, and `has_pip_deferral`.
- **INN-assisted substance fallback**: EUCTR `dimp.d38_imp_identification_details.d38_inn__proposed_inn` and `dimp.d391_inn_generic_name` are extracted as `DIMP_inn_name` and tokenised alongside product names so branded products can still match INN-based EMA PIP decisions when no decision/procedure identifier is present.
- **Conservative waiver classification**: EMA `W` decision types are classified as full waivers. Generic `P` decision types remain `Unknown` for waiver/deferral detail because the EMA bulk feed only says "with or without" partial waiver(s)/deferral(s), which is not record-level evidence.
- **Dashboard filtering and exports**: the sidebar Trial group adds a PIP Waiver filter, URL/filter save state preserves it, Data Explorer exports include PIP decision/procedure/waiver/deferral fields, and trial detail modals link to the matched EMA PIP page.
- **Normalised product/substance filter**: the Product / Substance sidebar field is now a server-backed autocomplete list, populated from normalised product and INN labels rather than free text.
- **PIP analytics**: PIP Analysis replaces the former combined Geography & PIP subsection and highlights evidence strength, ambiguous same-compound EMA decision matches, waiver status over time, and deferral status alongside existing PIP status charts. Geography remains a separate Analysis subsection for country-level trial distribution.
- **Active substance exploration**: the Active Substances tab is separated from PIP analysis and now focuses on top active substances, yearly evolution, register mix, and age-group profiles.
- **CTIS result reporting fix**: CTIS trials with `resultsFirstReceived = TRUE` now use the textual application trial status before numeric `ctStatus`, and code `8` maps to `Ended`, so completed CTIS records appear in the Result Reporting posted-results table.
- **Cache schema guard**: cache validation now requires the new PIP enrichment columns so old caches rebuild automatically when v0.11.0 pipeline logic is loaded.
- **Repository layout cleanup**: local agent notes moved into ignored `AGENTS/`, report templates moved into `rmarkdown/`, deploy scripts moved into `nightly_update/`, and maintenance helpers moved into `helper_scripts/`; runtime and deployment paths were updated for the new layout.

## v0.10.4 — 2026-05-05

- **CTIS transition EudraCT matching**: CTIS transition applications now extract `authorizedApplication.eudraCt.eudraCtCode`, the embedded legacy EudraCT number. Cross-register deduplication uses that field to replace EUCTR "Trial now transitioned" rows with the active CTIS record even when the CTIS EU trial number is a new `2024-...` identifier rather than the old EudraCT base.
- **Searchable transitioned-trial aliases**: transitioned CTIS rows keep their old EudraCT number in `transition_eudract_number` and expose `trial_identifiers`, so users can still find the trial by the legacy EudraCT number after the CTIS row is kept as canonical.
- **Preprocessing audit corrected**: the Deduplication Pipeline report now checks transition EudraCT number, CTIS base ID, and `title_key` fallbacks before labelling a transitioned EUCTR trial as unmatched. The previous "no CTIS match found" wording has been narrowed to "unmatched by current fallbacks."
- **Safer deduplication ordering**: transitioned EUCTR rows can now use identifier fallbacks even when their title is short or missing, and title-key-only cross-register drops are limited to records explicitly flagged as transitioned to avoid false merges on generic trial-title prefixes.
- **Latest CTIS amendment protection**: CTIS title/base fallback swaps now keep only the latest amendment version instead of reintroducing older CTIS versions after the first latest-version pass.
- **Source provenance preserved**: CTIS rows with pre-2023 submission dates now keep `register == "CTIS"` and use `analysis_register == "EUCTR"` only for timeline grouping, so filters, links, and source-register counts remain truthful.
- **Register Migration tab**: added a dedicated Analysis tab with a migration signal chart that separates EUCTR source records, CTIS-native records, and CTIS-source records analysed as EUCTR-era migrations over submission year.
- **Canonical duplicate audit**: the preprocessing report now audits duplicate `canonical_trial_id` values rather than exact display `CT_number` strings, catching transition-alias duplicates that exact CT-number checks miss.
- **Cache schema guard**: cached data now rebuilds automatically when the transition alias columns are absent, preventing old caches from masking the new deduplication behavior.
- **CTIS MedDRA organ classes restored**: the CTIS flattener now preserves known numeric EMA MedDRA SOC codes instead of dropping them as generic numeric IDs, allowing `clean_organ_class()` to resolve CTIS organ classes and repopulate the Top MedDRA Organ Classes chart when the Source Register filter is set to CTIS.
- **Migration detection corrected**: `analysis_register` now uses `transition_eudract_number` as the definitive migration signal instead of the CTIS submission date. CTIS stores its own authorization date (2023+) rather than the original EudraCT registration date, so the pre-2023 date heuristic only caught 402 of 3,955 migrated trials.
- **`analysis_year` column**: migrated CTIS trials now carry an `analysis_year` derived from the year encoded in the EudraCT number format (`YYYY-NNNNNN-NN`), placing them in their original registration year in timeline charts instead of 2023–2025.
- **Yearly submission chart corrected**: `plot_yearly` now groups by `analysis_year`, so migrated CTIS trials appear alongside original EUCTR registrations in the correct pre-2023 bars.
- **Migration Completeness gauge**: new plotly indicator on the Register Migration tab showing the fraction of EudraCT-era trials (EUCTR source + CTIS-migrated) that have transitioned to CTIS; filter-aware.
- **Migration Timeline chart**: new dual-axis chart on the Register Migration tab showing new migrations per CTIS authorization month (bars) and cumulative total (line).
- **Sponsor curation workflow tooling**: sponsor alias review scripts were moved into `sponsor_curation/` with a dedicated guide. The workflow now supports interactive review, CSV batch approval, applying approved aliases back into `app.R`, refreshing sponsor names in `trials_cache.rds`, regenerating sponsor logs/candidates, and updating the manual-curation baseline without needing Codex.
- **Resumable sponsor review**: `sponsor_curation/review_sponsor_aliases.R` now saves both approvals and skips to `config/sponsor_review_decisions.csv`, resumes after previously reviewed candidates, reports how many candidates remain, and avoids killing the R session when sourced from RStudio.

## v0.10.3 — 2026-05-04

- **Persistent sidebar comparison report button**: replaced the custom sidebar shortcut that attempted to click the Tools-tab download link with a real Shiny `downloadButton`, so "Compare Paediatric vs Adult" works from the side panel even when the Tools tab is not active.
- **Shared comparison report handler**: extracted the comparison PDF `downloadHandler` into a reusable helper and wired both the persistent sidebar button and the Tools-tab button to it. The generated filename, active filter handling, age-group exclusion logic, TinyTeX/PDF checks, and `comparison_report.Rmd` rendering path now stay identical for both entry points.

## v0.10.2 — 2026-05-04

- **Map normalisation by selected age group**: the Map tab now changes its per-million option according to the sidebar Age Group filter. Paediatric mode keeps the existing "Per million children (0-17)" denominator, adult mode uses "Per million adults (18+)", and All uses "Per million total population". Adult and total denominators use 2026 total-population estimates from Worldometer/UN Population Division, with adult population derived as total minus the existing child-population denominator.
- **Chart Builder age-aware country normalisation**: the country/member-state per-million checkbox now uses the same denominator as the selected Age Group filter: children for paediatric, adults for adult, and total population for All. Plot y-axis labels and summary-table headers update with the chosen denominator.

## v0.10.1 — 2026-05-04

- **Dynamic plot container heights**: the Top Sponsors box now auto-sizes to the selected Top N slider value so larger sponsor lists do not overflow their containing box. The CTIS multinational decision-date spread chart box now uses automatic height instead of clipping the violin plot.
- **Violin/box plot hover details**: removed the custom `hoverinfo` override so Plotly's default box/violin summaries are visible again, including Q1, median, Q3, minimum, and maximum. Log-axis labels now use plain `log10` text for clearer rendering.
- **Result Reporting KPI percentages**: the Academic and Industry "no results" KPI cards now show each group's percentage of all completed trials, matching the Results Posted card's denominator and making the compliance strip easier to compare.
- **Terminology cleanup**: renamed "Results Posting" to "Result Reporting" throughout the app UI and documentation for clearer wording.
- **Initial loading overlay timing**: the custom startup overlay now hides after the initial Shiny render reaches `shiny:idle`, with a short minimum display time and a 15-second fallback. This avoids exposing the half-themed default AdminLTE screen on shinyapps/Posit Cloud while still preventing a stuck overlay if startup fails.

## v0.10.0 — 2026-05-04

- **Country Comparison tab**: new Analysis sub-tab to compare trial activity across 2–3 EU member states side-by-side. Shows phase distribution, trial status, sponsor type, PIP status, top organ classes, submissions per year, and result reporting. Mirrors the Sponsor Comparison layout with a Count/Percentage toggle.
- **Example questions — tab redirect**: "How do the clinical trials between Belgium and Croatia differ?" applies the country filter and navigates directly to Country Comparison. "How does the portfolio of GSK, Novartis and Roche compare?" selects all three sponsors and navigates to Sponsor Comparison.

## v0.9.9 — 2026-05-03

- **Grouped sidebar navigation**: Basic Analytics, Phase Analytics, Sponsor Comparison, Country Comparison, and Result Reporting are nested under a collapsible "Analysis" parent item. Data Explorer remains a standalone top-level item below Map.
- **Submenu theming**: added dedicated sidebar submenu CSS for dark and light Nord themes, including hover, active, and indentation styling.
- **Changelog split**: full version history moved into `CHANGELOG.md`; README and the About tab now keep only the latest release entry and link to the full changelog.
- **Project instructions**: `AGENTS.md` now requires `CHANGELOG.md` updates whenever the project version is bumped.

## v0.9.8 — 2026-05-02

- **Example questions replace quick filters**: the overview footer now shows four conversational example questions instead of pill-shaped preset buttons. Each question applies the relevant sidebar filters in one click: "Which trials have been authorized in the last 12 months?", "What are the open trials for neuroblastoma in Belgium?", "How is the evolution of the PIPs in the past 10 years?", and "How does the portfolio of Novartis differ between paediatrics and adults?" (sets sponsor filter; see the Compare button). The Novartis preset uses server-side selectize correctly (choices + selected passed together).
- **Compare Paediatric vs Adult button promoted**: the button is now displayed prominently in the main sidebar directly below the navigation menu, always visible without switching to the Tools tab. The existing Tools tab button is retained.
- **Navigation cards — CSS grid**: the two mismatched `fluidRow`/`column` blocks (4 × col-3 + 3 × col-4) are replaced with a single `display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr))` container. Cards reflow cleanly at any screen width. Data Explorer card removed from the grid.
- **Removed orientation tips strip**: the three-column "Use sidebar filters / Shareable URL / Select a feature below" banner is removed from the overview page.

## v0.9.7 — 2026-05-02

- **Light theme now default**: Nord Light is the default appearance. Theme selector ("Dark" / "Light") in the sidebar Tools tab. Full sidebar theming via JS inline-style override (definitive — survives all CSS cascade). Sidebar nav text, filter group labels, open-state summaries, button text, and link colours all correctly themed for both modes.
- **Overview page — orientation strip**: a compact 3-column tips bar now appears at the top of the Overview page, pointing users to the sidebar filters, KPI card interactions, and feature navigation.
- **Overview page — Phase Analytics nav card added**: Phase Analytics was the only feature tab missing from the overview quick-start grid. The 6-card single-row layout is replaced with a 4+3 two-row grid (4 × `column(3)` + 3 × `column(4)`), with a labelled section header "Explore the Dashboard".
- **Overview page — KPI click hint**: a small right-aligned text line below the KPI strip reads "Click any card to filter the dashboard by that group."
- **Results Posting — KPI parity**: replaced the four old AdminLTE `valueBox` widgets with the same custom kpi-card style used on the overview. Cards: Completed Trials (green), Results Posted with % (blue), Academic — no results (yellow), Industry — no results (orange). Theme-aware colours via `tc()`.

## v0.9.5 — 2026-05-01

- **Overview page redesigned**: KPI cards now use full Nord accent colours (blue / green / yellow / purple) with white text and are sized appropriately. The hero subtitle is displayed in the top navbar. Six clickable navigation shortcut cards link directly to each feature tab. Nine quick-filter preset buttons (CTIS only, EUCTR only, Ongoing PIP trials, Orphan designation, Completed trials, Last 12 months, Last year, Adult trials, Paediatric trials) apply sidebar filters in one click. The 5 most recently authorized trials table is restored at the bottom of the overview.
- **AdminLTE theming replaced with `fresh`**: removed the hand-crafted 90-line `generate_css()` `sprintf` template that was losing CSS specificity battles against AdminLTE defaults (e.g. box headers rendering in the wrong orange). Replaced with `fresh::create_theme()` which compiles AdminLTE SASS variables at the correct level — box header colours, sidebar background, body background, and button colours are now set at source. A slim `generate_supplement_css()` covers elements `fresh` does not reach (DataTables, modals, sliders, links, filter chips, navbar background, button text).
- **Nord dark theme polished**: sidebar is now darker (`bg0`) than the main content panel (`bg1`), improving visual depth. Plotly chart backgrounds aligned with their containing box. Muted box solid headers. Download PDF and Compare buttons have white text. Save / Load buttons have proper vertical spacing.
- **Nord Light theme fixed**: dark sidebar with light main panel now correctly themed throughout — sidebar form controls, labels, tab links, and dropdown backgrounds all use the dark Nord palette; nav cards use a light overlay appropriate for the light main background.
- **Chart background consistency**: plotly `chart_bg` updated to match the box background (`bg2`), eliminating the visible dark rectangle inside chart boxes.
- **Theme selector hidden**: app defaults to Nord dark; the radio buttons remain in the DOM for future use but are hidden from the UI.

## v0.9.4 — 2026-04-30

- **Data Explorer**: fixed duplicate tokens in slash-separated fields (e.g. Product name). `deep_flatten_col` now trims whitespace before `unique()` so near-identical values collapse correctly; a dedicated `dedup_slash` pass is applied to `DIMP_product_name` after MedDRA cleaning.

## v0.9.3 — 2026-04-30

- **Compare Paediatric vs Adult report**: new parameterized PDF report (xelatex) downloadable from the Tools tab. Compares both age groups across status, phase, sponsor type, PIP, orphan designation, results posting, submission/decision timelines, therapeutic areas (top 15), and geographic distribution (top 20). Applies all active sidebar filters except age group so both populations are always present.

## v0.9.2 — 2026-04-30

- **CTIS decision date fix**: decision date now uses the earliest per-country member-state decision date (`memberStatesConcerned.firstDecisionDate`) instead of the application-level date, which was NA for many multinational trials.
- **CTIS submission date fix**: `submissionDate` is a per-amendment list; now takes the minimum (first submission) date, fixing empty `submission_date_parsed` / `year` / `days_to_decision` for many CTIS trials.
- **New graph**: Decision Date Spread Within CTIS Multinational Trials — violin plot grouped by number of member states (2 / 3 / 4 / 5+), log₁₀ y-axis.

## v0.9.1 — 2026-04-29

- **Preprocessing report**: added a standalone Age Group Coverage section for Paediatric / Adult / Paediatric & Adult / Unknown classifications, plus filter inclusion counts and register split.
- **Preprocessing audit fixes**: corrected the deduplication waterfall after the all-ages cache rename, restored EUCTR cache-base examples, and rendered the updated `www/preprocessing.html`.
- **Data pipeline**: `update_data.R` v18 refreshes CTIS by default and makes EUCTR opt-in; EUCTR result documents can be refreshed explicitly with `--euctr-results` or `FORCE_RESULTS=true`. Explicit EUCTR refreshes still bisect failures down to single-day ranges before trial-level fallback, with bounded retries/timeouts for fallback URL reads.
- **Docs and report paths**: updated remaining cache/database references to `trials.sqlite` and `trials_cache.rds`.

## v0.9.0 — 2026-04-29

- **All-ages dataset**: EUCTR and CTIS queries now fetch all age groups (not just paediatric). Database renamed from `pediatric_trials.sqlite` → `trials.sqlite`; cache renamed to `trials_cache.rds`. Total trials roughly doubled to ~17 500.
- **Age Group filter**: selectInput pinned at the top of the sidebar (`< 18 years` / `≥ 18 years` / `All`). Defaults to `< 18 years` to preserve existing behaviour. Trials enrolling both age groups appear under both filters. Wired into URL state, reset, active filter chips, and badge counter.
- **Chart Builder**: "Age Group" added as an X-axis and Group-by option (Paediatric / Adult / Both / Unknown).
- **Data pipeline — resilient ingestion engine** (`update_data.R` v15): quarterly date-range splitting with recursive bisection when a range exceeds the 10 000-trial EUCTR limit. Completed and failed chunks logged to `data/done_chunks.txt` / `data/failed_chunks.txt` so interrupted runs resume from where they left off.

## v0.8.2 — 2026-04-28

- **Pipeline audit report**: `preprocessing.Rmd` added — knits to `www/preprocessing.html` (linked from the About tab). Documents every normalisation step, deduplication counts with real intermediate row totals, before/after examples, and a severity-ranked data quality issue list with `app.R` fix suggestions.
- **Data pipeline**: transitioned EUCTR trials now matched to CTIS counterparts by base ID (strip country/version suffix) as a fallback after title_key matching — catches cases where the trial title changed during the EUCTR→CTIS transition.

## v0.8.1 — 2026-04-28

- **Map — per million children**: radio button in the map box toggles between total trial counts and trials per million children (0–17). Population data from Eurostat 2023 (EU/EEA) and UN WPP 2022 (all other countries); covers all 108 countries in the map. Countries with no population data (Liechtenstein) shown in grey with a note.
- **Chart Builder — normalise by child population**: a "Normalise by child population" checkbox appears below the controls when the x-axis or group is set to "Country / Member State". Divides each country's count by its own child population. Column header in the summary table updates to "Trials / M children".

## v0.8.0 — 2026-04-27

- **Recent trials table**: sorted by authorization date (was submission date); rows clickable — opens the same trial detail modal as the Data Explorer.
- **"Register Comparison" renamed** to "Trial Status by Register".
- **Mononational filter**: toggle button in Geography & Sponsor sidebar section below the Country filter; state encoded in URL; shows active badge and filter chip.
- **Clickable KPI value boxes**: clicking Ongoing/Completed filters trial status; clicking Total resets; clicking PIP sets PIP filter to Yes.
- **Results Posting tab**: new "Completed Trials With Results Posted" table with download button, above the existing overdue list.
- **Sponsor Comparison**: note added explaining that percentages are calculated within each sponsor's own portfolio.
- **Days to decision — data quality**: negative values (decision before submission, impossible in practice) now set to NA during cache build rather than silently dropped chart-by-chart. Requires cache rebuild.
- **Days to Decision by Sponsor Type**: changed from overlapping violin plot to grouped box plot (EUCTR / CTIS side-by-side per sponsor type).
- **Trial Phase by Sponsor Type**: changed from grouped to stacked bar chart, consistent with the other phase charts.
- **Phase Analytics — two new completion rate charts**: Completion Rate by Sponsor Type (line chart, Academic vs Industry) and Completion Rate by Phase (bar chart, Phase I–IV).

## v0.7.1 — 2026-04-20

- **Nord Light theme**: palette and CSS added to codebase (hidden from theme selector while in development).
- **PDF report**: switched LaTeX engine from pdflatex to xelatex to fix Unicode crash (`≥` and other characters from trial data breaking PDF generation); Helvetica font set via `fontspec` with automatic fallback to TeX Gyre Heros on Linux.
- **Violin plots (log scale)**: Time from Submission to Decision and Days to Decision by Sponsor Type now use a log₁₀ y-axis; data is pre-transformed before kernel density estimation so violin shapes are correct.

## v0.7.0 — 2026-04-19

- **Results Posting tab**: shows which completed trials have posted results to the registry and which have not, using real registry data (`endPoints.endPoint.readyForValues` for EUCTR; `resultsFirstReceived` for CTIS). Value boxes (completed total, results posted %, academic/industry without results), bar chart by authorization year, breakdown by sponsor type, downloadable CSV.
- **Orphan Designation filter**: derived from EUCTR DIMP D.2.5 field and CTIS orphan designation numbers; fully integrated with URL state, reset, and active filter chips.

## v0.6.1 — 2026-04-19

- Data pipeline: trials with NA status now classified as Other instead of being silently excluded.
- Additional cross-register deduplication: EUCTR records with a matching CT number or normalised title in CTIS are dropped in favour of the CTIS copy.
- Pre-2023 CTIS records (migrated from EudraCT) relabelled as EUCTR so the Submissions per Year chart shows CTIS bars only from 2023 onward.
- Sidebar trial count bar showing filtered / total trials.
- Basic Analytics: Top MedDRA Organ Classes and Top Conditions charts expanded to full width.

## v0.6.0 — 2026-04-18

- Sidebar filters and tools split into Filters / Tools tabs to reduce scrolling.
- Filters reordered: date range and free-text at top, then sponsor and country.
- Trial Status and Source Register converted from checkboxes to selectize dropdowns.
- Active filter chips redesigned as two-tone pills.
- Tools tab: compact full-width Save / Load / PDF / Theme buttons.

## v0.5.1 — 2026-04-18

- Sponsor Comparison promoted to a dedicated sidebar tab with contextual help.
- PIP Unknown category displayed in amber.
- Removed Cumulative Trials by Start Date from Overview.

## v0.5.0 — 2026-04-18

- Free-text search now includes sponsor name.
- Phase Funnel chart (Phase Analytics).
- Completion Rate by Authorization Cohort line chart.
- Sponsor Comparison section in Analytics (when 2–3 sponsors selected).

## v0.4.0 — 2026-04-15

- Trial detail modal (click any row in Data Explorer).
- URL state: filters encoded in `?f=` query string.
- Active filter chips with Reset all.
- Violin plot for days-to-decision by sponsor type.
- Empty-state messages on charts; plotly toolbar with PNG export.

## v0.3.0 — 2026-04-06

- Chart Builder tab: custom bar/line charts with freely chosen X axis, grouping, and four chart types; included in PDF report.

## v0.2.4 — 2026-04-05

- Sponsor name normalisation (legal suffix stripping, canonical brand mapping, ~28% reduction in duplicate names).
- Sponsor filter, Top Sponsors bar chart, Sponsor Trial Timeline.
- Seven normalisation logs written to `data/` on each cache rebuild.

## v0.2.3 — 2026-03-30

- Data Explorer: Decision Date column added.
- Basic Analytics: violin plot of days from submission to decision, split by register.

## v0.2.2 — 2026-03-30

- Data pipeline: EUCTR download skipped when query URL unchanged since last run; nightly updates re-fetch only CTIS (~5 min) unless search criteria change.


## v0.2.1 — 2026-03-29

- MedDRA spelling normalisation (leukemia → leukaemia, tumor → tumour, etc.) and Roman numeral type notation converted to Arabic (Type I → Type 1).

## v0.2.0 — 2026-03-29

- Filter save/restore: download active filter settings as JSON; re-upload to restore in any session.
- PDF report: full summary PDF for any filter selection via sidebar.

## v0.1.5 — 2026-03-29

- Analytics split into Analytics and Phase Analysis tabs.

## v0.1.4 — 2026-03-28

- Sidebar: Trial Phase filter added.
- Analytics: Phase charts by register, status, and sponsor type.

## v0.1.3 — 2026-03-28

- Map tab: interactive Leaflet map of ongoing trials by country; trial table at zoom ≥ 5.

## v0.1.1 — 2026-03-28

- Overview: Sponsor Type by Register chart; CT numbers as clickable links.
- Analytics: PIP Status by Year chart; MedDRA SOC code resolution.

## v0.1.0

Initial release.
