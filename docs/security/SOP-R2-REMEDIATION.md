# SOP r2 — JAR + screenshot remediation

## Why

The first sync from this repo to the public mirror
(`jdtogni78/dstrader-docker-public`) shipped roughly 22 MB of compiled
trading-engine JARs and roughly 3.7 MB of pyautogui reference screenshots
(some of which contained real account-number text in the rendered TWS
windows). Both classes of asset had been treated as "deliberate vendored
assets" by earlier sweeps but are not public-safe: Java bytecode is
trivially decompilable, and the screenshots are PII. The public mirror was
re-privatized immediately, and this round of work (SOP r2) relocates both
classes to the private `dstrader-secrets` companion before the next sync.

This file is the **public-safe summary**. The detailed receive-side commit
SHAs, the byte-level inventory, and the operator-side cutover sequencing
live in the `dstrader-secrets` companion under
`secrets/dstrader-docker/docs/`, alongside the SOP r1 + history-audit
artifacts.

## HEAD-level remediation (this PR)

Done in this branch:

1. Compiled JARs (`dstrader/DSTrader.jar`, `dstrader/prod/DSTrader-withIB.jar`)
   removed from the tree. Runtime now resolves them at
   `$DSTRADER_SECRETS_DIR/jars/`, mirroring the existing pattern used by the
   SOPS / legacy-GPG credential pipeline (the same `dstrader-secrets`
   bind-mount declared in `docker-compose.yml` carries them).
2. pyautogui reference images (`dstrader/auto_login/images/`, 52 PNGs)
   removed from the tree. Runtime now resolves them via the new
   `DSTRADER_IMAGES_DIR` env var (default `/root/dstrader-secrets/images`
   in container).
3. `dstrader/tws_profile/tws.xml` deleted; the corresponding bind-mount in
   `docker-compose.yml` was removed. TWS recreates the profile on first
   launch — operators may need a one-time interactive run to re-set window
   prefs (see operator notes in the receive-side commit in the companion).
4. `.gitignore` updated so `*.jar`, `dstrader/auto_login/images/`, and the
   recreated `dstrader/tws_profile/tws.xml` cannot re-enter this repo.
5. `dstrader/tws_profile/jts.ini` reviewed: generic IB-public connection
   config (default SSL endpoint, generic timezone, no account IDs / internal
   IPs / owner-tied identifiers). Left in place.

## What is NOT addressed by this PR

This PR scrubs **HEAD only**. The relocated blobs still exist in this
(private) repo's git history; anyone with read access to this private
repo can check out a prior commit and recover them.

## Why this is NOT a blocker for the next public sync

Under the 3-tier go-public model ([three-tier-public-strategy] /
`docs/security/HISTORY-AUDIT-SUMMARY.md`), this repo is the
**private daily-driver** and stays permanently private; the public
mirror is `jdtogni78/dstrader-docker-public`. The public mirror is
synced via **Option 6b** (single-commit fresh `git init` of the
daily-driver's HEAD tree — see [the SOP](../../../familyfund-secrets/docs/RE-SANITIZATION-SOP.md)
§Step 6b). The public mirror therefore has no shared git object DB
with this repo and inherits none of its history — only the cleaned
HEAD tree this PR produces. The relocated blobs cannot reach the
public mirror via that mechanism.

Same exposure surface as before this round: the blobs sit in a
permanently-private repo, accessible only to the owner (and any
collaborators added later — there are none today).

## Optional defense-in-depth — daily-driver history scrub (NOT executed)

A daily-driver history rewrite would push the residual exposure to
zero (even if this repo's privacy were ever lost), but it carries
real cost — every commit SHA changes; every existing clone (owner
laptop, prod host, any sibling worktrees) needs re-anchoring — and
under [[rewrite-to-new-repo-pattern]] it must be done via push-to-NEW-repo
plus owner rename-swap (force-push to the existing main is anti-pattern
because GitHub leaves the bad blobs reachable via `refs/pull/*` hidden
refs). Owner has accepted the residual private-history risk for this
round (2026-05-31); the rewrite is therefore deliberately **not** run
as part of SOP r3 / re-sync. Reference sketch if the choice is
revisited later:

1. Confirm the receive-side commit in `dstrader-secrets` is pushed.
2. Mirror-clone this repo to scratch; run `git filter-repo --invert-paths` with the path list:
   - `dstrader/DSTrader.jar`
   - `dstrader/prod/DSTrader-withIB.jar`
   - `dstrader/auto_login/images/`
   - `dstrader/tws_profile/tws.xml`
3. Push the rewritten mirror to a NEW private repo (e.g.
   `jdtogni78/dstrader-docker-v2`) per [[rewrite-to-new-repo-pattern]].
4. Owner rename-swaps (`dstrader-docker-v2` → `dstrader-docker`, old →
   archive name).
5. Re-anchor every existing clone (`origin` retarget + `git fetch
   --prune`).

The detailed `git filter-repo` command list, expected post-rewrite
size delta, and re-anchor runbook would live in the `dstrader-secrets`
companion if/when executed — same reason as the original HISTORY-AUDIT
split: those artifacts name internal hosts / paths / owner identifiers.

## Tracking

Master tracker: `dstrader-docker-archive#16` (SOP audits roll-up).
