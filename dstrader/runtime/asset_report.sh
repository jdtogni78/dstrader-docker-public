#!/bin/bash

cd "$(dirname "$0")"
. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh
# JAR ships from the dstrader-secrets companion (proprietary bytecode, not
# public-safe). Override with DSTRADER_SECRETS_DIR.
DSTRADER_JAR="${DSTRADER_SECRETS_DIR:-/root/dstrader-secrets}/jars/DSTrader.jar"
RUN_REPORT="java -Dlog4j.configurationFile=log4j2.xml -cp $DSTRADER_JAR com.dotstar.dstrader.AssetReportRun"
SLEEP=5

logInfo "[ASSET REPORT] Started..."
cd ${DSTRADER_DIR}/${RUNTIME}

$DSTRADER_DIR/opt/encr_files.sh decrypt

function asset_report_from_json() {
    mode=$1
    logInfo "[ASSET REPORT] Launching DSTrader for portfolios: $(ls ${DSTRADER_DIR}/${RUNTIME}/portfolios/port*.json)"
    for portfolio in ${DSTRADER_DIR}/${RUNTIME}/portfolios/port*.json; do
        [[ -e "${portfolio}" ]] || break
        logInfo "[ASSET REPORT] Launching DSTrader for ${portfolio}..."
        $RUN_REPORT today ${mode} "${portfolio}" "${RUNTIME}" "${TWS_PORT}"
        sleep 5
    done
}

# Gap detection and backfill (runs before daily reports)
if [ "${GAP_DETECT_ENABLED:-true}" = "true" ]; then
    logInfo "[GAP DETECTION] Running gap detection and backfill..."
    GAP_DAYS=${GAP_DETECT_DAYS:-60}
    GAP_EXCHANGE=${GAP_DETECT_EXCHANGE:-NYSE}
    logInfo "[GAP DETECTION] Parameters: days=${GAP_DAYS}, exchange=${GAP_EXCHANGE}"
    $RUN_REPORT gaps "${RUNTIME}" "${GAP_DAYS}" "${GAP_EXCHANGE}" "${TWS_PORT}"
    logInfo "[GAP DETECTION] Completed"
    sleep ${SLEEP}
else
    logInfo "[GAP DETECTION] Skipped (GAP_DETECT_ENABLED=false)"
fi

logInfo "[ASSET REPORT] report positions of API..."
$RUN_REPORT today position "API" "${RUNTIME}" "${TWS_PORT}"
asset_report_from_json position

logInfo "[ASSET REPORT] sleep ${SLEEP}..."
sleep ${SLEEP}

logInfo "[ASSET REPORT] report prices of API..."
$RUN_REPORT today price    "API" "${RUNTIME}" "${TWS_PORT}"
asset_report_from_json price
#$RUN_REPORT history price price_portfolios/portfolio_GTIP.json prod 2020-12-01 2024-01-01 ${TWS_PORT}

logInfo "[ASSET REPORT] sleep ${SLEEP}..."
sleep ${SLEEP}

$DSTRADER_DIR/opt/encr_files.sh clear


logInfo "[ASSET REPORT] Ended..."
