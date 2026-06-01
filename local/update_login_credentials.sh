#!/usr/bin/env bash

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh
. bashlib.sh

stty sane
read -p "TWS User:   " TWS_USER
read -s -p "TWS Password:   " TWS_PASSWORD

if [ -z $TWS_USER ]; then
  logError "User cannot be empty. Exiting..."
  exit 1
fi

if [ -z $TWS_PASSWORD ]; then
  logError "Password cannot be empty. Exiting..."
  exit 2
fi

update_login_credentials "$TWS_USER" "$TWS_PASSWORD"

# SOPS+age: encrypt the plaintext to a committable blob LOCALLY (the host holds the
# age key). No server round-trip, no scp, and no private key in the repo. The
# plaintext stays git-ignored; commit only the resulting secrets/<runtime>/*.sops.
cd "${DSTRADER_DIR}/${RUNTIME}"
SECRETS_BACKEND=sops "${DSTRADER_DIR}/opt/encr_files.sh" encrypt

echo "Wrote ${DSTRADER_DIR}/secrets/${RUNTIME}/auto_login.properties.sops (encrypted)."
echo "Commit it:  git add secrets/${RUNTIME}/auto_login.properties.sops && git commit"
