#!/bin/bash

# shellcheck source=_load_env.sh
source "$(cd "$(dirname "$0")" && pwd)/_load_env.sh"
require_env FFSERVER
require_env REMOTE_USER
require_env FAMFUN_PROD_PASSWORD

# shellcheck source=deploy_log.sh
source "$(cd "$(dirname "$0")" && pwd)/deploy_log.sh"
deploy_log_start familyfund "${HOME}/dev/FamilyFund" || exit $?

echo "=== Backing up database before deploy ==="
ssh "${REMOTE_USER}@${FFSERVER}" -t "
  if docker --context rootless ps --format '{{.Names}}' | grep -q '^db$'; then
    backup_file=~/dev/dstrader-docker/prod/backups/db-backup-predeploy-\$(date +%F-%H%M%S).sql
    mkdir -p ~/dev/dstrader-docker/prod/backups
    docker --context rootless exec db mariadb-dump --single-transaction --quick --lock-tables=false \
      --user=famfun_prod -p'${FAMFUN_PROD_PASSWORD}' familyfund_prod > \$backup_file
    if [ -s \"\$backup_file\" ]; then
      echo \"Backup saved: \$backup_file\"
    else
      echo \"ERROR: Backup failed or empty\"
      exit 1
    fi
  else
    echo 'ERROR: db container not running'
    exit 1
  fi
"

echo "=== Backing up emails and attachments before deploy ==="
ssh "${REMOTE_USER}@${FFSERVER}" -t "
  backup_dir=~/dev/dstrader-docker/prod/backups/storage-\$(date +%F-%H%M%S)
  mkdir -p \$backup_dir
  storage_path=~/dev/FamilyFund/app1/family-fund-app/storage/app/private
  if [ -d \$storage_path ]; then
    cp -r \$storage_path/* \$backup_dir/ 2>/dev/null || true
    count=\$(find \$backup_dir -name '*.json' 2>/dev/null | wc -l)
    echo \"Storage backup saved: \$backup_dir (\$count email files)\"
  else
    echo \"No private storage found, skipping backup\"
  fi
"

echo "=== Building frontend assets ==="
cd ~/dev/FamilyFund/app1/family-fund-app && npm run build
if [ $? -ne 0 ]; then
  echo "ERROR: npm build failed"
  exit 1
fi

echo "=== Deploying FamilyFund ==="
ssh "${REMOTE_USER}@${FFSERVER}" -t "eval \`ssh-agent -s\`; ssh-add; sudo chown ${REMOTE_USER}:${REMOTE_USER} ~/dev/FamilyFund/app1/family-fund-app/ -R"
rsync -avc \
    --exclude='.git' --exclude='.DS_Store' \
    --exclude='.claude' --exclude='.idea' --exclude='*.iml' \
    --exclude='__pycache__' --exclude='.env' \
    --exclude='logs' --exclude='backups' --exclude='local' --exclude='out' \
    --exclude='datadir' --exclude='datadir_prod' --exclude='tests' \
    --exclude='storage/app/private' --exclude='storage/app/emails' \
    ~/dev/FamilyFund/app1/ "${REMOTE_USER}@${FFSERVER}:~/dev/FamilyFund/app1/"
rsync -avc ~/dev/dstrader-docker/docker-compose*.yml "${REMOTE_USER}@${FFSERVER}:~/dev/dstrader-docker/"
ssh "${REMOTE_USER}@${FFSERVER}" -t "eval \`ssh-agent -s\`; ssh-add; sudo chown dockeruser:dockeruser ~/dev/FamilyFund/app1/family-fund-app/ -R"

echo "=== Restarting familyfund ==="
ssh "${REMOTE_USER}@${FFSERVER}" -t "cd ~/dev && ./run_familyfund.sh prod"

echo "=== Waiting for containers to be ready ==="
sleep 5

echo "=== Running migrations ==="
ssh "${REMOTE_USER}@${FFSERVER}" -t "
  if docker --context rootless ps --format '{{.Names}}' | grep -q '^familyfund$'; then
    docker --context rootless exec familyfund php artisan migrate --force
  else
    echo 'ERROR: familyfund container not running'
    exit 1
  fi
"

echo "=== Clearing caches ==="
ssh "${REMOTE_USER}@${FFSERVER}" -t "docker --context rootless exec familyfund php artisan optimize:clear"

echo "=== Deploy complete ==="
