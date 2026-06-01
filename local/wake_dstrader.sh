#!/bin/bash

# Wake the production trading server via Wake-on-LAN.
# Required env (set in local/local.env.sh):
#   FFSERVER             - server IP / FQDN to ping after WoL
#   FFSERVER_MAC         - server NIC MAC address (e.g. AA:BB:CC:DD:EE:FF)
#   FFSERVER_BROADCAST   - subnet broadcast IP (e.g. 192.168.1.255)
# Uses the `dstrader` SSH alias for the post-wake SSH check.

# shellcheck source=_load_env.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_load_env.sh"
require_env FFSERVER
require_env FFSERVER_MAC
require_env FFSERVER_BROADCAST

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST_NAME="dstrader"

echo "Sending Wake-on-LAN magic packet to $FFSERVER_MAC..."
"$SCRIPT_DIR/wakeonlan.py" "$FFSERVER_MAC" "$FFSERVER_BROADCAST"

echo "Waiting for server to come online..."
echo "Monitoring $FFSERVER (timeout: 120 seconds)"

# Wait up to 2 minutes for server to respond to ping
TIMEOUT=120
ELAPSED=0
INTERVAL=2

while [ $ELAPSED -lt $TIMEOUT ]; do
    if ping -c 1 -W 1 "$FFSERVER" >/dev/null 2>&1; then
        echo "✓ Server is responding to ping after ${ELAPSED}s"

        # Give SSH daemon a few more seconds to start
        echo "Waiting for SSH daemon to be ready..."
        sleep 5

        # Test SSH connection via the configured alias
        if ssh -o ConnectTimeout=5 -o BatchMode=yes "$HOST_NAME" "echo 'SSH ready'" >/dev/null 2>&1; then
            echo "✓ SSH is ready on $HOST_NAME"
            echo "Trading server is fully online and ready!"
            exit 0
        else
            echo "⏳ Ping successful, waiting for SSH daemon..."
            sleep 5
        fi
    fi

    printf "."
    sleep $INTERVAL
    ELAPSED=$((ELAPSED + INTERVAL))
done

echo ""
echo "⚠️  Timeout waiting for server to respond (${TIMEOUT}s elapsed)"
echo "Server may still be booting. You can:"
echo "  - Wait a bit longer and try: ssh $HOST_NAME"
echo "  - Check manually: ping $FFSERVER"
exit 1
