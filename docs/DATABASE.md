# DATABASE.md — MariaDB on dstrader-docker

Scope: the MariaDB service that backs FamilyFund + DSTrader. Covers image,
volume layout, binary-logging configuration, backup format, restore, and
point-in-time recovery (PITR). Sister memory-bank docs (when they land):
ARCHITECTURE (containers / network), OPERATIONS (day-to-day procedures),
SECURITY (secret flow that feeds the DB passwords).

## 1. Engine + image

- **Image:** `mariadb:lts` (`docker-compose.yml:27`). The `lts` tag floats —
  there is no pinned MariaDB version in this repo. Whichever LTS minor the
  Docker Hub `lts` tag points to at pull time is what runs. To check the live
  version on a host:

  ```sh
  docker --context rootless exec db mariadb --version
  # or
  docker --context rootless exec db mariadb -uroot -p"$MARIADB_PROD_ROOT_PASSWORD" \
    -e 'SELECT VERSION();'
  ```

  Pin to a specific minor (or digest) in `docker-compose.yml:27` if a major LTS
  rollover ever introduces a behaviour change you need to defer.
- **Service / container name:** `mariadb` (compose service) / `db` (container
  name, `docker-compose.yml:25-26`). Other containers reach it as the DNS name
  `mariadb` (e.g. `dstrader/runtime/wait_for_db.sh:7`,
  `dstrader/runtime/backup_database.sh:20`,
  `docker-compose.yml:38` sets `DB_HOST=mariadb` for FamilyFund).
- **Restart policy:** `on-failure` (`docker-compose.yml:28`).
- **Auth:** `ALLOW_EMPTY_PASSWORD=no` is set in all three compose layers; the
  root and per-runtime user passwords come from the operator's gitignored
  `local/local.env.sh` (see `local/local.env.sh.example:31-37`) and are mapped
  into compose env vars by `dstrader/runtime/start_dstrader.sh:21-42`.
- Migration target: pull DB passwords from `secrets/<env>/db.sops` once the SOPS
  prod cutover (`dstrader-docker-archive#11`) lands — noted inline in
  `local/local.env.sh.example:28-29`.

## 2. Per-runtime layout

The same compose stack is reused for stage and prod via overlay files. The
database identity and host port differ; the schema is identical.

| Runtime | Compose overlay | DB name | App user | Host port | Datadir (host) |
|---|---|---|---|---|---|
| dev     | (base only)               | unset (no `MARIADB_DATABASE`)  | unset      | none (no `ports:` in base) | none (no `volumes:` in base) |
| stage   | `docker-compose.stage.yml` | `familyfund_dev`  | `famfun_dev`  | `3306:3306` | `./datadir_dev` |
| prod    | `docker-compose.prod.yml`  | `familyfund_prod` | `famfun_prod` | `3307:3306` | `./datadir_prod` |

Sources: `docker-compose.stage.yml:13-24`, `docker-compose.prod.yml:13-24`.

> The base `docker-compose.yml` defines the `mariadb` and `familyfund`
> services (with `DB_HOST=mariadb`, `depends_on: mariadb`,
> `docker-compose.yml:25-45`) but does **not** set DB name/user/password, host
> ports, or a datadir mount — so it isn't a complete runnable stack on its own.
> An overlay (`stage` / `prod`) is required.

> Note: FamilyFund's stage container is configured with `DB_USERNAME=root`
> (`docker-compose.stage.yml:8,29`), so `DB_PASSWORD` is the **MariaDB root
> password** in stage. Prod uses the dedicated `famfun_prod` user
> (`docker-compose.prod.yml:8,29`). This asymmetry is intentional — keep it in
> mind when copying credentials between envs.

`start_dstrader.sh` also uses a per-RUNTIME compose project (`-p dstrader-stage`
/ `-p dstrader-prod`, `dstrader/runtime/start_dstrader.sh:54-55`) so both
stacks can coexist on one host (the host port split 3306 vs 3307 keeps them
from colliding on the network side).

### Volume layout under `datadir_*/`

Each runtime bind-mounts a sibling directory in the repo root into the
container's `/var/lib/mysql`:

```
docker-compose.{stage,prod}.yml:
  volumes:
    - ./datadir_<runtime>/:/var/lib/mysql
    - ./mariadb-binlog.cnf:/etc/mysql/conf.d/binlog.cnf:ro
```

Contents (standard MariaDB layout — these live on the **host filesystem** as
the operator user):

- `mysql/`, `performance_schema/`, `sys/` — system schemas (created on first
  boot).
- `familyfund_<runtime>/` — the app schema; one `.ibd` per InnoDB table plus the
  table definitions.
- `ib_logfile*`, `ibdata1`, `aria_log*`, `ib_buffer_pool` — engine state.
- `mysql-bin.NNNNNN`, `mysql-bin.index` — binary logs (only when binlog is on;
  see §3).
- `<hostname>.err` — server error log.
- `auto.cnf` — server UUID (regenerated if removed; matters for replication).
- `mysql_upgrade_info` — version of the engine the datadir was last upgraded to.

The whole `**/datadir*/` tree is gitignored (`.gitignore:9,40`); `mysql-bin.*`
and `*.ibd` / `*.frm` / `*.sql.gz` are also gitignored explicitly (`.gitignore:41-44`)
so a stray copy in any working tree can't be committed.

**Why bind-mount instead of a named volume:** datadir persistence survives
container rebuilds without an extra `docker volume` step, and backups operate
on a path the host's other tools (rsync, `dstrader/opt/backup.sh`) can see
directly.

### Schema management (Laravel)

FamilyFund (Laravel) owns the schema. The conventions:

- **Migrations are the single source of truth** for the schema. All schema
  changes go through migration classes; manual `ALTER TABLE` on a running DB is
  reserved for emergency recovery only.
- The migration sources live in the sibling **FamilyFund** repo, mounted into
  the `familyfund` container as `/app` (`docker-compose.yml:44`). The repo-root
  `FamilyFund` symlink points to `../FamilyFund` (a sibling of the
  `dstrader-docker` checkout) — in this worktree the link dangles; the canonical
  location is `~/dev/FamilyFund/app1/family-fund-app/database/migrations/` on a
  normal checkout layout.
- **Apply migrations in prod** via Artisan inside the container:

  ```
  docker --context rootless exec familyfund php artisan migrate --force
  ```

  This is exactly how `local/deploy_ff.sh:75` runs them post-deploy. `--force`
  bypasses the "production" interactive prompt.
- **Roll back** with `php artisan migrate:rollback` if a migration must be
  undone; in practice the team rolls forward — fix-forward with a new migration.
- **ERD + per-table semantics** are documented in the FamilyFund repo (intentionally
  out of scope here). This memory-bank doc covers only the
  container / storage / backup layer.
- **DSTrader does not touch the schema.** It reads/writes through the FamilyFund
  HTTP API on `familyfund:8000` (see CLAUDE.md → "Docker Inter-Container
  Communication"). There is no DSTrader-side migration tool.

## 3. Binary logging — `mariadb-binlog.cnf` + `enable_binlog_prod.sh`

### `mariadb-binlog.cnf` (the config)

Mounted read-only at `/etc/mysql/conf.d/binlog.cnf` in both stage and prod
(`docker-compose.stage.yml:24`, `docker-compose.prod.yml:24`). MariaDB auto-loads
everything under `conf.d/` on boot. Settings (`mariadb-binlog.cnf:1-26`):

| Setting | Value | Purpose |
|---|---|---|
| `log_bin` | `/var/lib/mysql/mysql-bin` | Path prefix inside the container. Because `/var/lib/mysql` is the bind-mounted datadir, the binlog files end up on the host at `./datadir_<runtime>/mysql-bin.*`. |
| `binlog_format` | `ROW` | Row-based events — safest for PITR; not affected by non-deterministic statements. |
| `expire_logs_days` | `7` | Server auto-purges binlogs older than 7 days. Sized for a once-a-day SQL-dump cadence; widen if dumps go further apart. |
| `max_binlog_size` | `100M` | Rotation size — small so individual segments are easier to mail/copy and to scan with `mysqlbinlog`. |
| `server_id` | `1` | Required when `log_bin` is on. No replication today, so the value is arbitrary; bump if a replica is ever introduced. |
| `sync_binlog` | `1` | fsync on every commit — durable but slower. Single-host trading workload; the durability win matters more than the throughput cost. |

### `enable_binlog_prod.sh` (the rollout)

Top-level script (`enable_binlog_prod.sh:1-61`) that turns binlog on for the
**prod** stack by:

1. `scp`ing `mariadb-binlog.cnf` and `docker-compose.prod.yml` to the trading
   host (`enable_binlog_prod.sh:18-25`).
2. Restarting the `db` container via `docker --context rootless restart db`
   (`enable_binlog_prod.sh:28-29`). The restart re-reads `conf.d/`.
3. Verifying with `SHOW VARIABLES LIKE 'log_bin';` and `SHOW BINARY LOGS;`
   (`enable_binlog_prod.sh:39,43`).

Operator inputs: `MARIADB_PROD_ROOT_PASSWORD` from `local/local.env.sh`
(loaded via `local/_load_env.sh`, see `enable_binlog_prod.sh:9-11`). The script
also **hardcodes the SSH alias `dstrader`** for `scp`/`ssh` to the prod host
(`enable_binlog_prod.sh:19,24,29,39,43`); the operator's `~/.ssh/config` must
define that alias. `FFSERVER` in `local/local.env.sh` is used by the deploy /
wake scripts but NOT by `enable_binlog_prod.sh` itself.

**When to run it:**

- One-time enablement on a host where binlog is off. Safe to re-run later
  (the `scp` and config are idempotent), but **note that every run restarts
  the prod `db` container** (`enable_binlog_prod.sh:29`) — schedule outside
  the active trading window.
- After editing `mariadb-binlog.cnf` (e.g. lengthening `expire_logs_days`).

Stage uses the same `binlog.cnf` mount in `docker-compose.stage.yml:24`, so a
normal stage restart already activates binlog there — no separate script is
needed for stage. Use the standard launcher (which sources
`local/local.env.sh` so the `${VAR:?…}` requirements in
`docker-compose.stage.yml:11-19` succeed):

```sh
dstrader/runtime/start_dstrader.sh restart stage
```

Raw `docker compose ... up` will fail at the env-var check if `local.env.sh`
isn't sourced; see CLAUDE.md → "Why NOT to Use docker compose Directly".

**Caution:** turning binlog **off** later requires removing the mount and
restarting; just deleting `mysql-bin.*` files without disabling will break
`mysql-bin.index`.

## 4. Backup format

Three backup paths exist for the prod DB. All are logical SQL dumps; they
differ in scope and in whether DDL is captured:

| Path | Schema (DDL) | Data | Encrypted | Trigger |
|---|---|---|---|---|
| `dstrader/runtime/backup_database.sh` | no (`--no-create-info`) | yes | yes (`dstrader_encr` → GPG, then gzip) | end of daily run, inside `dstrader` container |
| `dstrader/opt/backup.sh`              | no (`--no-create-info`) | yes | yes (GPG, then gzip) | host-side cron (root) |
| `local/deploy_ff.sh` (pre-deploy)     | **yes** (default `mariadb-dump`) | yes | no — plaintext | from dev box before each `deploy_ff` run |

### 4a. Daily backup — `dstrader/runtime/backup_database.sh`

Invoked from inside the `dstrader` container at the end of the daily run
(part of the orchestration chain described in `CLAUDE.md` →
`daily_run.sh → ... → backup_database.sh`). Behaviour
(`dstrader/runtime/backup_database.sh:13-27`):

- Waits for the DB to be reachable (`wait_for_db.sh`).
- Writes `${DSTRADER_DIR}/${RUNTIME}/backups/db-backup-<RUNTIME>-YYYY-MM-DD.sql`.
- Uses `mysqldump --single-transaction --quick --lock-tables=false
  --column-statistics=FALSE --no-create-info` — i.e. **data only, no schema**.
  Schema lives in Laravel migrations and is re-created by `php artisan migrate`,
  so dump+restore round-trips through migrations, not through the dump itself.
- Post-processes with `sed -e $'s/),(/),\\\n(/g'` to put one row per line — keeps
  the file diffable and makes partial recovery (grep, head, cut) feasible.
- Encrypts with `dstrader_encr` (GPG via `dstrader/opt/encr_files_lib.sh:21-30`)
  → `…sql.encr`.
- Gzips → `…sql.encr.gz`.

> The repo is mid-migration from a committed-GPG-private-key scheme to SOPS+age
> for property-file secrets (see `secrets/`, `.sops.yaml`); the DB dump path
> still uses the legacy `dstrader_encr` GPG wrapper. The dump-side rotation is
> not part of the in-flight SOPS work — keep §4a's GPG commands in sync with
> whatever recipient keys the prod host actually carries.

### 4b. Server-side backup — `dstrader/opt/backup.sh`

Run from the **host** (typically root via cron) when wider host state needs
archiving (`dstrader/opt/backup.sh:1-87`):

- Saves crontabs, `rsync`s `$HOME`/`/var/log`/`/etc` to `/mnt/backup/dstrader_server`.
- Periodically `docker image save`s the `dev-dstrader` and `dev-familyfund`
  images (one tarball per month).
- If the `db` container is up, dumps `familyfund_prod` via `docker exec db
  mariadb-dump --single-transaction --quick --lock-tables=false --no-create-info`
  using `FAMFUN_PROD_PASSWORD` from the environment
  (`dstrader/opt/backup.sh:44-47`). Same `--no-create-info` = data-only convention.
- Encrypts the resulting `.sql` via `gpg -r docker@dev.local` and `gzip`s it
  (`dstrader/opt/backup.sh:50-58`), then `shred`s the plaintext.
- Also `tar`s `/app/storage/app/private` out of the familyfund container — the
  emails and attachments paired with the DB dump.

### 4c. Pre-deploy backup — `local/deploy_ff.sh`

Runs `mariadb-dump` over SSH before each FamilyFund deploy
(`local/deploy_ff.sh:13-30`). **Unlike 4a/4b, this dump does NOT pass
`--no-create-info`** — so the file contains the full schema (DDL +
`DROP TABLE IF EXISTS` per the mariadb-dump default) plus the data. Plaintext
`.sql` stays on the prod host under
`~/dev/dstrader-docker/prod/backups/db-backup-predeploy-YYYY-MM-DD-HHMMSS.sql`
(not encrypted — short-lived rollback floor for the deploy window). The same
block also `cp -r`s the FamilyFund private storage dir to
`~/dev/dstrader-docker/prod/backups/storage-…/` as the email/attachment
companion (`local/deploy_ff.sh:32-44`).

### Where backups live + retention

- In-container daily dump path: `${DSTRADER_DIR}/${RUNTIME}/backups/` →
  host path `~/dev/dstrader-docker/dstrader/prod/backups/` (via the dstrader
  bind mount, `docker-compose.yml:6`).
- Host-side `backup.sh` writes its DB dump to `${DSTRADER_DIR}/prod/backups/`
  (`dstrader/opt/backup.sh:36-47`) — same parent dir as 4a. Separately, it
  rsyncs `$HOME`, `/var/log`, and `/etc` to `/mnt/backup/dstrader_server`
  (`dstrader/opt/backup.sh:24-27`); the DB dump is not duplicated there
  unless it was already inside one of those rsync'd trees.
- Pre-deploy dumps land at `~/dev/dstrader-docker/prod/backups/`
  (sibling of the daily-dump tree — note: **different parent**:
  `dstrader-docker/prod/` vs `dstrader-docker/dstrader/prod/`).
- Binlogs retain 7 days (§3, `expire_logs_days = 7`).
- No automatic retention/rotation for `.sql.encr.gz` files lives in this repo
  — backup pruning is the host operator's responsibility.
  `/mnt/backup/dstrader_server` is mounted from external storage and any
  rotation it has is configured outside this repo.

## 5. Restore procedures

### 5a. Restore from a daily / server-side encrypted dump

For files produced by `backup_database.sh` or `dstrader/opt/backup.sh`:

```sh
# On the host where the dump lives.
gunzip db-backup-prod-YYYY-MM-DD.sql.encr.gz
gpg --decrypt -o db-backup-prod-YYYY-MM-DD.sql db-backup-prod-YYYY-MM-DD.sql.encr

# Ensure the schema is in place (idempotent — fresh DB or post-migrate state):
docker --context rootless exec familyfund php artisan migrate --force

# Load the data-only dump back into the target DB:
docker --context rootless exec -i db mariadb \
  --user=famfun_prod -p"$FAMFUN_PROD_PASSWORD" familyfund_prod \
  < db-backup-prod-YYYY-MM-DD.sql

# Securely remove plaintext.
shred -un 3 db-backup-prod-YYYY-MM-DD.sql
```

Notes:

- Dumps are `--no-create-info`, so the DB + tables must exist first. The
  expected sequence is therefore: **drop/recreate the DB → run migrations →
  load the dump.** Example for prod:

  ```sql
  DROP DATABASE familyfund_prod;
  CREATE DATABASE familyfund_prod CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  ```

  then `php artisan migrate --force`, then the `mariadb … < dump.sql` line above.
- If the target DB already has data (e.g. a partial restore on a live system),
  truncate the affected tables first — `mysqldump --no-create-info` emits
  plain INSERTs, not REPLACEs, so it will collide on existing PKs.
- Stage restore is the same with `RUNTIME=stage`, `DB=familyfund_dev`, and the
  stage credentials (stage's `DB_USERNAME=root`, see §2).

### 5b. Restore from a pre-deploy plaintext dump

Different from 5a because the file **contains DDL** (the dump is full schema +
data — see §4c). The dump emits `DROP TABLE IF EXISTS` per table before
recreating it, so loading it into an existing DB will silently replace those
tables and lose any rows / migrations / triggers added after the dump.
Recommended flow:

```sh
# 1. Stop FamilyFund so nothing writes during the load.
docker --context rootless stop familyfund

# 2. (Optional but safer) drop and recreate the DB so post-dump migrations don't
#    leave dangling tables not present in the dump.
docker --context rootless exec db mariadb -uroot -p"$MARIADB_PROD_ROOT_PASSWORD" \
  -e 'DROP DATABASE familyfund_prod;
      CREATE DATABASE familyfund_prod CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;'

# 3. Load the dump (skip the gunzip + gpg steps from 5a — it's already plaintext).
docker --context rootless exec -i db mariadb \
  --user=famfun_prod -p"$FAMFUN_PROD_PASSWORD" familyfund_prod \
  < db-backup-predeploy-YYYY-MM-DD-HHMMSS.sql

# 4. Bring FamilyFund back up; re-run pending migrations IF the codebase moved on.
docker --context rootless start familyfund
docker --context rootless exec familyfund php artisan migrate --force
```

### 5c. Restore from a full datadir snapshot

For a worst-case rebuild (corrupted InnoDB, container won't come up):

1. Stop the stack: `docker --context rootless compose -p dstrader-prod -f
   docker-compose.yml -f docker-compose.prod.yml down`.
2. Move the bad datadir aside: `mv datadir_prod datadir_prod.broken-$(date +%F)`.
3. Restore the offline backup tarball: `tar -xf datadir_prod-YYYY-MM-DD.tar` (the
   "Phase 0 — Full prod backup" artifact described in the prod-cutover
   runbook in the `dstrader-secrets` companion under
   `secrets/dstrader-docker/docs/`).
4. Start the stack again with `dstrader/runtime/start_dstrader.sh restart prod`.

This path skips the dump/restore + migrate cycle entirely — it's bit-for-bit
the old data. Pair with §5d if you also want to replay anything that landed
between the snapshot and the failure.

### 5d. Point-in-time recovery via binlog

PITR replays binlog events after the latest full restore, so the DB ends up at
an exact wall-clock moment.

Prerequisites:

- `mariadb-binlog.cnf` must have been active continuously since the dump
  (otherwise the binlog stream is incomplete).
- The binlog files `mysql-bin.NNNNNN` are available — either still on the host
  in `./datadir_<runtime>/` (binlog auto-purges after `expire_logs_days = 7`),
  or copied off-host before that.

> **Known gap — before relying on PITR end-to-end:** none of the backup scripts
> (`dstrader/runtime/backup_database.sh`, `dstrader/opt/backup.sh`,
> `local/deploy_ff.sh`) currently record the binlog file + position at dump
> time. Without that anchor, the PITR start point can only be approximated from
> wall-clock timestamps and may replay events already included in the dump
> (causing duplicate-key errors) or skip events that landed between the dump's
> transaction snapshot and its end. The fix is to add `--master-data=2` to the
> `mariadb-dump` invocations (writes the position as a comment in the dump) or
> capture `SHOW MASTER STATUS;` into a sidecar file alongside the dump. This is
> tracked as a follow-up in the §7 drift watchlist; until then, treat PITR as
> a best-effort tool, not a precision tool.

Workflow:

```sh
# 1. List the available binlogs (on the running server).
docker --context rootless exec db mariadb \
  -uroot -p"$MARIADB_PROD_ROOT_PASSWORD" \
  -e 'SHOW BINARY LOGS;'

# 2. Restore the most recent full dump that PRE-dates the target moment (§5a or §5c).
#    If you captured a binlog position alongside the dump, use it as the start
#    anchor in step 4 (--start-position) instead of a timestamp.

# 3. Locate the target moment in the binlog. Two options:
#    (a) by timestamp — easiest if you know "around 14:23 PT".
#    (b) by position — required if you need to stop mid-second / mid-transaction.
docker --context rootless exec db mariadb \
  -uroot -p"$MARIADB_PROD_ROOT_PASSWORD" \
  -e "SHOW BINLOG EVENTS IN 'mysql-bin.000042' LIMIT 50;"

# 4. Replay from the binlog into the restored DB.
#    Both binlog files and the mariadb client live inside the `db` container
#    (the host's `./datadir_prod/` is bind-mounted to /var/lib/mysql, so the
#    files are visible from either side; we use `docker exec` to keep this
#    portable across hosts without a local mariadb-client install).
docker --context rootless exec db sh -c \
  "mariadb-binlog --start-datetime='2026-05-28 09:30:00' \
                  --stop-datetime='2026-05-28 14:23:00' \
                  /var/lib/mysql/mysql-bin.000042 \
   | mariadb -uroot -p$MARIADB_PROD_ROOT_PASSWORD familyfund_prod"

# `mysqlbinlog` is still shipped as an alias by mariadb:lts (verify with
# `docker --context rootless exec db which mysqlbinlog` if in doubt).
# Use --start-position / --stop-position when you need event-level precision.
# Concatenate multiple binlog files in order if the window spans several segments.
```

`enable_binlog_prod.sh:55-59` echoes a short cheat sheet of these commands at
the end of its run.

> PITR caveat: because the daily/server-side dumps are `--no-create-info`, you
> cannot rebuild the schema from binlogs alone — you always need a full dump
> (or datadir snapshot) as the floor. Schema-changing migrations replayed from
> binlog will work, but only if the dump's schema state matches the binlog's
> starting state.

## 6. Operational notes

- **Port conflicts on prod (3307):** rootlesskit daemon sometimes holds 3307
  across restarts. `start_dstrader.sh restart prod` invokes
  `local/kill_port_conflicts.sh` to clear it
  (`dstrader/runtime/start_dstrader.sh:85-92`). Avoid raw `docker compose up`
  — see CLAUDE.md "Why NOT to Use docker compose Directly".
- **DB host name from app containers:** always `mariadb` (the compose service
  name), never `localhost`. See CLAUDE.md → "Docker Inter-Container
  Communication".
- **Stage uses `root`, prod uses `famfun_prod`:** documented above. The
  asymmetry shows up in `DB_USERNAME` / `DB_PASSWORD` mapping in
  `start_dstrader.sh:23-37` and in the compose overlays.
- **No replication today.** `server_id=1` is set for compatibility with
  `log_bin`. Adding a replica means bumping `server_id` on the replica and
  giving the primary a `REPLICATION SLAVE` user.

## 7. Drift watchlist (things likely to rot)

- `mariadb:lts` tag floats. If a major LTS rollover breaks behaviour, pin to a
  specific minor here and in `docker-compose.yml:27`.
- The legacy GPG path in `dstrader_encr` will be retired in favour of SOPS+age;
  when that lands, §4a's "Encrypts with `dstrader_encr`" step changes shape.
  Update this doc and `enable_binlog_prod.sh` together.
- `expire_logs_days = 7` assumes a daily dump. If the dump cadence ever drops
  to weekly, raise the value here AND in `mariadb-binlog.cnf:11`.
- `local/local.env.sh.example` notes the DB-password SOPS migration target as
  `secrets/<env>/db.sops`; cross-check this filename here once that ticket
  ships.
- Follow-up: capture binlog position alongside each dump so PITR has an exact
  start anchor (see §5d known-gap callout). Candidate change: add
  `--master-data=2` to the `mariadb-dump` lines in
  `dstrader/runtime/backup_database.sh`, `dstrader/opt/backup.sh`, and
  `local/deploy_ff.sh`.
