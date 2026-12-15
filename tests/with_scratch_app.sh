#!/bin/bash
# Run a command that loads the DASHBOARD (app.R) against copies of its data,
# then prove the real data was not touched.
#
# Usage: tests/with_scratch_app.sh Rscript tests/app_load_equivalence.R
#        APP_SCRATCH_CACHE=trials_cache_local.rds tests/with_scratch_app.sh <command>
#
# Why this exists. app.R loads its data while it is being sourced, and
# load_trial_data() REBUILDS the cache when the SQLite database is newer than
# it. On a development machine that is the normal state, so a bare
# `Rscript -e 'source("app.R")'` — or a test that does the same — deletes rows
# from the 12 GB database, rewrites the normalisation logs in data/ and
# overwrites trials_cache.rds. Nothing in the output says so.
#
# Here DB_PATH points at a file that does not exist, inside a scratch
# directory. With no database the app takes its "stale cache, no database"
# path: it reads the cache, re-attaches the label files next to DB_PATH, and
# writes nothing. Every other path the app reads is redirected to a copy too.
#
# That is the theory; the hash comparison at the bottom is what makes it true
# (see tests/with_scratch_v2.sh for the day a "scratch" run overwrote
# production labels). It also fails when a NEW file appears in data/, config/,
# www/ or the repository root.
#
# Not for use inside the Docker container: app.R starts with
# try(setwd("/shiny_trials/shiny_trials")), which succeeds there and would
# leave whatever directory the command was started in.
#
# Exit 0 = the command succeeded AND the real state is byte-identical.

set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [ $# -eq 0 ]; then
    echo "usage: [APP_SCRATCH_CACHE=<cache.rds>] $0 <command> [args...]" >&2
    exit 2
fi

# A shell that sourced the rebuild env.sh has these set, and the pipeline
# scripts would follow them. This wrapper is for the dashboard only.
for v in SPONSOR_V2_DIR SUBSTANCE_V2_DIR DATA_DIR; do
    if [ -n "${!v:-}" ]; then
        echo "refusing to run: $v is set (a rebuild environment was sourced in this shell)" >&2
        exit 2
    fi
done

CACHE="${APP_SCRATCH_CACHE:-trials_cache.rds}"
if [ ! -f "$CACHE" ]; then
    echo "cannot measure: cache '$CACHE' not found" >&2
    exit 2
fi

# Content hashes for everything small enough to hash; size and mtime for the
# SQLite files (12 GB); and a plain listing of the repository root and www/, so
# a file created there shows up as a difference.
snapshot() {
    find data config -type f ! -name '.DS_Store' ! -name '*.sqlite' 2>/dev/null \
        | LC_ALL=C sort | xargs shasum -a 256 2>/dev/null
    find . -maxdepth 1 -type f -name '*.rds' | LC_ALL=C sort | xargs shasum -a 256 2>/dev/null
    find data -type f -name '*.sqlite*' 2>/dev/null | LC_ALL=C sort | while read -r f; do
        echo "$(wc -c < "$f" | tr -d ' ') $(date -r "$f" +%s) $f"
    done
    find . -maxdepth 1 ! -name '.DS_Store' | LC_ALL=C sort
    find www -type f ! -name '.DS_Store' 2>/dev/null | LC_ALL=C sort
}
BEFORE="$(snapshot)"

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/appscratch.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
mkdir -p "$SCRATCH/data" "$SCRATCH/config"

# cp -p keeps the modification times, which cache_is_valid() and the
# "last updated" line both read.
cp -p "$CACHE" "$SCRATCH/cache.rds"
# The label files the app looks for NEXT TO the database.
for f in trial_sponsor_labels.csv trial_substance_labels.csv \
         substance_normalisation_log_v2.csv trial_overrides.csv; do
    [ -f "data/$f" ] && cp -p "data/$f" "$SCRATCH/data/"
done
for f in config/pip_decisions.csv config/population_by_year.csv \
         config/sponsor_norm_v2/E_review_queue.csv \
         config/review_ledger/review_decisions.csv; do
    [ -f "$f" ] && cp -p "$f" "$SCRATCH/config/"
done

export APP_SCRATCH_ROOT="$SCRATCH"
export APP_REPO_ROOT="$ROOT"
export DB_PATH="$SCRATCH/data/trials.sqlite"          # must not exist
export CACHE_PATH="$SCRATCH/cache.rds"
export TRIAL_OVERRIDES_PATH="$SCRATCH/data/trial_overrides.csv"
export PIP_DECISIONS_PATH="$SCRATCH/config/pip_decisions.csv"
export POP_BY_YEAR_PATH="$SCRATCH/config/population_by_year.csv"
export SPONSOR_QUEUE_PATH="$SCRATCH/config/E_review_queue.csv"
export REVIEW_LEDGER_PATH="$SCRATCH/config/review_decisions.csv"
# FIELD_SPEC_PATH is deliberately NOT set: an equivalence test runs an older
# copy of the code from another directory, and each copy must load its own
# curation_app/R/field_spec.R.
unset FIELD_SPEC_PATH

"$@"
STATUS=$?

AFTER="$(snapshot)"
if [ "$BEFORE" != "$AFTER" ]; then
    echo "" >&2
    echo "FAIL: the run changed real data despite the scratch copies." >&2
    echo "Differing paths:" >&2
    diff <(printf '%s\n' "$BEFORE") <(printf '%s\n' "$AFTER") >&2
    exit 1
fi

if [ $STATUS -ne 0 ]; then
    echo "command exited $STATUS (real data is intact)" >&2
fi
exit $STATUS
