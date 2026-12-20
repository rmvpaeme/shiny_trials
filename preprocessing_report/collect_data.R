# ══════════════════════════════════════════════════════════════════════════════
# preprocessing_report/collect_data.R
#
# Pure read-only audit collector for www/preprocessing.html.
# Reads the live cache, optional SQLite source DB (read-only), normalisation
# logs, v2 sponsor/substance registries, vaccine/override rules, curation
# outputs, and curation_app/R/field_spec.R — returning one structured R list
# ready for JSON serialisation.
#
# Zero new package dependencies: base R + dplyr, tidyr, stringr, readr,
# jsonlite, DBI, RSQLite (all already required by the dashboard & Dockerfile).
# ══════════════════════════════════════════════════════════════════════════════

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(readr)
  library(jsonlite)
})

`%||%` <- function(x, y) {
  if (is.null(x) || length(x) == 0L || (length(x) == 1L && is.na(x))) y else x
}

nz_env <- function(name, default) {
  v <- Sys.getenv(name, unset = "")
  if (nzchar(v)) v else default
}

find_repo_root <- function(start = getwd()) {
  cur <- normalizePath(start, mustWork = FALSE)
  for (i in seq_len(8L)) {
    if (file.exists(file.path(cur, "app.R")) && dir.exists(file.path(cur, "R"))) return(cur)
    parent <- dirname(cur)
    if (identical(parent, cur)) break
    cur <- parent
  }
  normalizePath(start, mustWork = FALSE)
}

resolve_path <- function(path, root) {
  if (is.null(path) || is.na(path) || !nzchar(path)) return(NA_character_)
  if (file.exists(path) || dir.exists(path)) return(normalizePath(path, mustWork = FALSE))
  cand <- file.path(root, path)
  if (file.exists(cand) || dir.exists(cand)) return(normalizePath(cand, mustWork = FALSE))
  cand
}

read_csv_opt <- function(path) {
  if (is.na(path) || !file.exists(path)) return(NULL)
  tryCatch(
    readr::read_csv(path, show_col_types = FALSE, progress = FALSE),
    error = function(e) NULL
  )
}

read_json_opt <- function(path) {
  if (is.na(path) || !file.exists(path)) return(NULL)
  tryCatch(
    jsonlite::fromJSON(path, simplifyVector = TRUE),
    error = function(e) NULL
  )
}

safe_mtime_utc <- function(path) {
  if (is.na(path) || !file.exists(path)) return(NULL)
  format(file.info(path)$mtime, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
}

safe_size_bytes <- function(path) {
  if (is.na(path) || !file.exists(path)) return(NULL)
  as.numeric(file.info(path)$size)
}

# Encode a data.frame as compact { cols, rows } JSON -> gzip -> base64 string.
# Decoded lazily in-browser via native DecompressionStream("gzip").
pack_table_gz <- function(df, cols = names(df)) {
  if (is.null(df) || !nrow(df)) return(NULL)
  cols <- intersect(cols, names(df))
  if (!length(cols)) return(NULL)
  sub_df <- df[, cols, drop = FALSE]
  # Convert each column cleanly to character/numeric/logical primitives without factors
  mat_cols <- lapply(sub_df, function(col) {
    if (is.factor(col)) col <- as.character(col)
    if (inherits(col, c("Date", "POSIXt"))) col <- as.character(col)
    if (is.numeric(col)) {
      col[!is.finite(col)] <- NA_real_
    }
    col
  })
  # Columnar encoding compresses ~15% better and avoids slow row-by-row R loops
  payload <- list(
    n_rows = nrow(sub_df),
    cols   = as.list(cols),
    data   = mat_cols
  )
  js <- jsonlite::toJSON(payload, auto_unbox = TRUE, na = "null", dataframe = "columns")
  # Emit standard RFC 1952 gzip (magic 1f 8b) via gzfile(), NOT memCompress("gzip")
  # which in R produces RFC 1950 zlib (78 9c) and fails browser DecompressionStream("gzip").
  tmp_gz <- tempfile(fileext = ".gz")
  on.exit(unlink(tmp_gz), add = TRUE)
  gz_con <- gzfile(tmp_gz, open = "wb")
  writeBin(charToRaw(enc2utf8(as.character(js))), gz_con)
  close(gz_con)
  gz <- readBin(tmp_gz, what = "raw", n = file.info(tmp_gz)$size)
  list(
    n_rows    = nrow(sub_df),
    cols      = as.list(cols),
    raw_bytes = nchar(js, type = "bytes"),
    gz_bytes  = length(gz),
    b64_gz    = jsonlite::base64_enc(gz)
  )
}

# Convert small data.frame to list-of-row-objects (clean JSON array)
df_to_records <- function(df, max_rows = NULL) {
  if (is.null(df) || !nrow(df)) return(list())
  if (!is.null(max_rows) && nrow(df) > max_rows) df <- df[seq_len(max_rows), , drop = FALSE]
  df <- as.data.frame(df, stringsAsFactors = FALSE, check.names = FALSE)
  for (nm in names(df)) {
    if (is.factor(df[[nm]]) || inherits(df[[nm]], c("Date", "POSIXt"))) {
      df[[nm]] <- as.character(df[[nm]])
    } else if (is.numeric(df[[nm]])) {
      df[[nm]][!is.finite(df[[nm]])] <- NA_real_
    }
  }
  df
}

parse_hpc_votes <- function(reason_vec) {
  if (is.null(reason_vec) || !length(reason_vec)) return(character(0))
  m <- str_match(coalesce(as.character(reason_vec), ""), "^\\[(\\d+/\\d+)\\]")
  m[, 2]
}

is_euctr_id <- function(x) str_detect(coalesce(as.character(x), ""), "^[0-9]{4}-[0-9]{6}-[0-9]{2}-([A-Z]|3RD)")
is_ctis_id  <- function(x) !is_euctr_id(x)

make_title_key <- function(title) {
  title |>
    as.character() |>
    tolower() |>
    str_replace_all("[^a-z0-9 ]", " ") |>
    str_squish() |>
    substr(1, 80)
}

safe_git_info <- function(root) {
  sha <- tryCatch(
    trimws(system2("git", c("-C", root, "rev-parse", "--short", "HEAD"), stdout = TRUE, stderr = FALSE)),
    error = function(e) character()
  )
  branch <- tryCatch(
    trimws(system2("git", c("-C", root, "rev-parse", "--abbrev-ref", "HEAD"), stdout = TRUE, stderr = FALSE)),
    error = function(e) character()
  )
  list(
    commit = if (length(sha) && nzchar(sha[[1]])) sha[[1]] else NULL,
    branch = if (length(branch) && nzchar(branch[[1]])) branch[[1]] else NULL
  )
}

collect_preprocessing_data <- function(
    root                 = find_repo_root(),
    cache_path           = nz_env("CACHE_PATH", "trials_cache.rds"),
    db_path              = nz_env("DB_PATH", "data/trials.sqlite"),
    data_dir             = nz_env("DATA_DIR", ""),
    sponsor_v2_dir       = nz_env("SPONSOR_V2_DIR", "config/sponsor_norm_v2"),
    substance_v2_dir     = nz_env("SUBSTANCE_V2_DIR", "config/substance_norm_v2"),
    trial_overrides_path = nz_env("TRIAL_OVERRIDES_PATH", ""),
    review_ledger_path   = nz_env("REVIEW_LEDGER_PATH", "config/review_ledger/review_decisions.csv"),
    pip_decisions_path   = nz_env("PIP_DECISIONS_PATH", "config/pip_decisions.csv"),
    population_path      = nz_env("POPULATION_BY_YEAR_PATH", "config/population_by_year.csv"),
    field_spec_path      = nz_env("FIELD_SPEC_PATH", "curation_app/R/field_spec.R"),
    embed_full_logs      = TRUE
) {
  t_start <- proc.time()[["elapsed"]]
  root <- normalizePath(root, mustWork = TRUE)

  cache_file <- resolve_path(cache_path, root)
  if (is.na(cache_file) || !file.exists(cache_file)) {
    stop("Cache not found at: ", cache_path)
  }

  db_file <- resolve_path(db_path, root)
  if (!nzchar(data_dir)) {
    data_dir <- if (!is.na(db_file) && dir.exists(dirname(db_file))) dirname(db_file) else file.path(root, "data")
  } else {
    data_dir <- resolve_path(data_dir, root)
  }

  spon_dir <- resolve_path(sponsor_v2_dir, root)
  sub_dir  <- resolve_path(substance_v2_dir, root)
  if (!nzchar(trial_overrides_path)) {
    trial_overrides_file <- file.path(data_dir, "trial_overrides.csv")
  } else {
    trial_overrides_file <- resolve_path(trial_overrides_path, root)
  }
  ledger_file <- resolve_path(review_ledger_path, root)
  pip_file    <- resolve_path(pip_decisions_path, root)
  pop_file    <- resolve_path(population_path, root)
  spec_file   <- resolve_path(field_spec_path, root)
  derive_file <- file.path(root, "R", "derive.R")
  meddra_file <- file.path(root, "R", "meddra.R")

  # Source pure helper modules into an isolated env so we reuse canonical rules
  helpers <- new.env(parent = globalenv())
  helpers$`%||%` <- `%||%`
  if (!is.na(spec_file) && file.exists(spec_file)) sys.source(spec_file, envir = helpers)
  if (file.exists(derive_file)) sys.source(derive_file, envir = helpers)
  if (file.exists(meddra_file)) sys.source(meddra_file, envir = helpers)

  # ── 1. Load cache ───────────────────────────────────────────────────────────
  t0 <- proc.time()[["elapsed"]]
  df <- readRDS(cache_file)
  cache_load_sec <- round(proc.time()[["elapsed"]] - t0, 2)
  df <- tibble::as_tibble(df)

  # Guarantee core columns exist even on older cache snapshots
  defaults <- list(
    DIMP_inn_name = NA_character_,
    transition_eudract_number = NA_character_,
    trial_identifiers = if ("CT_number" %in% names(df)) df$CT_number else NA_character_,
    analysis_register = if ("register" %in% names(df)) df$register else NA_character_,
    sponsor_label = if ("sponsor_name" %in% names(df)) df$sponsor_name else NA_character_,
    canonical_trial_id = if ("_id" %in% names(df)) df$`_id` else NA_character_,
    override_fields = NA_character_,
    sponsor_label_source = NA_character_
  )
  for (nm in names(defaults)) {
    if (!nm %in% names(df)) df[[nm]] <- defaults[[nm]]
  }

  n_tot   <- nrow(df)
  n_cols  <- ncol(df)
  n_euctr <- sum(df$register == "EUCTR", na.rm = TRUE)
  n_ctis  <- sum(df$register == "CTIS", na.rm = TRUE)
  n_an_euctr <- sum(df$analysis_register == "EUCTR", na.rm = TRUE)
  n_an_ctis  <- sum(df$analysis_register == "CTIS", na.rm = TRUE)
  n_migrated <- sum(df$register == "CTIS" & df$analysis_register == "EUCTR", na.rm = TRUE)

  # ── 2. Load logs, registries, rules, sentinels ──────────────────────────────
  log_country  <- read_csv_opt(file.path(data_dir, "country_normalisation_log.csv"))
  log_meddra   <- read_csv_opt(file.path(data_dir, "meddra_term_normalisation_log.csv"))
  log_organ    <- read_csv_opt(file.path(data_dir, "organ_class_normalisation_log.csv"))
  log_phase    <- read_csv_opt(file.path(data_dir, "phase_normalisation_log.csv"))
  log_status_c <- read_csv_opt(file.path(data_dir, "status_category_normalisation_log.csv"))
  log_status_d <- read_csv_opt(file.path(data_dir, "status_display_normalisation_log.csv"))

  spon_log      <- read_csv_opt(file.path(data_dir, "sponsor_normalisation_log_v2.csv"))
  spon_labels   <- read_csv_opt(file.path(data_dir, "trial_sponsor_labels.csv"))
  spon_raw      <- read_csv_opt(file.path(data_dir, "trial_sponsors_raw.csv"))
  spon_blocks   <- read_csv_opt(file.path(data_dir, "sponsor_blocks.csv"))
  spon_registry <- read_csv_opt(file.path(spon_dir, "registry.csv"))
  spon_assign   <- read_csv_opt(file.path(spon_dir, "assignments.csv"))
  spon_queue    <- read_csv_opt(file.path(spon_dir, "E_review_queue.csv"))
  spon_splits   <- read_csv_opt(file.path(spon_dir, "S_split.csv"))
  spon_merges   <- read_csv_opt(file.path(spon_dir, "D_consolidate_merges.csv"))
  spon_native   <- read_csv_opt(file.path(spon_dir, "D_native_names.csv"))
  spon_runs     <- read_csv_opt(file.path(spon_dir, "N_nightly_runs.csv"))
  spon_backlog  <- read_csv_opt(file.path(spon_dir, "N_backlog.csv"))
  spon_spend    <- read_csv_opt(file.path(spon_dir, "llm_spend.csv"))

  sub_log       <- read_csv_opt(file.path(data_dir, "substance_normalisation_log_v2.csv"))
  sub_labels    <- read_csv_opt(file.path(data_dir, "trial_substance_labels.csv"))
  sub_raw       <- read_csv_opt(file.path(data_dir, "trial_substances_raw.csv"))
  sub_rejected  <- read_csv_opt(file.path(data_dir, "substance_rejected.csv"))
  sub_families  <- read_csv_opt(file.path(data_dir, "substance_families.csv"))
  sub_registry  <- read_csv_opt(file.path(sub_dir, "registry.csv"))
  sub_assign    <- read_csv_opt(file.path(sub_dir, "assignments.csv"))
  sub_queue     <- read_csv_opt(file.path(sub_dir, "E_review_queue.csv"))
  sub_rollups   <- read_csv_opt(file.path(sub_dir, "D_salt_rollups.csv"))
  sub_merges    <- read_csv_opt(file.path(sub_dir, "D_consolidate_merges.csv"))
  sub_runs      <- read_csv_opt(file.path(sub_dir, "N_nightly_runs.csv"))
  sub_backlog   <- read_csv_opt(file.path(sub_dir, "N_backlog.csv"))
  sub_spend     <- read_csv_opt(file.path(sub_dir, "llm_spend.csv"))

  sub_scripts_dir  <- file.path(root, "helper_scripts", "substance_norm_pipeline_v2")
  vaccine_rules    <- read_csv_opt(file.path(sub_scripts_dir, "vaccine_rules.csv"))
  vaccine_products <- read_csv_opt(file.path(sub_scripts_dir, "vaccine_products.csv"))
  manual_overrides <- read_csv_opt(file.path(sub_scripts_dir, "manual_overrides.csv"))
  inn_names        <- read_csv_opt(file.path(sub_scripts_dir, "inn_names.csv"))

  third_country_ids <- read_csv_opt(file.path(data_dir, "euctr_third_country_ids.csv"))
  trial_overrides   <- read_csv_opt(trial_overrides_file)
  legacy_ledger     <- read_csv_opt(ledger_file)
  pip_decisions     <- read_csv_opt(pip_file)
  pop_by_year       <- read_csv_opt(pop_file)
  build_stats       <- read_json_opt(file.path(data_dir, "pipeline_build_stats.json"))

  # Check nightly failure sentinels
  read_sentinel <- function(p) {
    if (!is.na(p) && file.exists(p)) {
      paste(readLines(p, warn = FALSE), collapse = " | ")
    } else NULL
  }
  sentinels <- list(
    sponsor_nightly   = read_sentinel(file.path(data_dir, ".sponsor_nightly_failed")),
    substance_nightly = read_sentinel(file.path(data_dir, ".substance_nightly_failed")),
    curation_export   = read_sentinel(file.path(data_dir, ".curation_export_failed")),
    hpc_cycle         = read_sentinel(file.path(dirname(root), "hpc_norm", ".hpc_cycle_failed"))
  )

  # ── 3. Read-only SQLite inspection (for dedup & transition checks) ──────────
  db_available <- !is.na(db_file) && file.exists(db_file) &&
    requireNamespace("DBI", quietly = TRUE) && requireNamespace("RSQLite", quietly = TRUE)
  all_ids <- character(0)
  trans_df <- tibble(`_id` = character(), trial_status = character(), end_status = character(), title = character())

  if (db_available) {
    tryCatch({
      con <- DBI::dbConnect(RSQLite::SQLite(), db_file, flags = RSQLite::SQLITE_RO)
      on.exit(try(DBI::dbDisconnect(con), silent = TRUE), add = TRUE)
      all_ids <- DBI::dbGetQuery(con, 'SELECT "_id" FROM trials')[["_id"]]
      trans_df <- DBI::dbGetQuery(con, '
        SELECT "_id",
          json_extract(json, "$.x5_trial_status") AS trial_status,
          json_extract(json, "$.p_end_of_trial_status") AS end_status,
          json_extract(json, "$.a3_full_title_of_the_trial") AS title
        FROM trials
        WHERE "_id" NOT GLOB "*-[0-9][0-9]"
          AND (lower(json_extract(json, "$.x5_trial_status")) LIKE "%transition%"
            OR lower(json_extract(json, "$.p_end_of_trial_status")) LIKE "%transition%")
      ')
    }, error = function(e) {
      db_available <<- FALSE
    })
  }

  # ── 4. Deduplication & Cross-Register Analysis ──────────────────────────────
  euctr_all <- all_ids[is_euctr_id(all_ids)]
  ctis_all  <- all_ids[is_ctis_id(all_ids)]
  euctr_base_all <- str_replace(euctr_all, "-[A-Z0-9]{2,3}$", "")
  ctis_base_all  <- str_replace(ctis_all, "-[0-9]{2}$", "")

  n_raw          <- length(all_ids)
  n_euctr_base   <- n_distinct(euctr_base_all)
  n_ctis_base    <- n_distinct(ctis_base_all)
  n_ctis_amended <- if (length(ctis_base_all) > 0L) sum(table(ctis_base_all) > 1L) else 0L
  n_step1        <- n_euctr_base + length(ctis_all)
  n_step2        <- n_euctr_base + n_ctis_base
  n_drop_country <- max(0L, n_raw - n_step1)
  n_drop_ctis    <- max(0L, n_step1 - n_step2)
  n_drop_final   <- n_step2 - n_tot

  # Waterfall (prefers exact build_stats if present, falls back to SQLite reconstruction)
  wf_source <- if (!is.null(build_stats) && !is.null(build_stats$raw_rows_loaded)) "build_stats" else if (db_available) "sqlite_reconstructed" else "cache_only"
  if (identical(wf_source, "build_stats")) {
    bs <- build_stats
    b_raw <- bs$raw_rows_loaded %||% n_raw
    b_euctr_b <- bs$raw_euctr_base_trials %||% n_euctr_base
    b_ctis_r  <- bs$raw_ctis_rows %||% length(ctis_all)
    b_ctis_b  <- bs$raw_ctis_base_trials %||% n_ctis_base
    b_s1 <- b_euctr_b + b_ctis_r
    b_s2 <- b_euctr_b + b_ctis_b
    b_uniq <- bs$after_unique_ids_rows %||% n_tot
    wf_rows <- tibble(
      step = c(
        "Raw DB rows loaded",
        "After EUCTR country collapse",
        "After CTIS latest amendment",
        "After unique-ID & transition swaps",
        "After final cross-register dedup"
      ),
      remaining = c(b_raw, b_s1, b_s2, b_uniq, bs$final_rows %||% n_tot),
      removed   = c(0L, b_raw - b_s1, b_s1 - b_s2, b_s2 - b_uniq, b_uniq - (bs$final_rows %||% n_tot)),
      type      = c("start", "step", "step", "step", "end"),
      logic     = c(
        sprintf("All SQLite records after removing %d UUID, %d meta-info, %d -3RD records",
                bs$db_cleanup_uuid %||% 0L, bs$db_cleanup_meta %||% 0L, bs$db_cleanup_3rd %||% 0L),
        "One EudraCT base trial per country-record family; first-entered record picked deterministically",
        "Keep highest CTIS amendment suffix (-VV) per base CTIS number",
        sprintf("dbFindIdsUniqueTrials + transition swaps (title: %d, base ID: %d, EudraCT: %d, any-status twin: %d)",
                bs$swapped_trans_title %||% 0L, bs$swapped_trans_base_id %||% 0L,
                bs$swapped_trans_eudract %||% 0L, bs$swapped_any_status_twin %||% 0L),
        sprintf("Drop EUCTR duplicates of CTIS (Pass 0 transition: %d, Pass 1 CT: %d, Pass 2 title: %d, Pass 3 unlinked: %d)",
                bs$dropped_pass0_transition_dup %||% 0L, bs$dropped_pass1_ct_dup %||% 0L,
                bs$dropped_pass2_title_dup %||% 0L, bs$dropped_pass3_residual_dup %||% 0L)
      )
    )
  } else if (db_available) {
    wf_rows <- tibble(
      step = c(
        "Raw DB rows",
        "After EUCTR country collapse",
        "After CTIS latest amendment",
        "After cross-register dedup (Final cache)"
      ),
      remaining = c(n_raw, n_step1, n_step2, n_tot),
      removed   = c(0L, n_drop_country, n_drop_ctis, n_drop_final),
      type      = c("start", "step", "step", "end"),
      logic     = c(
        "All records currently present in data/trials.sqlite (post-cleanup)",
        "Collapse EUCTR member-state suffixes (-BE, -DE, ...) to unique EudraCT base trials",
        "Collapse CTIS amendment suffixes (-00, -01, ...) to latest version per trial",
        "Prefer CTIS over EUCTR duplicates (transition numbers, CT numbers, corroborated title matches)"
      )
    )
  } else {
    wf_rows <- tibble(
      step = "Final cache", remaining = n_tot, removed = 0L, type = "end",
      logic = "SQLite database not available; raw row counts skipped"
    )
  }

  # EUCTR country-row distribution & top multi-country trials
  euctr_dist <- if (db_available && length(euctr_all) > 0L) {
    tibble(raw_id = euctr_all, base = euctr_base_all) |>
      count(base, name = "country_rows") |>
      count(country_rows, name = "trials") |>
      arrange(country_rows)
  } else tibble(country_rows = integer(), trials = integer())

  euctr_top_variants <- if (db_available && length(euctr_all) > 0L) {
    cache_euctr_base <- str_replace(df$`_id`[is_euctr_id(df$`_id`)], "-[A-Z0-9]{2,3}$", "")
    tibble(raw_id = euctr_all, base = euctr_base_all, country = str_extract(euctr_all, "[A-Z0-9]{2,3}$")) |>
      group_by(base) |>
      summarise(
        n_countries = n_distinct(country),
        variants    = paste(sort(unique(country)), collapse = ", "),
        in_cache    = first(base) %in% cache_euctr_base,
        .groups     = "drop"
      ) |>
      filter(in_cache) |>
      arrange(desc(n_countries), base) |>
      slice_head(n = 30)
  } else tibble()

  # CTIS amendment distribution & top multi-version trials
  ctis_dist <- if (db_available && length(ctis_all) > 0L) {
    tibble(base = ctis_base_all) |>
      count(base, name = "versions") |>
      count(versions, name = "trials") |>
      arrange(versions)
  } else tibble(versions = integer(), trials = integer())

  ctis_top_versions <- if (db_available && length(ctis_all) > 0L) {
    tibble(
      raw_id  = ctis_all,
      base    = ctis_base_all,
      version = suppressWarnings(as.integer(str_extract(ctis_all, "[0-9]{2}$")))
    ) |>
      group_by(base) |>
      filter(n() > 1L) |>
      summarise(
        n_versions = n(),
        latest_ver = max(version, na.rm = TRUE),
        latest_id  = raw_id[which.max(version)],
        kept       = latest_id %in% df$`_id`,
        all_vers   = paste(sort(raw_id), collapse = " -> "),
        .groups    = "drop"
      ) |>
      arrange(desc(n_versions), base) |>
      slice_head(n = 30)
  } else tibble()

  # Cross-register checks:
  # 1. Strict corroborated residual duplicates (matching R/derive.R::find_residual_duplicates)
  strict_resid <- if (exists("find_residual_duplicates", envir = helpers)) {
    helpers$find_residual_duplicates(
      id               = df$`_id`,
      register         = df$register,
      title            = df$Full_title,
      sponsor          = coalesce(df$sponsor_name_raw, df$sponsor_label),
      inn              = df$DIMP_inn_name,
      euctr_end_status = if ("p_end_of_trial_status" %in% names(df)) df$p_end_of_trial_status else NA_character_
    )
  } else tibble(euctr_id = character(), ctis_id = character())

  if (nrow(strict_resid) > 0L) {
    strict_resid <- strict_resid |>
      left_join(df |> select(euctr_id = `_id`, euctr_title = Full_title, euctr_status = status), by = "euctr_id") |>
      left_join(df |> select(ctis_id = `_id`, ctis_status = status), by = "ctis_id")
  }

  # 2. Broad title-key overlap (informational — includes legitimate protocol extensions)
  ctis_by_tk <- df |>
    filter(register == "CTIS") |>
    mutate(tk = make_title_key(Full_title)) |>
    filter(!is.na(tk), nchar(tk) >= 20L) |>
    select(ctis_id = `_id`, tk, ctis_status = status)
  euctr_by_tk <- df |>
    filter(register == "EUCTR") |>
    mutate(tk = make_title_key(Full_title)) |>
    filter(!is.na(tk), nchar(tk) >= 20L) |>
    select(euctr_id = `_id`, tk, euctr_status = status)
  title_overlap_tbl <- ctis_by_tk |>
    inner_join(euctr_by_tk, by = "tk", relationship = "many-to-many") |>
    filter(ctis_id != euctr_id) |>
    distinct(euctr_id, ctis_id, .keep_all = TRUE) |>
    select(euctr_id, ctis_id, shared_title_key = tk, euctr_status, ctis_status)

  # 3. Transitioned EUCTR records in SQLite matched against CTIS
  trans_matched <- tibble()
  if (db_available && nrow(trans_df) > 0L) {
    ctis_transition <- df |>
      filter(register == "CTIS", !is.na(transition_eudract_number), transition_eudract_number != "") |>
      separate_rows(transition_eudract_number, sep = " / ") |>
      mutate(transition_eudract_number = str_trim(transition_eudract_number)) |>
      distinct(transition_eudract_number, ctis_id = `_id`, ctis_status = status)

    trans_matched <- trans_df |>
      as_tibble() |>
      rename(euctr_id = `_id`) |>
      mutate(
        euctr_base = str_replace(euctr_id, "-[A-Z0-9]{2,3}$", ""),
        tk         = make_title_key(title)
      ) |>
      distinct(euctr_base, tk, trial_status, end_status) |>
      left_join(ctis_transition, by = c("euctr_base" = "transition_eudract_number"), relationship = "many-to-many") |>
      left_join(ctis_by_tk |> distinct(tk, .keep_all = TRUE), by = "tk") |>
      mutate(
        matched_ctis_id = coalesce(ctis_id.x, ctis_id.y),
        match_method = case_when(
          !is.na(ctis_id.x) ~ "transition EudraCT number",
          !is.na(ctis_id.y) ~ "title key",
          TRUE              ~ "unmatched"
        ),
        euctr_status = coalesce(end_status, trial_status)
      ) |>
      distinct(euctr_base, .keep_all = TRUE) |>
      select(euctr_base, euctr_status, matched_ctis_id, match_method)
  }

  trans_summary <- if (nrow(trans_matched) > 0L) {
    trans_matched |> count(match_method, name = "n") |> arrange(desc(n))
  } else tibble(match_method = character(), n = integer())
  n_unmatched_transitioned <- if (nrow(trans_matched) > 0L) sum(trans_matched$match_method == "unmatched") else NA_integer_

  # ── 5. Field Lineage Matrix (driven by curation_app/R/field_spec.R) ─────────
  col_complete_pct <- function(vec) {
    if (is.null(vec) || !length(vec)) return(NA_real_)
    round(mean(!(is.na(vec) | (is.character(vec) & vec == ""))) * 100, 1)
  }
  df_euctr <- df |> filter(register == "EUCTR")
  df_ctis  <- df |> filter(register == "CTIS")

  field_lineage <- if (exists("TRIAL_FIELD_SPEC", envir = helpers)) {
    lapply(helpers$TRIAL_FIELD_SPEC, function(f) {
      nc <- f$norm_col %||% NA_character_
      in_cache <- !is.na(nc) && nc %in% names(df)
      list(
        id          = f$id,
        label       = f$label,
        group       = f$group,
        raw_cols    = if (length(f$raw_cols)) paste(f$raw_cols, collapse = " → ") else "(derived from multiple fields)",
        norm_col    = nc,
        pipeline    = f$pipeline %||% "",
        editable    = isTRUE(f$editable),
        route       = if (isTRUE(f$editable)) (f$route %||% "none") else "read_only",
        override_col = f$override_col %||% NA_character_,
        note        = f$note %||% "",
        pct_all     = if (in_cache) col_complete_pct(df[[nc]]) else NA_real_,
        pct_euctr   = if (in_cache) col_complete_pct(df_euctr[[nc]]) else NA_real_,
        pct_ctis    = if (in_cache) col_complete_pct(df_ctis[[nc]]) else NA_real_
      )
    })
  } else list()

  # ── 6. Worked Trial Traces (real examples from the live cache) ──────────────
  build_trace <- function(idx, badge, story) {
    if (length(idx) == 0L || is.na(idx[[1]])) return(NULL)
    row <- df[idx[[1]], , drop = FALSE]
    frows <- if (exists("field_rows", envir = helpers)) {
      lapply(helpers$field_rows(row), function(fr) {
        list(
          label    = fr$label,
          group    = fr$group,
          raw      = if (identical(fr$raw_status, "present")) fr$raw else paste0("(", fr$raw_status, ")"),
          norm     = fr$norm %||% "—",
          change   = fr$change,
          pipeline = fr$pipeline %||% ""
        )
      })
    } else list()
    url <- if (exists("trial_link", envir = helpers)) helpers$trial_link(row) else NULL
    list(
      badge    = badge,
      story    = story,
      id       = as.character(row$`_id`[[1]]),
      ct_number = as.character(row$CT_number[[1]] %||% ""),
      title    = as.character(row$Full_title[[1]] %||% ""),
      register = as.character(row$register[[1]]),
      analysis_register = as.character(row$analysis_register[[1]] %||% ""),
      analysis_year     = if ("analysis_year" %in% names(row)) as.integer(row$analysis_year[[1]]) else NA_integer_,
      url      = url,
      extra    = list(
        transition_eudract_number = as.character(row$transition_eudract_number[[1]] %||% ""),
        first_registration_source = as.character(row$first_registration_source[[1]] %||% ""),
        sponsor_label_source      = as.character(row$sponsor_label_source[[1]] %||% ""),
        has_non_eea_sites         = if ("has_non_eea_sites" %in% names(row)) as.character(row$has_non_eea_sites[[1]]) else "",
        has_PIP                   = if ("has_PIP" %in% names(row)) as.character(row$has_PIP[[1]]) else "",
        override_fields           = as.character(row$override_fields[[1]] %||% "")
      ),
      fields   = frows
    )
  }

  pick_first <- function(cond) {
    w <- which(cond)
    if (length(w)) w[[1]] else NA_integer_
  }

  has_str <- function(col) if (col %in% names(df)) !is.na(df[[col]]) & nzchar(trimws(as.character(df[[col]]))) else rep(FALSE, n_tot)

  idx_trans <- pick_first(
    df$register == "CTIS" & df$analysis_register == "EUCTR" &
      has_str("transition_eudract_number") & has_str("substance_label") &
      has_str("sponsor_label") & has_str("MEDDRA_organ_class")
  )
  idx_multi_spon <- pick_first(grepl("; ", coalesce(df$sponsor_label, ""), fixed = TRUE))
  if (is.na(idx_multi_spon)) {
    idx_multi_spon <- pick_first(
      df$sponsor_label_source == "pipeline" & has_str("sponsor_name_raw") &
        tolower(coalesce(df$sponsor_name_raw, "")) != tolower(coalesce(df$sponsor_label, "")) &
        has_str("substance_label") & df$age_group == "Paediatric"
    )
  }
  idx_euctr_mc <- pick_first(
    df$register == "EUCTR" & coalesce(df$n_countries, 0L) >= 5L &
      coalesce(df$has_non_eea_sites, "") == "Yes" & has_str("MEDDRA_term") &
      has_str("substance_label")
  )
  idx_sub_norm <- pick_first(
    has_str("DIMP_inn_name") & has_str("substance_label") &
      tolower(coalesce(df$DIMP_inn_name, "")) != tolower(coalesce(df$substance_label, "")) &
      df$age_group %in% c("Paediatric", "Paediatric & Adult")
  )
  idx_ctis_native <- pick_first(
    df$register == "CTIS" & df$analysis_register == "CTIS" &
      df$age_group %in% c("Paediatric", "Paediatric & Adult") &
      !is.na(df$participants_planned_eea) & has_str("MEDDRA_organ_class") &
      has_str("substance_label")
  )
  idx_override <- pick_first(has_str("override_fields"))

  traces <- Filter(Negate(is.null), list(
    build_trace(idx_trans, "Transitioned EUCTR → CTIS",
                "Migrated trial stored in CTIS but analysed in the EUCTR era via transition_eudract_number, inheriting its original EudraCT first-entry year."),
    build_trace(idx_multi_spon,
                if (any(grepl("; ", coalesce(df$sponsor_label, ""), fixed = TRUE))) "Multi-sponsor split" else "Sponsor normalisation",
                "Demonstrates raw sponsor string resolution through the v2 canonical registry and register commercial-flag precedence."),
    build_trace(idx_euctr_mc, "Multi-country EUCTR",
                "Aggregates countries, MedDRA terms, age flags, and non-EEA site flags across all country records while picking one deterministic first-entered record."),
    build_trace(idx_sub_norm, "Substance harmonisation",
                "Shows raw drug/INN/product strings resolved to EU INN canonical labels with salt and formulation harmonisation."),
    build_trace(idx_ctis_native, "CTIS-native paediatric",
                "Shows CTIS numeric SOC resolution, combined-phase parsing, EEA vs worldwide planned participant counts, and Member State status filtering."),
    if (!is.na(idx_override)) build_trace(idx_override, "Human override applied",
                "Trial with an active per-trial override applied at runtime from data/trial_overrides.csv.") else NULL
  ))

  # ── 7. Core Field Harmonisation Summaries ───────────────────────────────────
  # Age group
  age_by_reg <- df |>
    mutate(age_group = coalesce(as.character(age_group), "Unknown")) |>
    count(register, age_group, name = "n")
  age_summary <- df |>
    mutate(age_group = coalesce(as.character(age_group), "Unknown")) |>
    count(age_group, name = "n") |>
    mutate(pct = round(n / sum(n) * 100, 1))

  # Phase
  phase_by_reg <- df |>
    mutate(phase = coalesce(as.character(phase), "Unknown")) |>
    count(register, phase, name = "n") |>
    arrange(desc(n))

  # Status
  status_levels <- c("Ongoing", "Completed", "Withdrawn", "Not Authorised", "Administrative", "Unknown")
  status_by_reg <- df |>
    mutate(status = coalesce(as.character(status), "Unknown")) |>
    count(register, status, name = "n")

  # Dates & registration year
  year_by_an_reg <- if ("analysis_year" %in% names(df)) {
    df |>
      filter(!is.na(analysis_year), analysis_year >= 1995L, analysis_year <= as.integer(format(Sys.Date(), "%Y"))) |>
      count(year = as.integer(analysis_year), analysis_register = coalesce(analysis_register, "Missing"), name = "n") |>
      arrange(year)
  } else tibble()

  year_source_tbl <- if ("first_registration_source" %in% names(df)) {
    df |>
      mutate(source = coalesce(as.character(first_registration_source), "Missing")) |>
      count(register, source, name = "n") |>
      arrange(register, desc(n))
  } else tibble()

  # Days to decision histogram (log10(days+1) binned cleanly for SVG)
  days_valid <- df |>
    filter(!is.na(days_to_decision), days_to_decision >= 0, days_to_decision <= 3650) |>
    select(register, days_to_decision)
  days_breaks <- c(0, 7, 14, 30, 60, 90, 120, 180, 270, 365, 540, 730, 1095, 1825, 3650)
  days_labels <- c("0-7d", "8-14d", "15-30d", "31-60d", "61-90d", "91-120d", "121-180d",
                   "181-270d", "271-365d", "1-1.5y", "1.5-2y", "2-3y", "3-5y", "5-10y")
  days_bins <- if (nrow(days_valid) > 0L) {
    days_valid |>
      mutate(bin = cut(days_to_decision, breaks = days_breaks, labels = days_labels, include.lowest = TRUE)) |>
      count(bin, register, name = "n") |>
      filter(!is.na(bin)) |>
      mutate(bin = as.character(bin))
  } else tibble()

  # Trial duration bins
  dur_bins <- if ("trial_duration_days" %in% names(df)) {
    dur_breaks <- c(0, 90, 180, 365, 730, 1095, 1825, 2555, 3650)
    dur_labels <- c("<3m", "3-6m", "6-12m", "1-2y", "2-3y", "3-5y", "5-7y", "7-10y")
    df |>
      filter(!is.na(trial_duration_days), trial_duration_days >= 0, trial_duration_days <= 3650) |>
      mutate(bin = cut(trial_duration_days, breaks = dur_breaks, labels = dur_labels, include.lowest = TRUE)) |>
      count(bin, register, name = "n") |>
      filter(!is.na(bin)) |>
      mutate(bin = as.character(bin))
  } else tibble()

  # Countries & geography
  top_countries <- if ("Member_state" %in% names(df)) {
    df |>
      filter(!is.na(Member_state), Member_state != "") |>
      separate_rows(Member_state, sep = " / ") |>
      mutate(Member_state = str_squish(Member_state)) |>
      filter(Member_state != "") |>
      count(country = Member_state, sort = TRUE, name = "n") |>
      slice_head(n = 25)
  } else tibble()

  # Count CTIS refused Member States from member_state_status_ctis (codes 9, 11, 12)
  ctis_refused_ms <- if ("member_state_status_ctis" %in% names(df)) {
    ms_vals <- df$member_state_status_ctis[!is.na(df$member_state_status_ctis) & nzchar(df$member_state_status_ctis)]
    parts <- unlist(strsplit(ms_vals, " / ", fixed = TRUE), use.names = FALSE)
    codes <- suppressWarnings(as.integer(str_extract(parts, "\\d+$")))
    list(
      total_ms_entries   = length(parts),
      excluded_9_expired = sum(codes == 9L, na.rm = TRUE),
      excluded_11_not_auth = sum(codes == 11L, na.rm = TRUE),
      excluded_12_cancelled = sum(codes == 12L, na.rm = TRUE),
      total_excluded     = sum(codes %in% c(9L, 11L, 12L), na.rm = TRUE)
    )
  } else NULL

  non_eea_by_reg <- if ("has_non_eea_sites" %in% names(df)) {
    df |>
      mutate(val = coalesce(as.character(has_non_eea_sites), "Unknown")) |>
      count(register, val, name = "n")
  } else tibble()

  pop_summary <- if (!is.null(pop_by_year) && nrow(pop_by_year) > 0L) {
    list(
      n_rows      = nrow(pop_by_year),
      n_countries = n_distinct(pop_by_year$country),
      min_year    = min(pop_by_year$year, na.rm = TRUE),
      max_year    = max(pop_by_year$year, na.rm = TRUE)
    )
  } else NULL

  # MedDRA terms & organ classes
  top_meddra <- if ("MEDDRA_term" %in% names(df)) {
    df |>
      filter(!is.na(MEDDRA_term), MEDDRA_term != "") |>
      separate_rows(MEDDRA_term, sep = " / ") |>
      mutate(MEDDRA_term = str_squish(MEDDRA_term)) |>
      filter(MEDDRA_term != "") |>
      count(term = MEDDRA_term, sort = TRUE, name = "n") |>
      slice_head(n = 20)
  } else tibble()

  top_organ <- if ("MEDDRA_organ_class" %in% names(df)) {
    df |>
      filter(!is.na(MEDDRA_organ_class), MEDDRA_organ_class != "") |>
      separate_rows(MEDDRA_organ_class, sep = " / ") |>
      mutate(MEDDRA_organ_class = str_squish(MEDDRA_organ_class)) |>
      filter(MEDDRA_organ_class != "") |>
      count(organ = MEDDRA_organ_class, sort = TRUE, name = "n") |>
      slice_head(n = 20)
  } else tibble()

  # Participants, PIP, Orphan, Results, COVID/Late-EEA
  part_summary <- tibble(
    register = c("EUCTR", "CTIS"),
    n_known_worldwide = c(
      sum(!is.na(df_euctr$participants_planned)),
      sum(!is.na(df_ctis$participants_planned))
    ),
    median_worldwide = c(
      median(df_euctr$participants_planned, na.rm = TRUE),
      median(df_ctis$participants_planned, na.rm = TRUE)
    ),
    iqr_worldwide = c(
      paste0(round(quantile(df_euctr$participants_planned, 0.25, na.rm = TRUE)), "–",
             round(quantile(df_euctr$participants_planned, 0.75, na.rm = TRUE))),
      paste0(round(quantile(df_ctis$participants_planned, 0.25, na.rm = TRUE)), "–",
             round(quantile(df_ctis$participants_planned, 0.75, na.rm = TRUE)))
    ),
    n_known_eea = c(0L, sum(!is.na(df_ctis$participants_planned_eea))),
    median_eea  = c(NA_real_, median(df_ctis$participants_planned_eea, na.rm = TRUE))
  )

  flag_cols <- intersect(c("has_PIP", "has_results", "is_orphan"), names(df))
  flags_dist <- if (length(flag_cols) > 0L) {
    df |>
      select(register, all_of(flag_cols)) |>
      pivot_longer(-register, names_to = "flag", values_to = "value", values_transform = list(value = as.character)) |>
      mutate(value = coalesce(value, "Unknown")) |>
      count(flag, register, value, name = "n") |>
      group_by(flag, register) |>
      mutate(pct = round(n / sum(n) * 100, 1)) |>
      ungroup()
  } else tibble()

  pip_placeholder_n <- if ("PIP_status" %in% names(df)) {
    sum(grepl("EMEA-000000-PIP00-00", coalesce(df$PIP_status, ""), fixed = TRUE))
  } else 0L

  pip_summary <- list(
    placeholder_count = as.integer(pip_placeholder_n),
    trials_with_pip_substances = if ("pip_active_substances" %in% names(df)) sum(has_str("pip_active_substances")) else 0L,
    ema_decisions_rows = if (!is.null(pip_decisions)) nrow(pip_decisions) else 0L,
    ema_full_waivers   = if (!is.null(pip_decisions) && "has_full_waiver" %in% names(pip_decisions)) sum(pip_decisions$has_full_waiver %in% c(TRUE, "TRUE", "Yes"), na.rm = TRUE) else NA_integer_,
    ema_deferrals      = if (!is.null(pip_decisions) && "has_deferral" %in% names(pip_decisions)) sum(pip_decisions$has_deferral %in% c(TRUE, "TRUE", "Yes"), na.rm = TRUE) else NA_integer_
  )

  spike_2021 <- if (all(c("is_covid19", "late_first_eea_record", "analysis_year") %in% names(df))) {
    df |>
      filter(analysis_register == "EUCTR", analysis_year %in% 2018:2023) |>
      mutate(
        category = case_when(
          is_covid19 == "Yes" & late_first_eea_record == "Yes" ~ "COVID-19 & late EEA",
          is_covid19 == "Yes"                                  ~ "COVID-19",
          late_first_eea_record == "Yes"                       ~ "Late first EEA (>=3y gap)",
          TRUE                                                 ~ "Standard EudraCT"
        )
      ) |>
      count(year = as.integer(analysis_year), category, name = "n") |>
      pivot_wider(names_from = year, values_from = n, values_fill = 0L)
  } else tibble()

  # ── 8. Sponsor Normalisation v2 ─────────────────────────────────────────────
  spon_has_v2 <- !is.null(spon_log) && all(c("raw_sponsor", "sponsor_clean", "n_trials") %in% names(spon_log))
  spon_by_canon <- if (spon_has_v2) {
    spon_log |>
      filter(!is.na(sponsor_clean), sponsor_clean != "") |>
      group_by(sponsor_clean) |>
      summarise(n_trials = sum(n_trials, na.rm = TRUE), n_variants = n(), .groups = "drop") |>
      arrange(desc(n_trials))
  } else tibble()

  spon_n_live <- if (!is.null(spon_registry) && "canonical" %in% names(spon_registry)) {
    if ("merged_into" %in% names(spon_registry)) sum(is.na(spon_registry$merged_into) | spon_registry$merged_into == "") else nrow(spon_registry)
  } else NA_integer_
  spon_n_merged <- if (!is.null(spon_registry) && "merged_into" %in% names(spon_registry)) {
    sum(!is.na(spon_registry$merged_into) & spon_registry$merged_into != "")
  } else NA_integer_

  # Human curation count: v2 assignments (decided_by == "human") + optional legacy ledger
  spon_human_v2 <- if (!is.null(spon_assign) && "decided_by" %in% names(spon_assign)) {
    sum(spon_assign$decided_by == "human", na.rm = TRUE)
  } else 0L
  spon_human_ledger <- if (!is.null(legacy_ledger) && "domain" %in% names(legacy_ledger)) {
    sum(legacy_ledger$domain %in% "sponsor", na.rm = TRUE)
  } else 0L
  spon_multi_trials <- sum(grepl("; ", coalesce(df$sponsor_label, ""), fixed = TRUE))

  # Lorenz concentration points (sampled cleanly along log rank so SVG stays fast)
  spon_lorenz <- if (nrow(spon_by_canon) > 10L) {
    conc <- spon_by_canon |>
      mutate(rank = row_number(), cum_share = round(cumsum(n_trials) / sum(n_trials) * 100, 2))
    idx <- unique(round(c(1:20, exp(seq(log(21), log(nrow(conc)), length.out = 90)), nrow(conc))))
    idx <- sort(unique(pmin(pmax(idx, 1L), nrow(conc))))
    conc[idx, c("rank", "cum_share"), drop = FALSE]
  } else tibble()

  spon_milestones <- if (nrow(spon_by_canon) > 10L) {
    tot <- sum(spon_by_canon$n_trials)
    cs  <- cumsum(spon_by_canon$n_trials) / tot * 100
    ks  <- c(10L, 50L, 100L, 500L, 1000L)
    ks  <- ks[ks <= nrow(spon_by_canon)]
    tibble(rank = ks, cum_pct = round(cs[ks], 1))
  } else tibble()

  spon_type_dist <- if (spon_has_v2 && "sponsor_type" %in% names(spon_log)) {
    spon_log |>
      mutate(sponsor_type = coalesce(na_if(str_trim(as.character(sponsor_type)), ""), "unknown")) |>
      count(sponsor_type, wt = n_trials, name = "n_trials", sort = TRUE)
  } else tibble()

  spon_conf_bands <- if (spon_has_v2 && "confidence" %in% names(spon_log)) {
    spon_log |>
      mutate(band = cut(
        suppressWarnings(as.numeric(confidence)),
        breaks = c(0, 0.5, 0.7, 0.75, 0.9, 1),
        labels = c("<= 0.50", "0.50–0.70", "0.70–0.75", "0.75–0.90", "> 0.90"),
        include.lowest = TRUE
      )) |>
      mutate(band = coalesce(as.character(band), "Missing")) |>
      count(band, wt = n_trials, name = "n_trials")
  } else tibble()

  spon_provenance <- if (!is.null(spon_assign) && nrow(spon_assign) > 0L) {
    votes <- parse_hpc_votes(spon_assign$reason)
    list(
      by_decided_by = df_to_records(spon_assign |> mutate(decided_by = coalesce(decided_by, "unrecorded")) |> count(decided_by, name = "n", sort = TRUE)),
      by_channel    = df_to_records(spon_assign |> mutate(channel = coalesce(channel, "unrecorded")) |> count(channel, name = "n", sort = TRUE)),
      by_model      = df_to_records(spon_assign |> mutate(model_id = coalesce(model_id, "unrecorded")) |> count(model_id, name = "n", sort = TRUE)),
      hpc_votes     = if (any(!is.na(votes))) df_to_records(tibble(vote = votes[!is.na(votes)]) |> count(vote, name = "n", sort = TRUE)) else list()
    )
  } else NULL

  spon_spend_summary <- if (!is.null(spon_spend) && nrow(spon_spend) > 0L && "cost_usd" %in% names(spon_spend)) {
    list(
      total_usd = round(sum(spon_spend$cost_usd, na.rm = TRUE), 2),
      total_requests = if ("n_requests" %in% names(spon_spend)) sum(spon_spend$n_requests, na.rm = TRUE) else NA_integer_,
      by_pass = df_to_records(
        spon_spend |>
          group_by(pass, model_id) |>
          summarise(n_requests = sum(n_requests, na.rm = TRUE), cost_usd = round(sum(cost_usd, na.rm = TRUE), 2), .groups = "drop") |>
          arrange(desc(cost_usd))
      )
    )
  } else NULL

  # ── 9. Substance Normalisation v2 & Vaccines ────────────────────────────────
  sub_has_v2 <- !is.null(sub_log) && all(c("raw_substance", "substance_clean", "match_status", "n_trials") %in% names(sub_log))
  sub_raw_pairs  <- if (!is.null(sub_raw)) nrow(sub_raw) else NA_integer_
  sub_raw_unique <- if (!is.null(sub_raw) && "raw_substance" %in% names(sub_raw)) n_distinct(sub_raw$raw_substance, na.rm = TRUE) else NA_integer_
  sub_label_trials <- if (!is.null(sub_labels) && "_id" %in% names(sub_labels)) n_distinct(sub_labels$`_id`) else sum(has_str("substance_label"))
  sub_n_live <- if (!is.null(sub_registry) && "canonical" %in% names(sub_registry)) {
    if ("merged_into" %in% names(sub_registry)) sum(is.na(sub_registry$merged_into) | sub_registry$merged_into == "") else nrow(sub_registry)
  } else NA_integer_
  sub_n_merged <- if (!is.null(sub_registry) && "merged_into" %in% names(sub_registry)) {
    sum(!is.na(sub_registry$merged_into) & sub_registry$merged_into != "")
  } else NA_integer_

  sub_human_v2 <- if (!is.null(sub_assign) && "decided_by" %in% names(sub_assign)) {
    sum(sub_assign$decided_by == "human", na.rm = TRUE)
  } else 0L

  sub_status_wt <- if (sub_has_v2) {
    sub_log |>
      count(match_status, wt = n_trials, name = "n_trials") |>
      left_join(sub_log |> count(match_status, name = "n_strings"), by = "match_status")
  } else tibble()

  sub_decided_wt <- if (sub_has_v2 && "decided_by" %in% names(sub_log)) {
    sub_log |>
      filter(match_status == "accepted") |>
      mutate(decided_by = coalesce(na_if(as.character(decided_by), ""), "unrecorded")) |>
      count(decided_by, wt = n_trials, name = "n_trials", sort = TRUE) |>
      left_join(
        sub_log |>
          filter(match_status == "accepted") |>
          mutate(decided_by = coalesce(na_if(as.character(decided_by), ""), "unrecorded")) |>
          count(decided_by, name = "n_strings"),
        by = "decided_by"
      )
  } else tibble()

  sub_type_wt <- if (sub_has_v2 && "substance_type" %in% names(sub_log)) {
    sub_log |>
      filter(match_status == "accepted", !is.na(substance_type), substance_type != "") |>
      count(substance_type, wt = n_trials, name = "n_trials", sort = TRUE) |>
      slice_head(n = 15)
  } else tibble()

  sub_provenance <- if (!is.null(sub_assign) && nrow(sub_assign) > 0L) {
    votes <- parse_hpc_votes(sub_assign$reason)
    list(
      by_decided_by = df_to_records(sub_assign |> mutate(decided_by = coalesce(decided_by, "unrecorded")) |> count(decided_by, name = "n", sort = TRUE)),
      by_channel    = df_to_records(sub_assign |> mutate(channel = coalesce(channel, "unrecorded")) |> count(channel, name = "n", sort = TRUE)),
      by_model      = df_to_records(sub_assign |> mutate(model_id = coalesce(model_id, "unrecorded")) |> count(model_id, name = "n", sort = TRUE)),
      hpc_votes     = if (any(!is.na(votes))) df_to_records(tibble(vote = votes[!is.na(votes)]) |> count(vote, name = "n", sort = TRUE)) else list()
    )
  } else NULL

  # Per-trial active substance counts by register and age group
  active_by_trial <- if (sub_has_v2 && !is.null(sub_raw) && all(c("_id", "raw_substance") %in% names(sub_raw))) {
    sub_raw |>
      inner_join(
        sub_log |>
          filter(match_status == "accepted", !is.na(substance_clean), substance_clean != "") |>
          select(raw_substance, substance_clean),
        by = "raw_substance"
      ) |>
      distinct(`_id`, substance_clean) |>
      left_join(df |> select(`_id`, register, age_group), by = "_id")
  } else tibble()

  sub_top <- if (nrow(active_by_trial) > 0L) {
    active_by_trial |>
      count(substance_clean, register, name = "n") |>
      group_by(substance_clean) |>
      mutate(total = sum(n)) |>
      ungroup() |>
      filter(substance_clean %in% (
        active_by_trial |> count(substance_clean, sort = TRUE) |> slice_head(n = 30) |> pull(substance_clean)
      )) |>
      arrange(desc(total), substance_clean)
  } else tibble()

  sub_age_mix <- if (nrow(active_by_trial) > 0L) {
    top15 <- active_by_trial |> count(substance_clean, sort = TRUE) |> slice_head(n = 15) |> pull(substance_clean)
    active_by_trial |>
      filter(substance_clean %in% top15) |>
      mutate(age_group = coalesce(as.character(age_group), "Unknown")) |>
      count(substance_clean, age_group, name = "n") |>
      group_by(substance_clean) |>
      mutate(pct = round(n / sum(n) * 100, 1)) |>
      ungroup()
  } else tibble()

  sub_spend_summary <- if (!is.null(sub_spend) && nrow(sub_spend) > 0L && "cost_usd" %in% names(sub_spend)) {
    list(
      total_usd = round(sum(sub_spend$cost_usd, na.rm = TRUE), 2),
      total_requests = if ("n_requests" %in% names(sub_spend)) sum(sub_spend$n_requests, na.rm = TRUE) else NA_integer_,
      by_pass = df_to_records(
        sub_spend |>
          group_by(pass, model_id) |>
          summarise(n_requests = sum(n_requests, na.rm = TRUE), cost_usd = round(sum(cost_usd, na.rm = TRUE), 2), .groups = "drop") |>
          arrange(desc(cost_usd))
      )
    )
  } else NULL

  # Deterministic share (trial occurrences resolved with no LLM)
  sub_det_trials <- if (nrow(sub_decided_wt) > 0L) {
    sum(sub_decided_wt$n_trials[sub_decided_wt$decided_by %in% c("registry", "human")], na.rm = TRUE)
  } else NA_integer_
  sub_acc_trials <- if (nrow(sub_status_wt) > 0L) {
    sum(sub_status_wt$n_trials[sub_status_wt$match_status == "accepted"], na.rm = TRUE)
  } else NA_integer_
  sub_det_pct <- if (!is.na(sub_det_trials) && !is.na(sub_acc_trials) && sub_acc_trials > 0L) {
    round(sub_det_trials / sub_acc_trials * 100, 1)
  } else NA_real_

  # ── 10. Human Curation & Per-Trial Overrides ────────────────────────────────
  override_field_counts <- if ("override_fields" %in% names(df) && any(has_str("override_fields"))) {
    df |>
      filter(has_str("override_fields")) |>
      select(`_id`, override_fields) |>
      separate_rows(override_fields, sep = " / ") |>
      count(field = str_trim(override_fields), name = "n_trials", sort = TRUE)
  } else tibble(field = character(), n_trials = integer())

  # ── 11. Schema Completeness & Missingness Heatmap ───────────────────────────
  schema_tbl <- tibble(
    column    = names(df),
    type      = vapply(df, function(x) class(x)[1], character(1)),
    non_miss  = vapply(df, function(x) sum(!(is.na(x) | (is.character(x) & x == ""))), integer(1)),
    pct_all   = round(non_miss / n_tot * 100, 1),
    pct_euctr = vapply(df_euctr, col_complete_pct, numeric(1)),
    pct_ctis  = vapply(df_ctis, col_complete_pct, numeric(1)),
    n_unique  = vapply(df, function(x) n_distinct(x, na.rm = TRUE), integer(1))
  ) |>
    arrange(pct_all, column)

  heat_cols <- intersect(c(
    "CT_number", "Full_title", "MEDDRA_term", "MEDDRA_organ_class", "Member_state",
    "sponsor_label", "sponsor_type", "phase", "status", "has_PIP", "has_results",
    "is_orphan", "has_non_eea_sites", "submission_date_parsed", "decision_date",
    "start_date", "days_to_decision", "trial_duration_days", "analysis_year",
    "first_registration_date", "participants_planned", "participants_planned_eea",
    "DIMP_product_name", "DIMP_inn_name", "substance_label"
  ), names(df))

  missing_heatmap <- tibble(
    column     = heat_cols,
    euctr_miss = vapply(heat_cols, function(c) round(100 - col_complete_pct(df_euctr[[c]]), 1), numeric(1)),
    ctis_miss  = vapply(heat_cols, function(c) round(100 - col_complete_pct(df_ctis[[c]]), 1), numeric(1)),
    all_miss   = vapply(heat_cols, function(c) round(100 - col_complete_pct(df[[c]]), 1), numeric(1))
  ) |>
    arrange(desc(all_miss))

  # ── 12. Automated Data Quality Scorecard ────────────────────────────────────
  cache_mtime <- file.info(cache_file)$mtime
  db_mtime    <- if (db_available) file.info(db_file)$mtime else as.POSIXct(NA)
  cache_stale <- isTRUE(db_available && !is.na(db_mtime) && !is.na(cache_mtime) && cache_mtime < db_mtime)

  active_sentinels <- names(Filter(Negate(is.null), sentinels))

  ct_dupes <- df |>
    filter(!is.na(canonical_trial_id), canonical_trial_id != "") |>
    add_count(canonical_trial_id) |>
    filter(n > 1L) |>
    arrange(canonical_trial_id) |>
    select(any_of(c("_id", "register", "canonical_trial_id", "CT_number", "transition_eudract_number", "sponsor_label", "status")))
  n_ct_dupes <- n_distinct(ct_dupes$canonical_trial_id)

  unmapped_status <- if (!is.null(log_status_c) && all(c("register", "raw", "normalised", "n_trials") %in% names(log_status_c))) {
    log_status_c |>
      filter(register == "CTIS", !is.na(raw), str_detect(as.character(raw), "^[0-9]+$"), !(as.character(raw) %in% as.character(1:6))) |>
      arrange(desc(n_trials))
  } else tibble()
  n_unmapped_status <- if (nrow(unmapped_status) > 0L) sum(unmapped_status$n_trials, na.rm = TRUE) else 0L

  country_fail <- if (!is.null(log_country) && all(c("raw", "normalised", "n_trials") %in% names(log_country))) {
    log_country |>
      filter(!is.na(raw), raw != "", is.na(normalised) | normalised == "") |>
      arrange(desc(n_trials)) |>
      slice_head(n = 50)
  } else tibble()
  n_country_fail <- if (nrow(country_fail) > 0L) sum(country_fail$n_trials, na.rm = TRUE) else 0L
  n_zero_country <- sum(is.na(df$n_countries) | df$n_countries == 0L)

  organ_unresolved <- if (!is.null(log_organ) && all(c("raw", "normalised", "n_trials") %in% names(log_organ))) {
    log_organ |>
      filter(!is.na(normalised), str_detect(as.character(normalised), "^[0-9]+$")) |>
      arrange(desc(n_trials)) |>
      slice_head(n = 50)
  } else tibble()
  n_organ_unresolved <- if (nrow(organ_unresolved) > 0L) sum(organ_unresolved$n_trials, na.rm = TRUE) else 0L

  junk_pat <- regex("\\bGmbH\\b|\\bInc\\.?\\b|\\bLtd\\.?\\b|\\bS\\.A\\.\\b|\\bAG\\b|\\bB\\.V\\.\\b|\\bLLC\\b|\\bPLC\\b", ignore_case = FALSE)
  sponsor_junk <- df |>
    filter(!is.na(sponsor_label), str_detect(sponsor_label, junk_pat)) |>
    count(sponsor_label, sponsor_label_source, sort = TRUE, name = "n_trials") |>
    slice_head(n = 40)
  n_sponsor_junk <- sum(!is.na(df$sponsor_label) & str_detect(df$sponsor_label, junk_pat))

  n_spon_unknown <- if (spon_has_v2) sum(spon_log$match_status == "unknown", na.rm = TRUE) else NA_integer_
  n_sub_unknown  <- if (sub_has_v2) sum(sub_log$match_status == "unknown", na.rm = TRUE) else NA_integer_
  n_spon_backlog <- if (!is.null(spon_backlog)) nrow(spon_backlog) else 0L
  n_sub_backlog  <- if (!is.null(sub_backlog)) nrow(sub_backlog) else 0L

  n_completed_no_dec <- sum(df$status == "Completed" & is.na(df$decision_date), na.rm = TRUE)
  days_neg <- df |>
    filter(!is.na(days_to_decision), days_to_decision < 0) |>
    select(any_of(c("_id", "register", "submission_date_parsed", "decision_date", "days_to_decision"))) |>
    slice_head(n = 30)
  days_extreme <- df |>
    filter(!is.na(days_to_decision), days_to_decision > 3650) |>
    arrange(desc(days_to_decision)) |>
    select(any_of(c("_id", "register", "sponsor_label", "submission_date_parsed", "decision_date", "days_to_decision"))) |>
    slice_head(n = 30)
  year_implaus <- if ("analysis_year" %in% names(df)) {
    df |>
      filter(!is.na(analysis_year), analysis_year < 1995L | analysis_year > as.integer(format(Sys.Date(), "%Y"))) |>
      select(any_of(c("_id", "register", "first_registration_date", "first_registration_source", "analysis_year"))) |>
      slice_head(n = 30)
  } else tibble()

  mk_check <- function(id, category, title, status, severity, count, detail, action, evidence = NULL) {
    list(
      id       = id,
      category = category,
      title    = title,
      status   = status,   # "pass" | "warn" | "fail" | "info"
      severity = severity, # "High" | "Medium" | "Low" | "Info"
      count    = count,
      detail   = detail,
      action   = action,
      evidence = if (!is.null(evidence) && nrow(evidence) > 0L) df_to_records(evidence, max_rows = 40L) else list()
    )
  }

  quality_checks <- list(
    mk_check(
      "cache_freshness", "Build", "Cache freshness vs SQLite database",
      if (!db_available) "info" else if (cache_stale) "warn" else "pass",
      if (cache_stale) "Medium" else "Info",
      if (cache_stale) 1L else 0L,
      if (!db_available) "SQLite DB unavailable on this host (deployed/cache-only mode)."
      else if (cache_stale) sprintf("trials_cache.rds (%s) predates trials.sqlite (%s).", safe_mtime_utc(cache_file), safe_mtime_utc(db_file))
      else "trials_cache.rds is up to date with trials.sqlite.",
      "Run rebuild_cache.R (via nightly or scratch script) when SQLite is newer."
    ),
    mk_check(
      "nightly_sentinels", "Operations", "Nightly / HPC failure sentinels",
      if (length(active_sentinels) > 0L) "fail" else "pass",
      "High",
      length(active_sentinels),
      if (length(active_sentinels) > 0L) paste("Active sentinel(s):", paste(active_sentinels, collapse = ", "))
      else "No nightly or HPC failure sentinels present.",
      "Inspect nightly_deploy.log and N_nightly_runs.csv for the failing stage."
    ),
    mk_check(
      "canonical_dupes", "Deduplication", "Duplicate canonical_trial_id values in cache",
      if (n_ct_dupes > 0L) "fail" else "pass",
      "High",
      n_ct_dupes,
      sprintf("%d canonical trial ID(s) appear more than once in trials_cache.rds.", n_ct_dupes),
      "Inspect transition_eudract_number swaps and latest CTIS amendment retention.",
      ct_dupes
    ),
    mk_check(
      "strict_residual_dupes", "Deduplication", "Corroborated residual EUCTR/CTIS duplicates (find_residual_duplicates)",
      if (nrow(strict_resid) > 0L) "fail" else "pass",
      "High",
      nrow(strict_resid),
      sprintf("%d unlinked EUCTR/CTIS pair(s) share >60-char title + sponsor/INN with non-ended EUCTR status.", nrow(strict_resid)),
      "Rebuild cache so Pass 3 deduplication drops these pairs.",
      strict_resid
    ),
    mk_check(
      "title_only_overlap", "Deduplication", "Title-only cross-register overlaps (informational)",
      if (nrow(title_overlap_tbl) > 0L) "info" else "pass",
      "Info",
      nrow(title_overlap_tbl),
      sprintf("%d EUCTR/CTIS pair(s) share an 80-char title prefix (includes legitimate protocol extensions and completed trials).", nrow(title_overlap_tbl)),
      "Not collapsed automatically unless corroborated by transition ID or sponsor/INN + active status.",
      title_overlap_tbl
    ),
    mk_check(
      "unmatched_transitioned", "Deduplication", "Transitioned EUCTR records in SQLite without CTIS match",
      if (is.na(n_unmatched_transitioned)) "info" else if (n_unmatched_transitioned > 0L) "warn" else "pass",
      "Medium",
      if (is.na(n_unmatched_transitioned)) 0L else n_unmatched_transitioned,
      if (is.na(n_unmatched_transitioned)) "SQLite DB unavailable."
      else sprintf("%d EUCTR record(s) marked transitioned have no CTIS match by transition number or title key.", n_unmatched_transitioned),
      "Refresh CTIS data; some trials have not yet been published publicly in CTIS after transition.",
      if (nrow(trans_matched) > 0L) trans_matched |> filter(match_method == "unmatched") else tibble()
    ),
    mk_check(
      "unmapped_ctis_status", "Status", "Unmapped numeric CTIS status codes",
      if (n_unmapped_status > 0L) "fail" else "pass",
      "High",
      n_unmapped_status,
      sprintf("%d trial(s) carry numeric CTIS status codes outside 1–6.", n_unmapped_status),
      "Update CTIS status lookup in R/data_prep.R.",
      unmapped_status
    ),
    mk_check(
      "country_unmapped", "Geography", "Country strings normalised to missing & 0-country trials",
      if (n_country_fail > 0L || n_zero_country > 0L) "warn" else "pass",
      "Medium",
      n_country_fail + n_zero_country,
      sprintf("%d country entry/entries normalised to missing; %d trial(s) have 0/NA EEA countries.", n_country_fail, n_zero_country),
      "Add valid country spellings to R/countries.R; verify whether 0-country CTIS trials were refused in all Member States.",
      country_fail
    ),
    mk_check(
      "organ_unresolved", "MedDRA", "Unresolved numeric CTIS MedDRA SOC codes",
      if (n_organ_unresolved > 0L) "warn" else "pass",
      "Medium",
      n_organ_unresolved,
      sprintf("%d organ-class entry/entries remain numeric codes after lookup.", n_organ_unresolved),
      "Extend ctis_soc_lookup in R/meddra.R.",
      organ_unresolved
    ),
    mk_check(
      "sponsor_unassigned_junk", "Sponsors", "Unassigned sponsor strings & legal-suffix fallback labels",
      if (isTRUE(n_spon_unknown > 0L) || n_sponsor_junk > 0L) "warn" else "pass",
      "Medium",
      (n_spon_unknown %||% 0L) + n_sponsor_junk,
      sprintf("%s unassigned raw sponsor string(s); %d trial(s) display legal-suffix tokens (GmbH/Inc/Ltd/AG/...); %d in nightly backlog.",
              as.character(n_spon_unknown %||% "NA"), n_sponsor_junk, n_spon_backlog),
      "Run the weekly HPC cycle (hpc_cycle.sh) to assign queued strings and review fallback labels in curation_app.",
      sponsor_junk
    ),
    mk_check(
      "substance_unresolved", "Substances", "Unresolved substance strings & nightly backlog",
      if (isTRUE(n_sub_unknown > 0L) || n_sub_backlog > 0L) "warn" else "pass",
      "Medium",
      (n_sub_unknown %||% 0L) + n_sub_backlog,
      sprintf("%s unresolved raw substance string(s) in log; %d queued in N_backlog.csv.",
              as.character(n_sub_unknown %||% "NA"), n_sub_backlog),
      "Run A_resolve --incremental and weekly HPC cycle; review E_review_queue.csv in curation_app.",
      if (sub_has_v2) sub_log |> filter(match_status == "unknown") |> arrange(desc(n_trials)) |> slice_head(n = 40) else tibble()
    ),
    mk_check(
      "completed_no_decision", "Dates", "Completed trials missing decision_date",
      if (n_completed_no_dec > 0L) "warn" else "pass",
      "Low",
      n_completed_no_dec,
      sprintf("%d completed trial(s) (%.1f%% of completed) lack a competent-authority decision date in the source register.",
              n_completed_no_dec, if (sum(df$status == "Completed", na.rm = TRUE) > 0) n_completed_no_dec / sum(df$status == "Completed", na.rm = TRUE) * 100 else 0),
      "Source-register completeness limitation (largely older EUCTR filings); excluded from decision-lag distributions."
    ),
    mk_check(
      "date_anomalies", "Dates", "Implausible decision lags (<0 or >10y) & registration years",
      if (nrow(days_neg) > 0L || nrow(days_extreme) > 0L || nrow(year_implaus) > 0L) "warn" else "pass",
      "Low",
      nrow(days_neg) + nrow(days_extreme) + nrow(year_implaus),
      sprintf("%d negative lag(s); %d lag(s) > 3,650 days; %d registration year(s) outside [1995, %d].",
              nrow(days_neg), nrow(days_extreme), nrow(year_implaus), as.integer(format(Sys.Date(), "%Y"))),
      "Audit raw source dates or apply per-trial overrides in curation_app.",
      bind_rows(days_neg, days_extreme)
    )
  )

  # ── 13. Pack full searchable mapping logs (base64-gzip) ─────────────────────
  packed_logs <- if (isTRUE(embed_full_logs)) {
    list(
      sponsor   = if (spon_has_v2) pack_table_gz(
        spon_log |> arrange(desc(n_trials)),
        c("raw_sponsor", "sponsor_clean", "sponsor_parent", "sponsor_type", "match_status", "confidence", "decided_by", "n_trials")
      ) else NULL,
      substance = if (sub_has_v2) pack_table_gz(
        sub_log |> arrange(match_status, desc(n_trials)),
        c("raw_substance", "substance_clean", "substance_salt", "substance_type", "match_status", "confidence", "decided_by", "n_trials")
      ) else NULL,
      country   = if (!is.null(log_country)) pack_table_gz(
        log_country |> arrange(desc(changed), desc(n_trials)),
        c("register", "raw", "normalised", "n_trials", "changed")
      ) else NULL,
      meddra    = if (!is.null(log_meddra)) pack_table_gz(
        log_meddra |> arrange(desc(changed), desc(n_trials)),
        c("register", "raw", "normalised", "n_trials", "changed")
      ) else NULL,
      organ     = if (!is.null(log_organ)) pack_table_gz(
        log_organ |> arrange(desc(changed), desc(n_trials)),
        c("register", "raw", "normalised", "n_trials", "changed")
      ) else NULL,
      spon_queue = if (!is.null(spon_queue) && nrow(spon_queue) > 0L) pack_table_gz(
        spon_queue |> arrange(desc(n_trials)),
        intersect(c("raw_sponsor", "proposed", "confidence", "n_trials", "review_reason", "channel", "model_id"), names(spon_queue))
      ) else NULL,
      sub_queue  = if (!is.null(sub_queue) && nrow(sub_queue) > 0L) pack_table_gz(
        sub_queue |> arrange(desc(n_trials)),
        intersect(c("raw_substance", "proposed", "confidence", "n_trials", "review_reason", "channel", "model_id"), names(sub_queue))
      ) else NULL
    )
  } else list()

  git_info <- safe_git_info(root)
  collect_sec <- round(proc.time()[["elapsed"]] - t_start, 2)

  # ── Assemble final structured audit object ──────────────────────────────────
  list(
    meta = list(
      report_schema_version   = "2.0",
      generated_utc           = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
      generated_local         = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"),
      collect_seconds         = collect_sec,
      cache_load_seconds      = cache_load_sec,
      data_processing_version = paste(unique(na.omit(df$data_processing_version)), collapse = ", "),
      git_commit              = git_info$commit,
      git_branch              = git_info$branch,
      embed_full_logs         = isTRUE(embed_full_logs),
      paths = list(
        cache_path         = cache_file,
        cache_mtime_utc    = safe_mtime_utc(cache_file),
        cache_size_mb      = round((safe_size_bytes(cache_file) %||% 0) / 1048576, 2),
        db_path            = if (db_available) db_file else NULL,
        db_available       = db_available,
        db_mtime_utc       = safe_mtime_utc(db_file),
        data_dir           = data_dir,
        sponsor_v2_dir     = spon_dir,
        sponsor_v2_is_live = !identical(normalizePath(spon_dir, mustWork = FALSE),
                                        normalizePath(file.path(root, "config", "sponsor_norm_v2"), mustWork = FALSE)),
        substance_v2_dir   = sub_dir,
        substance_v2_is_live = !identical(normalizePath(sub_dir, mustWork = FALSE),
                                          normalizePath(file.path(root, "config", "substance_norm_v2"), mustWork = FALSE)),
        build_stats_present = !is.null(build_stats)
      ),
      sentinels = sentinels
    ),

    overview = list(
      n_trials            = n_tot,
      n_cols              = n_cols,
      n_euctr             = n_euctr,
      n_ctis              = n_ctis,
      n_analysis_euctr    = n_an_euctr,
      n_analysis_ctis     = n_an_ctis,
      n_migrated          = n_migrated,
      n_paediatric_any    = sum(df$age_group %in% c("Paediatric", "Paediatric & Adult"), na.rm = TRUE),
      n_not_authorised    = sum(df$status == "Not Authorised", na.rm = TRUE),
      n_human_decisions   = as.integer(spon_human_v2 + spon_human_ledger + sub_human_v2 +
                                         sum(has_str("override_fields"))),
      n_raw_db_rows       = if (db_available) n_raw else NULL,
      n_third_country_ids = if (!is.null(third_country_ids)) nrow(third_country_ids) else 0L
    ),

    field_lineage = field_lineage,
    trial_traces  = traces,

    dedup = list(
      source          = wf_source,
      db_available    = db_available,
      build_stats     = build_stats,
      waterfall       = df_to_records(wf_rows),
      n_raw           = if (db_available) n_raw else NA_integer_,
      n_euctr_raw     = length(euctr_all),
      n_ctis_raw      = length(ctis_all),
      n_euctr_base    = n_euctr_base,
      n_ctis_base     = n_ctis_base,
      n_ctis_amended  = n_ctis_amended,
      n_third_country_ledger = if (!is.null(third_country_ids)) nrow(third_country_ids) else 0L,
      euctr_dist      = df_to_records(euctr_dist),
      euctr_top       = df_to_records(euctr_top_variants),
      ctis_dist       = df_to_records(ctis_dist),
      ctis_top        = df_to_records(ctis_top_versions),
      trans_summary   = df_to_records(trans_summary),
      trans_unmatched = df_to_records(
        if (nrow(trans_matched) > 0L) trans_matched |> filter(match_method == "unmatched") else tibble(),
        max_rows = 50L
      ),
      n_strict_resid  = nrow(strict_resid),
      n_title_overlap = nrow(title_overlap_tbl)
    ),

    fields = list(
      dates = list(
        n_submission        = sum(!is.na(df$submission_date_parsed)),
        n_decision          = sum(!is.na(df$decision_date)),
        n_completed_no_dec  = n_completed_no_dec,
        median_days_to_dec  = round(median(df$days_to_decision, na.rm = TRUE), 1),
        n_duration_valid    = if ("trial_duration_days" %in% names(df)) sum(!is.na(df$trial_duration_days)) else 0L,
        median_duration_days = if ("trial_duration_days" %in% names(df)) round(median(df$trial_duration_days, na.rm = TRUE), 0) else NA_real_,
        year_by_an_reg      = df_to_records(year_by_an_reg),
        year_source         = df_to_records(year_source_tbl),
        days_bins           = df_to_records(days_bins),
        dur_bins            = df_to_records(dur_bins)
      ),
      status = list(
        by_register   = df_to_records(status_by_reg),
        log_category  = df_to_records(if (!is.null(log_status_c)) log_status_c |> arrange(register, desc(n_trials)) else tibble()),
        log_display   = df_to_records(if (!is.null(log_status_d)) log_status_d |> arrange(register, desc(n_trials)) else tibble())
      ),
      age_phase = list(
        age_by_reg  = df_to_records(age_by_reg),
        age_summary = df_to_records(age_summary),
        phase_by_reg = df_to_records(phase_by_reg),
        phase_log   = df_to_records(if (!is.null(log_phase)) log_phase |> arrange(desc(n_trials)) else tibble())
      ),
      geography = list(
        n_entries     = if (!is.null(log_country)) sum(log_country$n_trials, na.rm = TRUE) else NA_integer_,
        n_raw_unique  = if (!is.null(log_country)) n_distinct(log_country$raw) else NA_integer_,
        n_norm_unique = if (!is.null(log_country)) n_distinct(log_country$normalised, na.rm = TRUE) else NA_integer_,
        n_changed     = if (!is.null(log_country) && "changed" %in% names(log_country)) sum(log_country$n_trials[log_country$changed %in% TRUE], na.rm = TRUE) else NA_integer_,
        top_countries = df_to_records(top_countries),
        ctis_refused_ms = ctis_refused_ms,
        non_eea_by_reg  = df_to_records(non_eea_by_reg),
        population      = pop_summary
      ),
      meddra = list(
        term_entries     = if (!is.null(log_meddra)) sum(log_meddra$n_trials, na.rm = TRUE) else NA_integer_,
        term_raw_unique  = if (!is.null(log_meddra)) n_distinct(log_meddra$raw) else NA_integer_,
        term_norm_unique = if (!is.null(log_meddra)) n_distinct(log_meddra$normalised, na.rm = TRUE) else NA_integer_,
        term_changed     = if (!is.null(log_meddra) && "changed" %in% names(log_meddra)) sum(log_meddra$n_trials[log_meddra$changed %in% TRUE], na.rm = TRUE) else NA_integer_,
        organ_entries     = if (!is.null(log_organ)) sum(log_organ$n_trials, na.rm = TRUE) else NA_integer_,
        organ_raw_unique  = if (!is.null(log_organ)) n_distinct(log_organ$raw) else NA_integer_,
        organ_norm_unique = if (!is.null(log_organ)) n_distinct(log_organ$normalised, na.rm = TRUE) else NA_integer_,
        organ_changed     = if (!is.null(log_organ) && "changed" %in% names(log_organ)) sum(log_organ$n_trials[log_organ$changed %in% TRUE], na.rm = TRUE) else NA_integer_,
        soc_lookup_size   = if (exists("ctis_soc_lookup", envir = helpers)) length(helpers$ctis_soc_lookup) else NA_integer_,
        top_meddra        = df_to_records(top_meddra),
        top_organ         = df_to_records(top_organ)
      ),
      flags = list(
        participants = df_to_records(part_summary),
        flags_dist   = df_to_records(flags_dist),
        pip          = pip_summary,
        spike_2021   = df_to_records(spike_2021)
      )
    ),

    sponsors = list(
      available          = spon_has_v2,
      n_strings          = if (spon_has_v2) nrow(spon_log) else NA_integer_,
      n_trial_rows       = if (spon_has_v2) sum(spon_log$n_trials, na.rm = TRUE) else NA_integer_,
      n_canon_displayed  = nrow(spon_by_canon),
      n_canon_live       = spon_n_live,
      n_canon_merged     = spon_n_merged,
      collapse_ratio     = if (spon_has_v2 && nrow(spon_by_canon) > 0L) round(nrow(spon_log) / nrow(spon_by_canon), 2) else NA_real_,
      n_single_trial_canon = sum(spon_by_canon$n_trials == 1L),
      n_unassigned       = n_spon_unknown,
      n_multi_sponsor_trials = spon_multi_trials,
      n_splits_rules     = if (!is.null(spon_splits)) nrow(spon_splits) else 0L,
      n_native_renames   = if (!is.null(spon_native)) nrow(spon_native) else 0L,
      n_queue_rows       = if (!is.null(spon_queue)) nrow(spon_queue) else 0L,
      n_queue_trials     = if (!is.null(spon_queue) && "n_trials" %in% names(spon_queue)) sum(spon_queue$n_trials, na.rm = TRUE) else 0L,
      n_backlog          = n_spon_backlog,
      n_human_v2         = spon_human_v2,
      n_human_ledger     = spon_human_ledger,
      n_blocks           = if (!is.null(spon_blocks) && "block_id" %in% names(spon_blocks)) n_distinct(spon_blocks$block_id) else NA_integer_,
      label_source_dist  = df_to_records(df |> mutate(source = coalesce(sponsor_label_source, "unknown")) |> count(source, name = "n", sort = TRUE)),
      top_sponsors       = df_to_records(spon_by_canon |> slice_head(n = 20)),
      lorenz             = df_to_records(spon_lorenz),
      milestones         = df_to_records(spon_milestones),
      type_dist          = df_to_records(spon_type_dist),
      conf_bands         = df_to_records(spon_conf_bands),
      provenance         = spon_provenance,
      spend              = spon_spend_summary,
      nightly_runs       = df_to_records(if (!is.null(spon_runs)) tail(spon_runs, 15) else tibble())
    ),

    substances = list(
      available         = sub_has_v2,
      n_raw_pairs       = sub_raw_pairs,
      n_raw_unique      = sub_raw_unique,
      n_log_strings     = if (sub_has_v2) nrow(sub_log) else NA_integer_,
      n_canon_live      = sub_n_live,
      n_canon_merged    = sub_n_merged,
      n_displayed       = if (sub_has_v2) n_distinct(sub_log$substance_clean[sub_log$match_status == "accepted" & !is.na(sub_log$substance_clean)]) else NA_integer_,
      n_label_trials    = sub_label_trials,
      det_share_pct     = sub_det_pct,
      n_queue_rows      = if (!is.null(sub_queue)) nrow(sub_queue) else 0L,
      n_queue_trials    = if (!is.null(sub_queue) && "n_trials" %in% names(sub_queue)) sum(sub_queue$n_trials, na.rm = TRUE) else 0L,
      n_rejected_strings = if (!is.null(sub_rejected)) nrow(sub_rejected) else 0L,
      n_backlog         = n_sub_backlog,
      n_human_v2        = sub_human_v2,
      n_salt_rollups    = if (!is.null(sub_rollups)) nrow(sub_rollups) else 0L,
      status_dist       = df_to_records(sub_status_wt),
      decided_by_dist   = df_to_records(sub_decided_wt),
      type_dist         = df_to_records(sub_type_wt),
      provenance        = sub_provenance,
      top_substances    = df_to_records(sub_top),
      age_mix           = df_to_records(sub_age_mix),
      spend             = sub_spend_summary,
      nightly_runs      = df_to_records(if (!is.null(sub_runs)) tail(sub_runs, 15) else tibble()),
      rejected_table    = df_to_records(if (!is.null(sub_rejected)) sub_rejected |> arrange(desc(n_trials)) else tibble(), max_rows = 200L),
      rules = list(
        n_vaccine_products = if (!is.null(vaccine_products)) nrow(vaccine_products) else 0L,
        n_vaccine_rules    = if (!is.null(vaccine_rules)) nrow(vaccine_rules) else 0L,
        n_manual_overrides = if (!is.null(manual_overrides)) nrow(manual_overrides) else 0L,
        n_inn_renames      = if (!is.null(inn_names)) nrow(inn_names) else 0L,
        n_vaccine_families = if (!is.null(sub_families) && "family" %in% names(sub_families)) n_distinct(sub_families$family) else
          if (!is.null(vaccine_rules) && "family" %in% names(vaccine_rules)) n_distinct(vaccine_rules$family) else 0L,
        vaccine_products   = df_to_records(vaccine_products),
        vaccine_rules      = df_to_records(vaccine_rules),
        manual_overrides   = df_to_records(manual_overrides),
        inn_names          = df_to_records(inn_names),
        family_counts      = if (!is.null(sub_families) && "family" %in% names(sub_families)) df_to_records(sub_families |> count(family, name = "n_labels", sort = TRUE)) else
          if (!is.null(vaccine_rules) && "family" %in% names(vaccine_rules)) df_to_records(vaccine_rules |> count(family, name = "n_rules", sort = TRUE)) else list()
      )
    ),

    curation = list(
      sponsor_human_v2      = spon_human_v2,
      sponsor_human_ledger  = spon_human_ledger,
      substance_human_v2    = sub_human_v2,
      trial_overrides_file_present = !is.na(trial_overrides_file) && file.exists(trial_overrides_file),
      n_trial_overrides_rows = if (!is.null(trial_overrides)) nrow(trial_overrides) else 0L,
      n_trials_with_overrides = sum(has_str("override_fields")),
      override_field_counts = df_to_records(override_field_counts),
      override_sample       = df_to_records(if (!is.null(trial_overrides)) trial_overrides |> slice_head(n = 100) else tibble()),
      deny_list             = c("_id", "register", "data_processing_version", "sponsor_*", "human_*", "substance_label", "*_raw")
    ),

    completeness = list(
      schema          = df_to_records(schema_tbl),
      missing_heatmap = df_to_records(missing_heatmap)
    ),

    quality_checks = quality_checks,
    packed_logs    = packed_logs
  )
}
