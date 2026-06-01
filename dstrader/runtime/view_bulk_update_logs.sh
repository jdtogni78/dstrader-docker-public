#!/bin/bash
# Extract verbose bulk update logs from Laravel log

RUNTIME=${1:-prod}
LOG_FILE="/var/log/dstrader/${RUNTIME}/familyfund.log"

if [ ! -f "$LOG_FILE" ]; then
    echo "Log file not found: $LOG_FILE"
    echo "Checking docker logs instead..."
    docker logs familyfund 2>&1 | grep -A 5 -B 1 "insertHistorical" | tail -100
    exit 0
fi

echo "=== Latest insertHistorical operations from $LOG_FILE ==="
echo ""

# Extract the last 500 lines containing insertHistorical operations
grep "insertHistorical" "$LOG_FILE" | tail -500

echo ""
echo "=== Summary ==="
echo "Total insertHistorical calls: $(grep -c 'insertHistorical START' $LOG_FILE || echo 0)"
echo "Same value extends: $(grep -c 'SAME VALUE' $LOG_FILE || echo 0)"
echo "Value changes (splits): $(grep -c 'VALUE CHANGED' $LOG_FILE || echo 0)"
echo "New records created: $(grep -c 'Created new record' $LOG_FILE || echo 0)"
echo "Conflicts (exact timestamp): $(grep -c 'CONFLICT' $LOG_FILE || echo 0)"
