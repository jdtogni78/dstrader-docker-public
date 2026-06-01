#!/bin/bash
# backups

export BACKUP_DIR=$DSTRADER_DIR/backups
function backup_docker {
  IMAGE=$1
  DATE=$(date +%Y%m)
  if [ ! -f ${BACKUP_DIR}/docker-${IMAGE}_${DATE}.tgz ]; then
    echo "Backing up docker image ${IMAGE} for ${DATE}"
    docker --context rootless image save ${IMAGE} | gzip -9 > ${BACKUP_DIR}/docker-${IMAGE}_${DATE}.tgz
  fi
}

echo "Backup start $(date)"
# BACKUP_OWNER = the unix user whose home + crontab gets archived. Defaults to
# whoever's running this script (typically root via cron); override via env.
BACKUP_OWNER="${BACKUP_OWNER:-${SUDO_USER:-$USER}}"
BACKUP_HOME="${BACKUP_HOME:-/home/${BACKUP_OWNER}}"

echo "Backing up crontabs at ${DSTRADER_DIR}/backup"
crontab -l > ${BACKUP_DIR}/crontab.root
crontab -l -u "${BACKUP_OWNER}" > "${BACKUP_DIR}/crontab.${BACKUP_OWNER}"

SERVER_DIR=/mnt/backup/dstrader_server
echo "Backup /home";     rsync -a "${BACKUP_HOME}/" "${SERVER_DIR}/home/${BACKUP_OWNER}/"
echo "Backup /var/logs"; rsync -a /var/log/ ${SERVER_DIR}/var/log/
echo "Backup /etc";      rsync -a /etc/ ${SERVER_DIR}/etc/

# once per month (if file doesnt exists), backup docker images
backup_docker dev-dstrader
backup_docker dev-familyfund

# Database backup (works without dstrader container)
echo "Backup database"
RUNTIME=prod
DB_BACKUP_DIR=${DSTRADER_DIR}/${RUNTIME}/backups
mkdir -p "$DB_BACKUP_DIR"
backup_file=${DB_BACKUP_DIR}/db-backup-${RUNTIME}-$(date +%F).sql

# Check if db container is running
if docker --context rootless ps --format '{{.Names}}' | grep -q '^db$'; then
  # Dump database via docker exec
  # Pull the prod DB password from env (set FAMFUN_PROD_PASSWORD before invoking
  # this script via systemd/cron). Migration target: load via SOPS once #11 lands.
  : "${FAMFUN_PROD_PASSWORD:?FAMFUN_PROD_PASSWORD must be set for the DB dump}"
  docker --context rootless exec db mariadb-dump --single-transaction --quick --lock-tables=false \
    --no-create-info --user=famfun_prod -p"${FAMFUN_PROD_PASSWORD}" familyfund_prod > $backup_file

  if [ -f "$backup_file" ] && [ -s "$backup_file" ]; then
    echo "Encrypt backup"
    gpg --batch --yes --trust-model always \
      -o ${backup_file}.encr -e -r "docker@dev.local" "$backup_file"

    # Securely remove unencrypted file
    shred -un 3 "$backup_file" 2>/dev/null || rm -f "$backup_file"

    echo "Gzip backup"
    gzip --force ${backup_file}.encr

    echo "DB backup complete: ${backup_file}.encr.gz"
  else
    echo "ERROR: DB dump failed or empty"
  fi
else
  echo "WARNING: db container not running, skipping DB backup"
fi

# Email and attachments backup (via docker to handle permissions)
echo "Backup emails and attachments"
STORAGE_BACKUP_DIR=${DB_BACKUP_DIR}/storage-$(date +%F)
mkdir -p "$STORAGE_BACKUP_DIR"

if docker --context rootless ps --format '{{.Names}}' | grep -q '^familyfund$'; then
  # Create tarball inside container and extract to backup dir
  docker --context rootless exec familyfund tar -cf - -C /app/storage/app/private . 2>/dev/null | \
    tar -xf - -C "$STORAGE_BACKUP_DIR" 2>/dev/null

  email_count=$(find "$STORAGE_BACKUP_DIR" -name '*.json' 2>/dev/null | wc -l)
  if [ "$email_count" -gt 0 ]; then
    echo "Email backup complete: $STORAGE_BACKUP_DIR ($email_count email files)"
  else
    echo "WARNING: No email files found in backup"
  fi
else
  echo "WARNING: familyfund container not running, skipping email backup"
fi

echo Backup end $(date)