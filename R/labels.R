# Sponsor labels and per-trial corrections, applied on every load: the sponsor
# display-label precedence (human ledger > pipeline labels > raw name), the
# sponsor-type groups and readable labels, the per-trial overrides with their
# deny list, and the sponsor review queue. No Shiny.

normalize_sponsor_name <- function(x) {
  # Minimal stub — full regex normalisation was replaced by the sponsor
  # normalisation pipeline (trial_sponsor_labels.csv). sponsor_label =
  # coalesce(pipeline output, this stub) provides the enriched display name.
  x <- str_trim(as.character(x))
  x[x %in% c("NA", "", "NULL")] <- NA_character_
  x <- str_replace_all(x, "\\s{2,}", " ")
  x
}

# ══════════════════════════════════════════════════════════════════════════════
# SPONSOR DISPLAY LABEL — precedence, highest first
# ══════════════════════════════════════════════════════════════════════════════
#
#   1. HUMAN CURATION   config/review_ledger/review_decisions.csv
#   2. pipeline label   data/trial_sponsor_labels.csv (sponsor_clean)
#   3. raw sponsor      sponsor_name
#
# A reviewer's decision is the top of that list and nothing downstream may
# override it. The ledger is read on EVERY load and never enters
# trials_cache.rds, so a curation decision is live on the next app start without
# a cache rebuild — which matters because curation happens continuously in
# the reviewer app (retired to LEGACY/ pending a rewrite), on its own
# schedule, long after the pipeline last ran.
#
# The ledger is append-only and a reviewer may change their mind, so the LATEST
# row per raw sponsor wins (the same rule curation_app's latest_decisions()
# applies). Join key is the RAW sponsor string: `row_key` in the ledger,
# `raw_sponsor` in the labels file, `sponsor_name_raw` on the trial rows.
#
# A `reject` clears the pipeline label rather than replacing it — the reviewer
# has said the proposal is wrong without supplying a better one, so the display
# falls back to the raw name instead of continuing to show something a human
# has explicitly refused.

read_human_sponsor_decisions <- function(path = REVIEW_LEDGER_PATH) {
  if (!file.exists(path)) return(NULL)
  led <- tryCatch(
    readr::read_csv(path, col_types = readr::cols(.default = readr::col_character()),
                    progress = FALSE),
    error = function(e) NULL)
  if (is.null(led) || !nrow(led)) return(NULL)
  needed <- c("row_key", "action")
  if (!all(needed %in% names(led))) return(NULL)
  if (!"domain" %in% names(led)) led$domain <- "sponsor"
  if (!"final_value" %in% names(led)) led$final_value <- NA_character_
  if (!"decided_at_utc" %in% names(led)) led$decided_at_utc <- ""

  led |>
    dplyr::filter(domain %in% "sponsor",
                  action %in% c("accept", "edit", "reject"),
                  !is.na(row_key), nzchar(row_key)) |>
    dplyr::arrange(decided_at_utc) |>
    dplyr::group_by(row_key) |>
    dplyr::slice_tail(n = 1L) |>
    dplyr::ungroup() |>
    dplyr::transmute(
      sponsor_name_raw = row_key,
      human_label = dplyr::if_else(action %in% "reject", NA_character_,
                                   dplyr::na_if(str_trim(final_value), "")),
      human_action = action
    )
}

attach_sponsor_labels <- function(d, data_dir) {
  d <- dplyr::select(d, -dplyr::any_of(c("sponsor_clean", "sponsor_label",
                                         "sponsor_parent", "sponsor_type",
                                         "sponsor_label_source", "sponsor_raw_parts",
                                         "human_label", "human_action")))
  human <-tryCatch(read_human_sponsor_decisions(), error = function(e) NULL)
  if (is.null(human) || !nrow(human)) {
    human <- tibble::tibble(sponsor_name_raw = character(), human_label = character(),
                            human_action = character())
  }
  if (!"sponsor_name_raw" %in% names(d)) d$sponsor_name_raw <- NA_character_

  # The labels file has one row per (trial, sponsor): a string naming two
  # sponsors is split upstream, and each part has its own label. The human
  # ledger is keyed on the raw string, so it is applied PER PART (raw_sponsor in
  # the labels file); for a trial that was not split, the part IS the trial's
  # raw string, which is what the ledger has always been keyed on.
  slabels <- NULL
  labels_path <- file.path(data_dir, "trial_sponsor_labels.csv")
  if (file.exists(labels_path)) {
    slabels <- tryCatch({
      x <- readr::read_csv(labels_path, show_col_types = FALSE,
                           col_types = readr::cols(.default = readr::col_character()))
      for (cl in c("raw_sponsor", "sponsor_clean", "sponsor_parent", "sponsor_type"))
        if (!cl %in% names(x)) x[[cl]] <- NA_character_
      x
    }, error = function(e) { message("Could not attach sponsor labels: ", e$message); NULL })
  }
  if (!file.exists(labels_path))
    message("WARNING: ", labels_path, " not found; sponsor labels and types are empty")

  if (!is.null(slabels) && nrow(slabels)) {
    # Precedence, per part: human label > pipeline label > the part itself.
    parts <- slabels |>
      dplyr::filter(`_id` %in% d$`_id`) |>
      dplyr::mutate(.ord = dplyr::row_number()) |>
      dplyr::left_join(dplyr::rename(human, raw_sponsor = sponsor_name_raw), by = "raw_sponsor") |>
      dplyr::mutate(
        .curated = !is.na(human_action),
        .label = dplyr::coalesce(human_label,
                                 dplyr::if_else(.curated, NA_character_, sponsor_clean),
                                 raw_sponsor),
        # The separator must stay unambiguous inside one sponsor's name.
        .label = str_replace_all(.label, fixed(SPONSOR_SEP), ", "),
        .source = dplyr::case_when(
          !is.na(human_label)   ~ "human",
          .curated              ~ "human_reject",
          !is.na(sponsor_clean) ~ "pipeline",
          TRUE                  ~ "raw")
      ) |>
      # Two parts that resolve to the same sponsor are one sponsor.
      dplyr::distinct(`_id`, .label, .keep_all = TRUE) |>
      dplyr::arrange(.ord)
    rank_src <- c(human = 1L, human_reject = 2L, pipeline = 3L, raw = 4L)
    per_trial <- parts |>
      dplyr::group_by(`_id`) |>
      dplyr::summarise(
        sponsor_label     = paste(.label, collapse = SPONSOR_SEP),
        sponsor_raw_parts = paste(str_replace_all(raw_sponsor, fixed(SPONSOR_SEP), ", "),
                                  collapse = SPONSOR_SEP),
        sponsor_clean     = paste(stats::na.omit(sponsor_clean), collapse = SPONSOR_SEP),
        # Per-trial charts by type and parent take the FIRST listed sponsor.
        sponsor_parent    = dplyr::first(sponsor_parent),
        sponsor_type      = dplyr::first(sponsor_type),
        sponsor_label_source = .source[which.min(rank_src[.source])],
        human_label       = dplyr::first(stats::na.omit(human_label)),
        human_action      = dplyr::first(stats::na.omit(human_action)),
        .groups = "drop") |>
      dplyr::mutate(sponsor_clean = dplyr::na_if(sponsor_clean, ""))
    d <- dplyr::left_join(d, per_trial, by = "_id")
    # A reviewer's decision on the WHOLE string of a trial that was later split
    # (made before the split existed) still wins over the parts: nothing
    # downstream may override a human decision. It applies only when no part has
    # a decision of its own. A reject there leaves the parts' labels standing.
    hw <- human[match(d$sponsor_name_raw, human$sponsor_name_raw), ]
    whole <- !is.na(hw$human_label) & is.na(d$human_action) &
      !is.na(d$sponsor_raw_parts) & d$sponsor_raw_parts != d$sponsor_name_raw
    if (any(whole)) {
      d$sponsor_label[whole] <- hw$human_label[whole]
      d$sponsor_raw_parts[whole] <- d$sponsor_name_raw[whole]
      d$human_label[whole] <- hw$human_label[whole]
      d$human_action[whole] <- hw$human_action[whole]
      d$sponsor_label_source[whole] <- "human"
    }
    message(sprintf("Attached sponsor labels: %d / %d trials matched (%d with 2+ sponsors)",
                    sum(!is.na(d$sponsor_label)), nrow(d),
                    sum(grepl(SPONSOR_SEP, d$sponsor_label, fixed = TRUE))))
  } else {
    d$sponsor_label <- NA_character_; d$sponsor_raw_parts <- NA_character_
    d$sponsor_clean <- NA_character_; d$sponsor_parent <- NA_character_
    d$sponsor_type <- NA_character_; d$sponsor_label_source <- NA_character_
    d$human_label <- NA_character_; d$human_action <- NA_character_
  }

  # A trial with no row in the labels file: human label on its raw string, else
  # the raw name, exactly as before.
  miss <- is.na(d$sponsor_label)
  if (any(miss)) {
    h <- human[match(d$sponsor_name_raw[miss], human$sponsor_name_raw), ]
    curated <- !is.na(h$human_action)
    d$human_label[miss]  <- h$human_label
    d$human_action[miss] <- h$human_action
    d$sponsor_label[miss] <- dplyr::coalesce(h$human_label,
                                             dplyr::if_else(curated, NA_character_, d$sponsor_name[miss]))
    d$sponsor_label_source[miss] <- dplyr::case_when(
      !is.na(h$human_label) ~ "human",
      curated               ~ "human_reject",
      TRUE                  ~ "raw")
    d$sponsor_label[miss] <- dplyr::coalesce(d$sponsor_label[miss], d$sponsor_name[miss])
  }
  message(sprintf("Applied human curation: %d decision(s), %d trial row(s)",
                  nrow(human), sum(!is.na(d$human_action))))
  d
}

# ── Sponsor type: groups for the charts, readable labels for tables ─────────
# sponsor_type holds the sponsor pipeline's lowercase entity type (industry,
# hospital, academic, cooperative_group, foundation, public_body, individual,
# network, charity, unknown), NA or "" — and a legacy cache has title-case
# "Academic"/"Industry". The value itself is never rewritten (downloads keep
# it); charts and tables map it through these two functions.
SPONSOR_TYPE_LABELS <- c(
  industry = "Industry", hospital = "Hospital", academic = "Academic",
  cooperative_group = "Cooperative group", foundation = "Foundation",
  public_body = "Public body", individual = "Individual", network = "Network",
  charity = "Charity", unknown = "Unknown")
SPONSOR_TYPE_GROUPS <- c("Industry", "Non-commercial", "Unknown")

# Industry / Non-commercial / Unknown. Case-insensitive; missing, blank and
# "unknown" are Unknown; every other type (legacy "Academic" too) is
# Non-commercial.
sponsor_type_group <- function(x) {
  k <- tolower(trimws(as.character(x)))
  out <- rep("Non-commercial", length(k))
  out[!is.na(k) & k == "industry"] <- "Industry"
  out[is.na(k) | k %in% c("", "unknown")] <- "Unknown"
  out
}

# "cooperative_group" -> "Cooperative group"; NA / "" -> "Unknown"; a value
# outside the ten known types passes through with its first letter capitalised.
sponsor_type_label <- function(x) {
  raw <- trimws(as.character(x))
  k <- tolower(raw)
  out <- unname(SPONSOR_TYPE_LABELS[k])
  other <- is.na(out) & !is.na(k) & k != ""
  out[other] <- paste0(toupper(substr(raw[other], 1, 1)),
                       substr(gsub("_", " ", raw[other]), 2, nchar(raw[other])))
  out[is.na(out)] <- "Unknown"
  out
}

# ══════════════════════════════════════════════════════════════════════════════
# PER-TRIAL OVERRIDES — one reviewer's correction to one cell
# ══════════════════════════════════════════════════════════════════════════════
#
# Sponsor and substance corrections do NOT come through here. They are written
# into the v2 registries as decided_by = "human", so the fix applies to every
# trial carrying that raw string. This file is for the fields that have no
# registry to generalise through — phase, status, MedDRA, country, age group,
# dates — where the only sensible scope is the single trial.
#
# Read on EVERY cache load and never written into trials_cache.rds, so a
# correction goes live on the next app start without a rebuild. Same contract
# read_human_sponsor_decisions() already has.
#
# Schema:
#   _id, field_id, column, value, value_type, reviewer, decided_at_utc,
#   decision_id, comment
#
# `column` is stored explicitly rather than re-derived from field_id, so that
# renaming a field in curation_app/R/field_spec.R cannot silently re-point an
# old override at a different cell. `value_type` is stored because the cache is
# typed — participants_planned is numeric, has_results logical, start_date a Date —
# and casting from a bare string with no declared type is how "12" ends up in a
# numeric column.
#
# THE DENY LIST IS THE LOAD-BEARING PART.
#
# Nothing here may touch sponsor_*, substance_label or any _raw column. The
# field spec already routes those elsewhere, but a spec is a convention and this
# file is hand-editable. Without the deny list a stray row punches a per-trial
# sponsor label through and there are two sources of truth for the same value —
# at which point the routing split is no longer enforced anywhere.
trial_override_deny <- function(d) {
  c("_id", "register", "data_processing_version",
    "sponsor_label", "sponsor_clean", "sponsor_parent", "sponsor_type",
    "sponsor_name", "sponsor_name_raw", "sponsor_label_source", "sponsor_raw_parts",
    "human_label", "human_action", "substance_label",
    grep("_raw$", names(d), value = TRUE))
}

attach_trial_overrides <- function(d, path = TRIAL_OVERRIDES_PATH) {
  # Always present, so downstream code can rely on the column existing.
  d$override_fields <- NA_character_
  if (is.null(d) || !nrow(d) || !file.exists(path)) return(d)

  ov <- tryCatch(
    readr::read_csv(path, col_types = readr::cols(.default = readr::col_character()),
                    progress = FALSE),
    error = function(e) { message("Could not read trial overrides: ", e$message); NULL })
  if (is.null(ov) || !nrow(ov)) return(d)
  if (!all(c("_id", "column", "value") %in% names(ov))) {
    message("Trial overrides: missing required columns — ignoring the file.")
    return(d)
  }
  if (!"value_type"     %in% names(ov)) ov$value_type     <- NA_character_
  if (!"decided_at_utc" %in% names(ov)) ov$decided_at_utc <- ""
  if (!"decision_id"    %in% names(ov)) ov$decision_id    <- ""

  deny <- trial_override_deny(d)
  n_in <- nrow(ov)
  refused <- ov |> dplyr::filter(column %in% deny)
  if (nrow(refused)) {
    message(sprintf("Trial overrides: REFUSED %d row(s) targeting %s — these route through the registries, not here.",
                    nrow(refused),
                    paste(sort(unique(refused$column)), collapse = ", ")))
  }

  # Columns renamed since the override was stored. `column` is stored verbatim
  # on purpose (see above), so a rename has to be mapped here or every earlier
  # decision for that field would silently stop applying.
  renamed <- c(participants_n = "participants_planned")
  hit <- !is.na(ov$column) & ov$column %in% names(renamed)
  ov$column[hit] <- unname(renamed[ov$column[hit]])

  ov <- ov |>
    dplyr::filter(!is.na(`_id`), nzchar(`_id`), !is.na(column),
                  column %in% names(d), !column %in% deny) |>
    # Defensive latest-wins. export.R already emits one row per (_id, column),
    # but this file is hand-editable and a duplicate must resolve the same way
    # the decision store resolves it rather than by row order.
    dplyr::arrange(decided_at_utc, decision_id) |>
    dplyr::distinct(`_id`, column, .keep_all = TRUE)
  if (!nrow(ov)) return(d)

  cast <- function(v, type, target) {
    if (identical(type, "numeric") || is.numeric(target))   return(suppressWarnings(as.numeric(v)))
    if (identical(type, "integer") || is.integer(target))   return(suppressWarnings(as.integer(v)))
    if (identical(type, "logical") || is.logical(target))   return(v %in% c("TRUE", "true", "T", "1", "yes", "Yes"))
    if (identical(type, "date")    || inherits(target, "Date")) return(suppressWarnings(as.Date(v)))
    as.character(v)
  }

  applied <- 0L
  for (cn in unique(ov$column)) {
    rows <- ov[ov$column == cn, ]
    idx  <- match(rows$`_id`, d$`_id`)
    keep <- !is.na(idx)
    if (!any(keep)) next
    idx <- idx[keep]; rows <- rows[keep, ]
    # An empty value means "set this to NA" — a reviewer saying the register's
    # value is wrong and there is no right one. Distinct from clearing the
    # override, which removes the row entirely and is export.R's job.
    val <- rows$value
    val[!is.na(val) & !nzchar(val)] <- NA
    d[[cn]][idx] <- cast(val, rows$value_type[[1]], d[[cn]])
    d$override_fields[idx] <- ifelse(is.na(d$override_fields[idx]), cn,
                                     paste(d$override_fields[idx], cn, sep = " / "))
    applied <- applied + length(idx)
  }

  # Two derived columns are cheap to recompute and actively misleading if not:
  # a three-country list beside "# Countries: 5" reads as a bug in the override,
  # not in the derivation. Everything else derived stays non-editable in the
  # field spec precisely so this list does not grow.
  touched <- unique(ov$column)
  if ("Member_state" %in% touched && "n_countries" %in% names(d)) {
    hit <- !is.na(d$override_fields) & grepl("Member_state", d$override_fields, fixed = TRUE)
    d$n_countries[hit] <- vapply(
      str_split(d$Member_state[hit], fixed(" / ")),
      function(x) length(unique(str_trim(x[nzchar(str_trim(x))]))), integer(1))
  }
  if (any(c("start_date", "trial_duration_end_date") %in% touched) &&
      "trial_duration_days" %in% names(d)) {
    hit <- !is.na(d$override_fields) &
      grepl("start_date|trial_duration_end_date", d$override_fields)
    dur <- as.numeric(d$trial_duration_end_date[hit] - d$start_date[hit])
    dur[is.na(dur) | dur < 0 | dur >= 3650] <- NA_real_
    d$trial_duration_days[hit] <- dur
  }

  message(sprintf("Applied %d trial override(s) across %d field(s)%s",
                  applied, length(touched),
                  if (nrow(refused)) sprintf(" (%d refused of %d)", nrow(refused), n_in) else ""))
  d
}

# The v2 review queue, surfaced so the app can show what still needs a human.
# Its rows are the pipeline's own low-confidence proposals — NOT decisions — so
# nothing here affects a displayed label until a reviewer acts on it.
load_sponsor_review_queue <- function(path = SPONSOR_QUEUE_PATH) {
  if (!file.exists(path)) return(NULL)
  tryCatch(
    readr::read_csv(path, show_col_types = FALSE, progress = FALSE),
    error = function(e) { message("Could not read sponsor review queue: ", e$message); NULL })
}
