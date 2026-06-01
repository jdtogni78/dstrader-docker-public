# History Audit — Summary

This repository (`jdtogni78/dstrader-docker`) is the **clean private daily-driver**
built from a 2026-05-25 git-history scrub of the original repo (now archived
as `jdtogni78/dstrader-docker-archive`). The scrub removed credentials,
personal identifiers, and prod-host references that had accumulated in the
historical commits, and rebuilt the repo on a tight history with the
plaintext residue gone.

The **detailed evidence ledger** — what was found, what was scrubbed, the
re-audit verification, the clean-repo swap plan, and the prod cutover
runbook — lives in the **private companion repo
`jdtogni78/dstrader-secrets`** under `secrets/dstrader-docker/docs/`.
Sensitive operational detail (internal hostnames, IP addresses, account
identifiers, owner contact info) is intentionally kept there, not here,
per the project-wide convention documented in `CLAUDE.md`
§ "Credential Management" and the 3-tier go-public model that mirrors
the FamilyFund / `familyfund-secrets` split.

For the public mirror (`jdtogni78/dstrader-docker-public`, periodic sync via
Option 6b single-commit fresh-init), this summary file is the only
history-audit artifact present.
