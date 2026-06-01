#!/bin/bash
# Script to kill processes holding dstrader ports and restart Docker

PORTS=(1025 3001 3307 5901 8025)

echo "Checking for processes using dstrader ports..."
for PORT in "${PORTS[@]}"; do
    echo "=== Port $PORT ==="
    PIDS=$(lsof -ti :$PORT 2>/dev/null)
    if [ -n "$PIDS" ]; then
        echo "Found PIDs: $PIDS"
        for PID in $PIDS; do
            PROCESS=$(ps -p $PID -o comm= 2>/dev/null)
            echo "  PID $PID: $PROCESS"
            # Don't kill Docker-related processes - we'll handle containers via docker commands
            if [[ "$PROCESS" != "dockerd" && "$PROCESS" != "containerd" && "$PROCESS" != "rootlesskit" ]]; then
                echo "  Killing PID $PID..."
                kill -9 $PID 2>/dev/null || true
            else
                echo "  Skipping $PROCESS (Docker-related)"
            fi
        done
    else
        echo "  Port $PORT is free"
    fi
done

echo ""
echo "Stopping and removing all rootless Docker containers..."
docker --context rootless stop $(docker --context rootless ps -q) 2>/dev/null || true
docker --context rootless rm $(docker --context rootless ps -aq) 2>/dev/null || true

echo "Removing rootless Docker networks..."
docker --context rootless network prune -f 2>/dev/null || true

echo "Waiting for ports to be fully released..."
sleep 5

echo ""
echo "Verifying ports are free..."
for PORT in "${PORTS[@]}"; do
    if lsof -i :$PORT 2>/dev/null | grep -q LISTEN; then
        echo "WARNING: Port $PORT still in use!"
    else
        echo "✓ Port $PORT is free"
    fi
done

echo ""
echo "Cleanup complete. You can now start dstrader."
