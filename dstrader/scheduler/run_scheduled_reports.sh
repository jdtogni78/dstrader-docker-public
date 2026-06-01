#!/usr/bin/env bash

cd "$(dirname "$0")"

export FF_PORT=$1

. familyfund_bashlib.sh

ff_post schedule_jobs ""
echo
ff_artisan queue:work --stop-when-empty
