# DEPLOYMENT — dstrader-docker

How the three environments (**dev**, **stage**, **prod**) are composed, how
to bring each one up, how to roll forward or back, and how the trading-host
deploy pipeline ships code from a laptop to the production server.

This doc is fact-fixed to the compose files at the root of the repo and the
runtime scripts under [`dstrader/runtime/`](../dstrader/runtime/) and
[`local/`](../local/). Operational gotchas (e.g. server sleeps daily) live in
[CLAUDE.md](../CLAUDE.md); architecture diagrams live in
[ARCHITECTURE.md](ARCHITECTURE.md).

## 1. Compose-file layout

The stack is one base file plus two thin overlays. There is no separate
`docker-compose.dev.yml` — **dev = the base file alone**.

| File | Purpose |
|---|---|
| [`docker-compose.yml`](../docker-compose.yml) | Base services + volumes + secrets mounts. Used by every environment. |
| [`docker-compose.stage.yml`](../docker-compose.stage.yml) | Stage overlay: paper trading, DB on host `:3306`, VNC on host `:5900`, `familyfund_dev` schema. |
| [`docker-compose.prod.yml`](../docker-compose.prod.yml) | Prod overlay: live trading, DB on host `:3307`, VNC on host `:5901`, `familyfund_prod` schema, `trading-calendar` additionally exposed on `:8002`. |

**Important — the working directory for `docker compose up` is `$DSTRADER_ROOT`
(the parent of `dstrader-docker/`), not the repo root.** The base compose file
references `build: dstrader-docker`, `./dstrader-docker/dstrader/...`,
`./FamilyFund/app1`, and `./dstrader-secrets/secrets/dstrader-docker` — all
resolved relative to the parent directory. `start_dstrader.sh` does this
automatically (it sources `DSTRADER_ROOT="${DSTRADER_ROOT:-$HOME/dev}"` and
`cd`s there). When invoking raw `docker compose`, mirror that.

Both overlays inherit every service from the base file. The overlay only sets
the fields that **must** differ per env: `RUNTIME`, DB schema/user/password,
`APP_ENV`, host-side port mappings, and the host-side data directory mount
(`./datadir_dev` vs `./datadir_prod`).

Secret mounts (base file):
- `${HOME}/.config/sops/age:/root/.config/sops/age:ro` — host's age private
  key, never committed.
- `./dstrader-secrets/secrets/dstrader-docker:/root/dstrader-secrets:ro` —
  sibling clone of the PRIVATE `jdtogni78/dstrader-secrets` repo carrying the
  legacy GPG `.encr` ciphertext. Compose-up fails loudly if the clone is
  missing. (**Transitional** — this whole bind-mount can be removed once the
  SOPS cutover tickets `#7`-`#9` land and the GPG `.encr` path retires.)

## 2. Side-by-side: what differs and why

| Field | dev (base only) | stage overlay | prod overlay |
|---|---|---|---|
| `RUNTIME` env on `dstrader` | unset | `stage` | `prod` |
| TWS port the engine connects to | n/a (engine in test mode) | 4002 (paper) | 7497 (live) |
| `DB_DATABASE` | unset | `familyfund_dev` | `familyfund_prod` |
| `DB_USERNAME` | unset | `root` | `famfun_prod` |
| `DB_PASSWORD` source | unset | `$MARIADB_STAGE_ROOT_PASSWORD` | `$FAMFUN_PROD_PASSWORD` |
| `MARIADB_USER` / `MARIADB_DATABASE` | unset | `famfun_dev` / `familyfund_dev` | `famfun_prod` / `familyfund_prod` |
| `MARIADB_PASSWORD` source | unset | `$FAMFUN_DEV_PASSWORD` | `$FAMFUN_PROD_PASSWORD` |
| `MARIADB_ROOT_PASSWORD` source | unset | `$MARIADB_STAGE_ROOT_PASSWORD` | `$MARIADB_PROD_ROOT_PASSWORD` |
| Host port for MariaDB | container-only | `3306:3306` | `3307:3306` |
| Host port for VNC | container-only | `5900:5900` | `5901:5900` |
| Host port for FamilyFund | container-only | `3000:8000` | `3001:8000` |
| Host port for `trading-calendar` | `8000:80` (base) | `8000:80` (inherited) | `8000:80` (base) **and** `8002:80` (overlay) |
| MariaDB data dir bind-mount | none | `./datadir_dev` | `./datadir_prod` |
| `APP_ENV` (Laravel) | unset | `stage` | `production` |
| `ALLOW_EMPTY_PASSWORD` | `no` | `no` | `no` |
| `DSTRADER_TEST` on `dstrader` | `yes` (base) | `yes` (inherited) | `yes` (inherited) |
| Required env vars at compose-up | none | `DB_PASSWORD`, `MARIADB_PASSWORD`, `MARIADB_ROOT_PASSWORD` | same three (different sources) |

The `DSTRADER_TEST=yes` env var is set in the base file and inherited by every
environment. The DSTrader engine's interpretation of it is per-`RUNTIME` — the
overlay differences in TWS port, DB schema, and `RUNTIME` are what drive
paper-vs-live behavior, not this flag. TODO(verify): confirm exact semantics
of `DSTRADER_TEST` in the engine code (in the sibling `dstrader` repo).

Why dev is intentionally bare:
- No port collisions with stage on a laptop (stage maps `3306`, dev keeps DB
  container-only).
- No live secrets needed; MailHog is included in the base file for SMTP
  capture during dev runs.

Stage vs prod coexistence on the same host:
- Different host-side ports for DB (3306 vs 3307), VNC (5900 vs 5901), and
  FamilyFund (3000 vs 3001).
- Different MariaDB data directories (`./datadir_dev` vs `./datadir_prod`).
- Different DB users + schemas.
- Compose **project name** is `dstrader-stage` vs `dstrader-prod` (set by
  `start_dstrader.sh` via `PROJECT="dstrader-${RUNTIME}"`); container names
  are namespaced so both stacks can coexist.
- **Caveat — `trading-calendar` host port 8000.** Compose merges list-typed
  `ports:` entries rather than replacing them. The base file maps
  `trading-calendar` to `8000:80`; the prod overlay **adds** `8002:80`, so
  prod publishes the calendar on BOTH 8000 and 8002. Stage inherits only
  `8000:80`. Consequence: stage and prod cannot run `trading-calendar` on the
  same host at the same time — port 8000 collides. The trading host runs only
  prod, so this is not a problem in practice; flag it if a future setup needs
  stage+prod parity on one host.

The compose files use the `${VAR:?...}` form for every DB password (see e.g.
[`docker-compose.prod.yml`](../docker-compose.prod.yml) `mariadb` →
`MARIADB_ROOT_PASSWORD`). Missing values fail compose-up loudly **before** any
container starts.

## 3. Per-env exact bring-up command

### dev — laptop, paper, fully hermetic

```bash
cd ~/dev    # NOT ~/dev/dstrader-docker — compose paths resolve relative to here
docker compose -f dstrader-docker/docker-compose.yml up
```

No env vars required. MailHog UI on `http://localhost:8025`,
`trading-calendar` on `http://localhost:8000`.

### stage — paper trading, real DB

`start_dstrader.sh` requires `docker --context rootless` (it calls
`docker --context rootless compose ...` unconditionally). Use the wrapper on
hosts that have the rootless context configured; on a vanilla laptop Docker
Desktop install, use the raw form below.

Wrapper (rootless-context hosts only):

```bash
cd ~/dev/dstrader-docker
./dstrader/runtime/start_dstrader.sh restart stage
```

Raw form (no rootless requirement):

```bash
cd ~/dev          # parent of dstrader-docker/, see §1
source dstrader-docker/local/_load_env.sh
export MARIADB_PASSWORD="$FAMFUN_DEV_PASSWORD"
export MARIADB_ROOT_PASSWORD="$MARIADB_STAGE_ROOT_PASSWORD"
export DB_PASSWORD="$MARIADB_STAGE_ROOT_PASSWORD"   # stage uses root DB user
docker compose \
    -f dstrader-docker/docker-compose.yml \
    -f dstrader-docker/docker-compose.stage.yml \
    -p dstrader-stage up
```

### prod — trading host, live trading, **always via `start_dstrader.sh`**

```bash
ssh dstrader
cd "$DSTRADER_ROOT/dstrader-docker/dstrader/runtime"
./start_dstrader.sh restart prod
```

What `start_dstrader.sh` adds over raw `docker compose`:
1. Sources `local/_load_env.sh` and asserts every required password is set
   (`FAMFUN_PROD_PASSWORD`, `MARIADB_PROD_ROOT_PASSWORD`); fails loudly
   otherwise.
2. Maps the per-runtime password names (`FAMFUN_PROD_PASSWORD` →
   `MARIADB_PASSWORD` + `DB_PASSWORD`, `MARIADB_PROD_ROOT_PASSWORD` →
   `MARIADB_ROOT_PASSWORD`) so the compose overlays' `${VAR:?...}` checks pass.
3. Sets compose project name `dstrader-prod` so stage and prod stacks can
   coexist on one host.
4. Targets the **rootless** Docker context (`docker --context rootless`).
5. On `restart`: runs `local/kill_port_conflicts.sh` (frees host ports
   **1025, 3001, 3307, 5901, 8025** held by rootlesskit daemons or leftover
   processes) **then** `compose up`. It does NOT call `compose down` first —
   the `kill_all_containers` helper defined in the script is reserved for ad-hoc
   use and is unreferenced from the `restart` case.
6. On `stop`: runs `compose down`, then moves `dstrader/$RUNTIME/logs/*` to
   `/var/log/dstrader/$RUNTIME/`. **The log move only fires on `stop`** — long
   chains of `restart` will leave logs accumulating in `dstrader/prod/logs/`.

`kill_port_conflicts.sh` does not free stage's host-side ports
(3000/3306/5900), only the prod + mailhog set. Cleaning stage ports manually
is a one-off if a stage rerun on the trading host fails with port-in-use.

Useful overrides at bring-up time (full list in [CLAUDE.md](../CLAUDE.md)
"DSTrader debugging environment variables"):

```bash
DSTRADER_DONT_VALIDATE_TRADING_HOURS=true ./start_dstrader.sh restart prod
DSTRADER_KEEP_RUNNING=true               ./start_dstrader.sh restart prod
DSTRADER_DONT_EXECUTE_ORDERS=true        ./start_dstrader.sh restart prod  # dry run
```

## 4. Pre-flight checklist

Run through this before any prod deploy or restart:

- [ ] **Server awake.** The trading host sleeps daily (~1pm PT). Run
      `./local/wake_dstrader.sh` and wait for SSH; see CLAUDE.md "IMPORTANT:
      Server sleeps daily".
- [ ] **On `main` and clean.** `deploy_dstrader.sh` refuses a dirty tree (see
      §5); resolve uncommitted work first. `DEPLOY_ALLOW_DIRTY=1` overrides
      for emergencies only.
- [ ] **Sibling repos present.** `~/dev/FamilyFund` and `~/dev/dstrader-secrets`
      both cloned next to `dstrader-docker/`. Compose-up fails loudly without
      them.
- [ ] **age key present** at `~/.config/sops/age/keys.txt` on the host running
      compose (laptop for dev/stage, trading host for prod).
- [ ] **local.env.sh filled in.** All passwords listed in
      [`local/_load_env.sh`](../local/_load_env.sh) header for the runtime
      you're targeting.

## 5. Roll-forward (deploy to the trading host)

Code on the trading host is a **mirror of the developer's local checkout**,
not a `git pull`. Deploys are an `rsync` push from the laptop.

```bash
cd ~/dev/dstrader-docker      # primary checkout — see warning below
./local/deploy_dstrader.sh
```

What [`local/deploy_dstrader.sh`](../local/deploy_dstrader.sh) does:
1. Sources `_load_env.sh`, asserts `FFSERVER` + `REMOTE_USER` are set.
2. Calls `deploy_log_start` with the hard-coded source
   `${HOME}/dev/dstrader-docker` (see [`local/deploy_log.sh`](../local/deploy_log.sh)).
   This is the dirty-check repo and the rsync source — they are
   `~/dev/dstrader-docker/` regardless of where you invoke the script from.
   See §6 for the implication on rollback via worktrees.
3. **Refuses to deploy from a dirty tree.** `rsync` would otherwise ship
   untracked/uncommitted files to prod unreviewed. Override:
   `DEPLOY_ALLOW_DIRTY=1`.
4. SSHes to `$FFSERVER` and reclaims ownership of `~/dev/dstrader-docker/`
   from `dockeruser` to `$REMOTE_USER` so `rsync -avc` can write metadata.
5. `rsync -avc` from laptop → server, excluding `.git`, `.DS_Store`,
   `.claude`, `.idea`, `*.iml`, `__pycache__`, `logs`, `backups`, `local`,
   `out`, `datadir_dev`, `datadir_prod`. (`.claude` matters — agent session
   state must not ship to prod.)
6. Restores ownership back to `dockeruser:dockeruser` so the running
   containers retain write access. This step runs **even on rsync failure**.
7. Writes a markdown log entry under `local/deploy_logs/` and appends a row
   to `local/deploy_logs/INDEX.md`. The trap also emails a redacted summary
   (see [`local/send_deploy_email.py`](../local/send_deploy_email.py)).

Typical duration: rsync is incremental after the first push and usually
completes in well under a minute on a healthy LAN; the first push of a fresh
checkout or after a large rebase is the long case.

After a successful deploy, restart the prod stack on the server:

```bash
ssh dstrader 'cd "$DSTRADER_ROOT/dstrader-docker/dstrader/runtime" && \
              ./start_dstrader.sh restart prod'
```

### Post-deploy smoke checks

- `ssh dstrader 'docker --context rootless ps'` — `dstrader`, `db`,
  `familyfund`, `mail`, `quickchart`, `trading-calendar` containers should be
  `Up` (under the `dstrader-prod-*` project names).
- `ssh dstrader 'tail -50 /var/log/dstrader/daily_run.log'` — look for the
  expected start-of-run banner and absence of `ERROR`.
- See CLAUDE.md "Production Investigation Checklist" for the deeper log-grep
  patterns (`Placing IB order`, `AUTO-LOGIN`, `OrderStatus`, etc.).

For FamilyFund code (sibling repo) use the parallel script
[`local/deploy_ff.sh`](../local/deploy_ff.sh).

## 6. Rollback

When to roll back vs forward-fix:
- **Roll back** when the running prod stack is actively misbehaving in a way
  that can cause real harm (orders being placed incorrectly, repeated crashes
  during market hours) and the fix is not a one-line change.
- **Forward-fix** for everything else — log noise, cosmetic regressions,
  off-hours issues, anything where you can land a corrective commit on `main`
  in minutes.

The repo is the source of truth; there is no separate artifact registry to
roll back. A rollback is a `git checkout` of the prior good SHA in the
**primary** checkout (`~/dev/dstrader-docker/`) followed by re-running
`deploy_dstrader.sh`:

```bash
# 1. Identify the last-known-good SHA. Each deploy writes a file under
#    local/deploy_logs/ and appends to INDEX.md; the SHA is recorded there.
ls -lt ~/dev/dstrader-docker/local/deploy_logs/    # newest first
sed -n '1,40p' ~/dev/dstrader-docker/local/deploy_logs/INDEX.md

# 2. Wake the trading host if asleep.
./local/wake_dstrader.sh

# 3. In the PRIMARY checkout (not a worktree — deploy_dstrader.sh hard-codes
#    the rsync source to ~/dev/dstrader-docker/), check out the rollback SHA.
cd ~/dev/dstrader-docker
git stash push -u -m "rollback-stash"   # if dirty; deploy refuses dirty trees
git checkout <GOOD_SHA>

# 4. Redeploy.
./local/deploy_dstrader.sh

# 5. Restart prod, preferably with DRY-RUN on the first restart if there's
#    any doubt about side effects.
ssh dstrader 'cd "$DSTRADER_ROOT/dstrader-docker/dstrader/runtime" && \
              DSTRADER_DONT_EXECUTE_ORDERS=true ./start_dstrader.sh restart prod'

# 6. Once the running stack is verified, return main to play and pop the stash.
git checkout main
git stash pop                                       # if you stashed in step 3
```

> **Why not a worktree.** `local/deploy_dstrader.sh` hard-codes
> `${HOME}/dev/dstrader-docker` as both the dirty-check repo and the rsync
> source (`deploy_dstrader.sh:10` and `:31`). Running the script from a
> worktree would still rsync the **primary** checkout's working tree, not
> the worktree's. Until the script honors `$(pwd)`, do rollback by checking
> out the rollback SHA in the primary checkout.

What rollback **does not** revert:
- **MariaDB data.** Schemas under `./datadir_prod/` are not touched by
  `deploy_dstrader.sh` (it's in the rsync exclude list). If a migration ran,
  restore from the most recent backup written by
  [`dstrader/runtime/backup_database.sh`](../dstrader/runtime/backup_database.sh)
  (see [DATABASE.md](DATABASE.md)).
- **`.encr` / `.sops` ciphertext on the host.** Credentials live in the
  sibling `dstrader-secrets` clone (legacy GPG) or in this repo's
  `secrets/<runtime>/*.sops` (SOPS). Rolling repo code back does NOT rotate
  credentials. Use `local/update_login_credentials.sh` if a rotation is the
  intent.
- **Cron + logrotate.** Installed by the templates under [`server/`](../server/);
  not part of the rsync payload. Re-run `server/install.sh` if those changed.

## 7. Image build / tag / push

There is no remote image registry for `dstrader-docker` images. The repo
ships **source + Dockerfile**, and every host (laptop or trading server)
builds the image locally on the first `docker compose up` and on every
`--build`.

| Service | Image source | Where it lives |
|---|---|---|
| `dstrader` | Built from [`Dockerfile`](../Dockerfile) at repo root (`build: dstrader-docker`) | Local Docker engine only |
| `familyfund` | Built from `./FamilyFund/app1/Dockerfile` in the symlinked sibling repo | Local Docker engine only |
| `mariadb` | Pulled: `mariadb:lts` | Docker Hub |
| `mailhog` | Pulled: `mailhog/mailhog` | Docker Hub |
| `quickchart` | Pulled: `ianw/quickchart` | Docker Hub |
| `trading-calendar` | Pulled: `ghcr.io/apptastic-software/trading-calendar:latest` | GHCR |

Implications:
- **No tags to bump, no `docker push` step.** The "version" of the engine on
  prod is `(git SHA of dstrader-docker on the trading host) + (the
  `DSTrader.jar` shipped via the `dstrader-secrets` companion at
  `$DSTRADER_SECRETS_DIR/jars/DSTrader.jar`)`. `DSTrader.jar` is produced by
  the sibling [`dstrader`](https://github.com/jdtogni78/dstrader) Java
  project; it is no longer rsynced by `deploy_dstrader.sh` (the proprietary
  bytecode lives in the PRIVATE companion repo and is updated there).
- **Force a rebuild** when the Dockerfile or a `COPY`-ed file changes:
  `docker compose build --no-cache dstrader` (or `--no-cache familyfund`),
  then `start_dstrader.sh restart <runtime>`.
- **External-image drift.** `mariadb:lts`, `mailhog/mailhog`,
  `ianw/quickchart`, and `trading-calendar:latest` are floating tags. The
  first pull on a new host snapshots the digest that host will use;
  `docker compose pull` refreshes them. None are pinned by SHA digest today;
  pin if a regression in any upstream is suspected.
- **No CI image build.** The only workflow in
  [`.github/workflows/`](../.github/workflows/) is `security-scan.yml` (gitleaks).
  If a registry-backed deploy is ever introduced, both this section and the
  rollback section will need a tag/push flow.

## 8. Quick reference

```bash
# Bring up
cd ~/dev && docker compose -f dstrader-docker/docker-compose.yml up    # dev
./dstrader/runtime/start_dstrader.sh restart stage                     # stage (rootless host)
ssh dstrader '.../start_dstrader.sh restart prod'                      # prod (always)

# Stop (prod/stage; also moves logs)
./dstrader/runtime/start_dstrader.sh stop {stage|prod}

# Deploy code to trading host (from PRIMARY checkout, clean tree)
cd ~/dev/dstrader-docker && ./local/deploy_dstrader.sh

# Force a rebuild after Dockerfile change
docker compose build --no-cache dstrader

# Inspect prod stack
ssh dstrader 'docker --context rootless ps -a'
ssh dstrader 'docker --context rootless logs -f dstrader'
```

## See also

- [CLAUDE.md](../CLAUDE.md) — operational gotchas (server sleeps daily, port
  conflicts, debugging env vars, prod investigation checklist).
- [AGENTS.md](../AGENTS.md) — repo index, bring-up summary, secrets policy.
- [ARCHITECTURE.md](ARCHITECTURE.md) — container layout, network, volumes.
- [OPERATIONS.md](OPERATIONS.md) — cron schedule, daily-run flow, wake-on-LAN.
- [DATABASE.md](DATABASE.md) — MariaDB volumes, binlog, backup/restore.
- [SECURITY.md](SECURITY.md) — SOPS+age, secrets layout, scan gates.
