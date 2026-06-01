#!/usr/bin/env python3
"""
Crop dstrader/auto_login/images/tws_<name>.png from rects.json.

The cropped PNGs are what pyautogui.locate() consumes at runtime. This
script regenerates them from rects + full screenshots — the durable
source of truth. Hand-edits to images/ will be overwritten.
"""
import json
import sys
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    print("Pillow not installed. Run: pip3 install Pillow", file=sys.stderr)
    sys.exit(1)

def _find_repo():
    p = Path(__file__).resolve()
    for parent in p.parents:
        if (parent / "dstrader" / "auto_login").is_dir():
            return parent
    raise RuntimeError("could not locate repo root (dstrader/auto_login)")

REPO = _find_repo()
AL = REPO / "dstrader" / "auto_login"
RECTS = AL / "rects.json"
IMAGES = AL / "images"


def main():
    if not RECTS.exists():
        print(f"rects.json not found at {RECTS}", file=sys.stderr)
        sys.exit(1)

    data = json.loads(RECTS.read_text())
    IMAGES.mkdir(parents=True, exist_ok=True)

    written, skipped = [], []
    for name, spec in sorted(data.items()):
        shot = AL / spec["screenshot"]
        x, y, w, h = spec["rect"]
        if not shot.exists():
            print(f"SKIP {name}: missing {shot}", file=sys.stderr)
            skipped.append(name)
            continue
        img = Image.open(shot)
        crop = img.crop((x, y, x + w, y + h))
        out = IMAGES / f"tws_{name}.png"
        crop.save(out)
        written.append((name, out, w, h))
        print(f"wrote {out.relative_to(REPO)}  ({w}×{h})")

    print(f"\n{len(written)} cropped, {len(skipped)} skipped")


if __name__ == "__main__":
    main()
