#!/bin/bash

cd "$(dirname "$0")"

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh

${DSTRADER_DIR}/init.d/xorg start
sleep 2

if [ -f ~/.vnc/passwd ]; then
  ${DSTRADER_DIR}/init.d/vnc start
else
  logInfo Will not launch VNC as there is no password.
fi