#!/bin/bash
cd "$(dirname "$0")"

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh
. $DSTRADER_DIR/opt/pid_lib.sh

logInfo "## Cleanup auto_login/tmp (rotate + background prune, 7-day retention)"
$DSTRADER_DIR/runtime/cleanup_tmp.sh 7 || true

logInfo "## Start TWS Started"
logInfo "Force Kill TWS if its running previously"
tws_pid=`cat ~/.tws_pid` 2> /dev/null
if [ ! -z $tws_pid ]; then
  kill_pid $tws_pid tws 2> /dev/null
fi

logInfo "Launching TWS"
/usr/local/bin/tws > /var/log/dstrader/tws.log 2>&1 &
tws_pid=$!
echo $tws_pid > ~/.tws_pid
logInfo "TWS PID=$tws_pid"

$DSTRADER_DIR/opt/encr_files.sh decrypt

logInfo "Launching AutoLogin (${TRADING_MODE})"
cd ${DSTRADER_DIR}/auto_login
python3 -u login.py ${TRADING_MODE} &
login_pid=$!
echo $login_pid > ~/.login_pid

# wait 20 min - 1200 seconds, so 1200/10 = 120
wait_pid "login" $login_pid 120
if is_running $login_pid; then
  kill_pid $tws_pid "tws"
  logErr "Failed to login, terminated tws"
fi
kill_pid $login_pid "login"

$DSTRADER_DIR/opt/encr_files.sh clear

logInfo "Launching Dialog Clicker"
cd ${DSTRADER_DIR}/auto_login
python3 -u runtime_dlgs.py ${TRADING_MODE} &
dlg_pid=$!
echo $dlg_pid > ~/.dlg_pid

logInfo "## Start TWS Ended"
