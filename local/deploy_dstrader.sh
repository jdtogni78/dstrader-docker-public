#!/bin/bash

# shellcheck source=_load_env.sh
source "$(cd "$(dirname "$0")" && pwd)/_load_env.sh"
require_env FFSERVER
require_env REMOTE_USER

# shellcheck source=deploy_log.sh
source "$(cd "$(dirname "$0")" && pwd)/deploy_log.sh"
deploy_log_start dstrader-docker "${HOME}/dev/dstrader-docker" || exit $?

# rsync preserves times and fails (exit 23) when files on the remote are owned
# by a different user (e.g. dockeruser writing back screenshots in
# dstrader/auto_login/). Reclaim ownership to the deploy user so rsync can
# update metadata, then chown back to dockeruser at the end so containers
# retain write access. Mirrors the deploy_ff.sh pattern.
#
# NOTE: sudo requires a TTY/password. Run this script interactively from a
# terminal, or configure NOPASSWD sudo for `chown` on ~/dev/dstrader-docker/
# so it can run non-interactively (see setup_deploy_sudoers.sh).
echo "=== Pre-rsync: reclaiming ownership as ${REMOTE_USER} on ${FFSERVER} ==="
ssh "${REMOTE_USER}@${FFSERVER}" -t "eval \`ssh-agent -s\`; ssh-add; sudo chown ${REMOTE_USER}:${REMOTE_USER} ~/dev/dstrader-docker/ -R"

echo "=== Syncing dstrader-docker to ${FFSERVER} ==="
rsync -avc \
    --exclude='.git' --exclude='.DS_Store' \
    --exclude='.claude' --exclude='.idea' --exclude='*.iml' \
    --exclude='__pycache__' \
    --exclude='logs' --exclude='backups' --exclude='local' --exclude='out' \
    --exclude='datadir_dev' --exclude='datadir_prod' \
    ~/dev/dstrader-docker/ "${REMOTE_USER}@${FFSERVER}:~/dev/dstrader-docker/"
rsync_rc=$?

# Always restore container ownership even if rsync partially failed, so the
# running containers aren't left with the wrong uid on their writable files.
echo "=== Post-rsync: restoring dockeruser ownership on ${FFSERVER} ==="
ssh "${REMOTE_USER}@${FFSERVER}" -t "eval \`ssh-agent -s\`; ssh-add; sudo chown dockeruser:dockeruser ~/dev/dstrader-docker/ -R"
chown_rc=$?

if [ "$rsync_rc" -ne 0 ]; then
  echo "=== Deploy FAILED: rsync exited $rsync_rc ==="
  exit "$rsync_rc"
fi
if [ "$chown_rc" -ne 0 ]; then
  echo "=== Deploy FAILED: post-rsync chown exited $chown_rc (content synced but ownership may be wrong) ==="
  exit "$chown_rc"
fi

echo "=== Deploy complete ==="
