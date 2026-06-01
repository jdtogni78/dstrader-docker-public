# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**dstrader-docker** is a containerized algorithmic trading platform integrating:
- **DSTrader** - Java-based trading engine (DSTrader.jar, shipped via the `dstrader-secrets` companion at `$DSTRADER_SECRETS_DIR/jars/`) that executes algorithmic strategies
- **TWS** - Interactive Brokers' Trader Workstation, automated via headless GUI
- **FamilyFund** - Laravel/PHP web app for portfolio and fund management
- **MariaDB** - Database for fund and trading data
- **Auto-Login** - Python GUI automation using pyautogui + image recognition

## Build & Run Commands

```bash
# Development (paper trading)
docker compose up

# Staging (paper trading, port 4002)
docker compose -f docker-compose.yml -f docker-compose.stage.yml up

# Production (live trading, port 7497)
docker compose -f docker-compose.yml -f docker-compose.prod.yml up

# Run FamilyFund + DB only
./local/run_familyfund.sh [stage|prod]

# Deploy to the trading server (set FFSERVER + REMOTE_USER in local/local.env.sh)
./local/deploy_ff.sh          # FamilyFund
./local/deploy_dstrader.sh    # DSTrader
```

## Running Production Server Manually

**IMPORTANT**: Always use `start_dstrader.sh` for production runs, NOT `docker compose`. This is the same method used by cron and handles port conflicts, cleanup, and proper container lifecycle.

### Production Run (Recommended Method)
```bash
# SSH to production server (uses the `dstrader` SSH alias defined in ~/.ssh/config)
ssh dstrader

# Navigate to project directory ($DSTRADER_ROOT defaults to $HOME/dev on the server)
cd "$DSTRADER_ROOT/dstrader-docker/dstrader/runtime"

# Start/restart production DSTrader (handles cleanup automatically)
./start_dstrader.sh restart prod

# Optional: Override trading hours validation
DSTRADER_DONT_VALIDATE_TRADING_HOURS=true ./start_dstrader.sh restart prod

# Optional: Keep TWS/VNC running after DSTrader completes (for debugging)
DSTRADER_KEEP_RUNNING=true ./start_dstrader.sh restart prod

# Combined example (ignore hours + keep running)
DSTRADER_DONT_VALIDATE_TRADING_HOURS=true \
DSTRADER_KEEP_RUNNING=true \
./start_dstrader.sh restart prod

# Stop production DSTrader
./start_dstrader.sh stop prod
```

### What start_dstrader.sh Does
1. **Automatic cleanup**: Runs `kill_port_conflicts.sh` to free ports (3306, 3307, 5900, 5901)
2. **Container lifecycle**: Stops existing containers gracefully before restart
3. **Environment setup**: Sources correct config (stage vs prod)
4. **Logging**: All output to `/var/log/dstrader/daily_run.log`
5. **Error handling**: Handles rootlesskit daemon conflicts automatically

### Why NOT to Use docker compose Directly
- ❌ Port conflicts (3307 held by rootlesskit daemon)
- ❌ Orphaned containers not cleaned up
- ❌ Wrong environment variables
- ❌ Missing pre-flight checks

### Accessing VNC During Run
```bash
# VNC available on port 5901 after TWS login completes
# Resolve the host via the `dstrader` SSH alias or your local DNS / hosts entry.
open vnc://dstrader:5901

# Default VNC password is in ~/.vnc/passwd on server
```

### Monitoring Logs
```bash
# Real-time logs
ssh dstrader "docker --context rootless logs -f dstrader"

# Filter for specific events
ssh dstrader "docker --context rootless logs dstrader" | grep -E "(OrderStatus|Placing IB order|runtime_dlgs)"

# Check Daily Run progress
ssh dstrader "docker --context rootless logs dstrader" | grep "Daily Run"
```

## Architecture

### Docker Services
| Service | Purpose | Ports |
|---------|---------|-------|
| dstrader | Main trading container (Java + TWS + X11) | 5900/5901 (VNC) |
| mariadb | Database | 3306/3307 |
| familyfund | Portfolio web app | 3000/3001 |
| mailhog | Email testing (dev only) | 1025, 8025 |

### Directory Structure
- `dstrader/prod/` - Production config (live trading, TWS port 7497)
- `dstrader/stage/` - Staging config (paper trading, TWS port 4002)
- `dstrader/runtime/` - Daily orchestration scripts (start_tws.sh, dstrader.sh, etc.)
- `dstrader/auto_login/` - Python GUI automation for TWS login
- `dstrader/opt/` - Utility libraries (logging, encryption, process management)
- `dstrader/scheduler/` - Report generation and fund management
- `local/` - Deployment scripts and credential updates
- `jump_server/` - Remote trigger scripts

### Daily Execution Flow
```
run.sh → install.sh → daily_run.sh (30-min timeout)
  → start_vnc.sh → start_tws.sh (auto-login) → dstrader.sh
  → asset_report.sh → stop_tws.sh → backup_database.sh
```

### Environment Configuration
- `RUNTIME`: stage or prod
- `TRADING_MODE`: paper or live
- `TWS_PORT`: 4002 (stage) or 7497 (prod)
- Config templates: `dstrader/{prod,stage}/config_template.sh`

## Auto-Login System (Python)

Located in `dstrader/auto_login/`:
- Uses pyautogui + image matching against reference images in `images/`
- `login.py` - Automated TWS login
- `logout.py` - Automated TWS logout
- `runtime_dlgs.py` - Handles runtime dialogs (crypto, session, bidask)
- `dstrader.py` - Core utilities and config management

## Credential Management

Two backends, gated on `SECRETS_BACKEND` (default `sops`):

**SOPS+age (preferred, public-safe)** — encrypted twins live in this repo at
`secrets/<RUNTIME>/<name>.sops`. The age PRIVATE key is mounted from the host
at `${HOME}/.config/sops/age`, never committed. Update via
`local/update_login_credentials.sh`. SOPS recipe in `.sops.yaml`.

**Legacy GPG `.encr` (deploy-track transition only)** — ciphertext now lives in
the PRIVATE companion repo `jdtogni78/dstrader-secrets` at
`secrets/dstrader-docker/encr/<RUNTIME>/<name>.encr`, NOT in this (public-bound)
repo. The runtime decryptor (`dstrader/opt/encr_files_lib.sh`) resolves them
via `$DSTRADER_SECRETS_DIR` (default `/root/dstrader-secrets`); the base
`docker-compose.yml` bind-mounts the sibling clone at
`./dstrader-secrets/secrets/dstrader-docker:/root/dstrader-secrets:ro`. Compose-up
fails loudly if the companion checkout is missing — clone
`jdtogni78/dstrader-secrets` next to `dstrader-docker/` under `$DSTRADER_ROOT`
(default `~/dev`). `*.encr` is `.gitignore`d here so the ciphertext cannot
re-enter the public-bound repo. Update via `local/update_login.sh` /
`local/update_email.sh` once a sibling clone is in place.

Files of interest:
- `dstrader/opt/encr_files_lib.sh` — both backends (sops + legacy gpg)
- `dstrader/opt/encr_files.sh` — entrypoint (`decrypt`/`encrypt`/`clear`)
- `local/update_login.sh`, `local/update_email.sh` — legacy GPG credential rotators
- `local/update_login_credentials.sh` — SOPS credential rotator

## Key Files
- `Dockerfile` - Multi-stage build: Ubuntu Noble + X11 + Java 21 + TWS + Python
- `dstrader/run.sh` - Docker entrypoint
- `dstrader/runtime/daily_run.sh` - Main orchestration script
- `$DSTRADER_SECRETS_DIR/jars/DSTrader.jar` - Trading engine executable (ships via the `dstrader-secrets` companion, not committed in this repo)
- `dstrader/*/portfolios/*.json` - Portfolio definitions

## Project Memories

**Critical operational patterns learned from production debugging:**

- **Always use start_dstrader.sh, NOT docker compose** - The start_dstrader.sh script handles port conflicts (3307 rootlesskit), container cleanup, and proper environment setup. This is the same method cron uses.

- **IMPORTANT: Docker Inter-Container Communication** - DSTrader and FamilyFund containers communicate using Docker service names, NOT localhost:
  - ✅ **CORRECT**: `familyfund.properties` URLs use `http://familyfund:8000/api/...`
  - ❌ **WRONG**: Using `http://localhost:3000/api/...` will FAIL inside containers
  - **Why**: Inside the dstrader container, `localhost` refers to the dstrader container itself, not familyfund
  - **Verified**: `ping familyfund` works, `curl localhost:3000` fails from dstrader container
  - **Files**: `dstrader/prod/familyfund.properties`, `dstrader/stage/familyfund.properties`
  - **Never change the familyfund:8000 URLs** - they are correct for Docker networking

- **Use wake_dstrader.sh when the trading server seems to be down** - The production trading host goes to sleep nightly. Use `./local/wake_dstrader.sh` (configure target IP/MAC via `local/local.env.sh`) to send a Wake-on-LAN packet and monitor boot progress until SSH is ready.

- **DSTrader debugging environment variables**:
  - `DSTRADER_KEEP_RUNNING=1` - Keeps TWS/VNC running after completion (for debugging or manual intervention)
  - `DSTRADER_DONT_VALIDATE_TRADING_HOURS=1` - Allows running outside market hours
  - `DSTRADER_DONT_EXECUTE_ORDERS=1` - Dry run mode, no actual orders placed
  - `DSTRADER_DONT_RUN_STRATEGY=1` - Skip strategy execution

- **Production logs location**: `$DSTRADER_ROOT/dstrader-docker/dstrader/prod/logs/` on the trading server. After run completes, logs move to `/var/log/dstrader/prod/`.

- **Always use deploy_dstrader.sh for deployments** - Use `./local/deploy_dstrader.sh` to deploy DSTrader changes to production server. This script handles rsync, jar copying, and proper file permissions.

- **FamilyFund README** - See `../FamilyFund/README.md` for server maintenance docs including: database backup/restore, Docker setup, GPG encryption, server disk space management, Wake-on-LAN, VNC setup, and deployment procedures.

- **IMPORTANT: Server sleeps daily around 1pm PT** - The production trading host is configured to sleep after the trading day ends (~1pm PT). Always assume it's asleep and wake it first before any SSH operations:
  ```bash
  ./local/wake_dstrader.sh   # Sends WoL packet and waits for SSH
  ```
  If SSH times out, the server is likely asleep - don't keep retrying, just wake it.

## Production Investigation Checklist

When investigating production run issues, follow this checklist:

### 1. Wake the Server First
```bash
./local/wake_dstrader.sh
```

### 2. Check Container Status
```bash
ssh dstrader "docker --context rootless ps -a"
```

### 3. Check Recent Logs
```bash
# Container logs (if running)
ssh dstrader "docker --context rootless logs dstrader 2>&1 | tail -100"

# Daily run log
ssh dstrader "tail -200 /var/log/dstrader/daily_run.log"

# Production logs directory
ssh dstrader 'ls -lt "$DSTRADER_ROOT/dstrader-docker/dstrader/prod/logs/" | head -20'
```

### 4. Key Log Patterns to Search
```bash
# High-level progress
grep -E "(Daily Run|Daily run)" logs

# Login status
grep -E "(AUTO-LOGIN|login.*isUp|Main screen found)" logs

# Order activity
grep -E "(Placing IB order|OrderStatus|Filled|Submitted)" logs

# Errors
grep -E "(ERROR|Error|error|Exception)" logs

# Account processing
grep -E "(Running strategy|API_U|Account download finished)" logs
```

### 5. Common Issues
- **"ui is gone"** from runtime_dlgs - TWS closed unexpectedly, check for dialog issues
- **"updateCurrentAccountAt retry"** - DSTrader waiting for fresh IB data, normal during off-hours
- **Order "will not be placed until 09:30"** - Normal warning for stock orders placed pre-market
- **SSH timeout** - Server is asleep, use wake_dstrader.sh
- **Port conflicts** - Use start_dstrader.sh which handles cleanup automatically
- **Stuck at "Cleanup screenshots"** - The `find` command cleaning `/root/dstrader/auto_login/tmp/` can hang if too many files accumulated. Check with `ps aux | grep find` inside container. Kill the find process to continue, then clean tmp directory manually:
  ```bash
  docker --context rootless exec dstrader kill $(pgrep -f "find.*tmp.*mtime")
  docker --context rootless exec dstrader rm -rf /root/dstrader/auto_login/tmp/*
  ```

### 6. Check Cron Schedule
```bash
ssh dstrader "crontab -l"
```

### 7. Manual Trigger (if needed)
```bash
ssh dstrader 'cd "$DSTRADER_ROOT/dstrader-docker/dstrader/runtime" && \
  DSTRADER_DONT_VALIDATE_TRADING_HOURS=true ./start_dstrader.sh restart prod'
```

## Project tracking

This local folder `dstrader-docker` is the clone of the GitHub repo
**`jdtogni78/dstrader-docker`** (the clean repo built from the 2026-05-25
history scrub; see `docs/security/HISTORY-AUDIT-SUMMARY.md` and the
detailed evidence ledger + swap plan in the private companion repo
`jdtogni78/dstrader-secrets` under `secrets/dstrader-docker/docs/`).
The old origin `jdtogni78/dstrader-docker-archive` still carries the unscrubbed history and
is being retired — the prod trading host swap is tracked on `dstrader-docker-archive#15`.

Existing tickets continue to live on **`jdtogni78/dstrader-docker-archive`** for continuity
(numbering preserved); open new ones there too until the archive step lands.
Work is tracked on the **Trading & Fund** GitHub Project board (user-level
project **#1**, shared with `dstrader`, `dstrader_python`, `DSTraderAnalysis`,
`FamilyFund`).

Operational runbooks that name internal hostnames/IPs / developer paths live
in the PRIVATE companion repo **`jdtogni78/dstrader-secrets`** (mirrors the
FamilyFund `familyfund-secrets` split). Do not move them back here.

- Board: <https://github.com/users/jdtogni78/projects/1>
- Add an issue to the board:
  ```bash
  gh issue create --repo jdtogni78/dstrader-docker-archive --title "..." --body "..."
  gh project item-add 1 --owner jdtogni78 --url <ISSUE_URL>
  ```
- Quick note without an issue: `gh project item-create 1 --owner jdtogni78 --title "..."`
- Open the board: `gh project view 1 --owner jdtogni78 --web`

Full setup notes: `~/dev/GITHUB_PROJECTS.md`. Managing boards via CLI needs the
`project` token scope (`gh auth refresh -s project --hostname github.com`).
