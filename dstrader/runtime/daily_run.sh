#!/bin/bash
cd "$(dirname "$0")"

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh
. $DSTRADER_DIR/opt/pid_lib.sh

setLogger "Daily Run"
$DSTRADER_DIR/runtime/wait_for_db.sh

logInfo "###############"
logInfo "Daily run start"
logInfo "###############"

./start_vnc.sh
./start_tws.sh

# forced termination mechanism, 15min
function force_termination() {
    logInfo "FORCING TERMINATION IN 30 MIN" && \
      sleep $((20*60)) && \
      logInfo "FORCING TERMINATION IN 10 MIN" && \
      sleep $((5*60)) && \
      logInfo "FORCING TERMINATION IN 5 MIN" && \
      sleep $((3*60)) && \
      logInfo "FORCING TERMINATION IN 2 MIN" && \
      sleep $((1*60)) && \
      logInfo "FORCING TERMINATION IN 1 MIN" && \
      sleep $((1*60)) && \
      logInfo "FORCING TERMINATION NOW" && \
      ./stop_tws.sh && \
      ./stop_vnc.sh
}

( force_termination ) &
end_pid=$!

logInfo "###############"
logInfo "DSTrader"
logInfo "###############"
./dstrader.sh

logInfo "###############"
logInfo "Asset Report"
logInfo "###############"
./asset_report.sh

# Check if we should keep running for debugging
if [ ! -z "$DSTRADER_KEEP_RUNNING" ]; then
  logInfo "###############"
  logInfo "DSTRADER_KEEP_RUNNING is set - keeping TWS/VNC running"
  logInfo "Press Ctrl+C to stop, or run: ssh dstrader 'pkill -f daily_run.sh'"
  logInfo "###############"

  # Stop forced termination since we're staying up
  kill_pid $end_pid end

  # Wait indefinitely (or until manual interrupt)
  while true; do
    sleep 60
  done
else
  logInfo "Shutting down services"
  ./stop_tws.sh
  ./stop_vnc.sh

  # stop forced termination as wasnt needed
  kill_pid $end_pid end
fi
$DSTRADER_DIR/opt/encr_files.sh clear

logInfo "###############"
logInfo "Daily run end"
logInfo "###############"

if [ ! -z "$SHUTDOWN_AFTER" ]; then
  # allow some time for intervention while managing the machine
  logInfo "Wait for 3 minutes before shutdown"
  sleep $((3*60))

  logInfo "Shutting down computer"
  sudo shutdown -h now
fi
