#!/bin/bash

function dstrader_env {
  export TRADING_MODE=$1
  export TWS_PORT=$2
  export RUNTIME=$3
}

dstrader_env paper 4002 stage
#dstrader_env live 7497 prod

# export SHUTDOWN_AFTER=1

# Gap Detection Configuration
export GAP_DETECT_ENABLED=true
# 60-day lookback so a short missed run (long weekend / vacation) self-heals on
# the next successful daily run. Longer outages still need the one-time backfill.
export GAP_DETECT_DAYS=60
export GAP_DETECT_EXCHANGE=NYSE
