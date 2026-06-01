#!/usr/bin/env bash

cd "$(dirname "$0")"

export FF_PORT=$1
TYPE=${2:-ADM}

. familyfund_bashlib.sh

# first of the month
DATE=$(date +%Y-%m-01)
DATA="{\"fund_id\": 2, \"type\": \"$TYPE\", \"as_of\": \"${DATE}\"}"

ff_post fund_reports "${DATA}"
ff_artisan queue:work --stop-when-empty
