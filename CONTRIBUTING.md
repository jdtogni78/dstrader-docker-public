# Contributing

Thanks for working on `dstrader-docker`. The big-picture conventions —
what this repo contains, how the stack is brought up, networking
between containers, the secrets policy, the go-public posture — live in
[AGENTS.md](AGENTS.md), the canonical guide for both AI agents and
human contributors. Read that first.

This file is the short, process-focused companion: how to land a change.

## Workflow

1. Pick (or file) a ticket on the **Trading & Fund** GitHub Project board
   ([#1](https://github.com/users/jdtogni78/projects/1)) — the source of
   truth for `dstrader-docker` work (see also
   [`docs/`](docs/) and `CLAUDE.md` "Project tracking").
2. Branch from `main`. Worktrees are encouraged so the canonical
   checkout stays on `main` for parallel work.
3. Make the change. Exercise it where it lives:
   - **Compose / Dockerfile** — `docker compose up` (dev) or
     `docker compose -f docker-compose.yml -f docker-compose.stage.yml up`
     (stage, paper trading).
   - **Runtime scripts** — `./start_dstrader.sh restart stage` on the
     trading host. Never use raw `docker compose` in prod (see AGENTS.md
     "Bring-up").
   - **Auto-login Python** — image-match flow runs inside the container;
     iterate against stage before touching prod.
4. Open a PR against `main`. The PR template
   ([`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md))
   prompts for a summary, test plan, memory-bank-sync check, and
   risk/rollback notes.
5. Pre-commit hooks ([`gitleaks`](.githooks/)) and the
   [Security Scan](.github/workflows/security-scan.yml) CI gate must be
   green before merge. The pre-push hook covers outgoing history.

## When to update the memory bank

The **memory bank** is [`AGENTS.md`](AGENTS.md) + everything under
[`docs/`](docs/) (architecture, deployment, security, subsystem guides
like [`docs/subsystems/tws-container.md`](docs/subsystems/tws-container.md),
plus the planned ADR index). It is the shared picture of the system
that AI agents and humans both read before starting work. **A code or
process change that invalidates that picture must update the relevant
doc in the same PR** — otherwise the next contributor (human or AI)
plans against a lie. Concretely, update the memory bank when you:

- change architecture, conventions, or directory layout that AGENTS.md
  describes (compose services, networking, repo map);
- add, remove, or rename a script, env var, compose service, port, or
  cron entry listed in AGENTS.md / CLAUDE.md / `docs/DEPLOYMENT.md`;
- alter the secrets policy, scan gates, or runtime decryption flow
  described in AGENTS.md "Secrets policy" or `docs/security/`;
- change the auto-login image set, runtime-dialog handling, or any
  behavior covered by [`docs/subsystems/tws-container.md`](docs/subsystems/tws-container.md);
- make a non-obvious decision worth recording — file an ADR under the
  planned `docs/decisions/` (see [#25](https://github.com/jdtogni78/dstrader-docker/issues/25))
  and index it in the planned `docs/DECISIONS.md`;
- ship a subsystem that does not yet have a memory-bank index page
  (file a follow-up ticket if it is larger than this PR).

Pure refactors, dependency bumps, and one-off fixes usually need **no**
doc change — just say so in the PR's memory-bank-sync line. If you are
unsure, default to updating: a short note now is cheaper than future
contributors re-learning from the code.

## Commit + PR conventions

- **Commit messages:** `area(scope): subject (#issue)` —
  e.g. `docs(mb-26): add PR template + CONTRIBUTING (#26)`. Areas in
  use: `docs`, `chore`, `fix`, `feat`. Match `git log -10 --oneline`
  for current style.
- One logical change per PR. Link the tracking issue.
- Use the PR template — at minimum: summary, test plan, memory-bank-sync
  line, risk + rollback.
- Don't add comments that just describe what well-named code already
  says. See [CLAUDE.md](CLAUDE.md).
- Don't commit unencrypted secrets. The pre-commit hook is a backstop,
  not a primary control (see AGENTS.md "Secrets policy" and
  [`docs/security/HISTORY-AUDIT-SUMMARY.md`](docs/security/HISTORY-AUDIT-SUMMARY.md);
  the detailed evidence ledger lives in `jdtogni78/dstrader-secrets`).

## Reporting vulnerabilities

Do not file public issues for security bugs. Until a dedicated
`SECURITY.md` lands, reach the maintainer via the contact listed on the
GitHub profile.
