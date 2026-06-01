# AGENTS.md — dstrader-docker

> Index for AI agents (Claude/Codex/etc.) and humans. Topical docs live in
> [`docs/`](docs/); operational gotchas + Claude-specific workflow live in
> [CLAUDE.md](CLAUDE.md). This file is the **map**.

## What this repo is

Docker-compose **orchestration layer** for the trading stack. It does NOT
contain the trading engine source (that's [`dstrader`](https://github.com/jdtogni78/dstrader);
the built `DSTrader.jar` ships via the `dstrader-secrets` PRIVATE companion
at `$DSTRADER_SECRETS_DIR/jars/`, not committed here) or the FamilyFund app
(that's a sibling repo, symlinked in via [`./FamilyFund`](FamilyFund)).

What lives here:
- [`Dockerfile`](Dockerfile) — Ubuntu Noble + X11 + Java 21 + TWS + Python
  (auto-login via pyautogui).
- [`docker-compose.yml`](docker-compose.yml) + per-env overlays
  ([`.stage.yml`](docker-compose.stage.yml), [`.prod.yml`](docker-compose.prod.yml)).
- [`dstrader/`](dstrader/) — runtime scripts, auto-login Python, per-env
  config (`prod/`, `stage/`), `runtime/` orchestration scripts. The compiled
  JAR and pyautogui reference images live in the `dstrader-secrets` companion
  (`$DSTRADER_SECRETS_DIR/jars/`, `$DSTRADER_IMAGES_DIR`).
- [`local/`](local/) — laptop-side deploy + wake-on-LAN + credential-update
  helpers ([`deploy_dstrader.sh`](local/deploy_dstrader.sh),
  [`wake_dstrader.sh`](local/wake_dstrader.sh),
  [`update_login_credentials.sh`](local/update_login_credentials.sh), …).
- [`server/`](server/) — host-side cron + install + logrotate templates for the
  trading host.
- [`jump_server/`](jump_server/) — wake script + cron entry for a remote trigger
  jump box.
- [`secrets/`](secrets/) — SOPS-encrypted properties (see [Secrets policy](#secrets-policy)).

## Repo map

```
.
├── README.md, AGENTS.md, CLAUDE.md   # entry points (this file is the index)
├── CONTRIBUTING.md                   # how to land a change + memory-bank-sync rule
├── Dockerfile, docker-compose*.yml   # the stack
├── .sops.yaml, .gitleaks.toml        # secrets policy + scan config
├── .github/workflows/                # CI: security-scan.yml (gitleaks)
├── .github/PULL_REQUEST_TEMPLATE.md  # PR template (summary, test plan, doc-sync, risk)
├── .githooks/                        # pre-commit + pre-push gitleaks
├── docs/                             # topical docs — see index below
├── dstrader/                         # vendored jar + runtime scripts + per-env config
├── local/                            # laptop-side helpers
├── server/                           # trading-host install + cron
├── jump_server/                      # remote-trigger jump box
├── secrets/                          # *.sops only (plaintext gitignored)
└── FamilyFund → ../FamilyFund        # sibling-repo symlink (not committed content)
```

## Docs index

Topical docs in [`docs/`](docs/). Items marked *(planned)* have a tracking
ticket and will be filled in as part of the memory-bank initiative
(umbrella tickets [#17–#26](https://github.com/jdtogni78/dstrader-docker/issues?q=is%3Aissue+memory-bank)).

| Doc | Purpose | Status |
|---|---|---|
| [docs/security/](docs/security/) | History audits, pre-public secrets audit, prod-cutover runbook, SWAP plan | ✅ |
| [docs/troubleshooting/gpg-encryption-fix.md](docs/troubleshooting/gpg-encryption-fix.md) | Legacy GPG-trust fix for the backup pipeline (until SOPS prod cutover lands) | ✅ |
| [docs/troubleshooting/tws-paper-vs-prod-smart-routing.md](docs/troubleshooting/tws-paper-vs-prod-smart-routing.md) | SMART-vs-PAXOS crypto-order discrepancy between paper & live | ✅ |
| `docs/ARCHITECTURE.md` | Containers, network, volumes (C4 container view) | *(planned — [#18](https://github.com/jdtogni78/dstrader-docker/issues/18))* |
| [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) | dev/stage/prod compose differences + deploy_dstrader flow + rollback | ✅ |
| `docs/OPERATIONS.md` | Cron schedule, daily-run flow, wake-on-LAN, monitoring | *(planned — [#20](https://github.com/jdtogni78/dstrader-docker/issues/20))* |
| `docs/DATABASE.md` | MariaDB volumes, binlog, backup/restore | *(planned — [#21](https://github.com/jdtogni78/dstrader-docker/issues/21))* |
| `docs/SECURITY.md` | SOPS+age, jump-server flow, secrets layout, scan gates | *(planned — [#22](https://github.com/jdtogni78/dstrader-docker/issues/22))* |
| [docs/subsystems/tws-container.md](docs/subsystems/tws-container.md) | TWS auto-login, runtime dialogs, image-matching | ✅ |
| `docs/subsystems/jump-server.md` | Remote-trigger flow + cron contract | *(planned — [#24](https://github.com/jdtogni78/dstrader-docker/issues/24))* |
| [docs/DECISIONS.md](docs/DECISIONS.md) | ADR index (compose-over-k8s, single-host, SOPS over GPG, jump-server WoL) | ✅ |

When a *(planned)* doc lands, replace the row's "planned" cell with ✅ in the
same PR — the PR template's memory-bank-sync checkbox
([`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md))
and [`CONTRIBUTING.md`](CONTRIBUTING.md) "When to update the memory bank"
together enforce this.

## Bring-up

```bash
# dev (paper, MailHog, all services)
docker compose up

# stage (paper, TWS port 4002)
docker compose -f docker-compose.yml -f docker-compose.stage.yml up

# prod (live, TWS port 7497) — ALWAYS via start_dstrader.sh on the trading host
ssh dstrader 'cd "$DSTRADER_ROOT/dstrader-docker/dstrader/runtime" && \
              ./start_dstrader.sh restart prod'
```

Why `start_dstrader.sh` and not raw `docker compose` in prod:
- Handles rootlesskit port conflicts (3306/3307/5900/5901).
- Stops orphaned containers cleanly before restart.
- Sources the right per-env config (stage vs prod).
- Centralizes logging at `/var/log/dstrader/daily_run.log`.

Useful env vars when running manually (see CLAUDE.md for the full list):
- `DSTRADER_DONT_VALIDATE_TRADING_HOURS=true` — bypass market-hours check.
- `DSTRADER_KEEP_RUNNING=true` — leave TWS/VNC up after the daily run.
- `DSTRADER_DONT_EXECUTE_ORDERS=true` — dry-run mode.

## Networking inside compose

Inter-container traffic uses **Docker service names**, not `localhost`:

| From → To | URL |
|---|---|
| `dstrader` → `familyfund` | `http://familyfund:8000/api/...` |
| `dstrader` → `mariadb` | `mariadb:3306` |
| `familyfund` → `mariadb` | `DB_HOST=mariadb` |

`localhost` inside the `dstrader` container is `dstrader` itself, not the host
and not other services. Do NOT change the `familyfund:8000` URL in
`dstrader/{prod,stage}/familyfund.properties`.

## Secrets policy

- **Backend:** SOPS + age. Public recipients in [`.sops.yaml`](.sops.yaml);
  private keys live at `~/.config/sops/age/keys.txt` on each host and are
  bind-mounted read-only into the container. **Private keys are never
  committed.** See [`secrets/README.md`](secrets/README.md).
- **Encrypted blobs:** `secrets/<runtime>/{auto_login,mail}.properties.sops`.
- **Plaintext properties:** rendered at runtime to `dstrader/<runtime>/*.properties`
  by `dstrader/opt/encr_files.sh decrypt`. Gitignored.
- **Legacy:** GPG `.encr` pipeline still runs in prod until the SOPS cutover
  ([#7–#9](https://github.com/jdtogni78/dstrader-docker/issues/16)) — toggle
  with `SECRETS_BACKEND=gpg` if a rollback is ever needed. The committed-private-
  key root cause is summarized in
  [`docs/security/HISTORY-AUDIT-SUMMARY.md`](docs/security/HISTORY-AUDIT-SUMMARY.md);
  the detailed evidence ledger lives in `jdtogni78/dstrader-secrets`
  under `secrets/dstrader-docker/docs/`.
- **Pre-commit + CI gates:** [`.githooks/pre-commit`](.githooks/) runs
  `gitleaks`; [`.github/workflows/security-scan.yml`](.github/workflows/security-scan.yml)
  re-runs it on every push.

## Go-public posture

This repo is **private**, tier 2 of a 3-tier model — see master tracker
[#16](https://github.com/jdtogni78/dstrader-docker/issues/16) and the strategy
table in `docs/security/`. The public sync target `dstrader-docker-public`
**does not exist yet**; first sync is gated on tickets `#27`, `#3`, `#4`,
`#1`, `#2`, the re-sanitization SOP run, then `#14` + `#15`.

## Conventions

- **Commit messages:** `area(scope): subject (#issue)` —
  e.g. `docs(security): pre-public secrets-surface audit (#1)`. Areas in use:
  `docs`, `chore`, `fix`. Match `git log -10 --oneline` for current style.
- **No `activeContext.md` / `progress.md`:** they drift the moment they're
  checked in. Live state belongs on the GitHub Project board ([Trading & Fund #1](https://github.com/users/jdtogni78/projects/1)),
  not in the repo.
- **Path:line refs:** when a doc points at code, use `path/to/file.sh:42` so
  IDEs and agents can jump straight there.

## Related repos

- [`dstrader`](https://github.com/jdtogni78/dstrader) — Java trading engine
  source. The compiled `.jar` ships via the `dstrader-secrets` companion at
  `secrets/dstrader-docker/jars/DSTrader.jar` (resolved at runtime from
  `$DSTRADER_SECRETS_DIR/jars/`).
- [`FamilyFund`](https://github.com/jdtogni78/FamilyFund) — Laravel portfolio
  app. Symlinked here as `./FamilyFund` for compose `build:` context.
- `dstrader-secrets` (private companion) — host-specific runbooks, SOPS+age
  recipient registry, anything that names internal hosts/IPs/paths.
- `dstrader-docker-archive` — frozen pre-scrub history (read-only since
  2026-05-29). Do not push here.
