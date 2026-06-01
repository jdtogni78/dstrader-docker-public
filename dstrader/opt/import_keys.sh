#!/usr/bin/env bash
. ~/dstrader_config.sh

# SOPS+age is the default backend; there is no committed GPG key to import
# (the private keys were removed from the repo — see docs/security/HISTORY-AUDIT-SUMMARY.md).
# This step only runs under the legacy backend, until the prod cutover retires GPG.
if [ "${SECRETS_BACKEND:-sops}" != "gpg" ]; then
  echo "SECRETS_BACKEND=${SECRETS_BACKEND:-sops}: skipping GPG key import (using SOPS+age)."
  exit 0
fi

gpg --batch --passphrase "$GPG_PASSWORD" --import $DSTRADER_DIR/dstrader_public.pgp
gpg --batch --passphrase "$GPG_PASSWORD" --import $DSTRADER_DIR/dstrader_private.pgp

for fpr in $(gpg --list-keys --with-colons  | awk -F: '/fpr:/ {print $10}' | sort -u); do
  echo -e "5\ny\n" |  gpg --command-fd 0 --expert --edit-key $fpr trust;
done
#gpg --batch --passphrase "$GPG_PASSWORD" --import $DSTRADER_DIR/database_public.pgp
#gpg --batch --passphrase "$GPG_PASSWORD" --import $DSTRADER_DIR/database_private.pgp
