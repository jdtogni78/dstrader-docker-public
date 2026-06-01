#!/usr/bin/env bash

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh

logInfo "Waiting for mariadb "
while ! mysqladmin ping -h"mariadb" --silent; do
    sleep 1
    echo -n .
done
echo "done"
