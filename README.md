# dstrader-docker

Docker-compose orchestration for the **DSTrader** algorithmic trading engine and
the **FamilyFund** portfolio web app: builds the TWS+Java+Python container,
wires it to MariaDB and FamilyFund, and ships the deploy/cron/wake scripts that
run the stack on the trading host.

| What | Where |
|---|---|
| **Repo map + bring-up + secrets policy + docs index** | [AGENTS.md](AGENTS.md) |
| **Topical docs** (architecture, ops, security, …) | [`docs/`](docs/) |
| **Operational runbooks + day-to-day Claude/agent guidance** | [CLAUDE.md](CLAUDE.md) |

## Quick start

```bash
# Dev (paper trading, MailHog, all services)
docker compose up

# Stage (paper, port 4002)
docker compose -f docker-compose.yml -f docker-compose.stage.yml up

# Prod (live, port 7497) — on the trading host, use start_dstrader.sh, NOT raw compose
ssh dstrader 'cd "$DSTRADER_ROOT/dstrader-docker/dstrader/runtime" && ./start_dstrader.sh restart prod'
```

See [AGENTS.md §Bring-up](AGENTS.md#bring-up) and [CLAUDE.md](CLAUDE.md) for
details (cleanup, port conflicts, debugging flags).

## Repo family

- This repo is the **private sanitized daily-driver** in a 3-tier model
  (archive / private-sanitized / public-sanitized). The public mirror
  `dstrader-docker-public` is created on a separate, lagging cadence — it is
  **not** a live mirror. See [`docs/security/`](docs/security/) and issue
  [#16](https://github.com/jdtogni78/dstrader-docker/issues/16) for the
  go-public master tracker.
- Sibling repos: [`dstrader`](https://github.com/jdtogni78/dstrader) (Java
  trading engine — the `.jar` lives here),
  [`FamilyFund`](https://github.com/jdtogni78/FamilyFund) (Laravel/PHP
  portfolio app), `dstrader-secrets` (private companion holding host-specific
  runbooks and SOPS+age recipients).

## License

No license set yet — treat as all-rights-reserved until a license file is
added. Tracking ticket: see master `#16`.
