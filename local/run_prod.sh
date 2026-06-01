#!/bin/bash
# Run DSTrader prod exactly like cron does.
# Usage: ./local/run_prod.sh [extra env vars...]
# Examples:
#   ./local/run_prod.sh
#   DSTRADER_DONT_VALIDATE_TRADING_HOURS=true ./local/run_prod.sh
#   DSTRADER_KEEP_RUNNING=true DSTRADER_DONT_VALIDATE_TRADING_HOURS=true ./local/run_prod.sh

set -e

REMOTE=dstrader
# Expanded by the remote shell — leaves the dev-side script free of personal paths.
DSTRADER_DIR='$HOME/dev/dstrader-docker/dstrader'
DSTRADER_LOG=/var/log/dstrader/prod/daily_run.log

echo "==> Triggering prod run on $REMOTE (same env as cron)..."
echo "    DSTRADER_DONT_VALIDATE_TRADING_HOURS=${DSTRADER_DONT_VALIDATE_TRADING_HOURS:-}"
echo "    DSTRADER_KEEP_RUNNING=${DSTRADER_KEEP_RUNNING:-}"
echo "    DSTRADER_DONT_EXECUTE_ORDERS=${DSTRADER_DONT_EXECUTE_ORDERS:-}"
echo "    DSTRADER_DONT_RUN_STRATEGY=${DSTRADER_DONT_RUN_STRATEGY:-}"
echo ""

ssh "$REMOTE" "
  export DOCKER_HOST=unix:///run/user/1000/docker.sock
  export DSTRADER_DIR=$DSTRADER_DIR
  export DSTRADER_DONT_VALIDATE_TRADING_HOURS=${DSTRADER_DONT_VALIDATE_TRADING_HOURS:-}
  export DSTRADER_KEEP_RUNNING=${DSTRADER_KEEP_RUNNING:-}
  export DSTRADER_DONT_EXECUTE_ORDERS=${DSTRADER_DONT_EXECUTE_ORDERS:-}
  export DSTRADER_DONT_RUN_STRATEGY=${DSTRADER_DONT_RUN_STRATEGY:-}
  nohup \${DSTRADER_DIR}/runtime/start_dstrader.sh restart prod >> $DSTRADER_LOG 2>&1 &
  echo \"Started PID \$! — tailing log ($DSTRADER_LOG)...\"
  sleep 2
  tail -f $DSTRADER_LOG
"
