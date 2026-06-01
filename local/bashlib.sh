#!/usr/bin/env bash

function expand_email_template() {
  EMAIL_FROM=redacted1@users.noreply
  EMAIL_USER=redacted1@users.noreply
  EMAIL_PASSWORD=$1

  file=${DSTRADER_DIR}/${RUNTIME}/mail.properties
  cp mail.properties.template $file
  sed -i.bkp -e "s/\%EMAIL_USER\%/${EMAIL_USER}/gi"         $file
  sed -i.bkp -e "s/\%EMAIL_PASSWORD\%/${EMAIL_PASSWORD}/gi" $file
  sed -i.bkp -e "s/\%EMAIL_FROM\%/${EMAIL_FROM}/gi"         $file
  rm $file.bkp

  echo " * $file"
  grep -i pass $file

  rm ${DSTRADER_DIR}/${RUNTIME}/mail.properties.encr 2> /dev/null
}

function update_login_credentials() {
  TWS_USER=$1
  TWS_PASSWORD=$2

  file=${DSTRADER_DIR}/${RUNTIME}/auto_login.properties
  cp auto_login.properties.template $file
  sed -i.bkp -e "s/\%TWS_USER\%/${TWS_USER}/gi"         $file
  sed -i.bkp -e "s/\%TWS_PASSWORD\%/${TWS_PASSWORD}/gi" $file
  rm $file.bkp

  echo " * $file"
  grep -i pass $file

  rm ${DSTRADER_DIR}/${RUNTIME}/auto_login.properties.encr 2> /dev/null
}

function expand_key_template() {
  GPG_PASSWORD=$1

  file=gpg_input
  cp gpg_input.template $file
  sed -i.bkp -e "s/\%GPG_PASSWORD\%/${GPG_PASSWORD}/gi" $file
  rm $file.bkp

  echo " * $file"
  grep -i pass $file
}

function create_gpg_keys() {
  PW=$1

  logInfo "Create Key"
  expand_key_template $PW
  gpg --batch --gen-key gpg_input
  #gpg --full-generate-key
  rm gpg_input

  export_gpg_keys $PW
}

function export_gpg_keys() {
  PW=$1
  logInfo "Create Passphrase file"
  mkdir -p "${DSTRADER_SECRETS_DIR}" 2>/dev/null || true
  echo $PW>${DSTRADER_SECRETS_DIR}/dstrader.passphrase

  logInfo "Reset files"
  rm ${DSTRADER_DIR}/dstrader_public.pgp 2> /dev/null
  rm ${DSTRADER_DIR}/dstrader_private.pgp 2> /dev/null

  logInfo "Export public key"
  gpg --batch --yes --output ${DSTRADER_DIR}/dstrader_public.pgp --export docker@dev.local

  logInfo "Export private key"
  gpg --batch --yes --passphrase-file ${DSTRADER_SECRETS_DIR}/dstrader.passphrase --pinentry-mode=loopback \
   --armor --output ${DSTRADER_DIR}/dstrader_private.pgp --export-secret-keys docker@dev.local
}
