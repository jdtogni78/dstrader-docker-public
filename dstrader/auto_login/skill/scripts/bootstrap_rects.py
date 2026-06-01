#!/usr/bin/env python3
"""
Bootstrap dstrader/auto_login/rects.json by template-matching every
existing images/tws_<name>.png against every screenshots/*.png.

For each template, picks the screenshot + (x,y) with the highest match
score (cv2.TM_CCOEFF_NORMED). Anything below --threshold is left out
and reported so we can recapture or set manually.

Run once. After this, rects.json is the source of truth and
crop_from_rects.py regenerates the PNGs from it.
"""
import argparse
import json
import sys
from pathlib import Path

import cv2

def _find_repo():
    p = Path(__file__).resolve()
    for parent in p.parents:
        if (parent / "dstrader" / "auto_login").is_dir():
            return parent
    raise RuntimeError("could not locate repo root (dstrader/auto_login)")

REPO = _find_repo()
AL = REPO / "dstrader" / "auto_login"
IMAGES = AL / "images"
SHOTS = AL / "screenshots"
OUT = AL / "rects.json"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--threshold", type=float, default=0.90,
                    help="Min normalized correlation to accept a match (default 0.90)")
    ap.add_argument("--force", action="store_true",
                    help="Overwrite existing rects.json")
    args = ap.parse_args()

    if OUT.exists() and not args.force:
        print(f"{OUT} already exists. Use --force to overwrite.", file=sys.stderr)
        sys.exit(1)

    shots = sorted(SHOTS.glob("*.png"))
    if not shots:
        print(f"no screenshots in {SHOTS}", file=sys.stderr)
        sys.exit(1)
    shot_imgs = {p: cv2.imread(str(p), cv2.IMREAD_COLOR) for p in shots}

    templates = sorted(p for p in IMAGES.glob("tws_*.png"))
    if not templates:
        print(f"no tws_*.png in {IMAGES}", file=sys.stderr)
        sys.exit(1)

    rects = {}
    unmatched = []

    for tpl_path in templates:
        name = tpl_path.stem[len("tws_"):]
        tpl = cv2.imread(str(tpl_path), cv2.IMREAD_COLOR)
        if tpl is None:
            print(f"  skip {name}: cannot read template", file=sys.stderr)
            continue
        th, tw = tpl.shape[:2]

        best = (-1.0, None, None)  # score, shot_path, (x,y)
        for shot_path, shot in shot_imgs.items():
            sh, sw = shot.shape[:2]
            if th > sh or tw > sw:
                continue
            res = cv2.matchTemplate(shot, tpl, cv2.TM_CCOEFF_NORMED)
            _, max_val, _, max_loc = cv2.minMaxLoc(res)
            if max_val > best[0]:
                best = (max_val, shot_path, max_loc)

        score, shot_path, loc = best
        if shot_path is None or score < args.threshold:
            print(f"  MISS  {name:40s} best={score:.3f} on {shot_path.name if shot_path else 'none'}")
            unmatched.append((name, score, shot_path.name if shot_path else None))
            continue

        x, y = loc
        rel_shot = shot_path.relative_to(AL).as_posix()
        rects[name] = {
            "screenshot": rel_shot,
            "rect": [int(x), int(y), int(tw), int(th)],
            "notes": "",
            "_match_score": round(float(score), 4),
        }
        print(f"  ok    {name:40s} score={score:.3f}  {rel_shot}  [{x},{y},{tw},{th}]")

    OUT.write_text(json.dumps(rects, indent=2, sort_keys=True) + "\n")
    print(f"\nwrote {OUT}  ({len(rects)} matched, {len(unmatched)} unmatched)")
    if unmatched:
        print("\nUnmatched (recapture screenshot or set manually):")
        for name, score, shot in unmatched:
            print(f"  {name}  best={score:.3f}  on={shot}")


if __name__ == "__main__":
    main()
