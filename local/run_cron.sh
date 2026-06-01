#!/bin/bash
# run_cron.sh - Trigger a DSTrader prod run exactly as cron would.
# Runs on the remote server, tails the log so you can monitor progress.
#
# Usage:
#   ./local/run_cron.sh
#   DSTRADER_DONT_VALIDATE_TRADING_HOURS=true ./local/run_cron.sh
#   DSTRADER_KEEP_RUNNING=true DSTRADER_DONT_VALIDATE_TRADING_HOURS=true ./local/run_cron.sh
#   DSTRADER_DONT_EXECUTE_ORDERS=true ./local/run_cron.sh

REMOTE=dstrader
# The remote shell expands ~ to the deploy user's home. DSTRADER_DIR is consumed
# by the script on the SERVER side, so leaving it unset locally is fine.
DSTRADER_DIR='$HOME/dev/dstrader-docker/dstrader'
DSTRADER_LOG=/var/log/dstrader/prod/daily_run.log

echo "==> Triggering prod run on $REMOTE (same env as cron)..."
echo "    DSTRADER_DONT_VALIDATE_TRADING_HOURS=${DSTRADER_DONT_VALIDATE_TRADING_HOURS:-<unset>}"
echo "    DSTRADER_KEEP_RUNNING=${DSTRADER_KEEP_RUNNING:-<unset>}"
echo "    DSTRADER_DONT_EXECUTE_ORDERS=${DSTRADER_DONT_EXECUTE_ORDERS:-<unset>}"
echo "    DSTRADER_DONT_RUN_STRATEGY=${DSTRADER_DONT_RUN_STRATEGY:-<unset>}"
echo ""

ssh "$REMOTE" bash <<EOF
  export DOCKER_HOST=unix:///run/user/1000/docker.sock
  export DSTRADER_DIR=$DSTRADER_DIR
  export DSTRADER_DONT_VALIDATE_TRADING_HOURS=${DSTRADER_DONT_VALIDATE_TRADING_HOURS:-}
  export DSTRADER_KEEP_RUNNING=${DSTRADER_KEEP_RUNNING:-}
  export DSTRADER_DONT_EXECUTE_ORDERS=${DSTRADER_DONT_EXECUTE_ORDERS:-}
  export DSTRADER_DONT_RUN_STRATEGY=${DSTRADER_DONT_RUN_STRATEGY:-}

  nohup \${DSTRADER_DIR}/runtime/start_dstrader.sh restart prod >> $DSTRADER_LOG 2>&1 &
  PID=\$!
  echo "Started PID \$PID — tailing log: $DSTRADER_LOG"
  sleep 3
  tail -f $DSTRADER_LOG
EOF
