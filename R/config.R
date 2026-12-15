# Configuration of the dashboard's data layer: paths (each overridable by an
# environment variable of the same name), the status choices, the cache
# version key, the multi-sponsor separator, and the recoded-field catalogue.
#
# Loaded first (R/load_all.R), by app.R, rebuild_cache.R and tests. Relative
# paths resolve against the working directory, which app.R and rebuild_cache.R
# set to the project root before loading this file.

DB_PATH       <- Sys.getenv("DB_PATH", unset = "./data/trials.sqlite")
DB_COLLECTION <- Sys.getenv("DB_COLLECTION", unset = "trials")
CACHE_PATH    <- Sys.getenv("CACHE_PATH", unset = "trials_cache.rds")
PIP_DECISIONS_PATH <- Sys.getenv("PIP_DECISIONS_PATH", unset = "config/pip_decisions.csv")
# Human curation outranks everything the pipeline produces — see
# attach_sponsor_labels(). Read fresh on every load, never cached.
REVIEW_LEDGER_PATH <- Sys.getenv("REVIEW_LEDGER_PATH",
                                 unset = "config/review_ledger/review_decisions.csv")
# Per-trial corrections from the curation app. In data/ and not config/ because
# the nightly does `git reset --hard origin/main`, which reverts config/ every
# night — the trap AGENTS/DEPLOY.md documents for SPONSOR_V2_DIR. It reaches
# Posit the same way the label CSVs do, force-added onto the deploy branch.
TRIAL_OVERRIDES_PATH <- Sys.getenv("TRIAL_OVERRIDES_PATH",
                                   unset = "data/trial_overrides.csv")
SPONSOR_QUEUE_PATH <- Sys.getenv("SPONSOR_QUEUE_PATH",
                                 unset = "config/sponsor_norm_v2/E_review_queue.csv")
STATUS_CHOICES <- c("Ongoing", "Completed", "Withdrawn", "Not Authorised", "Administrative", "Unknown")
# What the status filter selects by default and on reset. Refused applications
# never ran, so counting them as trials biases every trend upwards (flaw 5);
# they stay in the cache and one click brings them back.
STATUS_DEFAULT <- setdiff(STATUS_CHOICES, "Not Authorised")
# Cache-invalidation key, NOT the app version: bump it only when the data that
# lands in trials_cache.rds changes shape or meaning. A release that touches the
# UI alone leaves it alone, or every deployment pays for a full rebuild.
DATA_PROCESSING_VERSION <- "2026-12-v0.22.6-population-by-year"
# Joins the labels of a trial with several sponsors (see sponsor_long()). It is
# defined HERE, before the data load, because attach_sponsor_labels() uses it
# while the app starts: defined further down, the load failed with "object
# 'SPONSOR_SEP' not found" and the app came up with no data.
SPONSOR_SEP <- "; "

# The recoded-field catalogue, SHARED with curation_app/. It lives there because
# a Posit bundle is rooted at a directory and cannot reference paths above it, so
# the curation app cannot reach up into the repo root — but this app can reach
# down. manifest.json carries the path explicitly; if it is dropped from the
# bundle this source() is what says so.
#
# Sourced HARD, not guarded with file.exists(). A missing spec would otherwise
# render a trial-detail modal with no rows in it and nothing anywhere would
# report that — the same silent-success failure the regression gate is built to
# avoid.
FIELD_SPEC_PATH <- Sys.getenv("FIELD_SPEC_PATH",
                              unset = "curation_app/R/field_spec.R")
source(FIELD_SPEC_PATH)
