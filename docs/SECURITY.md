# SECURITY

Security overview for `dstrader-docker`: how the trading-engine container holds
its secrets, how operators reach the production host, and what must never be
committed. A short history-audit summary lives at
`docs/security/HISTORY-AUDIT-SUMMARY.md`; the detailed runbooks
(history scrub evidence ledger, swap plan, prod cutover) live in the
**private companion repo `jdtogni78/dstrader-secrets`** under
`secrets/dstrader-docker/docs/`. This doc is the index + ground rules.

The shape follows lightweight STRIDE / OWASP Top-10 thinking — for each
asset, where it lives, what the threat is, and the mitigation in *this* repo.

## 1. Trust model in one picture

```mermaid
flowchart LR
  dev["Dev laptop<br/>age key at ~/.config/sops/age/keys.txt"]
  repo["git repo (public-bound)<br/>.sops.yaml (public age recipients)<br/>secrets/&lt;runtime&gt;/*.sops"]
  jump["Jump server (LAN)<br/>cron: wake_dstrader.sh (WoL only)"]
  prod["Trading host (LAN)<br/>age key at ~/.config/sops/age/keys.txt<br/>(provisioned per the prod-cutover runbook in the dstrader-secrets companion)<br/>SSH alias: dstrader"]
  ib["Interactive Brokers<br/>TWS / IB Gateway"]

  dev -- "edit + sops -e (offline)" --> repo
  dev -- "ssh dstrader (operator)" --> prod
  jump -- "WoL magic packet" --> prod
  repo -- "git pull (deploy)" --> prod
  prod -- "sops -d at runtime" --> prod
  prod -- "TWS auto_login" --> ib
```

Key invariant: **age private keys never leave their host**. The repo only
carries SOPS-encrypted ciphertext plus the public-recipient list in
`.sops.yaml`. A leaked clone of the repo by itself decrypts nothing.

## 2. Secrets convention — SOPS + age (preferred)

This is the project standard (mirrors FamilyFund). It replaces the legacy
GPG `.encr` pipeline whose
private key was committed to the repo — the root cause of the historical
exposure summarized in `docs/security/HISTORY-AUDIT-SUMMARY.md` (detailed
ledger in the `dstrader-secrets` companion).

- **Tooling:** `sops` + `age`. Both are baked into the container image at
  the `base` stage (`Dockerfile`, in the `apt-get install age` + `curl …
  sops` step).
- **What's in the repo:**
  - `.sops.yaml` — `creation_rules` listing the **public** age recipients
    that secrets are wrapped to. Adding a host = add its pubkey here, then
    `sops updatekeys secrets/**/*.sops` and commit.
  - `secrets/<runtime>/<name>.sops` — SOPS-encrypted Java `.properties`
    files in *binary* input/output mode (so the original byte layout is
    preserved).
  - `secrets/README.md` — quick-reference for editors.
- **What's NOT in the repo:** any age private key, any plaintext
  `.properties`, any `.env` file. The container bind-mounts the host's
  private key read-only at `/root/.config/sops/age/keys.txt` (see
  `docker-compose.yml`, `dstrader` service `volumes:`) and reads
  `SOPS_AGE_KEY_FILE` to find it.
- **Backend selector:** `SECRETS_BACKEND` (default `sops`). The runtime
  decrypt path lives in `dstrader/opt/encr_files.sh` and the per-file
  helpers `sops_decr` / `sops_encr` in `dstrader/opt/encr_files_lib.sh`.
  Set `SECRETS_BACKEND=gpg` only to fall back to the legacy scheme
  (retained until the prod cutover retires GPG — see the prod-cutover
  runbook in the `dstrader-secrets` companion under
  `secrets/dstrader-docker/docs/`).

### Editor workflow

```bash
# Lower env (stage). The helper writes plaintext from the template, then
# sops-encrypts it locally — no server round-trip, no key in the repo.
RUNTIME=stage ./local/update_login_credentials.sh
git add secrets/stage/auto_login.properties.sops && git commit
```

The script (`local/update_login_credentials.sh`) ends by calling
`encr_files.sh encrypt` with `SECRETS_BACKEND=sops`; it always produces a
committable blob and never leaves plaintext on disk after the run.

## 3. `secrets/` directory layout

| Path | What it is | Who consumes it |
|---|---|---|
| `secrets/<runtime>/auto_login.properties.sops` | TWS / IB login (user + password) for that runtime | `dstrader/auto_login/` Python (via `encr_files.sh decrypt`) |
| `secrets/<runtime>/mail.properties.sops` | SMTP settings for daily-run mail | daily-run scripts under `dstrader/runtime/` (via `encr_files.sh decrypt`) |

`<runtime>` is `stage` (paper, TWS port 4002) or `prod` (live, TWS
port 7497). The committed `.gitignore` allow-lists are tight: under
`secrets/`, only `*.sops` and `secrets/README.md` (an editor
cheat-sheet, not a secret) pass — everything else (including any
plaintext that landed there during a botched edit) is ignored.

The subtrees `secrets/stage/` and `secrets/prod/` are created on first
write — the helper `local/update_login_credentials.sh` does it via
`mkdir -p` inside `sops_encr_file` (`dstrader/opt/encr_files_lib.sh`).
Until then, only `secrets/README.md` is present and `sops_decr_file`
logs a "no secret at …" line and skips. `secrets/prod/` typically gets
populated as part of the prod cutover (see the prod-cutover runbook in
the `dstrader-secrets` companion).

The plaintext that the engine actually reads is materialised at runtime
into `dstrader/<runtime>/auto_login.properties` etc. — those paths are
git-ignored and shredded by `dstrader_clear` after the run.

## 4. Jump-server access model

The trading host (`dstrader-host` / SSH alias `dstrader`) lives on the home LAN
and is asleep most of the day to keep the desk quiet. Two paths exist to
bring it up and reach it:

- **Operator path (dev laptop → prod):** the operator wakes the host with
  `./local/wake_dstrader.sh` (sends a WoL magic packet to
  `$FFSERVER_MAC` on `$FFSERVER_BROADCAST`, then polls `ping` + `ssh -o
  BatchMode=yes`), then connects via the `dstrader` SSH alias defined in
  `~/.ssh/config`. Credentials for SSH are **user SSH keys only** — no
  passwords, no shared accounts. The alias is per-operator (not
  committed).
- **Unattended path (jump-server → prod):** a small Linux jump host on
  the LAN runs `jump_server/wake_dstrader.sh` from cron every minute
  (`jump_server/cron_root`). The script sends a WoL packet **only** when
  an inbound SSH session targeting `dstrader` is observed. The jump host
  has no special privilege on the trading host; it just bounces the
  wake-up signal so the host comes back fast when someone tries to SSH
  in.

### Key handling

- **age keys:** dev laptop and trading host each generate their own at
  `~/.config/sops/age/keys.txt` (mode `0600`); the **public** key gets
  added to `.sops.yaml`; private key never leaves the machine. Rotation =
  generate new key, append public key to `.sops.yaml`, run `sops
  updatekeys`, drop the old recipient when no longer needed. See the
  prod-cutover runbook in the `dstrader-secrets` companion for the
  prod-side provisioning.
- **SSH keys (operator → trading host):** operator SSH keypairs are
  *not* managed by this repo — they are per-user and live in the
  operator's `~/.ssh/`. The trading host's `~/.ssh/authorized_keys`
  carries one entry per active operator; rotation = generate a new
  keypair locally, append the public side to `authorized_keys`, then
  remove the old entry. Adding a new operator = same, against the
  `dstrader` SSH alias. There is no shared deploy key in the repo and
  no CI bot key on the trading host. Operational specifics
  (`authorized_keys` path, who currently has access) live in the
  private companion `jdtogni78/dstrader-secrets`.
- **SSH keys (jump host → trading host):** the jump-server only sends
  WoL packets to the trading host's MAC; it does not SSH in, so no
  jump-host key is installed on the trading host.
- **Deploy sudo:** the deploy host installs a narrow `NOPASSWD` sudoers
  rule via `local/setup_deploy_sudoers.sh` so `deploy_dstrader.sh` /
  `deploy_ff.sh` can `chown` without an interactive prompt — exact path
  + arg match (`/home/<user>/dev/dstrader-docker/` and
  `/home/<user>/dev/FamilyFund/app1/family-fund-app/`), nothing broader.
- **Operator env (`local/local.env.sh`):** carries the prod server's IP,
  MAC, login user, and the MariaDB passwords consumed by
  `start_dstrader.sh`. **Git-ignored.** Operators copy
  `local/local.env.sh.example` and fill it in locally. Migration target:
  pull the DB passwords from `secrets/<runtime>/db.sops` once the prod
  SOPS cutover lands (`dstrader-docker-archive#11`).

### Wake-on-LAN env vars

The wake scripts read everything from env so no IPs or MACs land in
tracked files:

- `wake_dstrader.sh` requires `FFSERVER`, `FFSERVER_MAC`,
  `FFSERVER_BROADCAST` (in `local/local.env.sh`).
- `wake_dstrader.sh` (jump-server) requires `DSTRADER_MAC` (in
  `$HOME/wake_dstrader.env` on the jump host, or in the crontab).

## 5. Production-paper discrepancy (link)

TWS Paper does not always match Production behavior. Most relevantly for
this doc: a Paper-only signoff is **not** sufficient validation before a
live deploy — the trading host has different account permissions and
exchange routing. The full incident write-up, mitigation, and rollout
checklist live at `docs/PRODUCTION_PAPER_DISCREPANCY.md`.

Operational consequence for security: any change that touches order
placement (credentials, exchange routing, contract types) must be watched
live on its first production run before walking away.

## 6. What must NEVER be committed

The `.gitignore` already enforces most of this, and `.githooks/pre-commit`
+ `.githooks/pre-push` run `gitleaks` against staged content and
outgoing commits. The CI workflow `.github/workflows/security-scan.yml`
re-runs the working-tree scan on every PR + push + a daily cron. Install
hooks with `bin/install-git-hooks.sh`. The allow-list lives in
`.gitleaks.toml`. Bypass exists (`SKIP_GITLEAKS=1`) but is logged and
discouraged.

Concretely, never commit:

- **Plaintext `.env` files** — `.env`, `.env.*` ignored except
  `.env.example`.
- **Private keys of any kind** — `*_private.pgp`, `*.pem`, `*.key`,
  `*.p12`, `*.pfx`, `*.jks`, `*.keystore`, `id_rsa`, `id_ed25519`. The
  historical `dstrader_private.pgp` / `database_private.pgp` that
  triggered the audit are explicitly blocked.
- **age private keys** — covered implicitly by the `*.key` rule; the
  active host key at `~/.config/sops/age/keys.txt` lives outside the repo
  by convention.
- **Plaintext credential files** — `auto_login.properties` and
  `auto_login.properties.*` are ignored; the legacy `.encr` twin is
  re-allowed by `!auto_login.properties.*.encr` (during the
  transition). SOPS blobs do NOT share that allow rule — they live
  under `secrets/` and are re-allowed by a *separate* rule
  (`!secrets/**/*.sops`). Editing either rule without the other will
  break one path.
- **Operator env (`local/local.env.sh`)** — carries server IP/MAC and DB
  passwords.
- **Raw DB datadirs, dumps, binlogs** — `datadir*/`, `*.ibd`, `*.frm`,
  `*.sql.gz`, `mysql-bin.*`. The pre-SOPS history carried a full raw
  MariaDB datadir; do not let one back in (see
  `docs/security/HISTORY-AUDIT-SUMMARY.md`; detailed ledger §2 finding #2
  in the `dstrader-secrets` companion).
- **VNC passwords** — `**/vnc/passwd`.
- **Logs** — `**/*.log`, `**/*.log.[0-9]*` (may contain credentials in
  error paths).
- **Personal documents** — the audit found a stray medical PDF under
  the (now relocated) auto_login images dir. The TWS-screenshot reference
  assets themselves moved to the `dstrader-secrets` companion under
  `secrets/dstrader-docker/images/` (SOP r2 — some screenshots contained
  real account-number text); `dstrader/auto_login/images/` is now
  gitignored in this (public-bound) repo.

If a secret slips in: rotate the secret first, then scrub history per
the audit + swap-plan runbooks in the `dstrader-secrets` companion under
`secrets/dstrader-docker/docs/` (summary at
`docs/security/HISTORY-AUDIT-SUMMARY.md`).

## 7. Sibling docs

- `docs/security/HISTORY-AUDIT-SUMMARY.md` — sanitized summary of the
  2026-05-25 history scrub.
- `docs/GPG_FIX.md` — legacy GPG-trust troubleshooting; kept until the
  GPG backend is retired.
- `docs/PRODUCTION_PAPER_DISCREPANCY.md` — paper-vs-prod behavior gap;
  drives the "watch the first live run" rule above.

The detailed history-audit ledger, the re-audit verification, the
origin-swap plan, the `git filter-repo` path list, and the
prod-cutover runbook live in the **private companion repo
`jdtogni78/dstrader-secrets`** under `secrets/dstrader-docker/docs/`.

## 8. Threat-model checklist (STRIDE applied to this repo)

| STRIDE | Asset | This repo's mitigation |
|---|---|---|
| **S**poof | Trading host login | SSH keys only (no passwords); operator-specific. |
| **S**poof | Repo identity at deploy | `deploy_dstrader.sh` rsync over SSH alias; no shared deploy key in repo. |
| **T**amper | Encrypted secrets blob | SOPS MAC over the file; `sops -d` fails closed if mutated. |
| **R**epudiation | Production runs | Cron entry redirects `start_dstrader.sh` stdout/stderr to `/var/log/dstrader/daily_run.log`; per-run logs under `dstrader/<runtime>/logs/` get moved to `/var/log/dstrader/<runtime>/` post-run. |
| **I**nfo-disclosure | Credentials at rest | SOPS+age (no private key in repo). pre-commit + pre-push + CI gitleaks. |
| **I**nfo-disclosure | Credentials in history | Scrub recipe in the `dstrader-secrets` companion (summary at `HISTORY-AUDIT-SUMMARY.md`); pre-push gitleaks blocks new exposure in commits about to leave the machine. |
| **D**oS | Trading host availability | WoL wake from dev + jump host; trading-hours gating in the daily-run pipeline (engine-side, not in `start_dstrader.sh`). |
| **E**oP | Deploy account | NOPASSWD sudo limited to exact chown args (`local/setup_deploy_sudoers.sh`); no general sudo. |

## 9. Open / followup

- Prod host still on the legacy GPG backend; SOPS prod cutover tracked
  in `dstrader-docker-archive#18`. Until then, both backends coexist —
  see `dstrader/opt/encr_files.sh`.
- MariaDB passwords still live in `local/local.env.sh`; migration to
  `secrets/<runtime>/db.sops` is queued as
  `dstrader-docker-archive#11` (matches the pin in
  `local/local.env.sh.example`).
- `local/setup_deploy_sudoers.sh` writes to a hard-coded `/home/...`
  layout; verify before installing on a non-standard host.

### When the prod SOPS cutover (`dstrader-docker-archive#18`) closes, sweep these together so the transition language doesn't rot:

- §2 (default `SECRETS_BACKEND`) and §6 (legacy `.encr` allowance) and §9 (this list) here.
- The `\.encr$` allow-list in `.gitleaks.toml`.
- The `SECRETS_BACKEND=gpg` fallback in `dstrader/opt/encr_files.sh`.
- The legacy-key prose in `secrets/README.md`.
