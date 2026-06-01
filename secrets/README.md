# secrets/ — SOPS + age encrypted secrets

This directory holds the trading engine's credentials **encrypted with SOPS+age**.
It replaces the old GPG `.encr` scheme that committed a private key into the repo.

## What's committed here
- Only `*.sops` files (SOPS-encrypted blobs). Everything else under `secrets/` is
  git-ignored (see root `.gitignore`).
- Layout: `secrets/<runtime>/<name>.sops`, e.g.
  - `secrets/stage/auto_login.properties.sops` — TWS/IB paper login
  - `secrets/prod/auto_login.properties.sops`  — TWS/IB live login (set during the prod cutover; see the prod ticket)
  - `secrets/<runtime>/mail.properties.sops`   — SMTP settings

The plaintext (`auto_login.properties`, `mail.properties`) is produced at runtime
under `dstrader/<runtime>/` and is git-ignored — it never gets committed.

## Keys
- Private age keys are **never** committed. Each host has its own at
  `~/.config/sops/age/keys.txt`; the container bind-mounts it read-only and reads
  `SOPS_AGE_KEY_FILE`.
- Public keys (recipients) live in `../.sops.yaml`. Adding a host = add its public
  key there, then `sops updatekeys secrets/**/*.sops`.

## Set / update credentials (lower env)
The local helper does it for you (writes plaintext from the template, then
sops-encrypts it locally — no server round-trip, no key in the repo):

```bash
RUNTIME=stage ./local/update_login_credentials.sh   # prompts for TWS user/password
git add secrets/stage/auto_login.properties.sops && git commit
```

Manual equivalent (binary mode, since these are Java `.properties` files):

```bash
sops -e --input-type binary --output-type binary \
  dstrader/stage/auto_login.properties > secrets/stage/auto_login.properties.sops
```

## How it's consumed
`dstrader/opt/encr_files.sh decrypt` (called by the runtime scripts) sees
`SECRETS_BACKEND=sops` (default) and runs `sops -d` to materialize the `.properties`
files the engine/Python read. Set `SECRETS_BACKEND=gpg` to fall back to the legacy
path (retained only until the prod cutover retires GPG entirely).
