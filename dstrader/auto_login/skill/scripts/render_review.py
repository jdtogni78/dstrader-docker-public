#!/usr/bin/env python3
"""
Render dstrader/auto_login/review/index.html from rects.json.

Self-contained static HTML — no server, no base64. Links to screenshots
via relative paths (../screenshots/...). Open with `open` and reload as
rects.json changes.
"""
import json
import sys
from pathlib import Path
from html import escape

def _find_repo():
    p = Path(__file__).resolve()
    for parent in p.parents:
        if (parent / "dstrader" / "auto_login").is_dir():
            return parent
    raise RuntimeError("could not locate repo root (dstrader/auto_login)")

REPO = _find_repo()
AL = REPO / "dstrader" / "auto_login"
RECTS = AL / "rects.json"
OUT_DIR = AL / "review"
OUT = OUT_DIR / "index.html"


def main():
    if not RECTS.exists():
        print(f"rects.json not found at {RECTS}", file=sys.stderr)
        print("Create it as: { \"<name>\": {\"screenshot\": \"screenshots/foo.png\", \"rect\": [x,y,w,h], \"notes\": \"...\"} }", file=sys.stderr)
        sys.exit(1)

    data = json.loads(RECTS.read_text())
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    cards = []
    for name, spec in sorted(data.items()):
        shot = spec.get("screenshot", "")
        rect = spec.get("rect", [0, 0, 0, 0])
        notes = spec.get("notes", "")
        x, y, w, h = rect

        shot_path = AL / shot
        shot_rel = f"../{shot}"
        warn = "" if shot_path.exists() else f'<div class="warn">missing screenshot: {escape(shot)}</div>'

        cards.append(f"""
<section class="card" id="{escape(name)}">
  <header>
    <h2>{escape(name)}</h2>
    <code>{escape(shot)}  rect=[{x}, {y}, {w}, {h}]  ({w}×{h}px)</code>
    {f'<p class="notes">{escape(notes)}</p>' if notes else ''}
    {warn}
  </header>
  <div class="row">
    <div class="full-wrap">
      <div class="full" style="position:relative;display:inline-block">
        <img src="{escape(shot_rel)}" alt="{escape(name)}" onload="window._scaleOverlay&&window._scaleOverlay(this)">
        <div class="rect" style="left:{x}px;top:{y}px;width:{w}px;height:{h}px"></div>
      </div>
    </div>
    <div class="crop-wrap">
      <div class="crop-label">crop preview (4×)</div>
      <div class="crop" style="
        width:{w*4}px;height:{h*4}px;
        background-image:url('{escape(shot_rel)}');
        background-position:-{x*4}px -{y*4}px;
        background-size:auto;
        image-rendering:pixelated;
        transform:scale(1);
        background-repeat:no-repeat;
      "></div>
    </div>
  </div>
</section>
""")

    html = f"""<!doctype html>
<html><head>
<meta charset="utf-8">
<title>autologin-image review</title>
<style>
  body {{ font: 13px/1.4 -apple-system, system-ui, sans-serif; margin: 16px; background:#222; color:#eee }}
  h1 {{ margin: 0 0 16px }}
  .toc {{ margin-bottom: 16px }}
  .toc a {{ color:#9cf; margin-right:12px; white-space:nowrap }}
  .card {{ background:#2a2a2a; border:1px solid #444; border-radius:6px; padding:12px; margin-bottom:20px }}
  .card header h2 {{ margin: 0; font-size: 15px; color:#9cf }}
  .card code {{ color:#ccc; font-size:11px }}
  .notes {{ margin: 4px 0; color:#bbb; font-style: italic }}
  .warn {{ color:#f88; margin-top:4px }}
  .row {{ display:flex; gap:16px; align-items:flex-start; margin-top:8px; flex-wrap:wrap }}
  .full-wrap {{ flex: 1 1 auto; max-width:100%; overflow:auto; border:1px solid #555; background:#000 }}
  .full img {{ display:block; max-width:none }}
  .rect {{ position:absolute; outline:2px solid #f0f; box-shadow:0 0 0 9999px rgba(0,0,0,.55); pointer-events:none }}
  .crop-wrap {{ flex: 0 0 auto }}
  .crop-label {{ font-size:11px; color:#888; margin-bottom:4px }}
  .crop {{ border:1px solid #f0f; background-color:#000 }}
</style>
</head><body>
<h1>autologin-image review <span style="color:#888;font-weight:normal">— {len(data)} rects</span></h1>
<div class="toc">{' '.join(f'<a href="#{escape(n)}">{escape(n)}</a>' for n in sorted(data))}</div>
{''.join(cards)}
</body></html>
"""
    OUT.write_text(html)
    print(f"wrote {OUT} ({len(data)} rects)")
    print(f"open {OUT}")


if __name__ == "__main__":
    main()
