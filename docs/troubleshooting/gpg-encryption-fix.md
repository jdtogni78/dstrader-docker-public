# GPG Encryption Fix Guide

## Problem

From `daily_run_20260102.log`:
```
gpg: DD3DC2DBF0D4027F: There is no assurance this key belongs to the named user
gpg: encryption failed: Unusable public key
gzip: /root/dstrader/prod/backups/db-backup-prod-2026-01-02.sql.encr: No such file or directory
dstrader exited with code 1
```

The GPG key exists but isn't trusted, causing backup encryption to fail.

---

## Diagnosis Scripts

### 1. Check if key exists
```bash
docker exec -it dstrader gpg --list-keys DD3DC2DBF0D4027F
```

Expected output:
```
pub   rsa3072 2022-06-04 [SC]
      <fingerprint>
uid           [ unknown ] DSTrader Server <docker@dev.local>
sub   rsa3072 2022-06-04 [E]
```

Note: `[ unknown ]` indicates the key is not trusted.

### 2. Check current trust level
```bash
docker exec -it dstrader gpg --export-ownertrust | grep DD3DC2DBF0D4027F
```

If empty, the key has no trust assigned.

### 3. Test encryption manually
```bash
docker exec -it dstrader bash -c 'echo "test" | gpg --encrypt -r DD3DC2DBF0D4027F'
```

This will fail with the same error if trust is not set.

---

## Fix Options

### Option 1: Set trust level interactively (if TTY available)
```bash
docker exec -it dstrader gpg --edit-key DD3DC2DBF0D4027F trust
```

Then enter:
- `5` (ultimate trust)
- `y` (confirm)
- `quit`

### Option 2: Set trust level non-interactively (recommended for Docker)
```bash
docker exec -it dstrader bash -c 'echo "DD3DC2DBF0D4027F:6:" | gpg --import-ownertrust'
```

Trust levels:
- `2` = unknown
- `3` = marginal
- `4` = full
- `5` = ultimate
- `6` = ultimate (same as 5, used in ownertrust format)

### Option 3: Use --trust-model always (quick fix, less secure)

Modify the encryption command in backup script to:
```bash
gpg --trust-model always --encrypt -r DD3DC2DBF0D4027F file.sql
```

This bypasses trust checks entirely.

---

## Permanent Fix for Docker

Add to Dockerfile or entrypoint script after key import:

```bash
# Import the key
gpg --import /path/to/public.key
gpg --import /path/to/private.key

# Set trust level (add this line)
echo "DD3DC2DBF0D4027F:6:" | gpg --import-ownertrust
```

---

## Verification

After applying fix, verify:

```bash
# Check trust is now set
docker exec -it dstrader gpg --list-keys DD3DC2DBF0D4027F
```

Expected output should show `[ultimate]` instead of `[unknown]`:
```
uid           [ultimate] DSTrader Server <docker@dev.local>
```

Test encryption:
```bash
docker exec -it dstrader bash -c 'echo "test" | gpg --encrypt -r DD3DC2DBF0D4027F | gpg --decrypt'
```

Should output `test` without errors.

---

## Quick One-Liner Fix

Run this on the server:
```bash
docker exec -it dstrader bash -c 'echo "DD3DC2DBF0D4027F:6:" | gpg --import-ownertrust && gpg --list-keys DD3DC2DBF0D4027F'
```
