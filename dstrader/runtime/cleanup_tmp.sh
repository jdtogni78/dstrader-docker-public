#!/bin/bash
# Cleans auto_login/tmp/ (screenshot diagnostics from pyautogui).
#
# Strategy: instant rotate (mv tmp -> tmp.archive.<ts>) + recreate empty tmp.
# Old archives are pruned in the background. Returns in milliseconds even
# when tmp/ contains millions of files, so it's safe to call at run start.
#
# Usage: cleanup_tmp.sh [retention_days]   (default: 7)
#
# Safety:
#   - Path guard: refuses to operate unless target ends in auto_login/tmp
#   - Deletes only *.png files (the only thing auto_login writes there)
#   - Never touches images/, screenshots/, orig/, or screenshot.png

set -u

RETENTION_DAYS="${1:-7}"

if [ -z "${DSTRADER_DIR:-}" ]; then
  . ~/dstrader_config.sh
fi

PARENT="$DSTRADER_DIR/auto_login"
TMP_DIR="$PARENT/tmp"

case "$TMP_DIR" in
  */auto_login/tmp) ;;
  *)
    echo "ERROR: refusing to clean unexpected path: $TMP_DIR" >&2
    exit 1
    ;;
esac

mkdir -p "$TMP_DIR"

if [ -n "$(find "$TMP_DIR" -maxdepth 1 -type f -print -quit 2>/dev/null)" ]; then
  STAMP=$(date +%Y%m%d-%H%M%S)
  ARCHIVE="$PARENT/tmp.archive.$STAMP"
  mv "$TMP_DIR" "$ARCHIVE"
  mkdir -p "$TMP_DIR"
fi

(
  NOW=$(date +%s)
  CUTOFF=$(( RETENTION_DAYS * 86400 ))
  for dir in "$PARENT"/tmp.archive.*; do
    [ -d "$dir" ] || continue
    case "$dir" in
      */auto_login/tmp.archive.*) ;;
      *) continue ;;
    esac
    AGE=$(( NOW - $(stat -c %Y "$dir" 2>/dev/null || echo "$NOW") ))
    if [ "$AGE" -ge "$CUTOFF" ]; then
      find "$dir" -type f -name '*.png' -delete 2>/dev/null
      find "$dir" -type d -empty -delete 2>/dev/null
    fi
  done
) >/dev/null 2>&1 &

exit 0
