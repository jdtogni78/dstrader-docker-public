<!--
Concise PR template. See CONTRIBUTING.md and AGENTS.md for the
memory-bank conventions referenced below.
-->

## Summary

<!-- 1-3 bullets: what changed and why. -->

## Test plan

<!--
What you actually ran. For compose / Dockerfile changes, note which env
(dev / stage / prod) was exercised. For runtime-script changes, note
whether `start_dstrader.sh restart stage` was used and which
`DSTRADER_*` flags were set (see AGENTS.md "Bring-up"). For prod-host
changes, attach the relevant `daily_run.log` excerpt.
-->

- [ ] Secret-scan gate stays green (`gitleaks` pre-commit + the
      [Security Scan](.github/workflows/security-scan.yml) workflow)
- [ ] Compose change exercised in dev or stage (if applicable):
- [ ] Runtime/cron change verified on the trading host (if applicable):

## Memory-bank doc sync

The repo treats [`AGENTS.md`](../AGENTS.md) + [`docs/`](../docs/) as the
**memory bank** — the single shared picture of the system that AI agents and
humans both read before starting work. When a code or process change
invalidates that picture, update the docs in the **same PR**.

- [ ] Did you update memory-bank docs? (or: no docs change needed —
      explain in one line below)

<!--
If yes, list the files touched. If no, briefly say why (e.g. "pure
refactor, no architectural change", "secret rotation only", "behavior
already covered by existing docs"). See CONTRIBUTING.md "When to update
the memory bank" for the criteria.
-->

## Risk + rollback

<!--
What could this break, who/what is affected, and how to back it out.
For changes that touch the prod trading path (Dockerfile, compose,
runtime scripts, cron entries, SOPS-encrypted properties), note whether
the change was validated against paper (stage, TWS 4002) before being
proposed for live (prod, TWS 7497).
-->

## Related

<!-- Issue refs (Closes #N / Refs #N), linked PRs, board card. -->
