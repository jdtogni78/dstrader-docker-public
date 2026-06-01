#!/usr/bin/env bash
. ~/dstrader_config.sh

echo Setup VNC Password

stty sane
read -s -p "VNC Password: " VNC_PASSWORD

if [ -z $VNC_PASSWORD ]; then
  logError "Password cannot be empty. Exiting..."
  exit 2
fi

mkdir -p ~/.vnc
x11vnc -storepasswd "$VNC_PASSWORD" ${DSTRADER_DIR}/../vnc/passwd > /dev/null
chmod 600 ${DSTRADER_DIR}/../vnc/passwd