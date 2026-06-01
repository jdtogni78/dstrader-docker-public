#!/bin/bash
# Install a silent scrot replacement at /usr/local/bin/scrot.
#
# The shipped scrot uses XDAMAGE-based capture which causes a visible blink
# on the VNC display whenever pyautogui takes a screenshot. The mss-based
# Python wrapper below grabs the framebuffer silently. /usr/local/bin is
# ahead of /usr/bin on PATH, so pyautogui picks this up transparently.
#
# Pair this with `-noxdamage` on x11vnc (see dstrader/init.d/vnc).
#
# Idempotent — safe to re-run.
set -e

pip3 -q install mss

tee /usr/local/bin/scrot > /dev/null <<'SCROT'
#!/usr/bin/python3
import sys, mss, mss.tools
filename = sys.argv[-1] if len(sys.argv) > 1 else '/tmp/screenshot.png'
with mss.mss() as sct:
    shot = sct.grab(sct.monitors[0])
    mss.tools.to_png(shot.rgb, shot.size, output=filename)
SCROT
chmod +x /usr/local/bin/scrot
