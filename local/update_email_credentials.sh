#!/usr/bin/env bash

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh
. bashlib.sh

stty sane
read -s -p "Email Password: " EMAIL_PASSWORD

if [ -z $EMAIL_PASSWORD ]; then
  logError "$0 'email pw' 'tws pw'"
  exit 1
fi

expand_email_template "$EMAIL_PASSWORD"

$DSTRADER_DIR/opt/encr_files.sh encrypt
