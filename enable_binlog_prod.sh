#!/bin/bash
# Script to enable MySQL binary logging on production.
# Reads MARIADB_PROD_ROOT_PASSWORD from local/local.env.sh (gitignored operator
# config); see local/local.env.sh.example. Override by exporting it inline.

set -e

# shellcheck source=local/_load_env.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/local/_load_env.sh"
: "${MARIADB_PROD_ROOT_PASSWORD:?MARIADB_PROD_ROOT_PASSWORD not set — see local/local.env.sh.example}"
MARIADB_ROOT_PASSWORD="$MARIADB_PROD_ROOT_PASSWORD"

echo "========================================"
echo "Enabling MySQL Binary Logging (binlog)"
echo "========================================"
echo ""

echo "1. Copying binlog config to production server..."
scp mariadb-binlog.cnf dstrader:~/dev/dstrader-docker/
echo "   ✓ Config file copied"
echo ""

echo "2. Updating docker-compose.prod.yml on server..."
scp docker-compose.prod.yml dstrader:~/dev/dstrader-docker/
echo "   ✓ Docker compose file updated"
echo ""

echo "3. Restarting MariaDB container to apply binlog config..."
ssh dstrader "cd ~/dev && docker --context rootless restart db"
echo "   ✓ Container restarted"
echo ""

echo "4. Waiting for MariaDB to be ready..."
sleep 5
echo "   ✓ Ready"
echo ""

echo "5. Verifying binlog is enabled..."
ssh dstrader "docker --context rootless exec db mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e 'SHOW VARIABLES LIKE \"log_bin\";'"
echo ""

echo "6. Checking binlog files..."
ssh dstrader "docker --context rootless exec db mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e 'SHOW BINARY LOGS;'"
echo ""

echo "========================================"
echo "Binary Logging Setup Complete!"
echo ""
echo "Binlog files location (in container): /var/lib/mysql/mysql-bin.*"
echo "Binlog files location (on host): ~/dev/datadir_prod/mysql-bin.*"
echo ""
echo "Useful commands:"
echo "  - View current binlog: SHOW MASTER STATUS;"
echo "  - List all binlogs: SHOW BINARY LOGS;"
echo "  - View binlog events: SHOW BINLOG EVENTS IN 'mysql-bin.000001';"
echo "  - Purge old binlogs: PURGE BINARY LOGS BEFORE '2026-01-10';"
echo ""
echo "To recover deleted data:"
echo "  mysqlbinlog mysql-bin.000001 | mysql -uroot -p"
echo "========================================"
