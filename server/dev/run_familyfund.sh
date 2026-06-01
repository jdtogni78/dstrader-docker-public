#!/bin/bash

RUNTIME=${1:-stage}
SUBSET="mariadb familyfund trading-calendar"

# Fix ownership for file operations
sudo chown jdtogni:jdtogni ~/dev/FamilyFund/app1/family-fund-app/ -R

# Copy environment file for runtime
ENV_FILE=FamilyFund/app1/family-fund-app/.env.${RUNTIME}
TARGET_ENV=FamilyFund/app1/family-fund-app/.env
if [ -f "$ENV_FILE" ]; then
  echo "Copying $ENV_FILE to .env"
  cp "$ENV_FILE" "$TARGET_ENV"
else
  echo "WARNING: $ENV_FILE not found"
fi

# Restore ownership for docker
sudo chown dockeruser:dockeruser ~/dev/FamilyFund/app1/family-fund-app/ -R

# Use project name to match start_dstrader.sh
PROJECT="dstrader-${RUNTIME}"
CMD="docker --context rootless compose -p ${PROJECT} -f docker-compose.yml -f docker-compose.${RUNTIME}.yml"

# Stop and remove existing containers to avoid name conflicts
echo "Cleaning up existing containers..."
for container in db familyfund; do
  if docker --context rootless ps -a --format '{{.Names}}' | grep -q "^${container}$"; then
    echo "Removing existing container: ${container}"
    docker --context rootless stop ${container} 2>/dev/null || true
    docker --context rootless rm ${container} 2>/dev/null || true
  fi
done

echo $CMD up -d $SUBSET
$CMD up -d $SUBSET