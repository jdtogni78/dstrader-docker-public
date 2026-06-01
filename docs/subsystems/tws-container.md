# Subsystem — TWS container

What this doc covers: the **Interactive Brokers Trader Workstation (TWS)**
desktop client embedded inside the `dstrader` container, the Python +
pyautogui "auto-login" automation that drives its GUI, and the runtime-dialog
clicker that babysits the session for the duration of the trading day. This is
the GUI half of the trading stack; the Java engine (`DSTrader.jar`, shipped
via the `dstrader-secrets` companion at `$DSTRADER_SECRETS_DIR/jars/`) talks
to TWS over a localhost TCP socket — see
[`docs/ARCHITECTURE.md`](../ARCHITECTURE.md) for the wider container view.

> **In scope:** how TWS is installed, launched, logged in, and supervised; the
> volumes / ports / env vars that govern it; the most common failure modes.
> **Out of scope:** trading logic, strategy config, order quirks — those live
> with DSTrader (`docs/troubleshooting/tws-paper-vs-prod-smart-routing.md`
> documents one known prod-vs-paper crypto-routing quirk).

---

## 1. Why TWS runs inside the container

Interactive Brokers does not offer a headless API endpoint at our tier — both
**TWS** and the lighter **IB Gateway** are GUI Java applications, and an
operator session has to be logged into one of them for the API socket to
accept connections. We chose **TWS** (the full client, not the gateway)
because the order-confirmation dialogs that only TWS surfaces (crypto
"Cryptocurrency order confirmation", "Bid/Ask spread larger than usual",
etc. — see §5) are the only place to suppress those interactive prompts
through the UI, and we want to drive that suppression in code rather than
maintain per-account TWS preferences.

The container therefore bundles a virtual X server (`xorg dummy`), TWS, a VNC
server (`x11vnc`), and a Python automation layer (`pyautogui` + reference
PNGs) that performs the login, ticks through confirmation dialogs, and exits
cleanly when the trading day ends. The Java strategy engine
(`DSTrader.jar`, run by `dstrader/runtime/dstrader.sh` — JAR resolved from
`$DSTRADER_SECRETS_DIR/jars/`) then connects to TWS over its API port
(4002 paper / 7497 live).

```mermaid
flowchart LR
  cron((cron 12:33)) -- "restart prod" --> sd[start_dstrader.sh]
  sd --> dr[daily_run.sh]
  dr --> sv[start_vnc.sh]
  dr --> st[start_tws.sh]
  st -- "fork" --> tws["/usr/local/bin/tws<br/>(IB installer)"]
  st -- "fork" --> li["login.py<br/>(pyautogui)"]
  st -- "fork" --> rd["runtime_dlgs.py<br/>(pyautogui)"]
  li -. "click login + 2FA resend" .-> tws
  rd -. "tick dialogs every 10s" .-> tws
  dr --> dst["dstrader.sh<br/>java -jar $DSTRADER_SECRETS_DIR/jars/DSTrader.jar"]
  dst -- "TCP 4002/7497" --> tws
  dr --> stop[stop_tws.sh]
  stop -- "File→Exit" --> tws
```

---

## 2. Image source + version

TWS is installed at build time by the **`ibc`** stage of the multi-stage
[`Dockerfile`](../../Dockerfile):

| Concern | Value |
|---|---|
| Base | `ubuntu:noble` → `base` stage (X11, JRE 21, `age`, `sops`) |
| TWS installer URL | `https://download2.interactivebrokers.com/installers/tws/${version}/tws-${version}-linux-${arch}.sh` (`Dockerfile:36`) |
| TWS version | `ARG version=latest` (`Dockerfile:34`) — **floating** |
| Arch | `ARG arch=x64` (`Dockerfile:35`) |
| Install method | Silent: `tws-…-linux-${arch}.sh -q` (`Dockerfile:42`) |
| Resulting launcher | `/usr/local/bin/tws` (consumed by `start_tws.sh:19`) |
| Python deps | `pyautogui`, `pillow`, `ConfigParser` (`Dockerfile:31`); plus `python3-tk`, `gnome-screenshot`, `dbus-x11` (`Dockerfile:29`) |
| X server | `xserver-xorg-video-dummy` (`Dockerfile:10`) + dummy modeline in [`dstrader/etc/xorg.conf`](../../dstrader/etc/xorg.conf) (1024×768, 16-bit) |
| VNC | `x11vnc` (`Dockerfile:50`), launched on `:5900` by [`dstrader/init.d/vnc`](../../dstrader/init.d/vnc) |

**Version pinning caveat (architectural risk).** `version=latest` means every
image rebuild re-downloads whatever IB happens to be shipping that day, and
the reference PNGs (shipped via the `dstrader-secrets` companion at
`$DSTRADER_IMAGES_DIR`, default `/root/dstrader-secrets/images/`; some
contain real account-number text — see §5) are matched pixel-equivalent
against the live GUI. A TWS update that
shifts a dialog by even a few pixels can break login. The mitigation pattern
is the [`autologin-image`](../../dstrader/auto_login/skill/SKILL.md) skill +
[`rects.json`](../../dstrader/auto_login/rects.json) source-of-truth that
re-crops reference PNGs from canonical full screenshots without a fresh
manual capture (added in #12, 2026-05-29).

---

## 3. Volumes, ports, env vars

### Volumes ([`docker-compose.yml`](../../docker-compose.yml))

| Host path | In container | Purpose |
|---|---|---|
| `./dstrader-docker/dstrader/tws_profile/jts.ini` | `/root/Jts/jts.ini` | TWS startup config — locks `tradingMode=l`, SSL endpoint `ndc1.ibllc.com:4001`, dark palette, `TimeZone=America/Los_Angeles` |
| `./dstrader-secrets/secrets/dstrader-docker/jars/` | `$DSTRADER_SECRETS_DIR/jars/` (via the existing secrets bind-mount at `/root/dstrader-secrets`) | `DSTrader.jar` + `DSTrader-withIB.jar` — proprietary trading-engine bytecode (not public-safe). |
| `./dstrader-secrets/secrets/dstrader-docker/images/` | `$DSTRADER_IMAGES_DIR` (default `/root/dstrader-secrets/images/`) | pyautogui reference PNGs — some screenshots include real account-number text. |
| `./dstrader-docker/vnc` | `/root/.vnc` | x11vnc password file + log |
| `./dstrader-docker/dstrader` | `/root/dstrader` | Whole runtime tree (auto-login Python, runtime shell scripts, encrypted creds) is bind-mounted live; deploys are `rsync` (`local/deploy_dstrader.sh`), not image rebuilds |

Anything else under `/root/Jts/` is **ephemeral** — lost when the container is
removed. Only `jts.ini` survives across runs; `tws.xml` is no longer bind-
mounted (SOP r2 remediation — TWS recreates the profile on launch, a one-time
interactive run may be needed).

### Ports

| Direction | Where | Port | Notes |
|---|---|---|---|
| TWS API (outbound, in-container) | `localhost` inside `dstrader` | **4002** paper / **7497** live | Set by `TWS_PORT` in [`dstrader/{stage,prod}/config_template.sh`](../../dstrader/prod/config_template.sh); passed to `java -jar $DSTRADER_SECRETS_DIR/jars/DSTrader.jar … "${RUNTIME}" "${TWS_PORT}"` in [`dstrader/runtime/dstrader.sh`](../../dstrader/runtime/dstrader.sh) |
| VNC (operator inbound) | host | **5900** (stage) / **5901** (prod) | Bound only by overlays (`docker-compose.stage.yml:4`, `docker-compose.prod.yml:4`); base compose binds no VNC port |
| TWS → IB | outbound to `ndc1.ibllc.com:4001` | (IB's) | Pinned in `tws_profile/jts.ini:15` |

### Environment

| Var | Set by | Effect on TWS subsystem |
|---|---|---|
| `RUNTIME` | overlay (`stage` / `prod`) | Selects `auto_login.properties` (decrypted from `secrets/<runtime>/auto_login.properties.sops` by `dstrader/opt/encr_files.sh decrypt`, read by `dstrader/auto_login/dstrader.py:227`) |
| `TRADING_MODE` | `config_template.sh` (`paper` / `live`) | Argv to `login.py` (`start_tws.sh:28`); decides which set of login-screen reference images to match |
| `TWS_PORT` | `config_template.sh` | API port DSTrader connects to |
| `DISPLAY` | `:0` (`dstrader/install.sh` writes `~/dstrader_config.sh.extra`) | Target for the embedded xorg dummy |
| `TZ` | `America/Los_Angeles` (`docker-compose.yml:19`) | Aligns container clock with `jts.ini` `TimeZone=` and US-market hours |
| `DSTRADER_KEEP_RUNNING` | operator (debug) | `daily_run.sh:49` skips `stop_tws.sh`/`stop_vnc.sh` so the GUI stays visible for VNC inspection |
| `DSTRADER_DONT_VALIDATE_TRADING_HOURS` | operator (debug) | Lets `start_dstrader.sh restart prod` run outside market hours |

---

## 4. Lifecycle within the daily run

Entrypoint chain (from `dstrader/run.sh`):

```
run.sh → install.sh ${RUNTIME}
       → runtime/daily_run.sh
           ├─ wait_for_db.sh
           ├─ start_vnc.sh        (init.d/xorg start ; init.d/vnc start)
           ├─ start_tws.sh        (this subsystem — see below)
           ├─ ( force_termination & )   # ~30 min watchdog
           ├─ dstrader.sh         (java -jar $DSTRADER_SECRETS_DIR/jars/DSTrader.jar — uses TWS API)
           ├─ asset_report.sh
           ├─ stop_tws.sh         (this subsystem — see below)
           └─ stop_vnc.sh
       → runtime/backup_database.sh
```

### `start_tws.sh` ([`dstrader/runtime/start_tws.sh`](../../dstrader/runtime/start_tws.sh))

1. `cleanup_tmp.sh 7` — instant-rotate `auto_login/tmp/` to
   `tmp.archive.<ts>/` and prune in the background (mitigation for the
   million-PNG hang, see [`OPERATIONS.md` §7](../OPERATIONS.md)).
2. Kills any leftover TWS from a previous run via `~/.tws_pid`.
3. **Launches TWS:** `/usr/local/bin/tws > /var/log/dstrader/tws.log 2>&1 &`
   — PID saved to `~/.tws_pid` (line 21).
4. Decrypts credentials: `opt/encr_files.sh decrypt` writes
   `dstrader/<runtime>/auto_login.properties` in plaintext for the duration
   of login (re-cleared on line 40).
5. **Launches the login bot:** `python3 -u login.py ${TRADING_MODE} &` —
   PID saved to `~/.login_pid` (line 30).
6. Waits up to **~20 minutes** (`wait_pid "login" $login_pid 120`, line 33) for
   login to finish. If still running, kills TWS and logs an error.
7. **Launches the runtime-dialog clicker:**
   `python3 -u runtime_dlgs.py ${TRADING_MODE} &` — PID saved to `~/.dlg_pid`
   (line 46). This survives until TWS exits.

### `login.py` — what it does ([`dstrader/auto_login/login.py`](../../dstrader/auto_login/login.py))

- Detects whether the current screen is one of paper/live login or the
  already-logged-in main screen (`someLoginIsUp()`, `isMainScreenUp()` —
  lines 22-39). The main-screen check uses an **image OR pixel fallback** at
  `(20, 42)` (line 35) so a stale reference PNG cannot block the whole flow.
- If the wrong-mode login screen is up, clicks the toggle ("Paper / Live"
  button) until the requested mode is selected (lines 57-61).
- Types user + password — clicking explicit coordinates `(735, 358)` for
  username and `(735, 397)` for password (lines 71-87) as a fallback when
  image matching fails. Credentials come from
  `dstrader/<runtime>/auto_login.properties`, loaded by
  `dstrader.loadProperties()` (`auto_login/dstrader.py:223`).
- Waits for either the main screen or an interim dialog (`dlg_paper`,
  `dlg_session`, `dlg_bidask` — lines 109-117). Handles each.
- On 2FA: every **3 minutes** clicks the "Resend Notification" button (lines
  119-142). Gives up after **3** failed locate attempts to avoid infinite
  loops.
- On the main screen, calls `dstrader.enableApi()`
  (`auto_login/dstrader.py:118`) to walk `File → Global Configuration → API
  → Settings`, enable the **ActiveX** checkbox, and click **OK**. Every
  navigation step has an image match with a hard-coded coordinate fallback
  (lines 144-179).

### `runtime_dlgs.py` — what it does ([`dstrader/auto_login/runtime_dlgs.py`](../../dstrader/auto_login/runtime_dlgs.py))

A 10-second loop that keeps running **as long as the `jts4launch` process is
alive** (`pgrep -f jts4launch`, lines 9-11). Each tick checks for a
priority-ordered list of dialogs and clicks the appropriate button:

| Priority | Dialog | Why it appears | Click |
|---|---|---|---|
| 1 | `dlg_api_security_config` / `_ok` | TWS popped "API Security Settings Updated" mid-session | `enableApi()` (re-walks Global Config) |
| 2 | Main screen up, `api_enabled` still false | first observation of main screen | `enableApi()` once |
| 3 | `dlg_crypto_transmit_blue` | new (post-2024-01) crypto Transmit button | click it |
| 4 | `dlg_crypto_cashqty` or `dlg_crypto_paxos` + `dlg_crypto_checkbox` | crypto order confirmation w/ "Don't show again" | check the box, then click Transmit |
| 5 | `dlg_crypto_override` | crypto override warning | click it |
| 6 | `dlg_crypto_transmit` / `_2` | legacy Transmit (checkbox already suppressed) | click it |
| 7 | `dlg_paper` / `dlg_session` / `dlg_bidask` / `dlg_crypto` | misc info popups | dismiss / accept |
| (else) | nothing matched | — | snapshot `tmp/runtime_dlg.png` for forensics |

The loop **exits** the moment `menu_file_exit` is detected (TWS started
shutting down via `stop_tws.sh`), or when `jts4launch` dies.

### `stop_tws.sh` ([`dstrader/runtime/stop_tws.sh`](../../dstrader/runtime/stop_tws.sh))

1. Re-decrypts creds (so logout.py can read them if needed).
2. Forks `python3 -u logout.py &` (`auto_login/logout.py`), which clicks
   `File → Exit` via menu navigation (line 14-21).
3. `wait_pid "logout" $tws_pid 6` — waits up to ~60 s for TWS to die.
4. Force-kills `tws`, `logout`, `runtime_dlgs` PIDs.
5. `encr_files.sh clear` removes plaintext creds.

`daily_run.sh:35` also installs a **`force_termination` watchdog** that
unconditionally calls `stop_tws.sh` + `stop_vnc.sh` after ~30 min, so a stuck
GUI cannot pin the trading slot indefinitely. The watchdog is cancelled when
the run completes normally (or skipped entirely when
`DSTRADER_KEEP_RUNNING=1` is set, line 56).

---

## 5. Failure modes + recovery

| Symptom in logs | Root cause | Recovery |
|---|---|---|
| `Failed to login, terminated tws` (`start_tws.sh:36`) | 2FA never approved, OR TWS UI shifted enough that no image / pixel-fallback matches the main screen within 20 min | Inspect `auto_login/tmp/*.png` for the diagnostic screenshot the bot left; if UI drifted, run the [`autologin-image`](../../dstrader/auto_login/skill/SKILL.md) skill to re-crop PNGs from a fresh canonical |
| `ui is gone, we are done!` from `logout.py` (line 29) | Normal end-of-day path — not a failure | none |
| `Cant click on <png>` followed by `tws_err.png` saved in `tmp/` | `clickOrQuit()` (`dstrader.py:80`) hit a missing image at a hard-coded match site | Compare `tmp/tws_err.png` with `images/tws_<png>.png`; re-crop via the autologin-image skill |
| `Cleanup screenshots` step appears to hang at run start | Pre-mitigation `find … -mtime` over millions of files in `auto_login/tmp/` | Mitigation already landed in `cleanup_tmp.sh` (instant-rotate); if you see it again, `kill $(pgrep -f "find.*tmp.*mtime")` and `rm -rf` the archive dirs |
| Crypto order placed but never fills, no IB error | Known prod-vs-paper SMART-vs-PAXOS routing quirk | See [`docs/troubleshooting/tws-paper-vs-prod-smart-routing.md`](../troubleshooting/tws-paper-vs-prod-smart-routing.md) |
| New unknown popup appears every tick of `runtime_dlgs.py` and the bot snapshots `tmp/runtime_dlg.png` | IB added a dialog (regulatory disclaimer, new instrument warning, …) | Add a new `dlg_<name>` entry to `auto_login/rects.json`, regenerate the cropped PNG via the autologin-image skill, add a handler branch in `runtime_dlgs.py` |
| `force_termination` fired at 30 min mark | Strategy execution exceeded the watchdog (or login took too long and the strategy never started in time) | Re-run with `DSTRADER_DONT_VALIDATE_TRADING_HOURS=true DSTRADER_KEEP_RUNNING=true ./start_dstrader.sh restart prod` and observe via VNC |
| Port 5901 (or 5900) refuses VNC connections | x11vnc didn't start — likely `~/.vnc/passwd` missing | `start_vnc.sh` checks and silently no-ops if no password (`start_vnc.sh:11`); set one with `x11vnc -storepasswd` inside the container |

For an interactive look during a run, VNC into the trading host via the
operator alias (see CLAUDE.md "Accessing VNC During Run"). The password is
the one stored in `vnc/passwd` (bind-mounted from `./dstrader-docker/vnc/`).

---

## 6. Related docs

- [`docs/ARCHITECTURE.md`](../ARCHITECTURE.md) — container topology, port
  matrix, volume table (canonical bind-mount list).
- [`docs/OPERATIONS.md`](../OPERATIONS.md) — cron schedule, the "Cleanup
  screenshots hang" debug pattern, debugging env vars.
- [`docs/SECURITY.md`](../SECURITY.md) — how `auto_login.properties` gets
  from SOPS ciphertext to plaintext at run time, and back.
- [`docs/troubleshooting/tws-paper-vs-prod-smart-routing.md`](../troubleshooting/tws-paper-vs-prod-smart-routing.md)
  — the SMART-vs-PAXOS crypto-routing quirk.
- [`dstrader/auto_login/CLAUDE.md`](../../dstrader/auto_login/CLAUDE.md) —
  in-tree reference for the auto-login Python (image-detection internals,
  how to add a new dialog handler).
- [`dstrader/auto_login/skill/SKILL.md`](../../dstrader/auto_login/skill/SKILL.md)
  — the `autologin-image` skill for re-cropping reference PNGs from
  canonical screenshots when the TWS UI drifts.
