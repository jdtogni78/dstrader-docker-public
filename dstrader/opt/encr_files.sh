#!/bin/bash

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh
. $DSTRADER_DIR/opt/encr_files_lib.sh

# Secret backend: "sops" (SOPS+age, default — no private key in the repo) or
# "gpg" (legacy committed-key scheme, retained only until the prod cutover).
SECRETS_BACKEND="${SECRETS_BACKEND:-sops}"
logInfo "Secrets backend: ${SECRETS_BACKEND}"

case "$1" in
  setup)
    logInfo 'SOPS: set creds with local/update_login_credentials.sh (encrypts to secrets/<runtime>/*.sops)'
    logInfo 'Legacy GPG import (only if SECRETS_BACKEND=gpg): dstrader/opt/import_keys.sh'
    ;;
  decrypt)
    cd "$DSTRADER_DIR/$RUNTIME"
    if [ "$SECRETS_BACKEND" = "sops" ]; then
      sops_decr mail.properties auto_login.properties
    else
      dstrader_decr mail.properties
      dstrader_decr auto_login.properties
    fi
    ;;
  encrypt)
    cd "$DSTRADER_DIR/$RUNTIME"
    if [ "$SECRETS_BACKEND" = "sops" ]; then
      sops_encr mail.properties auto_login.properties
    else
      dstrader_encr mail.properties
      dstrader_encr auto_login.properties
    fi
    ;;
  clear)
    cd "$DSTRADER_DIR/$RUNTIME" ; dstrader_clear mail.properties
    cd "$DSTRADER_DIR/$RUNTIME" ; dstrader_clear auto_login.properties
    ;;
  *)
    logError "Usage: encr_files.sh {decrypt|encrypt|clear}"
    exit 1
esac

exit 0
