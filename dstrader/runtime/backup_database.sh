#!/usr/bin/env bash
. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh
. $DSTRADER_DIR/opt/encr_files_lib.sh

setLogger "Backup"
logInfo "###############"
logInfo "Backup"
logInfo "###############"

$DSTRADER_DIR/runtime/wait_for_db.sh

BACKUP_DIR=${DSTRADER_DIR}/${RUNTIME}/backups
mkdir -p "$BACKUP_DIR"
cd "$BACKUP_DIR"
backup_file=${BACKUP_DIR}/db-backup-${RUNTIME}-$(date +%F).sql

logInfo "Backup database into $backup_file"
mysqldump --single-transaction --quick --lock-tables=false --column-statistics=FALSE --no-create-info \
  --user=${DB_USERNAME} --host=mariadb --port=3306 -p${DB_PASSWORD} \
  familyfund_${RUNTIME} | sed -e $'s/),(/),\\\n(/g' > $backup_file

logInfo "Encrypt $backup_file"
dstrader_encr "${backup_file}"

logInfo "Gzip ${backup_file}.encr"
gzip --force ${backup_file}.encr
