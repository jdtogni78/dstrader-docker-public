# shellcheck shell=bash
# Sourced by other scripts in local/ — loads operator-specific settings from
# local/local.env.sh (gitignored) if present. Idempotent; safe to source twice.
#
# Required env vars after sourcing (callers should validate the ones they use):
#   FFSERVER                   — production server FQDN or IP
#   REMOTE_USER                — login user on the production server
#   DSTRADER_ROOT              — checkout root on the production server (parent of dstrader-docker/)
#   FFSERVER_MAC               — only if calling wake_dstrader.sh
#   FFSERVER_BROADCAST         — only if calling wake_dstrader.sh
#   FAMFUN_DEV_PASSWORD        — stage famfun_dev DB user; consumed via start_dstrader.sh → compose
#   MARIADB_STAGE_ROOT_PASSWORD — stage MariaDB root pw; consumed via start_dstrader.sh → compose
#   FAMFUN_PROD_PASSWORD       — prod famfun_prod DB user; consumed by start_dstrader.sh → compose, deploy_ff.sh, backup.sh
#   MARIADB_PROD_ROOT_PASSWORD  — prod MariaDB root pw; consumed by start_dstrader.sh → compose, enable_binlog_prod.sh

_dstrader_env_file="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/local.env.sh"
if [ -f "$_dstrader_env_file" ]; then
    # shellcheck source=/dev/null
    source "$_dstrader_env_file"
fi
unset _dstrader_env_file

# Helper: assert a var is set + non-empty, else print a useful error and exit.
require_env() {
    local var="$1"
    if [ -z "${!var:-}" ]; then
        echo "ERROR: \$$var is not set." >&2
        echo "       Create local/local.env.sh from local/local.env.sh.example and set it." >&2
        exit 64
    fi
}
