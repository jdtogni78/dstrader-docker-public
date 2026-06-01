#!/bin/bash

export RUNTIME=$1
export DSTRADER_DIR=/root/dstrader

if [ "$RUNTIME" != "stage" ] && [ "$RUNTIME" != "prod" ]; then
  echo "$0 <stage|prod> <vnc password> <gpg mail>"
  echo RUNTIME "$RUNTIME" must be stage OR prod
  exit 2
fi

echo Show Env
env

echo Make executables

chmod -R 755 ${DSTRADER_DIR}/init.d/*
chmod -R 755 ${DSTRADER_DIR}/opt/*sh
chmod -R 755 ${DSTRADER_DIR}/runtime/*sh
chmod -R 755 ${DSTRADER_DIR}/scripts/*sh

CONFIG_FILE=~/dstrader_config.sh
echo Create $CONFIG_FILE

cat << 'EOF' >> $CONFIG_FILE.extra
# GPG identity for encryption of tws & email passwords
export GPG_EMAIL=docker@dev.local
export DISPLAY=:0
export DSTRADER_DIR=/root/dstrader

echo DSTrader Config: $TRADING_MODE $RUNTIME
EOF

cat $RUNTIME/config_template.sh $CONFIG_FILE.extra > $CONFIG_FILE

echo Import PGP encryption key

$DSTRADER_DIR/opt/import_keys.sh


# pyautogui needs Xauthority setup
echo >> /root/.Xauthority

echo Install silent scrot wrapper to avoid VNC blink during screen captures
$DSTRADER_DIR/scripts/install_scrot_wrapper.sh

