# OPERATIONS

Runbook for the `dstrader-docker` stack on the production trading host (the
"trading server", reached via the `dstrader` SSH alias). Pattern follows the
Google SRE handbook: **what runs, where to look, what to do when it breaks.**

Scope: backups, restore drills, logs, healthchecks, and common ops tasks
(restart, exec, reseed). Architecture and database schema live in
**ARCHITECTURE.md** / **DATABASE.md** (TODO(verify): tickets #18 / #21 not yet
landed; do not link until they exist).

> Companion private repo: `jdtogni78/dstrader-secrets` holds anything that names
> internal hostnames / IPs / personal paths. Do not move that content here.

> **Blast-radius warning:** sections 3 (restore), 6a (restart prod) and 6d
> (reseed) touch live trading state. **Do not run between 06:30–13:30 PT on a
> trading day** without an explicit decision — the daily cron run from
> `server/cron_user` owns the stack during that window.

---

## 0. Pre-flight: wake the server

The trading host sleeps every afternoon (~13:30 PT) via `rtcwake` (scheduled
in root cron `45 13 * * *`; see `dstrader/opt/wake_up.sh`). Before ANY
ops action, wake it from a workstation:

```bash
./local/wake_dstrader.sh     # WoL + waits up to 120s for SSH
```

Required env (in gitignored `local/local.env.sh`, see
`local/local.env.sh.example`): `FFSERVER`, `FFSERVER_MAC`, `FFSERVER_BROADCAST`.

A second WoL safety net runs every minute from a jump host
(`jump_server/cron_root` + `jump_server/wake_dstrader.sh`), conditional on an
active `sshd: dstrader` session.

---

## 1. Scheduled jobs (what runs, when, where)

User cron is installed by `server/install.sh` (`crontab cron_user`); the root
template `cron_root` must be installed separately by root.

### Server user crontab — `server/cron_user`

All times are server local (`America/Los_Angeles`).

| Schedule | What | Log |
|---|---|---|
| `30 12 * * 2-6` | `dstrader/runtime/health_check.sh prod` — checks the log file matching `* * 2 days ago *` for run markers (see §5) | `/var/log/dstrader/prod/health_check.log` |
| `33 12 * * 1-5` | `dstrader/runtime/start_dstrader.sh restart prod` — launches the daily trading run | `/var/log/dstrader/prod/daily_run.log` |
| `36 12 * * 1-5` | `server/dev/run_familyfund.sh prod` — (re)brings FamilyFund + DB up with the prod `.env` | same daily_run.log |
| `00 14 * * 1-5` | `start_dstrader.sh stop prod` — tears the stack down | same |
| `50 12 * * *` | `scheduler/run_scheduled_reports.sh 3001` — calls FF `schedule_jobs` + drains queue | `/var/log/dstrader/prod/scheduler.log` |

### Root crontab — `server/cron_root`

| Schedule | What | Log |
|---|---|---|
| `45 13 * * *` | `dstrader/opt/wake_up.sh 12 30` — `rtcwake` for next 12:30 | `/var/log/dstrader/wake_dstrader.log` |
| `10 03 * * *` | `dstrader/opt/backup.sh` (pass 1, overnight) | `/var/log/dstrader/backup.log` |
| `00 13 * * *` | `dstrader/opt/backup.sh` (pass 2, mid-day) | same |
| `10 23 * * *` | `dstrader/opt/backup.sh` (pass 3, end-of-day) | same |

---

## 2. Backups

### What runs

`dstrader/opt/backup.sh` (root cron, 3× daily) does five things in order:

1. **Crontabs** — `crontab -l` for root + the backup owner → `$BACKUP_DIR/crontab.*`.
2. **rsync mirrors** to `/mnt/backup/dstrader_server/`:
   - `~/` (backup owner's home)
   - `/var/log/`
   - `/etc/`
3. **Docker image snapshots** — once per `YYYYMM`, `docker image save` for
   `dev-dstrader` + `dev-familyfund` → `$BACKUP_DIR/docker-<img>_<YYYYMM>.tgz`.
4. **DB dump** — `mariadb-dump --single-transaction --quick --no-create-info`
   of `familyfund_prod` via `docker exec db`, then **GPG-encrypted to
   `docker@dev.local`** and gzipped → `$BACKUP_DIR/prod/backups/db-backup-prod-<DATE>.sql.encr.gz`.
   Requires env `FAMFUN_PROD_PASSWORD`. The dump is **data-only**
   (`--no-create-info`) — schema must come from migrations on restore.
5. **FamilyFund storage** — `docker exec familyfund tar -cf -` of
   `/app/storage/app/private` (emails + attachments) → `$BACKUP_DIR/prod/backups/storage-<DATE>/`.

There is also a per-run DB dump from inside the dstrader container at the end of
`run.sh` — see `dstrader/runtime/backup_database.sh` — encrypted via
`dstrader_encr` (uses the in-container GPG key) and dropped under
`${DSTRADER_DIR}/${RUNTIME}/backups/`.

### Where backups land

| Source | Path | On host? |
|---|---|---|
| Crontabs | `$DSTRADER_DIR/backups/crontab.*` | yes |
| `~/`, `/var/log/`, `/etc/` mirrors | `/mnt/backup/dstrader_server/...` | yes (external mount) |
| Docker images | `$DSTRADER_DIR/backups/docker-*.tgz` | yes |
| Prod DB dump (cron) | `$DSTRADER_DIR/prod/backups/db-backup-prod-<DATE>.sql.encr.gz` | yes |
| Prod DB dump (per-run) | `dstrader/${RUNTIME}/backups/db-backup-${RUNTIME}-<DATE>.sql.encr.gz` | inside container, persisted via the `dstrader/` volume mount |
| FamilyFund storage | `$DSTRADER_DIR/prod/backups/storage-<DATE>/` | yes |
| Pre-deploy DB snapshot | `~/dev/dstrader-docker/prod/backups/db-backup-predeploy-<TS>.sql` | yes — written by `local/deploy_ff.sh` |

### Retention

- **MariaDB binlogs**: 7 days (`mariadb-binlog.cnf` — `expire_logs_days = 7`),
  capped at 100MB/file.
- **`auto_login/tmp/` screenshots**: 7-day in-script retention
  (`cleanup_tmp.sh` default, invoked from `start_tws.sh`); plus daily
  logrotate, 30 rotations (`server/logrotate.template`).
- **App logs** (`/var/log/dstrader/*.log`, `*/*.log`, FF storage logs):
  daily rotation, **30 rotations**, gzip-compressed (`server/logrotate.template`).
- **DB dumps / image tarballs / `/mnt/backup` mirrors**: **no automatic pruning
  — operational policy gap.** `backup.sh` only writes; the mount will grow
  unbounded. Operator action: monthly `du -sh $DSTRADER_DIR/prod/backups
  $DSTRADER_DIR/backups /mnt/backup/dstrader_server`; prune dumps older than
  90 days and monthly image snapshots older than 12 months. See §5 backup
  failure detection.

---

## 3. Restore drills

**Always restore into a scratch DB first** (`familyfund_restore_test` or
similar) — never overwrite `familyfund_prod` without a fresh `backup_database.sh`
snapshot taken seconds beforehand. Dumps are data-only, so loading into a DB
that already has rows will hit PK conflicts.

### 3a. Restore a DB dump (encrypted gz) into a scratch DB

```bash
# Choose a scratch name; never start with familyfund_prod.
SCRATCH=familyfund_restore_test

# 1. Decrypt + decompress
gunzip -k db-backup-prod-YYYY-MM-DD.sql.encr.gz
gpg --decrypt db-backup-prod-YYYY-MM-DD.sql.encr > restore.sql

# 2. Create scratch DB + schema via Laravel migrations
docker --context rootless exec db mariadb -uroot -p"$MARIADB_PROD_ROOT_PASSWORD" \
  -e "CREATE DATABASE $SCRATCH;"
docker --context rootless exec -e DB_DATABASE=$SCRATCH familyfund \
  php artisan migrate --force --database=mysql

# 3. Load the data
docker --context rootless exec -i db \
  mariadb -uroot -p"$MARIADB_PROD_ROOT_PASSWORD" "$SCRATCH" < restore.sql

# 4. Verify: spot-check row counts vs prod
docker --context rootless exec db mariadb -uroot -p"$MARIADB_PROD_ROOT_PASSWORD" \
  -e "SELECT COUNT(*) FROM users; SELECT MAX(created_at) FROM transactions;" "$SCRATCH"
```

If the spot-checks line up with prod, promote (`RENAME TABLE` or
backup-then-swap). Record the drill in your ops journal: date, dump filename,
SCRATCH duration, anomalies.

### 3b. Point-in-time recovery via binlog

Binlog is on in prod (`docker-compose.prod.yml` mounts `mariadb-binlog.cnf:ro`;
verify with `SHOW VARIABLES LIKE 'log_bin'`). Setup runbook lives in
`enable_binlog_prod.sh`. Host path: `~/dev/dstrader-docker/datadir_prod/mysql-bin.*`
(volume mount is `./datadir_prod` from the repo root, see
`docker-compose.prod.yml`).

Replay from the host (the `docker exec` boundary is awkward inside one shell —
keep the two halves explicit):

```bash
# 1. Generate replay SQL from the container into a host-side file
docker --context rootless exec db \
  mariadb-binlog --start-datetime='2026-05-27 09:00:00' \
                 --stop-datetime='2026-05-27 09:30:00' \
                 /var/lib/mysql/mysql-bin.000042 > /tmp/replay.sql

# 2. Apply to the scratch DB
docker --context rootless exec -i db \
  mariadb -uroot -p"$MARIADB_PROD_ROOT_PASSWORD" familyfund_restore_test \
  < /tmp/replay.sql
```

List binlogs: `SHOW BINARY LOGS;`  Current position: `SHOW MASTER STATUS;`
(MariaDB LTS aliases `SHOW BINLOG STATUS;` in newer point releases —
TODO(verify): pin to whichever the running image accepts).

### 3c. Restore the whole prod datadir from the offsite mirror

```bash
# stop everything that touches the datadir
./dstrader/runtime/start_dstrader.sh stop prod

# restore from /mnt/backup. Host path is the volume-mount source from
# docker-compose.prod.yml (./datadir_prod from the repo root).
sudo rsync -a --delete \
  /mnt/backup/dstrader_server/home/<owner>/dev/dstrader-docker/datadir_prod/ \
  ~/dev/dstrader-docker/datadir_prod/

# rootless docker remaps uid; if perms broke, re-run:
./local/migrate_to_rootless.sh   # fixes 999 → 100998 ownership

# restart
./dstrader/runtime/start_dstrader.sh restart prod
```

### 3d. Drill cadence

**No scheduled drill currently exists.** Recommended cadence:

- **Quarterly:** restore the latest `db-backup-prod-*.sql.encr.gz` into a
  scratch DB per §3a, run the verification queries, delete scratch DB.
  Target duration: < 15 min for current DB size. Record date + outcome.
- **Annually:** full §3b binlog replay drill into scratch DB. Target: < 30 min.

---

## 4. Logs

### Per-container, on the trading host

All containers run under the rootless context. Use `docker --context rootless`
on the host or proxy via ssh.

| Container | Where to look | Tail command (run via `ssh dstrader`) |
|---|---|---|
| `dstrader` | Docker stdout/stderr (Java + shell logger). Internal: `/var/log/dstrader/tws.log` (`start_tws.sh`). | `docker --context rootless logs -f dstrader` |
| `db` (mariadb) | Docker stdout. Datadir: `~/dev/dstrader-docker/datadir_prod/` | `docker --context rootless logs -f db` |
| `familyfund` (Laravel) | Docker stdout + storage logs at `/app/storage/logs/laravel.log` inside the container. | `docker --context rootless logs -f familyfund` and `docker --context rootless exec familyfund tail -f storage/logs/laravel.log` |
| `quickchart` | Docker stdout | `docker --context rootless logs -f quickchart` |
| `trading-calendar` | Docker stdout | `docker --context rootless logs -f trading-calendar` |
| `mail` (mailhog) | **Docker logging disabled** (`logging: driver: 'none'` in `docker-compose.yml`) — no logs available; use the web UI at port 8025 if running on dev. | n/a |

### Persistent log files on the host

| What | Path | Tail command |
|---|---|---|
| Daily trading run | `/var/log/dstrader/prod/daily_run.log` | `ssh dstrader 'tail -200 /var/log/dstrader/prod/daily_run.log'` |
| Per-component (during the run) | `${DSTRADER_DIR}/prod/logs/*` — moved to `/var/log/dstrader/prod/` on `stop` (see the `stop` branch of `start_dstrader.sh`) | `ssh dstrader 'ls -lt /var/log/dstrader/prod/ \| head'` |
| Scheduler (FF jobs/queue) | `/var/log/dstrader/prod/scheduler.log` | `ssh dstrader 'tail -f /var/log/dstrader/prod/scheduler.log'` |
| Healthcheck | `/var/log/dstrader/prod/health_check.log` | same pattern |
| Backup driver | `/var/log/dstrader/backup.log` | same |
| Wake-on-LAN driver | `/var/log/dstrader/wake_dstrader.log` | same |
| TWS (inside dstrader container) | `/var/log/dstrader/tws.log` | `ssh dstrader 'docker --context rootless exec dstrader tail -f /var/log/dstrader/tws.log'` |
| FamilyFund Laravel storage logs | `~/dev/FamilyFund/app1/family-fund-app/storage/logs/*.log` (rotated daily, 30 rotations) | `ssh dstrader 'tail -f ~/dev/FamilyFund/app1/family-fund-app/storage/logs/laravel.log'` |
| Deploy logs | `local/deploy_logs/INDEX.md` + per-deploy markdown (generated by `deploy_log.sh` after first deploy; gitignored) | open locally |

### Useful greps

```bash
# Filter the daily run for the events you usually care about
ssh dstrader "docker --context rootless logs dstrader" \
  | grep -E '(OrderStatus|Placing IB order|runtime_dlgs|Daily Run)'
```

### Log format

All shell-side log lines come from `dstrader/opt/log.sh`:

```
[<logger>] YYYY-MM-DD HH:MM:SS LEVEL <message>
```

Levels: `INFO `, `WARN `, `ERROR`, `DEBUG`. Loggers in the daily flow:
`Daily Run`, `DSTrader`, `ASSET REPORT`, `GAP DETECTION`, `Backup`.

### Logrotate

Template: `server/logrotate.template`. Install:

```bash
sed "s/__REMOTE_USER__/$(whoami)/g" server/logrotate.template \
  | sudo tee /etc/logrotate.d/dstrader > /dev/null
```

Three groups (all daily, missingok, rotate 30, create 664):
`/var/log/dstrader/{,*/}.log`, `auto_login/tmp/*`, and FamilyFund's
`storage/logs/*.log`.

---

## 5. Healthchecks + alerting

### Daily success check

`dstrader/runtime/health_check.sh` runs at 12:30 PT Tue–Sat. It greps the
**T−2 days** log files (`date -d '2 days ago'`) in `/var/log/dstrader/prod/`
for four markers:

| Marker | Regex |
|---|---|
| Strategy ran per account | `Processing account.*source .* @ prod` |
| Email sent | `Sending email` |
| No-update sentinel | `No updates to portfolio: wont send email` |
| Clean shutdown | `Daily run end` |

The script concatenates matches for **all four greps** and succeeds if the
concatenation is non-empty — so it only fires on **complete absence** of all
markers (`grep -n . $temp_file_*` would be stricter). Treat success as "the run
left at least one fingerprint", not "every checkpoint hit". Verify ad-hoc
with the per-component greps when stricter assurance is needed.

Result is emailed via `mail` to the configured recipient. Subject:

- `[DSTrader][prod] HealthCheck <date> - Success` (exit 0)
- `[DSTrader][prod] HealthCheck <date> - Failure` (exit 1)

### Per-alert runbook (compressed)

| Alert | Impact | First diagnosis | Mitigation | Verify |
|---|---|---|---|---|
| Healthcheck `Failure` email | Daily run probably didn't execute OR shipped no fingerprints | `ssh dstrader 'ls -lt /var/log/dstrader/prod/ \| head'` then tail the most recent daily_run.log | Wake server (§0); run §6b one-off trigger | next-day healthcheck = Success; or grep daily_run.log for `Daily run end` |
| Missing healthcheck email entirely | Mail subsystem down OR cron not running | `ssh dstrader 'sudo systemctl status cron; mail -V'` | Fix MTA; re-install cron via `server/install.sh` | manually run `health_check.sh prod` and check the inbox |
| `db container not running, skipping DB backup` in `/var/log/dstrader/backup.log` | One backup pass lost its DB dump — image+storage backups still ran | `docker --context rootless ps -a` to see why `db` is down (OOM? wrong context?) | Restart stack via §6a; manually re-run `dstrader/opt/backup.sh` | new `db-backup-prod-<DATE>.sql.encr.gz` appears in `$DSTRADER_DIR/prod/backups/` |
| Port conflict on restart | New cron run fails at compose-up | Run `local/kill_port_conflicts.sh` | Re-run §6a | `lsof -i :3307` shows no LISTEN owned by non-Docker pid |
| Server unreachable (SSH timeout) | Host asleep; no daily run possible | Don't retry SSH — run `./local/wake_dstrader.sh` | WoL packet; max 120 s wait | `ssh dstrader 'uptime'` succeeds |

### Container restart policy

`mariadb`, `familyfund`, `mailhog`, `quickchart`, `trading-calendar` all use
`restart: on-failure` (see `docker-compose.yml`). The `dstrader` service does
NOT auto-restart — it is meant to run once per trading day and exit.

### Forced-termination watchdog

The daily run installs a backgrounded `force_termination` that hard-stops TWS
+ VNC after ~30 minutes (`force_termination` in `daily_run.sh`). Override for
debugging with `DSTRADER_KEEP_RUNNING=1`.

### What's NOT yet wired

- No HTTP/process healthchecks defined in the compose files.
- No external alerting (PagerDuty / Slack / Sentry). The only "page" today is
  the absence of the healthcheck success email.
- TODO(verify): is `mail` MTA actually configured on the trading host?
  `health_check.sh` assumes a working local MTA.

---

## 6. Common ops tasks

> All commands assume you've already woken the host (§0). On the dev box,
> `docker compose` works directly. On the trading host, you must use the
> **rootless** context: `docker --context rootless …`.
>
> **Safety:** §6a, §6b, §6d touch live prod state. Do not run between
> 06:30–13:30 PT on a trading day unless the daily cron run has already failed
> and you intend to replace it.

### 6a. Restart prod (preferred — same path as cron)

```bash
ssh dstrader 'cd "$HOME/dev/dstrader-docker/dstrader/runtime" && \
              ./start_dstrader.sh restart prod'
```

(`start_dstrader.sh` sets `DSTRADER_ROOT` itself via
`DSTRADER_ROOT="${DSTRADER_ROOT:-$HOME/dev}"`, but the outer `cd` runs in the
ssh shell where `DSTRADER_ROOT` is not yet defined — so reach for `$HOME`.)

This script:

1. Sources `local/_load_env.sh` and maps the per-RUNTIME passwords to the
   names the compose files require; compose fails loudly with `${VAR:?…}`
   if a password is missing.
2. Calls `local/kill_port_conflicts.sh` to free `1025/3001/3307/5901/8025`
   and prune networks.
3. Brings the stack up under the isolated compose project `dstrader-prod`.

Stop: `./start_dstrader.sh stop prod` — also moves
`${DSTRADER_DIR}/prod/logs/*` into `/var/log/dstrader/prod/` (the `stop` branch
of the script).

**Do NOT call `docker compose` directly on prod** — you'll skip the port
cleanup and password mapping. (`CLAUDE.md` "Why NOT to Use docker compose
Directly".)

### 6b. Trigger a one-off prod run from your laptop

```bash
./local/run_prod.sh                                        # standard run
DSTRADER_DONT_VALIDATE_TRADING_HOURS=true ./local/run_prod.sh
DSTRADER_KEEP_RUNNING=true DSTRADER_DONT_VALIDATE_TRADING_HOURS=true \
  ./local/run_prod.sh
```

`run_prod.sh` SSHs in, exports the same env cron uses, fires
`start_dstrader.sh restart prod` in the background, and tails the log.
`run_cron.sh` is the equivalent.

Debug-only env vars (see also `CLAUDE.md` Project Memories):

| Var | Effect |
|---|---|
| `DSTRADER_KEEP_RUNNING=1` | Skip stop_tws/stop_vnc; leave TWS up |
| `DSTRADER_DONT_VALIDATE_TRADING_HOURS=1` | Run outside market hours |
| `DSTRADER_DONT_EXECUTE_ORDERS=1` | Dry run — no orders submitted |
| `DSTRADER_DONT_RUN_STRATEGY=1` | Skip strategy entirely |

### 6c. Exec into a container

```bash
# Dstrader (Java + TWS + Python)
ssh dstrader 'docker --context rootless exec -it dstrader bash'

# DB
ssh dstrader 'docker --context rootless exec -it db mariadb -uroot \
              -p"$MARIADB_PROD_ROOT_PASSWORD" familyfund_prod'

# FamilyFund (Laravel)
ssh dstrader 'docker --context rootless exec -it familyfund bash'
ssh dstrader 'docker --context rootless exec familyfund php artisan tinker'
```

Container name = compose service name when invoked via cron, but legacy
direct-name containers (`dstrader`, `db`, `familyfund`, `mail`, `quickchart`)
may exist if anything bypassed the project prefix (see the
`kill_all_containers` helper in `start_dstrader.sh`). `start_dstrader.sh
restart` removes both shapes.

### 6d. Reseed the stage DB

Stage uses `runtime=stage` with the `datadir_dev/` mount
(`docker-compose.stage.yml`). To reset:

```bash
# Stop stage stack
docker --context rootless compose -p dstrader-stage \
  -f docker-compose.yml -f docker-compose.stage.yml down

# Wipe (DESTRUCTIVE — datadir_dev only; gitignored)
rm -rf datadir_dev/

# Start fresh — MariaDB initializes from MARIADB_DATABASE + MARIADB_USER env
./dstrader/runtime/start_dstrader.sh restart stage

# Apply schema (FamilyFund migrations — required; the dump has no DDL)
docker --context rootless exec familyfund php artisan migrate --force

# Optional: seed from a prod dump (decrypt first; see §3a)
gunzip -kc backups/db-backup-prod-YYYY-MM-DD.sql.encr.gz \
  | gpg --decrypt \
  | docker --context rootless exec -i db \
      mariadb -uroot -p"$MARIADB_STAGE_ROOT_PASSWORD" familyfund_dev

# Optional: clear Laravel caches after schema changes
docker --context rootless exec familyfund php artisan optimize:clear
```

### 6e. Deploy

`local/deploy_dstrader.sh` (dstrader code) and `local/deploy_ff.sh`
(FamilyFund) both:

- Refuse to deploy from a dirty git tree (override:
  `DEPLOY_ALLOW_DIRTY=1`) — see `_deploy_log_check_clean` in
  `local/deploy_log.sh`.
- Reclaim ownership to `$REMOTE_USER` for the rsync, then restore to
  `dockeruser:dockeruser` so containers retain write access.
- Write a markdown deploy log + send notification email (the
  `_deploy_log_write` and `_deploy_log_send_email` functions). Index at
  `local/deploy_logs/INDEX.md` (generated after first deploy; not in git).
- `deploy_ff.sh` additionally runs `php artisan migrate --force` and
  `optimize:clear` on the remote after rsync.

### 6f. View / edit cron

```bash
ssh dstrader "crontab -l"                # user cron
ssh dstrader "sudo crontab -l"           # root cron
# Edit by editing server/cron_user (or server/cron_root) in repo, deploying,
# then re-running server/install.sh on the host.
```

### 6g. Check container state

```bash
ssh dstrader "docker --context rootless ps -a"
ssh dstrader "docker --context rootless stats --no-stream"
ssh dstrader "df -h ~/dev/dstrader-docker/datadir_prod /mnt/backup"
```

### 6h. Free stuck ports

`local/kill_port_conflicts.sh` handles the canonical five: `1025, 3001, 3307,
5901, 8025`. It skips Docker daemons. Always safe to run before a manual
start.

---

## 7. Known operational pitfalls

Mirrored from `CLAUDE.md` (Project Memories + Production Investigation
Checklist) — keep this list short and tactical:

- **Server is asleep most of the day.** If SSH times out, don't retry — run
  `./local/wake_dstrader.sh` first.
- **"Cleanup screenshots" hang.** If `find` over `auto_login/tmp/` accumulated
  millions of PNGs, the old in-container `find` could hang. The current
  `cleanup_tmp.sh` mitigates by **renaming `tmp/` to `tmp.archive.<ts>/`** in
  O(1) and pruning in the background. If you still see a stuck `find`:
  ```bash
  docker --context rootless exec dstrader kill $(pgrep -f "find.*tmp.*mtime")
  ```
- **"Order will not be placed until 09:30"** — expected for pre-market stock
  orders; not a failure.
- **`localhost` inside `dstrader` is NOT FamilyFund.** Use the docker service
  name `familyfund:8000`.
- **Database dumps are data-only** (`--no-create-info`) — restoring into an
  empty DB requires running Laravel migrations first (§3a, §6d).

---

## References

- Daily flow: `dstrader/run.sh` → `dstrader/install.sh` →
  `dstrader/runtime/daily_run.sh` →
  `start_vnc.sh` → `start_tws.sh` → `dstrader.sh` → `asset_report.sh` →
  `stop_tws.sh` → `stop_vnc.sh` → `backup_database.sh`.
- Compose: `docker-compose.yml`, `docker-compose.stage.yml`,
  `docker-compose.prod.yml`.
- Env loader: `local/_load_env.sh`; example: `local/local.env.sh.example`.
- Security history (decommissioned datadir / GPG → SOPS migration):
  `docs/security/HISTORY-AUDIT.md`, `docs/security/SWAP-PLAN.md`,
  `docs/security/PROD-CUTOVER-RUNBOOK.md`.
