#!/usr/bin/env bash

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh
. bashlib.sh

stty sane
read -p "GPG Password:   " GPG_PASSWORD

if [ -z $GPG_PASSWORD ]; then
  logError "$0 'gpg pw'"
  exit -1
fi

export_gpg_keys "$GPG_PASSWORD"
