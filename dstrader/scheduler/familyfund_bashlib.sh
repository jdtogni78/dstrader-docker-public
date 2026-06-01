#!/usr/bin/env bash

export FF_API_URL=localhost:${FF_PORT}/api

function ff_log() {
  echo "FF $*"
}

# FamilyFund API auth (#82): the /api/* surface is auth:sanctum-protected and
# reference-data writes are system-admin-only. The scheduler authenticates as
# the system-admin service user via a Sanctum token in FF_SCHEDULER_API_TOKEN
# (injected from SOPS+age into the container/cron env at deploy). Populates the
# FF_AUTH curl-arg array; empty (header omitted) when the var is unset, so a
# pre-cutover env degrades to the old behaviour instead of erroring.
function ff_auth_args() {
  if [ -n "${FF_SCHEDULER_API_TOKEN:-}" ]; then
    FF_AUTH=(-H "Authorization: Bearer ${FF_SCHEDULER_API_TOKEN}")
  else
    FF_AUTH=()
    ff_log "[FamilyFund Lib] WARNING: FF_SCHEDULER_API_TOKEN unset — calls will 401 against the auth-locked API"
  fi
}

function ff_post() {
  API_PATH=$1
  API_DATA=$2
  ff_auth_args
  echo "FF Post $1: $2 (${FF_API_URL}/${API_PATH})"
  curl -v \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    "${FF_AUTH[@]}" \
    -X POST "${FF_API_URL}/${API_PATH}" \
    --data-raw "${API_DATA}"
}

function ff_get() {
  API_PATH=$1
  ff_auth_args
  echo "FF Get $1"
  curl \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    "${FF_AUTH[@]}" \
    -X GET "${FF_API_URL}/${API_PATH}"
}

function ff_artisan() {
  echo "FF Artisan $*"
  docker --context rootless exec familyfund php artisan $*
}

function ff_report() {
  ID=$1
  TYPE=${2:-ADM}
  DATE=${3:-$(date +%Y-%m-01)}
  ff_post fund_reports "{\"fund_id\": ${ID}, \"type\": \"${TYPE}\", \"as_of\": \"${DATE}\"}"
}

ff_log "[FamilyFund Lib] PORT: ${FF_PORT}"
ff_log "[FamilyFund Lib] API_URL: ${FF_API_URL}"