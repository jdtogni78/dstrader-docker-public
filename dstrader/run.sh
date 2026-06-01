#!/usr/bin/env bash

/root/dstrader/install.sh ${RUNTIME}
. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh

${DSTRADER_DIR}/runtime/daily_run.sh

${DSTRADER_DIR}/runtime/backup_database.sh

#sleep 999999
