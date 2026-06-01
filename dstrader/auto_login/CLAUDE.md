# Auto-Login Tool - CLAUDE.md

## Overview

The **auto_login** tool automates Interactive Brokers TWS (Trader Workstation) login and runtime dialog handling using Python image recognition via pyautogui.

## Architecture

### Core Components

1. **login.py** - Handles TWS login sequence
2. **logout.py** - Handles TWS logout sequence
3. **runtime_dlgs.py** - Continuously monitors and handles runtime dialogs during trading
4. **dstrader.py** - Core utilities (image detection, logging, clicking)
5. **detect_image.py** - Low-level image matching using OpenCV

### Reference Images

Located in `images/` directory:
- **Naming convention**: `tws_<element_name>.png`
- **Example**: `tws_dlg_crypto_transmit.png`
- **Usage**: Matched against screenshots to detect UI elements

## Image Detection System

### How It Works

```python
# 1. Take screenshot of current display
screenshot = pyautogui.screenshot()

# 2. Find reference image within screenshot
location = pyautogui.locate('images/tws_dlg_crypto_transmit.png', screenshot)

# 3. If found, get center point and click
if location:
    center = pyautogui.center(location)
    pyautogui.click(center)
```

### Key Functions (dstrader.py)

- `isUp(image_name)` - Check if UI element is visible
- `clickOrQuit(image_name)` - Click element or exit if not found
- `clickOrQuitMulti([images])` - Try multiple image variants
- `logDownScreens()` - Log which screens are NOT currently visible

## Runtime Dialog Handler (runtime_dlgs.py)

### Purpose

Continuously monitors TWS GUI for popup dialogs that require user interaction and automatically handles them. This prevents trading interruptions.

### Dialogs Handled

#### 1. Cryptocurrency Dialogs
**Why**: TWS shows various warnings when trading crypto

**Variants**:
- `dlg_crypto` - Initial crypto trading warning
- `dlg_crypto_transmit` - "Transmit" button on crypto order confirmation
- `dlg_crypto_transmit2` - Alternative transmit button appearance
- `dlg_crypto_transmit_blue` - Blue transmit button variant
- `dlg_crypto_cashqty` - Cash quantity confirmation dialog (fractions warning)
- `dlg_crypto_paxos` - "Cryptocurrency order confirmation" dialog title (general Paxos warning)
- `dlg_crypto_checkbox` - "Don't display this message again" checkbox
- `dlg_crypto_override` - Override button for crypto warnings

**Reference Images - Strategy**:
- **Checkbox**: `tws_dlg_crypto_checkbox.png` - Just the empty checkbox (small, 13x13px)
- **Transmit**: `tws_dlg_crypto_transmit.png` - Just the "Transmit" button text (minimal, ~50x15px)
- **Transmit2**: `tws_dlg_crypto_transmit2.png` - Alternative styling of "Transmit" button

**Why Small Images Work Better**:
- ✅ More reliable detection - small elements less likely to change
- ✅ Works across different dialog variations
- ✅ Less affected by surrounding content changes
- ✅ Faster matching (smaller search area)

**Dialog Example** (Cryptocurrency order confirmation):
```
┌────────────────────────────────────────────┐
│ ⚠️ Cryptocurrency order confirmation       │
│                                            │
│ By clicking the "Transmit" button to      │
│ submit your order, you are placing an     │
│ order to trade cryptocurrency with Paxos. │
│                                            │
│ ☐ Don't display this message again.       │
│                                            │
│         [Transmit]      [Cancel]           │
└────────────────────────────────────────────┘
```

**Handling Logic**:
```python
# Priority order (most specific first)
if found_dlg_crypto_transmit_blue:
    click('dlg_crypto_transmit_blue')
elif (found_dlg_crypto_cashqty or found_dlg_crypto_paxos) and found_dlg_crypto_checkbox:
    # IMPORTANT: Checkbox + Transmit sequence
    # Multiple variants: cashqty (fractions warning) or paxos (general crypto confirmation)
    # 1. First check the checkbox to suppress future dialogs
    click('dlg_crypto_checkbox')
    time.sleep(1)  # Wait for checkbox state to update
    # 2. Then click Transmit to submit the order
    click(['dlg_crypto_transmit', 'dlg_crypto_transmit2'])
elif found_dlg_crypto_override:
    click('dlg_crypto_override')
elif found_dlg_crypto_transmit or found_dlg_crypto_transmit2:
    # Transmit without checkbox (already suppressed)
    click(['dlg_crypto_transmit', 'dlg_crypto_transmit2'])
```

**Important Notes**:
- The checkbox must be clicked BEFORE the Transmit button
- The `sleep(1)` after checkbox click is necessary to ensure TWS registers the state change
- If both checkbox and transmit are detected, always do checkbox first
- The dialog appears on the FIRST crypto order after TWS login
- After checkbox is checked once, subsequent orders won't show this dialog

#### 2. Paper Trading Dialog
**Why**: Paper TWS requires confirmation dialog

- `dlg_paper` - Paper trading confirmation
- `dlg_paper_button` - Button to accept

#### 3. Session Dialog
**Why**: TWS may ask about session settings

- `dlg_session` - Session configuration dialog
- `dlg_session_accept` - Accept button

#### 4. Bid/Ask Dialog
**Why**: Market data subscription warnings

- `dlg_bidask` - Bid/ask data dialog

#### 5. UI Shutdown Detection
**Why**: Stop monitoring when TWS closes

- `menu_file_exit` - File > Exit menu (TWS is shutting down)
- `main_menu_file` - Main menu visible (TWS still running)

### Main Loop

```python
while (found):
    time.sleep(10)  # Check every 10 seconds

    # Detect all possible dialogs
    found_dlg_crypto_transmit = isUp('dlg_crypto_transmit')
    # ... (check all other dialogs)

    # Check if ANY dialog is visible
    found = (found_menu_file_exit or found_main_menu_file or ... )

    # Handle dialogs in priority order
    if found_dlg_crypto_transmit_blue:
        click('dlg_crypto_transmit_blue')
    elif ...

    # Log which screens are currently down (for debugging)
    logDownScreens()
```

## Adding or Updating Reference Images

### Workflow: Toplevel Capture + Region Crops

Always capture **one canonical full-screen PNG** when the dialog is visible, then crop **all reference images for that dialog from the same source**. This keeps the title-bar match, checkbox match, and Transmit-button match pixel-coherent — same TWS version, same theme, same DPI, same anti-aliasing.

```
canonical_<dlg>.png  (toplevel, 1024x768, kept in screenshots/)
├── tws_dlg_<name>.png         ← title-bar text crop (e.g. 260x24)
├── tws_dlg_<name>_checkbox.png ← checkbox-only crop (~20x21)
└── tws_dlg_<name>_button.png   ← button text crop (~60x22)
```

### Step 1: Capture canonical screenshot when the dialog is up

```bash
# Inside the container
ssh dstrader "docker --context rootless exec dstrader bash -c \
  'DISPLAY=:0 gnome-screenshot -f /tmp/dialog.png'"

# Pull to host then to laptop (rootless docker can't bind-mount /tmp easily)
ssh dstrader "docker --context rootless cp dstrader:/tmp/dialog.png /tmp/dialog.png"
scp dstrader:/tmp/dialog.png /tmp/dialog_live.png

# Save the canonical alongside the repo for future re-cropping
cp /tmp/dialog_live.png dstrader/auto_login/screenshots/canonical_<dlg>.png
```

### Step 2: Crop sub-regions from the canonical PNG

Use Python/PIL so the coordinates stay reproducible — never crop in a GUI editor where you can't reproduce the bounds later.

```python
from PIL import Image
img = Image.open('/tmp/dialog_live.png')

# Title bar text — pick the unique part (avoid window-manager chrome)
img.crop((242, 184, 502, 208)).save('images/tws_dlg_<name>.png')

# Checkbox — just the empty box (no surrounding text)
img.crop((287, 559, 307, 580)).save('images/tws_dlg_<name>_checkbox.png')

# Button — center on the button text label, leave 2-4px breathing room
img.crop((437, 604, 500, 630)).save('images/tws_dlg_<name>_button.png')
```

To find coordinates: open the canonical in an editor that shows pixel coords on hover (Preview's "Tools → Show Inspector", or `python3 -c "from PIL import Image; Image.open('/tmp/dialog_live.png').show()"` and read positions). Record the `crop()` bounds in a comment near the line you add to `runtime_dlgs.py` so the next person can re-crop from the same canonical without guessing.

### Why a single canonical, not separate captures per element

- One TWS update can shift colors/spacing by a pixel and break a tiny crop. If all images came from the *same* screenshot, they all break together (and all get fixed in one re-capture pass) — no half-broken state where the title matches but the button doesn't.
- Reviewing diffs is straightforward: the new canonical sits next to the old one in `screenshots/`, and the small crops are obviously consistent with it.

### Image sizing — still keep crops small

The toplevel canonical is for **provenance**, not detection. The image used by `pyautogui.locateOnScreen()` should still be the smallest unique region: ~20px for checkboxes, ~60px wide for button text, ~250px for title-bar phrases. Large images match more slowly and break on cosmetic UI changes.

### Step 2: Update runtime_dlgs.py

```python
# 1. Add detection variable
found_dlg_new = dstrader.isUp('dlg_new')

# 2. Add to found condition
found = (... or found_dlg_new)

# 3. Add handler (in priority order)
elif found_dlg_new:
    dstrader.clickOrQuit('dlg_new')
```

### Step 3: Test

```bash
# Run runtime_dlgs.py standalone
cd dstrader/auto_login
DISPLAY=:0 python3 runtime_dlgs.py

# Monitor logs
tail -f /var/log/dstrader/prod/daily_run.log | grep runtime_dlgs
```

## Best Practices

### 1. Image Selection - Keep Images Small and Focused

**IMPORTANT**: We use **partial/small images** of UI elements, not full dialogs or large regions.

**Why Small Images Work Better**:
- More reliable - small elements less likely to change between TWS versions
- Faster detection - smaller search area
- Works across dialog variations - same button may appear in different dialogs
- Less false positives - unique elements are easier to match

**Examples of Good Reference Images**:
```
✅ GOOD: Just the checkbox (13x13px)
   tws_dlg_crypto_checkbox.png

✅ GOOD: Just the "Transmit" button text (~50x15px)
   tws_dlg_crypto_transmit.png

✅ GOOD: Just the "Cancel" button text
   tws_dlg_crypto_cancel.png

❌ BAD: Entire dialog window (300x200px)
   - Too much variable content
   - Window decoration may change
   - Text content may vary

❌ BAD: Button with lots of surrounding whitespace
   - Whitespace may differ across dialogs
   - Harder to match reliably
```

**How to Crop Reference Images**:
1. Take full screenshot when dialog appears
2. Open in image editor (Preview, GIMP, etc.)
3. Zoom in to the clickable element (button, checkbox, etc.)
4. Crop to JUST the visual element + 1-2px border
5. Save as PNG with descriptive name

**Image Naming Convention**:
- `tws_dlg_<dialog_type>_<element>.png`
- Examples:
  - `tws_dlg_crypto_checkbox.png` - Checkbox in crypto dialog
  - `tws_dlg_crypto_transmit.png` - Transmit button
  - `tws_dlg_paper_button.png` - Paper trading dialog button
  - `tws_login_live_username2.png` - Username field in live login

**Additional Guidelines**:
- **DO**: Capture unique visual elements (buttons, icons, specific text)
- **DO**: Keep images as small as possible while remaining unique
- **DO**: Test detection on screenshots with different window positions
- **DON'T**: Include variable content (timestamps, numbers, account names)
- **DON'T**: Include unnecessary whitespace or background
- **DON'T**: Capture rounded corners or shadows (may render differently)

### 2. Priority Order
- Handle most specific dialogs first (e.g., blue transmit before generic transmit)
- Handle checkbox + button combinations before individual elements
- Check for UI shutdown signals last

### 3. Multi-Variant Support
Use `clickOrQuitMulti()` for elements that may appear differently:
```python
dstrader.clickOrQuitMulti(['dlg_crypto_transmit', 'dlg_crypto_transmit2'])
```

### 4. Debugging
- Screenshots are saved to `tmp/runtime_dlg.png` every iteration
- `logDownScreens()` logs which elements are NOT visible (helps identify missing detections)
- Check `/var/log/dstrader/prod/daily_run.log` for runtime_dlgs output

## Common Issues

### Issue: Dialog not detected
**Cause**: Reference image doesn't match current UI
**Fix**: Recapture reference image from current TWS version

### Issue: Dialog detected but click fails
**Cause**: Image match found in wrong location
**Fix**: Make reference image more specific, add surrounding context

### Issue: Multiple handlers triggering
**Cause**: Order of if/elif conditions wrong
**Fix**: Move more specific handlers before generic ones

### Issue: Runtime dialog clicker stops
**Cause**: All detection conditions return False, loop exits
**Fix**: Ensure `main_menu_file` or `menu_file_exit` detection works correctly

## File Structure

```
auto_login/
├── CLAUDE.md              # This file
├── dstrader.py            # Core utilities
├── detect_image.py        # Image matching
├── login.py               # Login automation
├── logout.py              # Logout automation
├── runtime_dlgs.py        # Dialog handler
├── screenshot.py          # Screenshot utilities
├── test_images.py         # Image detection tests
├── images/                # Reference images
│   ├── tws_dlg_crypto_transmit.png
│   ├── tws_dlg_crypto_checkbox.png
│   └── ... (all reference images)
└── tmp/                   # Runtime screenshots (not committed)
    ├── runtime_dlg.png
    └── ...
```

## Environment Variables

- `DISPLAY` - X11 display (usually `:0` in Docker container)
- `DSTRADER_DIR` - Root directory of dstrader project

## Integration with DSTrader

### Startup Sequence (daily_run.sh)

```bash
1. start_vnc.sh          # Start VNC server
2. start_tws.sh          # Launch TWS
   ├── Run login.py      # Automated login
   └── Launch runtime_dlgs.py in background  # Monitor dialogs
3. dstrader.sh           # Run DSTrader trading logic
4. stop_tws.sh           # Shutdown TWS
   └── Run logout.py     # Automated logout
```

### Process Lifecycle

```
daily_run.sh
├── TWS process (Java)
├── runtime_dlgs.py (Python, continuous)
└── dstrader.sh (Java, runs once)
```

`runtime_dlgs.py` runs continuously throughout the entire trading session, monitoring for dialogs while DSTrader executes trades.

## Maintenance

### When TWS Updates
1. Check if UI elements changed
2. Recapture reference images if needed
3. Test all dialog handlers
4. Update this documentation with new dialogs

### Adding Support for New Exchanges/Markets
1. Identify new confirmation dialogs
2. Capture reference images
3. Add detection + handling logic
4. Test with paper trading first
5. Document in this file

## Related Documentation

- `../CLAUDE.md` - Main DSTrader project documentation
- `../../docs/troubleshooting/tws-paper-vs-prod-smart-routing.md` - Known differences between Paper and Production TWS
- `CRYPTO_ORDER_FIX_PLAN_FINAL.md` - Crypto order issue resolution
