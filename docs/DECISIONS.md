# Engineering Decisions (ADR index)

The canonical, living log of significant engineering decisions for
`dstrader-docker` — a lightweight ADR index. One file per decision under
[`decisions/`](decisions/). Each entry follows
**Context → Decision → Consequences**, with a date, a status, and a source
you can verify (commit, PR/issue, or doc).

> Scope is the **orchestration layer** in this repo (compose, Dockerfile,
> runtime scripts, jump-server WoL, secrets pipeline). Trading-strategy
> decisions live in the [`dstrader`](https://github.com/jdtogni78/dstrader)
> repo; FamilyFund app decisions live in
> [`FamilyFund/docs/DECISIONS.md`](https://github.com/jdtogni78/FamilyFund/blob/main/docs/DECISIONS.md).
> The `ED-NNNN` namespace is scoped per repo and does not collide.

## How to use this file

- Add a new `ED-NNNN-<slug>.md` under [`decisions/`](decisions/) when a
  decision is non-obvious, hard to reverse, or future-you would otherwise
  re-litigate. Don't duplicate what the code / [`AGENTS.md`](../AGENTS.md)
  already makes obvious.
- Then add the new row to the **Index** table below (and re-sort by ID).
- Never supersede in place — add a new entry and flip the old one's
  **Status** to `Superseded by ED-NNNN`. History stays readable.
- Keep secret VALUES out of these files (decisions only).

## Status legend

| Status | Meaning |
|--------|---------|
| **Proposed** | Captured here so we don't re-derive it from a plan doc; not yet implemented. |
| **Accepted** | In effect in the repo / runtime. Default for shipped work. |
| **Superseded** | Replaced by a later ED; the entry stays in the index for history. Link `Superseded by ED-NNNN` in the row and in the file's header. |
| **Deprecated** | Still factually in the tree but on the way out. New code must not extend it; flip to `Superseded` when a replacement ADR lands. |

## Index

| ID | Date | Status | Decision |
|----|------|--------|----------|
| [ED-0001](decisions/ED-0001-compose-over-k8s.md) | 2026-05-29 | Accepted | Docker Compose, not Kubernetes, for the trading stack |
| [ED-0002](decisions/ED-0002-single-host-prod.md) | 2026-05-29 | Accepted | Single trading host runs every service (no split deploy) |
| [ED-0003](decisions/ED-0003-sops-age-over-gpg-encr.md) | 2026-05-29 | Accepted | SOPS + age replaces the legacy GPG `.encr` pipeline; GPG kept for rollback only |
| [ED-0004](decisions/ED-0004-jump-server-wake-on-lan.md) | 2026-05-29 | Accepted | Always-on LAN jump server wakes the sleep-most-of-the-day trading host via WoL |
