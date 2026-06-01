#!/bin/bash
# setup_deploy_sudoers.sh — one-time install of NOPASSWD sudo rules so
# deploy_dstrader.sh and deploy_ff.sh can chown non-interactively.
#
# Without this, each deploy prompts for sudo password twice (pre- and
# post-rsync chown). With this, the deploys run end-to-end without prompts.
#
# You will be prompted ONCE for your sudo password on prod — to install the
# sudoers file itself. After that, the narrow chown rules listed below run
# without a password.
#
# To remove: ssh dstrader "sudo rm /etc/sudoers.d/${REMOTE_USER}-deploy-chown"

set -euo pipefail

# shellcheck source=_load_env.sh
source "$(cd "$(dirname "$0")" && pwd)/_load_env.sh"
require_env FFSERVER
require_env REMOTE_USER

SUDOERS_PATH="/etc/sudoers.d/${REMOTE_USER}-deploy-chown"

# Sudoers rules: exact path + arg match. Colons escaped per sudoers(5).
# Keep this list as narrow as possible — anything broader expands sudo powers.
read -r -d '' SUDOERS_CONTENT <<SUDOERS || true
# Managed by local/setup_deploy_sudoers.sh — do not edit by hand.
# Allows ${REMOTE_USER} to run the specific chown commands issued by
# deploy_dstrader.sh and deploy_ff.sh without a password prompt.
${REMOTE_USER} ALL=(root) NOPASSWD: /usr/bin/chown ${REMOTE_USER}\\:${REMOTE_USER} /home/${REMOTE_USER}/dev/dstrader-docker/ -R
${REMOTE_USER} ALL=(root) NOPASSWD: /usr/bin/chown dockeruser\\:dockeruser /home/${REMOTE_USER}/dev/dstrader-docker/ -R
${REMOTE_USER} ALL=(root) NOPASSWD: /usr/bin/chown ${REMOTE_USER}\\:${REMOTE_USER} /home/${REMOTE_USER}/dev/FamilyFund/app1/family-fund-app/ -R
${REMOTE_USER} ALL=(root) NOPASSWD: /usr/bin/chown dockeruser\\:dockeruser /home/${REMOTE_USER}/dev/FamilyFund/app1/family-fund-app/ -R
SUDOERS

local_tmp="$(mktemp -t deploy-chown-sudoers.XXXXXX)"
trap 'rm -f "$local_tmp"' EXIT
printf '%s\n' "$SUDOERS_CONTENT" > "$local_tmp"

remote_tmp="/tmp/deploy-chown-sudoers.$$"

echo "=== Target: ${REMOTE_USER}@${FFSERVER}:${SUDOERS_PATH} ==="
echo ""
echo "=== Proposed content ==="
cat "$local_tmp"
echo ""

echo "=== Uploading to ${FFSERVER}:${remote_tmp} ==="
scp -q "$local_tmp" "${REMOTE_USER}@${FFSERVER}:${remote_tmp}"

echo "=== Installing (sudo password required once) ==="
# -tt forces pseudo-TTY so sudo can prompt. Validate, install 0440 root:root, cleanup.
ssh -tt "${REMOTE_USER}@${FFSERVER}" "
  set -e
  sudo visudo -cf ${remote_tmp}
  sudo install -m 0440 -o root -g root ${remote_tmp} ${SUDOERS_PATH}
  rm -f ${remote_tmp}
  echo '--- Installed ${SUDOERS_PATH} ---'
  echo '--- Verifying passwordless chown ---'
  sudo -n chown ${REMOTE_USER}:${REMOTE_USER} /home/${REMOTE_USER}/dev/dstrader-docker/ -R && echo 'OK: dstrader-docker chown ${REMOTE_USER}'
  sudo -n chown dockeruser:dockeruser /home/${REMOTE_USER}/dev/dstrader-docker/ -R && echo 'OK: dstrader-docker chown dockeruser'
"

echo ""
echo "=== Done. Deploys should now run without sudo prompts. ==="
