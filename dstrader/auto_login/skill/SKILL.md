---
name: autologin-image
description: Update TWS auto_login reference images when the UI drifts. Captures full screenshots from the running TWS container, defines rectangle regions on those screenshots (per the small-rect guidelines in dstrader/auto_login/CLAUDE.md), generates a browser review page, and crops final PNGs into images/ once approved. Use when an auto_login dialog handler stops matching, when adding a new dialog handler, or when the user mentions "update reference images", "image regions", "tws image drift", or "autologin image".
---

# autologin-image

Iteratively update reference images for `dstrader/auto_login/` when TWS UI changes.

## Core idea

- **Full screenshots** live in [dstrader/auto_login/screenshots/](../screenshots/) — never crop these.
- **Rects** (regions of interest) are defined in [dstrader/auto_login/rects.json](../rects.json) — a name → `{screenshot, x, y, w, h, notes}` map. This is the source of truth.
- **Cropped PNGs** at `$DSTRADER_IMAGES_DIR/tws_<name>.png` (default `/root/dstrader-secrets/images/` in container — shipped via the `dstrader-secrets` companion, some contain real account-number text) are *generated* from rects + screenshots. These are what `pyautogui.locate()` matches against.
- **Review HTML** at `dstrader/auto_login/review/index.html` is regenerated each iteration (gitignored — local-only). User opens it in a browser, points out problems, you adjust rects, regenerate.

## Workflow

### 1. Decide if a fresh capture is needed

Check what the user wants updated. If they reference an existing rect that just needs trimming, skip capture and go to step 3. If the underlying TWS UI has changed (new dialog, version update), need fresh screenshots.

### 2. Capture (only if needed — ask first)

Capturing requires TWS to be running. **Always ask before launching production scripts.** Production server sleeps daily ~1pm PT.

Confirm with the user, then:

```bash
# Wake server
./local/wake_dstrader.sh

# Start TWS in keep-running, no-orders mode (safe for image work)
ssh dstrader 'cd "$DSTRADER_ROOT/dstrader-docker/dstrader/runtime" && \
  DSTRADER_KEEP_RUNNING=true \
  DSTRADER_DONT_EXECUTE_ORDERS=true \
  DSTRADER_DONT_VALIDATE_TRADING_HOURS=true \
  ./start_dstrader.sh restart prod'
```

Pull screenshots:

```bash
# Inside the container
ssh dstrader "docker --context rootless exec dstrader bash -c \
  'DISPLAY=:0 python3 /root/dstrader/auto_login/screenshot.py /tmp/cap_<name>.png'"

# Copy to local
ssh dstrader "docker --context rootless cp dstrader:/tmp/cap_<name>.png /tmp/cap_<name>.png"
scp dstrader:/tmp/cap_<name>.png dstrader/auto_login/screenshots/<name>.png
```

For dialogs that only appear at specific moments (e.g. crypto confirm), the user will need to trigger them in TWS via VNC (`vnc://dstrader:5901`) before each capture.

### 2.5. Bootstrap (one-time, only if rects.json doesn't exist)

If `rects.json` is missing but `images/tws_*.png` exist, recover them by template-matching against `screenshots/`:

```bash
python3 dstrader/auto_login/skill/scripts/bootstrap_rects.py
```

Anything below 0.90 normalized correlation is left out and reported — those need a fresh screenshot or manual entry.

### 3. Define / adjust rects

Edit [dstrader/auto_login/rects.json](../rects.json) directly. Format:

```json
{
  "dlg_crypto_transmit": {
    "screenshot": "screenshots/Crypto.png",
    "rect": [x, y, w, h],
    "notes": "Just the 'Transmit' button text"
  }
}
```

Coordinates are pixel offsets from top-left of the screenshot. Width/height should be the **smallest rect that uniquely identifies the element** per [dstrader/auto_login/CLAUDE.md](../CLAUDE.md):

- ✅ Just the button text (~50×15 px)
- ✅ Just a checkbox (~13×13 px)
- ❌ Whole dialog window
- ❌ Includes timestamps, account names, or other variable content

To find pixel coordinates initially: open the screenshot in Preview/GIMP and read off coords from the cursor, or eyeball from the rendered review page and iterate.

### 4. Regenerate the review page

```bash
python3 dstrader/auto_login/skill/scripts/render_review.py
```

Writes `dstrader/auto_login/review/index.html` referencing screenshots via relative paths. Opens with `open dstrader/auto_login/review/index.html` (no server, no perms needed).

The page shows each rect overlaid on its screenshot, with a zoomed crop preview, name, and notes. User reviews in browser and replies with adjustments.

### 5. Iterate

Loop with the user: they describe what's wrong ("rect is too tall", "missing the icon", "wrong screenshot"), you edit `rects.json`, rerun render, they reload the browser. Cheap loop — encourage it.

### 6. Once approved, generate cropped PNGs

```bash
python3 dstrader/auto_login/skill/scripts/crop_from_rects.py
```

Writes/overwrites `$DSTRADER_IMAGES_DIR/tws_<name>.png` (i.e. into the `dstrader-secrets` companion's `secrets/dstrader-docker/images/` checkout) for every rect. These are what `pyautogui.locate()` consumes. Commit the regenerated PNGs in `dstrader-secrets`, not in this repo (where `dstrader/auto_login/images/` is gitignored).

Optionally test detection in the container:

```bash
ssh dstrader "docker --context rootless exec dstrader bash -c \
  'cd /root/dstrader/auto_login && DISPLAY=:0 python3 test_images.py <name>'"
```

### 7. Stop the keep-running TWS (if launched)

```bash
ssh dstrader 'cd "$DSTRADER_ROOT/dstrader-docker/dstrader/runtime" && ./start_dstrader.sh stop prod'
```

Ask before stopping if the user might want to keep poking.

## Touchpoints in detection code

`runtime_dlgs.py`, `login.py`, `logout.py` call `dstrader.isUp(<name>)` for every reference image. When one consistently returns False on a UI that visually shows the dialog, that name is a candidate for this skill. The skill could later be auto-flagged from `logDownScreens()` output, but for now it is manually invoked.

## Runtime path

`dstrader/auto_login/dstrader.py` reads PNGs directly from `images/tws_<name>.png` at runtime. This skill is a **PNG generator** — `rects.json` + screenshots are the durable source; `crop_from_rects.py` regenerates the `images/` PNGs that prod consumes. No runtime change vs. the legacy hand-cropped workflow.

## Guardrails

- **Never run production capture without explicit confirmation in chat.** Production TWS is real money.
- Prefer staging (`DSTRADER_DONT_EXECUTE_ORDERS=true` + paper-trading port 4002) when possible.
- Never edit `images/tws_*.png` by hand — they are derived from `rects.json`. Hand-edits will be lost on next crop run.
- Keep `rects.json` committed. It is the durable record.
