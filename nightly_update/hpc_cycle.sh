#!/bin/bash
# Weekly HPC normalisation cycle, driven from the server HOST.
#
# Called by the nightly deploy script before rebuild_cache.R, and a no-op unless
# HPC_CYCLE_ENABLED=1. Each call advances the cycle by at most one step:
#
#   idle, on HPC_CYCLE_WEEKDAY  -> hpc_cycle.R --start   (in Docker), push, qsub
#   stage submitted, job done   -> fetch, hpc_cycle.R --advance (in Docker), push, qsub
#   stage submitted, running    -> nothing (checked again next night)
#
# so a cycle needs about three nights: start (split + assign), assign->mint,
# mint->adjudicate (+ native names), adjudicate->done (a stage with nothing
# to run is passed the same night). The
# nightly's own E_emit turns the result into labels the same night it lands.
#
# The split of responsibilities is the security boundary:
#   - the CONTAINER runs R and touches only files (LLM_HPC_DIR, *_V2_DIR);
#   - this HOST script is the only thing that holds network access to the HPC.
#
# ── THE SSH KEY ───────────────────────────────────────────────────────────────
# This script never contains, prints, copies or logs key material. It connects
# through an ssh_config alias ($HPC_SSH_HOST) defined in the host user's
# ~/.ssh/config, which names a DEDICATED key (IdentityFile) used for nothing
# else. Before every connection it checks that:
#   - the alias resolves to exactly one IdentityFile, and IdentitiesOnly is on
#     (so ssh cannot fall back to, or offer, any other key);
#   - that file exists, is owned by this user, and is not readable by group or
#     others (600/400);
#   - it is NOT inside the project or inside $SHINY_ROOT — that directory is
#     bind-mounted into the Docker container, so a key there would be readable
#     by everything that runs in it, and the work tree is pushed to a PUBLIC
#     repo.
# It refuses to connect if any check fails. See README "HPC normalisation".
#
# Environment (host)
#   HPC_CYCLE_ENABLED=1        required, else this script exits 0 immediately
#   HPC_SSH_HOST               ssh_config alias for the VSC login node (required)
#   HPCLLM_BIN                 the ugent-hpc-llm CLI (default: hpcllm on PATH). All HPC
#                              traffic (copy, qsub, status, fetch) goes through it, with
#                              $HOST_DIR/hpcllm.conf as the project config.
#   HPC_REMOTE_DIR             project folder on the HPC
#                              (default: $VSC_DATA_VO_USER/<PROJECT from hpcllm.conf>)
#   HPC_CLUSTER                default litleo
#   HPC_CYCLE_WEEKDAY          1-7 (Mon-Sun) a new cycle may start; default 1
#   HPC_INSTANCE               docker container name (default rstudio-rstudio-1)
#   PROJECT_ROOT               the repo on the host (default: parent of this folder)
#   SHINY_ROOT                 host folder mounted at /shiny_trials (default: parent of PROJECT_ROOT)
#   HPC_STALE_DAYS             a stage older than this raises the sentinel; default 5

set -uo pipefail
[ "${HPC_CYCLE_ENABLED:-0}" = "1" ] || exit 0

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SHINY_ROOT="${SHINY_ROOT:-$(dirname "$PROJECT_ROOT")}"
HPC_INSTANCE="${HPC_INSTANCE:-rstudio-rstudio-1}"
HPC_CLUSTER="${HPC_CLUSTER:-litleo}"
HPC_CYCLE_WEEKDAY="${HPC_CYCLE_WEEKDAY:-1}"
HPC_STALE_DAYS="${HPC_STALE_DAYS:-5}"
HOST_DIR="$SHINY_ROOT/hpc_norm"                 # == /shiny_trials/hpc_norm in the container
CONTAINER_DIR="/shiny_trials/hpc_norm"
CONTAINER_REPO="/shiny_trials/shiny_trials"
STATE="$HOST_DIR/cycle_state"                    # "<cycle> <stage-label> <qsub job ids> <epoch>"
SENTINEL="$HOST_DIR/.hpc_cycle_failed"

say()  { echo "[hpc_cycle $(date '+%F %T')] $*"; }
fail() { say "ERROR: $*"; echo "$(date -Is) $*" > "$SENTINEL"; exit 1; }
mkdir -p "$HOST_DIR/jobs" "$HOST_DIR/cycles"
rm -f "$SENTINEL"

# ── Key checks (before ANY connection) ────────────────────────────────────────
[ -n "${HPC_SSH_HOST:-}" ] || fail "HPC_SSH_HOST is unset (an ssh_config alias, never a key path)"
CFG="$(ssh -G "$HPC_SSH_HOST" 2>/dev/null)" || fail "ssh -G $HPC_SSH_HOST failed — is the alias defined?"
KEYS="$(printf '%s\n' "$CFG" | awk '$1=="identityfile"{print $2}')"
NKEYS="$(printf '%s\n' "$KEYS" | grep -c . || true)"
[ "$NKEYS" = "1" ] || fail "alias $HPC_SSH_HOST must name exactly one IdentityFile (has $NKEYS)"
printf '%s\n' "$CFG" | grep -qx 'identitiesonly yes' || fail "set 'IdentitiesOnly yes' for $HPC_SSH_HOST"
KEY="${KEYS/#\~/$HOME}"
[ -f "$KEY" ] || fail "the IdentityFile for $HPC_SSH_HOST does not exist"
KEY_REAL="$(cd "$(dirname "$KEY")" && pwd -P)/$(basename "$KEY")"
for forbidden in "$(cd "$PROJECT_ROOT" && pwd -P)" "$(cd "$SHINY_ROOT" && pwd -P)"; do
    case "$KEY_REAL" in "$forbidden"/*)
        fail "the HPC key is inside $forbidden (mounted into Docker / part of the repo). Move it to ~/.ssh." ;;
    esac
done
PERM="$(stat -c '%a %U' "$KEY_REAL" 2>/dev/null || stat -f '%Lp %Su' "$KEY_REAL")"
case "$PERM" in
    "600 $(id -un)"|"400 $(id -un)") ;;
    *) fail "the HPC key must be mode 600/400 and owned by $(id -un) (is: $PERM)" ;;
esac

in_container() {
    docker exec -e LLM_HPC_DIR="$CONTAINER_DIR" -e LLM_BACKEND=hpc "$HPC_INSTANCE" \
        Rscript "$CONTAINER_REPO/helper_scripts/llm_norm/hpc_cycle.R" "$@"
}

# ── The HPC side: ugent-hpc-llm ───────────────────────────────────────────────
# hpcllm copies jobs (never results/ or items.rds: PUSH_EXCLUDES in the conf),
# submits on the cluster, checks completion and fetches results. It writes on
# the HPC only inside the project folder and never deletes. It connects with
# the same alias, in batch mode (no password prompt, no ssh multiplexing).
HPCLLM_BIN="${HPCLLM_BIN:-hpcllm}"
command -v "$HPCLLM_BIN" >/dev/null || fail "hpcllm not found (install ugent-hpc-llm, or set HPCLLM_BIN)"
[ -f "$HOST_DIR/hpcllm.conf" ] || fail "no $HOST_DIR/hpcllm.conf — copy the project's HPC/hpcllm.conf there"
export HPC_HOST="$HPC_SSH_HOST" CLUSTER="$HPC_CLUSTER" HPCLLM_NO_CONTROLMASTER=1 \
       HPCLLM_SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=30 -o ServerAliveInterval=30"
[ -n "${HPC_REMOTE_DIR:-}" ] && export REMOTE_DIR="$HPC_REMOTE_DIR"
hpcllm() { "$HPCLLM_BIN" -C "$HOST_DIR" "$@"; }

ssh -o BatchMode=yes -o ConnectTimeout=30 "$HPC_SSH_HOST" true ||
    fail "cannot reach $HPC_SSH_HOST (VSC firewall whitelist for this server's IP?)"

# Push the job list of a cycle's current stage and submit ONE job for all of it.
# Sets JID (empty when the stage has nothing to run). Not called in $(...): a
# fail() inside a subshell would not stop this script. $2 = 1 when resubmitting
# a stage whose job is known to be gone (FORCE past the lock it left behind).
submit_stage() {   # $1 = cycle, $2 = force
    local jobs_file="$HOST_DIR/cycles/$1.jobs" tags=() t out
    JID=""
    while read -r t; do [ -n "$t" ] && tags+=("$t"); done < "$jobs_file"
    [ ${#tags[@]} -eq 0 ] && return 0
    if [ "${2:-0}" = 1 ]; then out="$(FORCE=1 hpcllm submit "${tags[@]}" 2>&1)"
    else out="$(hpcllm submit "${tags[@]}" 2>&1)"; fi || fail "hpcllm submit failed: $out"
    JID="$(printf '%s\n' "$out" | tail -1 | tr -d '[:space:]')"
    [[ "$JID" =~ ^[0-9]+ ]] || fail "hpcllm submit returned no job id: $out"
}
r_stage() { grep -o '"stage": *"[a-z]*"' "$HOST_DIR/cycles/$1.json" 2>/dev/null | sed 's/.*"\([a-z]*\)"$/\1/'; }
# Advance through stages that have nothing to run, then submit the first that does.
advance_until_work() {   # $1 = cycle
    submit_stage "$1"
    while [ -z "$JID" ] && [ "$(r_stage "$1")" != "done" ]; do
        in_container --advance="$1" || fail "hpc_cycle.R --advance failed (state restored if a safety check tripped)"
        submit_stage "$1"
    done
}

# All of a stage's jobs are complete when each has a complete*.json on the HPC.
stage_complete() {   # $1 = cycle
    local t
    while read -r t; do
        [ -n "$t" ] || continue
        hpcllm complete "$t" >/dev/null 2>&1 || return 1
    done < "$HOST_DIR/cycles/$1.jobs"
    return 0
}
fetch_stage() {      # $1 = cycle
    local tags=() t
    while read -r t; do [ -n "$t" ] && tags+=("$t"); done < "$HOST_DIR/cycles/$1.jobs"
    [ ${#tags[@]} -eq 0 ] && return 0
    hpcllm fetch "${tags[@]}" || fail "fetching results of ${tags[*]} failed"
    for t in "${tags[@]}"; do
        ls "$HOST_DIR/jobs/$t/results/"complete*.json >/dev/null 2>&1 || fail "results of $t did not arrive"
    done
}
job_running() {      # $1 = qsub job id
    [ -n "$1" ] && [ "$1" != "-" ] || return 1
    hpcllm running "$1" >/dev/null 2>&1
}
save_state() { echo "$1 $2 ${3:--} $(date +%s)" > "$STATE"; }

# ── One step ──────────────────────────────────────────────────────────────────
if [ ! -s "$STATE" ] || [ "$(awk '{print $2}' "$STATE")" = "done" ]; then
    LAST="$( [ -s "$STATE" ] && awk '{print $1}' "$STATE" )"
    CYCLE="wk$(date +%G%V)"
    if [ "$(date +%u)" != "$HPC_CYCLE_WEEKDAY" ] || [ "$LAST" = "$CYCLE" ]; then
        say "idle (next cycle on weekday $HPC_CYCLE_WEEKDAY)"; exit 0
    fi
    say "starting cycle $CYCLE"
    in_container --start="$CYCLE" || fail "hpc_cycle.R --start failed"
    advance_until_work "$CYCLE"
    save_state "$CYCLE" "$( [ -n "$JID" ] && echo running || echo done )" "$JID"
    say "cycle $CYCLE: ${JID:-nothing to run}"
    exit 0
fi

read -r CYCLE LABEL JID SINCE < "$STATE"
if job_running "$JID"; then
    AGE=$(( ($(date +%s) - SINCE) / 86400 ))
    [ "$AGE" -ge "$HPC_STALE_DAYS" ] && fail "cycle $CYCLE: job $JID still queued/running after $AGE days"
    say "cycle $CYCLE: job $JID still running"; exit 0
fi
if ! stage_complete "$CYCLE"; then
    # The job ended without finishing (walltime, node failure). The runner
    # resumes, so resubmitting continues where it stopped.
    TRIES="$(cat "$HOST_DIR/cycles/$CYCLE.tries" 2>/dev/null || echo 0)"
    [ "$TRIES" -ge 3 ] && fail "cycle $CYCLE: stage incomplete after $TRIES resubmissions"
    echo $((TRIES + 1)) > "$HOST_DIR/cycles/$CYCLE.tries"
    # The scheduler no longer lists the job, so a RUNNING lock it left behind
    # (walltime kill) is stale: FORCE past it.
    submit_stage "$CYCLE" 1
    save_state "$CYCLE" running "$JID"
    say "cycle $CYCLE: stage incomplete, resubmitted as $JID"; exit 0
fi

rm -f "$HOST_DIR/cycles/$CYCLE.tries"
fetch_stage "$CYCLE"
in_container --advance="$CYCLE" || fail "hpc_cycle.R --advance failed (state restored if a safety check tripped)"
advance_until_work "$CYCLE"
save_state "$CYCLE" "$( [ -n "$JID" ] && echo running || echo done )" "$JID"
say "cycle $CYCLE: ${JID:+submitted $JID}${JID:-done}"
exit 0
