# ARCHITECTURE — dstrader-docker

Shape follows C4 (https://c4model.com) levels 1-2 plus an arc42-style
deployment-view note for the dev/stage/prod compose overlays. Facts come from
the repo files cited inline; web research only informed the document shape.

> Scope: This repo is the **orchestrator** (Dockerfile + compose files + run
> scripts + jump-server WoL) that wires DSTrader, FamilyFund, TWS, and MariaDB
> into a runnable trading stack. The trading logic itself lives in `dstrader/`
> (Java jar + Python auto-login + shell runbooks) and in the sibling
> **`FamilyFund` checkout**, which must exist as a peer directory: the in-repo
> `FamilyFund` entry is a symlink to `../FamilyFund` and is **broken when the
> sibling repo isn't checked out** (e.g. inside isolated worktrees). Compose
> references it via `./FamilyFund/app1` (`docker-compose.yml:35`) and the
> bind mounts at `docker-compose.yml:44-45`.
>
> **Required compose cwd**: all relative paths in the compose files (including
> `build: dstrader-docker`, `./FamilyFund/...`, `./datadir_*`, and the
> `./dstrader-docker/...` bind mounts) resolve from the **parent of this
> repo**, i.e. `$DSTRADER_ROOT` (defaults to `$HOME/dev`, see
> `dstrader/runtime/start_dstrader.sh`). Running `docker compose up` from
> inside `dstrader-docker/` will fail on the `build:` path. Always invoke via
> `start_dstrader.sh`, which `cd`s to `$DSTRADER_ROOT` first.

---

## C4 L1 — System Context

This view shows only **external actors and external systems** in the C4 sense.
Host, network, ports and bind mounts are deferred to the arc42-style
deployment view further down.

```mermaid
flowchart LR
  Operator((Operator / cron))
  JumpHost([Jump host\nwake_dstrader.sh])
  IB[(Interactive Brokers\nTWS gateway)]
  Calendar[(Apptastic\ntrading-calendar)]
  Stack["dstrader-docker stack"]
  Vnc((Operator VNC viewer))

  Operator -- "SSH; start_dstrader.sh" --> Stack
  JumpHost -- "Wake-on-LAN MAC" --> Stack
  Stack -- "TWS API socket" --> IB
  Stack -- "HTTP" --> Calendar
  Vnc -- "VNC" --> Stack
```

External actors / dependencies:

- **Interactive Brokers (TWS)** — TWS desktop runs *inside* the `dstrader`
  container (installed in the `ibc` build stage of `Dockerfile`); auto-login
  is driven by pyautogui against reference screenshots
  (`dstrader/auto_login/`). Outbound socket to IB on the TWS port (4002 paper
  / 7497 live, set via `dstrader/{stage,prod}/config_template.sh`).
- **Apptastic trading-calendar** — though packaged in compose as a container,
  it is a third-party image consumed by DSTrader as an HTTP service; treat as
  an external system at L1.
- **Jump host** — `jump_server/wake_dstrader.sh` sends Wake-on-LAN packets
  from a separate always-on box; the trading host sleeps daily ~1pm PT (see
  `CLAUDE.md` "Server sleeps daily" note). MAC is env-driven
  (`DSTRADER_MAC` from `$HOME/wake_dstrader.env`).
- **Operator / cron** — Two crontabs ship in the repo: `server/cron_root`
  (sleep/wake + DB backups) and `server/cron_user` (the trading-day loop:
  `health_check.sh` 12:30, `start_dstrader.sh restart prod` 12:33,
  `server/dev/run_familyfund.sh prod` 12:36, `stop` at 14:00).

Services this repo orchestrates (from `docker-compose.yml`):

| Service           | Image / Build                                          | Role                                                                                  |
|-------------------|--------------------------------------------------------|---------------------------------------------------------------------------------------|
| `dstrader`        | built from `Dockerfile` (Ubuntu Noble + JRE 21 + TWS)  | Java trading engine (`DSTrader.jar` ships via the `dstrader-secrets` companion at `$DSTRADER_SECRETS_DIR/jars/`), TWS GUI under Xorg dummy, Python auto-login, VNC. |
| `mariadb` (`db`)  | `mariadb:lts` (floating LTS tag)                       | Persistent store for FamilyFund + DSTrader run data.                                  |
| `familyfund`      | built from `./FamilyFund/app1`                         | Laravel/PHP portfolio + fund-management web app. Bind-mounted from sibling repo.      |
| `mailhog` (`mail`)| `mailhog/mailhog`                                      | Captures outbound mail. Web UI on 8025, SMTP on 1025. Ports are declared in the base file so all environments inherit them. |
| `quickchart`      | `ianw/quickchart`                                      | Chart rendering. No host port; caller URL is not pinned in any in-tree file (see TODO at end). |
| `trading-calendar`| `ghcr.io/apptastic-software/trading-calendar:latest` (floating `latest` tag) | NYSE/holiday calendar HTTP API. Used by run-time gating.                              |

Container names are fixed (`container_name:`) on every service. That means
**stage and prod cannot run side-by-side on the same host** even though their
compose project names differ — see the deployment-view caveat below.

---

## C4 L2 — Containers & Relationships

C4 L2 here covers only the **containers in the stack** and the **service-name
relationships** between them. Host, ports, and bind mounts are in the
deployment view below.

```mermaid
flowchart TB
  subgraph composeNet["Default compose network (bridge, named ${COMPOSE_PROJECT_NAME}_default)"]
    direction LR
    dstrader["dstrader\n(container_name: dstrader)"]
    db["mariadb\n(container_name: db, service DNS: mariadb)"]
    ff["familyfund\n(container_name: familyfund)"]
    mh["mailhog\n(container_name: mail, service DNS: mailhog)"]
    qc["quickchart\n(service DNS: quickchart)"]
    tc["trading-calendar"]
  end

  dstrader -- "JDBC mariadb:3306" --> db
  ff       -- "PHP PDO mariadb:3306\n(DB_HOST=mariadb)" --> db
  dstrader -- "HTTP familyfund:8000 (prod)\n(stage props still use localhost:3000 — see note)" --> ff
  dstrader -- "HTTP trading-calendar:80" --> tc
  dstrader -. "SMTP mailhog:1025\n(dev/stage only)" .-> mh
  dstrader -. "HTTP quickchart\n(unverified, no in-tree caller)" .-> qc
```

**Networking facts**:
- No custom networks declared — compose creates one default bridge per
  project, named `${COMPOSE_PROJECT_NAME}_default`. `start_dstrader.sh`
  sets `-p dstrader-${RUNTIME}`, so the **networks** are project-scoped.
  However, every service has a fixed `container_name:` (`dstrader`, `db`,
  `familyfund`, `mail`, `quickchart`, `trading-calendar`) and the stage/prod
  overlays use overlapping host ports for some services, so **stage and prod
  cannot be co-run on the same host as independent stacks**. The two stacks
  are operationally exclusive — `start_dstrader.sh restart` enforces this
  via `local/kill_port_conflicts.sh`.
- Service-name DNS uses the **service key**, not the `container_name`. In
  particular DSTrader/FamilyFund reach the database as `mariadb` (the
  service name), even though `container_name: db`. Verified at:
  `dstrader/runtime/wait_for_db.sh` (`mysqladmin ping -h"mariadb"`),
  `dstrader/runtime/backup_database.sh` (`--host=mariadb`), and
  `docker-compose.yml:38` (`DB_HOST=mariadb`).
- `dstrader → familyfund` uses `http://familyfund:8000` in
  `dstrader/prod/familyfund.properties` (correct service DNS), but
  `dstrader/stage/familyfund.properties` still uses
  `http://localhost:3000` — that would only work if dstrader.jar happens to
  run outside the container, and is almost certainly a **stale/broken stage
  config**. TODO(verify): fix `dstrader/stage/familyfund.properties` or
  document why the divergence is intentional.
- `mailhog` has `extra_hosts: noreply.domain.com:127.0.0.1`
  (`docker-compose.yml`) so FamilyFund-side code that targets that hostname
  resolves to the local interface.

### Host port allocation (deployment view)

Collected from `docker-compose.{yml,stage.yml,prod.yml}` and
`local/kill_port_conflicts.sh`. "Base" means declared in the base
`docker-compose.yml` and therefore present in **every** environment unless an
overlay explicitly removes it (no overlay does).

| Host port  | Service            | Defined in       | In which env |
|------------|--------------------|------------------|--------------|
| 1025       | mailhog SMTP       | base             | dev, stage, prod (inherited) |
| 8025       | mailhog Web UI     | base             | dev, stage, prod (inherited) |
| 8000       | trading-calendar   | base (`8000:80`) | dev, stage, prod (inherited; prod **adds** 8002 but does not remove 8000) |
| 8002       | trading-calendar   | prod overlay     | prod         |
| 3000       | familyfund         | stage overlay    | stage        |
| 3306       | mariadb            | stage overlay    | stage        |
| 5900       | dstrader VNC       | stage overlay    | stage        |
| 3001       | familyfund         | prod overlay     | prod         |
| 3307       | mariadb            | prod overlay     | prod         |
| 5901       | dstrader VNC       | prod overlay     | prod         |

`local/kill_port_conflicts.sh` enumerates the prod-side ports
(`1025 3001 3307 5901 8025`). It is invoked from `start_dstrader.sh` on
`restart` only, and notably it also `docker stop`/`rm` **every** rootless
container on the host — not just this stack — so co-tenant rootless workloads
are not safe with `restart`.

---

## Volume Layout — persistent vs ephemeral

Volumes are exclusively **host bind mounts** (no named volumes are declared
in any compose file). All relative paths below resolve from the compose
cwd, which is **`$DSTRADER_ROOT` (default `$HOME/dev`)** — see the cwd
caveat at the top of this doc. The concrete host layout under
`$DSTRADER_ROOT` is therefore:

- `$DSTRADER_ROOT/datadir_dev/`, `$DSTRADER_ROOT/datadir_prod/` — MariaDB data
- `$DSTRADER_ROOT/dstrader-docker/dstrader/` — DSTrader runtime tree
- `$DSTRADER_ROOT/dstrader-docker/vnc/` — VNC password / state
- `$DSTRADER_ROOT/FamilyFund/app1/family-fund-app/` — sibling FamilyFund checkout

| Source (compose path, relative to cwd)                                      | Container path                                       | Lifetime  | Notes |
|-----------------------------------------------------------------------------|------------------------------------------------------|-----------|-------|
| `./datadir_dev` (stage) / `./datadir_prod` (prod)                           | `/var/lib/mysql`                                     | **persistent** | MariaDB on-disk state. Backed up daily by `server/cron_root` via `dstrader/opt/backup.sh` (03:10 / 13:00 / 23:10). Migrated to UID `100998` for rootless Docker — see `local/migrate_to_rootless.sh`. |
| `./dstrader-docker/mariadb-binlog.cnf`                                      | `/etc/mysql/conf.d/binlog.cnf:ro`                    | config    | Enables MariaDB binary logging; see `enable_binlog_prod.sh` for the bootstrap. Binlogs land under `datadir_prod/mysql-bin.*`. |
| `./dstrader-docker/dstrader`                                                | `/root/dstrader/`                                    | **persistent (via source)** | The whole `dstrader/` tree is bind-mounted live, so deploys are `rsync` of host files (`local/deploy_dstrader.sh`) rather than image rebuilds. Logs (`dstrader/$RUNTIME/logs/*`) are written here at run time and moved to `/var/log/dstrader/$RUNTIME/` by `start_dstrader.sh`'s `stop` branch on `compose down`. |
| `./dstrader-docker/dstrader/tws_profile/jts.ini`                            | `/root/Jts/jts.ini`                                  | config    | TWS startup config. (`tws.xml` is no longer bind-mounted — TWS recreates it on first launch; SOP r2 remediation.) |
| `./dstrader-docker/vnc`                                                     | `/root/.vnc`                                         | **persistent** | x11vnc password file lives here. |
| `${HOME}/.config/sops/age`                                                  | `/root/.config/sops/age:ro`                          | secret    | SOPS+age key for decrypting committed `.encr` files. `${HOME}` resolves to the user running `docker compose`. **Private key never committed** (see comment in `docker-compose.yml` near the mount, and `.sops.yaml`). Replaces the legacy GPG-key mount; the GPG path is documented in `docs/GPG_FIX.md`. |
| `./FamilyFund/app1/family-fund-app`                                         | `/app`                                               | source    | Laravel app bind-mount; FamilyFund repo is a sibling checkout. The `FamilyFund` entry inside this repo is a *symlink* to `../FamilyFund` and is broken in worktrees that don't have the sibling checkout. |
| `./FamilyFund/app1/family-fund-app/docker_tmp`                              | `/tmp`                                               | ephemeral | Per-run scratch, distinct from FamilyFund's own `tmp/` to keep it container-local. |

**Ephemeral by omission**: anything else inside `dstrader`, `mariadb`,
`familyfund` (e.g. `/tmp`, `/var/log` outside the bind mounts, `/root/Jts`
beyond the two pinned files) is lost when the container is removed.
`start_dstrader.sh restart` removes the project's containers (and, via
`kill_port_conflicts.sh`, every other rootless container on the host), so
the discipline is "if it must survive, it has a bind mount; otherwise treat
as disposable."

Note: `start_dstrader.sh` defines a `kill_all_containers()` helper that
enumerates both legacy (`dstrader`, `db`, ...) and project-style
(`dstrader-prod-dstrader-1`, ...) container names, but the function is not
currently called from any branch of the case statement; only
`kill_port_conflicts.sh` runs on `restart`. TODO(verify): decide whether
`kill_all_containers` is dead code or should be wired in.

---

## Environment differences (dev / stage / prod)

The base `docker-compose.yml` declares the six services with paper-trading
env vars (`DSTRADER_TEST=yes`, `DSTRADER_DONT_EXECUTE_ORDERS`,
`DSTRADER_DONT_RUN_STRATEGY`, `DSTRADER_DONT_VALIDATE_TRADING_HOURS`) and the
following host ports baked in (so they are present in every env unless an
overlay removes them — none do): mailhog `1025:1025` and `8025:8025`, and
trading-calendar `8000:80`. All other host ports (`familyfund`, `mariadb`,
VNC, and prod's extra trading-calendar `8002:80`) are defined in the overlays.

Environments differ only via overlays applied with `-f`:

```sh
# dev      — base only
docker compose up

# stage    — paper trading, port 4002 inside, exposed on 3000/3306/5900
docker compose -f docker-compose.yml -f docker-compose.stage.yml up

# prod     — live trading, port 7497 inside, exposed on 3001/3307/5901/8002
docker compose -f docker-compose.yml -f docker-compose.prod.yml up
```

| Concern                          | dev (base)                       | stage overlay                                                    | prod overlay                                                       |
|----------------------------------|----------------------------------|------------------------------------------------------------------|--------------------------------------------------------------------|
| `RUNTIME`                        | unset → engine default           | `stage`                                                          | `prod`                                                             |
| TWS port (inside container)      | from default `config_template.sh`| 4002 (paper)                                                     | 7497 (live)                                                        |
| DB                               | no DB user / DB defined          | `familyfund_dev`, user `root`                                    | `familyfund_prod`, user `famfun_prod`                              |
| DB password sourcing             | none                             | `${DB_PASSWORD:?…}` from `local/_load_env.sh`                    | same; `${VAR:?msg}` fails-fast if unset                            |
| `mariadb` host port              | (none)                           | `3306:3306`                                                      | `3307:3306`                                                        |
| `familyfund` host port           | (none)                           | `3000:8000`, `APP_ENV=stage`                                     | `3001:8000`, `APP_ENV=production`                                  |
| `dstrader` VNC host port         | (none)                           | `5900:5900`                                                      | `5901:5900`                                                        |
| MariaDB data volume              | (none)                           | `./datadir_dev:/var/lib/mysql`                                   | `./datadir_prod:/var/lib/mysql`                                    |
| Trading-calendar host port       | `8000:80` (base)                 | inherits base `8000:80`                                          | inherits `8000:80` **and adds** `8002:80` (both bind)              |
| `mailhog` host ports             | `1025:1025`, `8025:8025` (base)  | inherits                                                         | inherits (FamilyFund prod typically uses real SMTP; the ports still bind) |
| Compose project name             | depends on invocation            | `dstrader-stage` (set by `start_dstrader.sh -p`)                 | `dstrader-prod` (set by `start_dstrader.sh -p`)                    |

There is also a **partial-stack subset** used by the cron at 12:36 to refresh
FamilyFund mid-day: `server/dev/run_familyfund.sh <runtime>` brings up only
`mariadb familyfund trading-calendar` (no `dstrader`, no `mailhog`,
no `quickchart`), under the same `dstrader-${RUNTIME}` project name. This is
the only topology variant that does not include the dstrader container, and
it relies on `dstrader` having already been started by the 12:33 cron entry.

The `${VAR:?…}` pattern in both overlays is intentional: it fails the
`docker compose up` loudly when secrets aren't loaded, instead of silently
shipping wrong creds. `start_dstrader.sh` is the canonical entry point that
sources `local/_load_env.sh` and maps per-runtime variables
(`FAMFUN_PROD_PASSWORD` → `DB_PASSWORD` / `MARIADB_PASSWORD`, etc.).

**Why not run `docker compose` directly in prod?** Per `CLAUDE.md`:
port-3307 is normally held by the rootlesskit daemon, orphaned containers
accumulate, and env-var sourcing is non-trivial. `start_dstrader.sh restart prod`
runs `kill_port_conflicts.sh` first, then `docker --context rootless compose
-p dstrader-prod -f ... -f ... up`.

---

## Daily run lifecycle (deployment view)

```mermaid
sequenceDiagram
  participant Cron as host cron (server/cron_user)
  participant SD as start_dstrader.sh
  participant DC as docker compose
  participant DS as dstrader container
  participant DB as mariadb container
  participant FF as familyfund container
  participant IB as IB TWS gateway

  Cron->>SD: 12:33 restart prod
  SD->>SD: source _load_env.sh; map FAMFUN_*→DB_PASSWORD
  SD->>SD: kill_port_conflicts.sh (1025,3001,3307,5901,8025)
  SD->>DC: compose -p dstrader-prod up
  DC->>DB: start mariadb (3307:3306, datadir_prod)
  DC->>DS: start dstrader (depends_on db)
  DS->>DS: install.sh prod → write dstrader_config.sh
  DS->>DS: run.sh → daily_run.sh
  DS->>DS: start_vnc.sh → start_tws.sh (pyautogui login)
  DS->>IB: connect TWS API (4002 stage / 7497 prod)
  Cron->>FF: 12:36 server/dev/run_familyfund.sh prod
  DS->>FF: HTTP POST asset prices (familyfund:8000)
  DS->>DS: dstrader.sh (strategy) → asset_report.sh → stop_tws.sh
  Cron->>SD: 14:00 stop prod
  SD->>DC: compose down; mv logs/* /var/log/dstrader/prod/
```

References (function/file, not line numbers, to limit drift):
`dstrader/run.sh`, `dstrader/runtime/daily_run.sh`,
`dstrader/runtime/start_dstrader.sh` (`restart` branch),
`server/cron_user`, `server/dev/run_familyfund.sh`.

---

## Cross-references

- Build & run cheatsheet: `CLAUDE.md` ("Build & Run Commands").
- Cutover / decommission of the legacy archive origin:
  `docs/security/PROD-CUTOVER-RUNBOOK.md`,
  `docs/security/SWAP-PLAN.md`.
- Secrets transport (SOPS+age): `.sops.yaml`, `secrets/README.md`,
  `Dockerfile:17-23`.
- Known prod-vs-paper TWS quirks: `docs/PRODUCTION_PAPER_DISCREPANCY.md`.
- GPG legacy path (being retired): `docs/GPG_FIX.md`.

## Drift-risk notes

Items below are *moving targets* by design — flagged here so this doc isn't
treated as a behavioral contract for them:

- **Floating image tags**: `mariadb:lts`, `mailhog/mailhog`, `ianw/quickchart`,
  and `ghcr.io/apptastic-software/trading-calendar:latest` all track the
  current upstream image.
- **Floating TWS version**: `Dockerfile` uses `ARG version=latest` for the
  Interactive Brokers TWS installer.
- **Floating SOPS version**: `Dockerfile` curls the latest GitHub release of
  `getsops/sops` at image-build time.
- **Crontab times** (`12:33`, `12:36`, `14:00`, etc. in `server/cron_user`)
  are operational settings; if they shift, the daily-run sequence diagram
  needs an update but no architectural claim breaks.

TODOs from review:

- TODO(verify): `quickchart` upstream port and integration point — the
  `ianw/quickchart` image exposes `:3400` by default but no in-tree caller
  configures a URL for it; the L2 relationship `dstrader → quickchart` is
  drawn dashed because the code path could not be confirmed from this repo
  alone.
- TODO(verify): `dstrader/stage/familyfund.properties` uses
  `http://localhost:3000` — almost certainly stale; fix to
  `http://familyfund:8000` to mirror `dstrader/prod/familyfund.properties`,
  or document the intended out-of-container stage layout.
- TODO(verify): `kill_all_containers()` in `start_dstrader.sh` is defined
  but unused — remove or wire into `restart`.
