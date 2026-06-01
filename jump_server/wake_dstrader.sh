#!/bin/bash
# Wake the production trading server via Wake-on-LAN.
# Runs every minute from the jump-server crontab (see ./cron_root).
#
# Required env (set in $HOME/wake_dstrader.env on the jump server, or
# directly in the crontab):
#   DSTRADER_MAC           - server NIC MAC address (e.g. AA:BB:CC:DD:EE:FF)
# Optional:
#   DSTRADER_PROCESS_NAME  - sshd: <name> filter; defaults to "dstrader"
#
# Mirrors the env-driven pattern in local/wake_dstrader.sh — keeps the prod
# MAC out of tracked files.

set -euo pipefail

_env_file="$HOME/wake_dstrader.env"
if [ -f "$_env_file" ]; then
    # shellcheck source=/dev/null
    source "$_env_file"
fi

: "${DSTRADER_MAC:?DSTRADER_MAC must be set (e.g. in \$HOME/wake_dstrader.env or the crontab)}"
process_name="${DSTRADER_PROCESS_NAME:-dstrader}"

wake_dstrader() {
    if ps aux | grep -q "[s]shd: $process_name"; then
        /usr/bin/wakeonlan "$DSTRADER_MAC"
    fi
}

sleept=15
for i in {1..4}; do
    wake_dstrader
    sleep "$sleept"
done
