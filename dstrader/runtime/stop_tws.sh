#!/bin/bash
cd "$(dirname "$0")"

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/pid_lib.sh

$DSTRADER_DIR/opt/encr_files.sh decrypt

cd ${DSTRADER_DIR}/auto_login
python3 -u logout.py &
logout_pid=$!

tws_pid=`cat ~/.tws_pid`
dlg_pid=`cat ~/.dlg_pid`

wait_pid "logout" $tws_pid 6

kill_pid $tws_pid "tws"
kill_pid $logout_pid "logout"
kill_pid $dlg_pid "dlg"

$DSTRADER_DIR/opt/encr_files.sh clear
