# nightly_update — scheduled refresh and deploy

| Script | Where it runs | Purpose |
|---|---|---|
| `nightly_deploy_posit.sh` | repo copy | The nightly: update the database, rebuild the cache and labels, publish to the `deploy` branch (Posit Connect Cloud deploys from it) |
| `nightly_deploy_posit_local.sh` | server copy (run from the repo root) | Same script; `tests/nightly_scripts_agree.sh` fails if the two drift apart |
| `hpc_cycle.sh` | server host | One step of the weekly HPC normalisation cycle; called by the nightly |
| `archive/nightly_deploy.sh`, `archive/nightly_deploy_docker.sh` | — | Archived 2026-12-17, not used and not copied into the Docker image. The old shinyapps.io variants: they copy only `app.R`, the report templates and the caches into `deploy/`, so they cannot deploy the current app, which also needs `R/`. Kept for reference only |

## What a night does

```text
git reset --hard origin/main           (deploy branch = main + generated files)
1   update_data.R                      CTIS refresh into data/trials.sqlite
1b  hpc_cycle.sh                       only if HPC_CYCLE_ENABLED=1
2   rebuild_cache.R                    cache, curation export, sponsor + substance
                                       labels (nightly queue + E_emit with the
                                       regression gate), preprocessing report
3   publish live registries/queues, commit generated files, force-push deploy
```

Steps 1–2 run inside the RStudio container with `docker exec`. Mutable pipeline
state lives **outside** the work tree, in `SPONSOR_V2_DIR` and `SUBSTANCE_V2_DIR`
(`/shiny_trials/*_norm_v2` in the container). Otherwise `git reset --hard`
would discard it every night.

Failures in normalisation never stop the data refresh. They raise a sentinel
(`data/.sponsor_nightly_failed`, `.substance_nightly_failed`,
`.curation_export_failed`, `hpc_norm/.hpc_cycle_failed`), which the script
reports after pushing.

## Weekly HPC normalisation cycle

New sponsor and substance strings are no longer sent to a model in the nightly.
They are queued, and resolved once a week by Qwen on the UGent HPC, with five
runs per request and a vote (see
[`helper_scripts/llm_norm/README.md`](../helper_scripts/llm_norm/README.md)).

`hpc_cycle.sh` advances the cycle by at most one step per night:

| State | Action |
|---|---|
| idle, on `HPC_CYCLE_WEEKDAY` | `hpc_cycle.R --start` in the container; push the jobs; `qsub` |
| job still running | nothing |
| job ended, incomplete | resubmit (the runner resumes); give up after 3 tries |
| job complete | fetch results; `hpc_cycle.R --advance` (import, then export the next stage); push; `qsub` |

A cycle takes about three nights: start (sponsor joint strings `S_split` and
assign, one submission), assign → mint, mint → adjudicate (disputed sponsor
names `B2_adjudicate` and native names `D_native_names --ask`, one
submission), adjudicate → done. A stage with nothing to ask is passed the same
night. Results
become labels in the same night's `rebuild_cache.R`. The container side only
reads and writes files under `/shiny_trials/hpc_norm`. **Only this host script
talks to the HPC.**

### One-time setup

1. **Install ugent-hpc-llm** (github.ugent.be/SPARC/ugent-hpc-llm) on the
   server host, and put `bin/hpcllm` on the PATH of the user who runs the
   nightly (or set `HPCLLM_BIN`). From the Mac, `hpcllm deploy` and
   `hpcllm -C HPC init` once: this creates `$VSC_DATA_VO_USER/rshiny_norm` on
   the HPC. Copy `HPC/hpcllm.conf` to `$SHINY_ROOT/hpc_norm/hpcllm.conf` on the
   server; the cycle submits with that file. The model is shared with the SPARC
   LAB-3 setup under `$VSC_DATA_VO_USER/sparc_llm` and only read.
2. **Create a dedicated key on the server host**, used for nothing else:
   ```bash
   ssh-keygen -t ed25519 -f ~/.ssh/vsc_norm_ed25519 -C "rshiny-norm-cycle" -N ""
   chmod 600 ~/.ssh/vsc_norm_ed25519
   ```
   Upload **only the `.pub` file** on the VSC account page.
3. **Add an alias** to the host user's `~/.ssh/config`:
   ```text
   Host vsc-norm
       HostName login.hpc.ugent.be
       User <vsc account>
       IdentityFile ~/.ssh/vsc_norm_ed25519
       IdentitiesOnly yes
   ```
4. **Whitelist the server's IP** for VSC SSH access (firewall.vscentrum.be or
   the VSC account page), unless it is inside the UGent network. Test it with
   `ssh vsc-norm hostname`.
5. **Enable the cycle** in the environment of the user who runs the nightly
   (crontab line or a sourced env file):
   ```bash
   HPC_CYCLE_ENABLED=1
   HPC_SSH_HOST=vsc-norm
   ```

### Keeping the key safe

The key can log in to the VSC account, so the rules are strict, and
`hpc_cycle.sh` enforces them before every connection:

- The script never contains, prints, copies or logs key material. It only names
  the ssh_config alias.
- The alias must name exactly **one** `IdentityFile` and set `IdentitiesOnly yes`,
  so ssh can neither fall back to nor offer any other key.
- The key file must be mode 600 or 400 and owned by the user running the
  nightly.
- The key must **not** be inside the repository or inside the folder mounted
  into Docker (the host folder mounted at `/shiny_trials`). In either place,
  anything running in the container could read it, and the work tree is pushed
  to a public repository. Keep it in `~/.ssh`.
- `.gitignore` excludes SSH-key-shaped names (`id_*`, `*_ed25519`, `*_rsa`, …), and
  `tests/no_secrets.sh` checks that they stay excluded and that no tracked file
  contains a private key.

If the key may have leaked, remove its public half on the VSC account page
first, then generate a new one.

### Variables (host)

| Variable | Default | |
|---|---|---|
| `HPC_CYCLE_ENABLED` | unset | `1` turns the cycle on |
| `HPC_SSH_HOST` | — | ssh_config alias (required) |
| `HPC_REMOTE_DIR` | `$VSC_DATA_VO_USER/<PROJECT>` | project folder on the HPC (`PROJECT` from `hpcllm.conf`) |
| `HPCLLM_BIN` | `hpcllm` | the ugent-hpc-llm CLI |
| `HPC_CLUSTER` | `litleo` | GPU cluster |
| `HPC_CYCLE_WEEKDAY` | `1` (Monday) | day a new cycle may start |
| `HPC_STALE_DAYS` | `5` | raise the sentinel if a job has been running for longer than this |
| `SHINY_ROOT` | parent of the repo | host folder mounted at `/shiny_trials` |

State lives in `$SHINY_ROOT/hpc_norm/`: `cycle_state` on the host side, plus
`cycles/<cycle>.json` and `jobs/<tag>/` written by the container.
