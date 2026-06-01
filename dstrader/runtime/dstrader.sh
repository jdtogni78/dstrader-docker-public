#!/bin/bash

cd "$(dirname "$0")"
. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh

logInfo "[DAILY RUN] Started..."
cd ${DSTRADER_DIR}/${RUNTIME}

$DSTRADER_DIR/opt/encr_files.sh decrypt
# JAR ships from the dstrader-secrets companion (proprietary bytecode, not
# public-safe). Override with DSTRADER_SECRETS_DIR.
DSTRADER_JAR="${DSTRADER_SECRETS_DIR:-/root/dstrader-secrets}/jars/DSTrader.jar"
RUN_DSTRADER="java -Dlog4j.configurationFile=log4j2.xml -jar $DSTRADER_JAR"

# skipping, using API instead
function daily_run_from_json() {
  logInfo "[DAILY RUN] Launching DSTrader for portfolios: $(ls ${DSTRADER_DIR}/${RUNTIME}/portfolios/port*.json)"
  for portfolio in ${DSTRADER_DIR}/${RUNTIME}/portfolios/port*.json; do
    [[ -e "${portfolio}" ]] || break
    logInfo "[DAILY RUN] Launching DSTrader for ${portfolio}..."
    $RUN_DSTRADER "${portfolio}" "${RUNTIME}" "${TWS_PORT}"
    sleep 5
  done
}

logInfo "[DAILY RUN] Launching DSTrader for API..."
$RUN_DSTRADER "API" "${RUNTIME}" "${TWS_PORT}"
sleep 5

daily_run_from_json

$DSTRADER_DIR/opt/encr_files.sh clear

logInfo "[DAILY RUN] Ended..."
