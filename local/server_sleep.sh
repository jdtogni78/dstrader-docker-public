#!/bin/bash
# Runs on the trading server (not on dev). $HOME expands to the deploy user's home.

DSTRADER_DIR="${DSTRADER_DIR:-$HOME/dev/dstrader-docker/dstrader}"
sudo "${DSTRADER_DIR}/opt/wake_up.sh" 12 30