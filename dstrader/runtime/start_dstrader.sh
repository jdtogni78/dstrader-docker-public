#!/bin/bash -e

# DSTRADER_ROOT defaults to $HOME/dev so this works for any operator under whose
# account the container/cron runs. Override by exporting DSTRADER_ROOT before
# invocation if the checkout lives elsewhere.
DSTRADER_ROOT="${DSTRADER_ROOT:-$HOME/dev}"
cd "$DSTRADER_ROOT"

DSTRADER_DIR="$DSTRADER_ROOT/dstrader-docker/dstrader"
export ACTION=$1
export RUNTIME=$2
# move away to use reminder in docker compose
shift 2

# Load operator settings (DB passwords, etc.) and map per-RUNTIME vars to the
# names docker-compose.{stage,prod}.yml expect. The compose files reference
# ${MARIADB_PASSWORD} / ${MARIADB_ROOT_PASSWORD} / ${DB_PASSWORD} via ${VAR:?…}
# so missing values fail loudly here instead of silently shipping the wrong pw.
# shellcheck source=../../local/_load_env.sh
source "$DSTRADER_ROOT/dstrader-docker/local/_load_env.sh"
case "$RUNTIME" in
  stage)
    : "${FAMFUN_DEV_PASSWORD:?FAMFUN_DEV_PASSWORD not set — see local/local.env.sh.example}"
    : "${MARIADB_STAGE_ROOT_PASSWORD:?MARIADB_STAGE_ROOT_PASSWORD not set — see local/local.env.sh.example}"
    export MARIADB_PASSWORD="$FAMFUN_DEV_PASSWORD"
    export MARIADB_ROOT_PASSWORD="$MARIADB_STAGE_ROOT_PASSWORD"
    # docker-compose.stage.yml sets DB_USERNAME=root, so DB_PASSWORD == root pw.
    export DB_PASSWORD="$MARIADB_STAGE_ROOT_PASSWORD"
    ;;
  prod)
    : "${FAMFUN_PROD_PASSWORD:?FAMFUN_PROD_PASSWORD not set — see local/local.env.sh.example}"
    : "${MARIADB_PROD_ROOT_PASSWORD:?MARIADB_PROD_ROOT_PASSWORD not set — see local/local.env.sh.example}"
    export MARIADB_PASSWORD="$FAMFUN_PROD_PASSWORD"
    export MARIADB_ROOT_PASSWORD="$MARIADB_PROD_ROOT_PASSWORD"
    # docker-compose.prod.yml sets DB_USERNAME=famfun_prod, so DB_PASSWORD == famfun pw.
    export DB_PASSWORD="$FAMFUN_PROD_PASSWORD"
    ;;
  *)
    echo "ERROR: RUNTIME must be 'stage' or 'prod' (got '$RUNTIME')" >&2
    exit 1
    ;;
esac

echo "RUNTIME=$RUNTIME"
echo "DSTRADER_DIR=$DSTRADER_DIR"
echo "DSTRADER_DONT_EXECUTE_ORDERS=$DSTRADER_DONT_EXECUTE_ORDERS"
echo "DSTRADER_DONT_RUN_STRATEGY=$DSTRADER_DONT_RUN_STRATEGY"
echo "DSTRADER_DONT_VALIDATE_TRADING_HOURS=$DSTRADER_DONT_VALIDATE_TRADING_HOURS"
pwd
id
which docker

# Use project name to isolate stage/prod environments
PROJECT="dstrader-${RUNTIME}"
CMD="docker --context rootless compose -p ${PROJECT} -f docker-compose.yml -f docker-compose.${RUNTIME}.yml"
echo "CMD=$CMD $ACTION $*"

# Kill all known containers (old naming + new project naming)
kill_all_containers() {
  echo "Killing all known dstrader containers..."
  # Old-style container names
  docker --context rootless rm -f dstrader db familyfund mail quickchart 2>/dev/null || true
  # Project-style container names (stage)
  docker --context rootless rm -f dstrader-stage-dstrader-1 dstrader-stage-mariadb-1 dstrader-stage-familyfund-1 dstrader-stage-mailhog-1 dstrader-stage-quickchart-1 2>/dev/null || true
  # Project-style container names (prod)
  docker --context rootless rm -f dstrader-prod-dstrader-1 dstrader-prod-mariadb-1 dstrader-prod-familyfund-1 dstrader-prod-mailhog-1 dstrader-prod-quickchart-1 2>/dev/null || true
  # Clean up any orphaned containers in Created/Exited state
  docker --context rootless container prune -f 2>/dev/null || true
}

case "$ACTION" in
  start)
    echo -n "Starting DSTrader compose"
    ${CMD} up $*
    echo "."
    ;;
  stop)
    echo -n "Stopping DSTrader compose"
    ${CMD} down $*
    echo "."

    echo Moving logs: $DSTRADER_DIR/$RUNTIME/logs/ /var/log/dstrader/$RUNTIME/
    mv $DSTRADER_DIR/$RUNTIME/logs/* /var/log/dstrader/$RUNTIME/
    ;;
  restart)
    # Run port cleanup script to ensure clean start
    echo "Cleaning up port conflicts..."
    bash ${DSTRADER_DIR}/../local/kill_port_conflicts.sh

    echo "Starting containers..."
    ${CMD} up $*
    ;;
  *)
  echo "Usage: $0 {start|stop|restart} {stage|prod}"
  exit 1
esac

exit 0