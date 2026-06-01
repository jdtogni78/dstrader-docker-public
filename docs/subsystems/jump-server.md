# Subsystem: jump-server

Unattended wake-up relay for the production trading host. The trading host
sleeps every afternoon (~13:30 PT via `rtcwake`, see
`dstrader/opt/wake_up.sh:7` armed by `server/cron_root:15`); the jump server's
job is to fire a Wake-on-LAN packet whenever someone tries to SSH the trading
account on the jump host while the target is asleep, so an operator's
`ssh dstrader` "just works" without a separate wake step.

> **Not a classic SSH bastion.** Despite the directory name, this host does NOT
> proxy SSH to the trading host, hold a per-operator key registry, or enforce
> per-user ACLs. It only watches its own sshd for an inbound session against
> the trading-account name and, if it sees one, broadcasts WoL to the trading
> host's NIC. The privileged path (operator → trading host) still goes directly
> via the `dstrader` SSH alias. The broader trust model lives in
> [`../SECURITY.md`](../SECURITY.md) §4 (Jump-server access model).

## 1. Where it fits

This is the **second** of three independent wake paths into the trading host:

| Path | Trigger | Code |
|---|---|---|
| Operator (laptop) | Manual: `./local/wake_dstrader.sh` | `local/wake_dstrader.sh`, `local/wakeonlan.py` |
| **Jump server (unattended)** | Inbound `sshd: <user>` session observed on the jump host | `jump_server/wake_dstrader.sh`, `jump_server/cron_root` |
| Trading host self-wake (RTC) | `rtcwake -m mem -t <epoch>` armed at day-stop | `dstrader/opt/wake_up.sh`, `server/cron_root:15` |

All three target the trading host's NIC MAC. None of them touch its keypairs
or login state — WoL is a layer-2 broadcast, decoupled from authentication.

```mermaid
sequenceDiagram
  autonumber
  participant Op as Operator laptop
  participant Jump as Jump host (always-on)
  participant Cron as Jump cron (1/min)
  participant Trade as Trading host (asleep)

  Op->>Jump: ssh dstrader@jump-host (held while target asleep)
  Cron->>Jump: tick — run jump_server/wake_dstrader.sh
  Jump->>Jump: ps aux | grep "sshd: dstrader"
  alt match → WoL burst (4×, 15s apart)
    Jump->>Trade: WoL magic packet to $DSTRADER_MAC
    Trade-->>Op: NIC wakes, sshd up — operator's SSH completes
  else no match
    Jump->>Jump: noop
  end
```

## 2. What's in this repo

The jump-server payload is tiny and ships as two files in
[`jump_server/`](../../jump_server/):

| File | Purpose |
|---|---|
| [`jump_server/wake_dstrader.sh`](../../jump_server/wake_dstrader.sh) | Detect `sshd: <user>`; send WoL via `/usr/bin/wakeonlan`. 4× burst at 15s intervals (`jump_server/wake_dstrader.sh:31`). |
| [`jump_server/cron_root`](../../jump_server/cron_root) | Root crontab template — runs the script every minute, logs to `/var/log/wake_dstrader.log`. |

The host itself (OS image, user provisioning, install of `wakeonlan` and
`cron`) is **not** packaged by this repo. It's a low-effort always-on Linux
box on the same LAN as the trading host — anything that can broadcast UDP/9
and run cron qualifies.

### Required packages on the jump host
- `wakeonlan` (Debian/Ubuntu: `apt-get install wakeonlan`) — path is hard-coded
  at `/usr/bin/wakeonlan` in `jump_server/wake_dstrader.sh:27`.
- `cron` (any standard distro daemon).
- `procps` (for `ps aux` — present by default on every mainstream distro).

### Required env on the jump host
Read by `jump_server/wake_dstrader.sh` from `$HOME/wake_dstrader.env` (sourced
at `jump_server/wake_dstrader.sh:17-20`) or inline in the crontab:

| Var | Required? | Purpose |
|---|---|---|
| `DSTRADER_MAC` | **yes** | Trading host NIC MAC, e.g. `AA:BB:CC:DD:EE:FF`. Script aborts (`:?…`) if unset (`wake_dstrader.sh:22`). |
| `DSTRADER_PROCESS_NAME` | no (default `dstrader`) | Username to match against `sshd: <user>` (`wake_dstrader.sh:23`). Override if your jump host uses a different login name. |

`$HOME/wake_dstrader.env` is the canonical home for the MAC — it stays off
the tracked tree on the same principle as `local/local.env.sh` on the dev
side (see `local/local.env.sh.example`).

## 3. How the trigger works

The script's loop is short enough to inline:

```bash
wake_dstrader() {
    if ps aux | grep -q "[s]shd: $process_name"; then
        /usr/bin/wakeonlan "$DSTRADER_MAC"
    fi
}

for i in {1..4}; do
    wake_dstrader
    sleep 15
done
```

Key behavior:

- **Detection** is purely process-table inspection: an SSH connection to user
  `$DSTRADER_PROCESS_NAME` on the jump host shows up as `sshd: <user>` in
  `ps aux`. No port listener, no syslog hook. The `[s]shd` bracket trick
  keeps the grep from matching itself.
- **Burst pattern**: cron fires once per minute, but the script runs 4
  iterations × 15s = 60s of coverage. So as long as the inbound SSH session is
  held open, every minute a fresh burst goes out until the trading host's NIC
  responds.
- **Idempotency**: WoL is a fire-and-forget UDP broadcast; sending multiple
  packets to an already-awake host is harmless.
- **Privilege**: the script runs as whichever user owns the crontab. The
  shipped template (`jump_server/cron_root`) assumes `root` so `$HOME`
  expands to `/root` and writes to `/var/log/wake_dstrader.log`. Run as a
  non-root user only if (a) that user can read `wake_dstrader.env`, (b) the
  log path is writable, and (c) `wakeonlan` doesn't need raw-socket
  privileges on your kernel — most Linux distros allow it from any user via
  `SO_BROADCAST`.

## 4. Audit log

| Stream | Path | Source |
|---|---|---|
| Per-tick stdout/stderr | `/var/log/wake_dstrader.log` on the jump host | `jump_server/cron_root:17` (`>> /var/log/wake_dstrader.log 2>&1`) |
| WoL packet line | same log | `wakeonlan` prints `Sending magic packet to ...` per send |
| Cron firing record | `/var/log/syslog` or `journalctl -u cron` | host syslog |

There is intentionally **no rotation policy in this repo** — the log lives
on the jump host and should be rotated by an operator-installed `logrotate.d`
fragment alongside the OS's defaults. The log is low-volume (a few lines per
minute *only when an SSH session is held*; otherwise silent on the noop
branch).

The repo-side equivalent (operator wake path) writes to
`/var/log/dstrader/wake_dstrader.log` on the trading host and is rotated by
the daily logrotate template — see `docs/OPERATIONS.md:243-244` /
`server/logrotate.template`.

## 5. Common ops

### 5a. First-boot install

On a freshly-provisioned jump host:

```bash
# 1. Install deps.
sudo apt-get install -y wakeonlan cron procps

# 2. Drop the script in the crontab owner's home (root by default).
sudo install -m 0755 jump_server/wake_dstrader.sh /root/wake_dstrader.sh

# 3. Populate the env file with the trading host's MAC.
sudo install -m 0600 /dev/stdin /root/wake_dstrader.env <<'EOF'
DSTRADER_MAC=AA:BB:CC:DD:EE:FF
# DSTRADER_PROCESS_NAME=dstrader   # override only if your jump-user differs
EOF

# 4. Install the crontab.
sudo crontab jump_server/cron_root
sudo crontab -l            # verify

# 5. Verify by SSHing in from another box; tail the log.
ssh dstrader@jump-host     # hold this open
sudo tail -f /var/log/wake_dstrader.log
```

### 5b. Add an operator who can trigger wake-ups

The wake mechanism doesn't care *which* operator SSHs in — only that
**someone** does as user `$DSTRADER_PROCESS_NAME`. So onboarding a new
operator means giving them SSH access to that account on the jump host:

```bash
# On the jump host, as the trading-account user (default: dstrader)
mkdir -p ~/.ssh && chmod 700 ~/.ssh
echo "<their ssh-ed25519 public key here>" >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

No repo-side change is needed. The list of operators is whatever
`authorized_keys` says at any given moment.

### 5c. Revoke an operator

```bash
# On the jump host
sed -i '/<unique-comment-or-fingerprint>/d' ~/.ssh/authorized_keys
```

There is no audit trail of who was added/removed in this repo. If you need
one, mirror the FamilyFund/dstrader pattern and keep the canonical list in
the private companion `dstrader-secrets` (see `AGENTS.md` "Related repos").

### 5d. Rotate the target MAC (NIC replacement on the trading host)

```bash
# On the trading host
ip link show | awk '/link\/ether/ {print $2; exit}'   # capture the new MAC

# On the jump host
sudo $EDITOR /root/wake_dstrader.env                   # update DSTRADER_MAC
```

No restart needed — the next cron tick re-sources the env file.

### 5e. Pause the wake loop (e.g. during host maintenance)

```bash
sudo crontab -e        # comment out the wake_dstrader.sh line
```

While paused, the operator path (`local/wake_dstrader.sh`) and the RTC
self-wake path still work.

### 5f. Verify operation end-to-end

```bash
# 1. Confirm the trading host is asleep (ping fails).
ping -c 1 -W 1 $FFSERVER

# 2. Open a held SSH session against the jump host's trading account.
ssh dstrader@jump-host

# 3. From a second terminal on the jump host, tail the log and watch.
sudo tail -f /var/log/wake_dstrader.log
# expect: "Sending magic packet to AA:BB:CC:DD:EE:FF ..." within 60s

# 4. From the workstation, confirm the trading host comes up.
ping -c 1 -W 1 $FFSERVER && ssh dstrader 'uptime'
```

## 6. Known limitations

- **Same LAN required.** WoL is a layer-2 broadcast; the jump host must share
  the trading host's broadcast domain. There is no router-WoL or UDP-proxy
  configuration in this repo.
- **No reachability check on the target.** The script fires WoL whenever it
  sees a matching sshd entry, even if the trading host is already awake.
  Harmless (idempotent) but inflates the log.
- **No exponential backoff.** A misbehaving operator holding a stuck SSH
  session forever will cause the jump host to broadcast 4× WoL every minute
  indefinitely. Practical impact is minimal (one UDP packet per 15s), but
  worth knowing.
- **MAC rotation is manual.** Replacing the trading host's NIC (or moving
  to a new chassis) requires editing `wake_dstrader.env` on the jump host;
  there is no auto-discovery.

## 7. References

- Operator-side wake: `local/wake_dstrader.sh`, `local/wakeonlan.py`.
- Trading-host self-wake: `dstrader/opt/wake_up.sh`, `server/cron_root:15`.
- Trust model: [`../SECURITY.md`](../SECURITY.md) §4 (Jump-server access model).
- Ops context: [`../OPERATIONS.md`](../OPERATIONS.md) §0 (Pre-flight: wake the
  server).
- Architecture context: [`../ARCHITECTURE.md`](../ARCHITECTURE.md) §C4 L1
  (`JumpHost` external actor).
