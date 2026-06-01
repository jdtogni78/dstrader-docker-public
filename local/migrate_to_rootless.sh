#!/bin/bash
# Migration script to convert from root Docker to rootless Docker
# This script must be run on the production server (configure FFSERVER in local/local.env.sh)

set -e  # Exit on error

# shellcheck source=_load_env.sh
source "$(cd "$(dirname "$0")" && pwd)/_load_env.sh"
require_env FFSERVER
require_env REMOTE_USER

echo "=== Rootless Docker Migration Script ==="
echo "This script will:"
echo "  1. Stop all Docker containers"
echo "  2. Convert database files from UID 999 to UID 100998"
echo "  3. Ensure FamilyFund app is owned by dockeruser (UID 100999)"
echo "  4. Restart containers using rootless Docker"
echo ""
read -p "Are you ready to proceed? (yes/no): " confirm

if [ "$confirm" != "yes" ]; then
  echo "Migration cancelled."
  exit 0
fi

echo ""
echo "=== Step 1: Stopping all containers ==="
docker stop $(docker ps -aq) 2>/dev/null || true
docker rm $(docker ps -aq) 2>/dev/null || true

echo ""
echo "=== Step 2: Converting database ownership ==="
echo "Converting /home/${REMOTE_USER}/dev/datadir_prod from UID 999 to UID 100998..."
if [ -d /home/${REMOTE_USER}/dev/datadir_prod ]; then
  # Show current ownership
  echo "Current ownership:"
  ls -ld /home/${REMOTE_USER}/dev/datadir_prod
  ls -l /home/${REMOTE_USER}/dev/datadir_prod | head -5

  # Convert ownership
  sudo chown -R 100998:100998 /home/${REMOTE_USER}/dev/datadir_prod

  # Verify conversion
  echo "New ownership:"
  ls -ld /home/${REMOTE_USER}/dev/datadir_prod
  ls -l /home/${REMOTE_USER}/dev/datadir_prod | head -5
else
  echo "ERROR: /home/${REMOTE_USER}/dev/datadir_prod not found!"
  exit 1
fi

echo ""
echo "=== Step 3: Ensuring FamilyFund app ownership ==="
echo "Setting ownership to dockeruser (UID 100999)..."
sudo chown -R 100999:100999 /home/${REMOTE_USER}/dev/FamilyFund/app1/family-fund-app/

echo ""
echo "=== Step 4: Verifying rootless Docker is available ==="
if docker --context rootless info >/dev/null 2>&1; then
  echo "✓ Rootless Docker context is available"
else
  echo "ERROR: Rootless Docker context not found!"
  echo "Please set up rootless Docker first."
  exit 1
fi

echo ""
echo "=== Migration Complete! ==="
echo ""
echo "Next steps:"
echo "  1. Test FamilyFund: cd ~/dev && ./run_familyfund.sh prod"
echo "  2. Test DSTrader: Use start_dstrader.sh"
echo ""
echo "All containers are now ready to run with rootless Docker."
