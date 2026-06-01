#!/bin/bash
. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh

# .encr ciphertext for credential property files (auto_login.properties, ...)
# lives in the PRIVATE companion repo `jdtogni78/dstrader-secrets` so the
# (going-public) dstrader-docker HEAD ships no committed credential material.
# Resolves at decrypt time via $DSTRADER_SECRETS_DIR; in the container the
# secrets clone is bind-mounted at /root/dstrader-secrets. Backup-encryption
# .encr blobs (db dumps) are written next to their plaintext and are NOT
# routed through this path.
DSTRADER_SECRETS_DIR="${DSTRADER_SECRETS_DIR:-/root/dstrader-secrets}"

function validate_email() {
  if [ -z "${GPG_EMAIL}" ]; then
    logErr set GPG_EMAIL
    kill -INT $$
  fi
}

# Where to find/write the .encr ciphertext for a credential property file.
# Looks under $DSTRADER_SECRETS_DIR/encr/$RUNTIME/<basename>.encr; falls back
# to the legacy in-repo location (<file>.encr) only if the companion isn't
# present, so transitional checkouts still work.
function dstrader_encr_path() {
  local plain="$1"
  local name
  name=$(basename "$plain")
  local companion="${DSTRADER_SECRETS_DIR}/encr/${RUNTIME}/${name}.encr"
  local legacy="${plain}.encr"
  if [ -f "$companion" ] || [ -d "${DSTRADER_SECRETS_DIR}/encr/${RUNTIME}" ]; then
    printf '%s\n' "$companion"
  elif [ -f "$legacy" ]; then
    printf '%s\n' "$legacy"
  else
    printf '%s\n' "$companion"
  fi
}

function dstrader_encr() {
  # process every arg as a file to encrypt
  while [ $# -gt 0 ]; do
    FILE=$1
    shift
    dstrader_encr_file "${FILE}"
  done
}

function dstrader_encr_file() {
  FILE=$1
  validate_email
  local encr_path
  encr_path=$(dstrader_encr_path "${FILE}")
  logInfo "Encrypting ${FILE} -> ${encr_path} with ${GPG_EMAIL}"
  if [ -f ${FILE} ]; then
    mkdir -p "$(dirname "${encr_path}")"
    gpg --no-tty --batch --yes --pinentry-mode loopback --passphrase-file ${DSTRADER_SECRETS_DIR}/dstrader.passphrase \
      -o "${encr_path}" -e -r "${GPG_EMAIL}" "${FILE}" && \
    dstrader_clear ${FILE}
  fi
}

function dstrader_decr() {
  # process every arg as a file to encrypt
  while [ $# -gt 0 ]; do
    FILE=$1
    shift
    dstrader_decr_file "${FILE}"
  done
}


function dstrader_decr_file() {
  FILE=$1
  validate_email

  # lets first encrypt when file is recreated
  # this allows to start with the unencrypted file
  dstrader_encr ${FILE}

  # usually we will only decrypt though
  local encr_path
  encr_path=$(dstrader_encr_path "${FILE}")
  if [ ! -f "${encr_path}" ]; then
    logErr "GPG ciphertext not found: ${encr_path} -- populate \$DSTRADER_SECRETS_DIR (${DSTRADER_SECRETS_DIR}) from jdtogni78/dstrader-secrets, or switch SECRETS_BACKEND to sops."
    kill -INT $$
  fi
  logInfo "Decrypting ${encr_path} -> ${FILE}"
  gpg --no-tty --batch --yes --pinentry-mode loopback --passphrase-file ${DSTRADER_SECRETS_DIR}/dstrader.passphrase \
    -o ${FILE} -d "${encr_path}"

  logInfo "### After decrypting ${FILE}"
  ls ${FILE} "${encr_path}" 2> /dev/null

  echo .
}

function dstrader_clear() {
  # process every arg as a file to encrypt
  while [ $# -gt 0 ]; do
    FILE=$1
    shift
    dstrader_clear_file "${FILE}"
  done
}

function dstrader_clear_file() {
  FILE=$1

  logInfo "Clear ${FILE}"
  shred -un 3 ${FILE}

  logInfo "### After clear ${FILE}"
  ls ${FILE} ${FILE}.encr 2> /dev/null

  echo .
}

# ---- SOPS+age backend (preferred; replaces the committed-GPG-key scheme) ----
# Secrets live encrypted as secrets/<RUNTIME>/<name>.sops (sops binary mode — the
# files are Java .properties blobs). The host's age PRIVATE key is mounted at
# $SOPS_AGE_KEY_FILE; only PUBLIC keys are committed (.sops.yaml). No key in repo.

function sops_decr() {
  while [ $# -gt 0 ]; do sops_decr_file "$1"; shift; done
}

function sops_decr_file() {
  local target="$1"   # e.g. auto_login.properties — written to CWD (= $RUNTIME dir)
  local src="${DSTRADER_DIR}/secrets/${RUNTIME}/$(basename "$target").sops"
  if [ ! -f "$src" ]; then
    logInfo "SOPS: no secret at $src — skipping $(basename "$target") (set it with local/update_login_credentials.sh)"
    return 0
  fi
  logInfo "SOPS: decrypting $src -> $target"
  sops -d --input-type binary --output-type binary "$src" > "$target"
}

function sops_encr() {
  while [ $# -gt 0 ]; do sops_encr_file "$1"; shift; done
}

function sops_encr_file() {
  local target="$1"   # plaintext file in CWD (= $RUNTIME dir) to encrypt
  local dst="${DSTRADER_DIR}/secrets/${RUNTIME}/$(basename "$target").sops"
  if [ ! -f "$target" ]; then
    logInfo "SOPS: $target not present — nothing to encrypt"
    return 0
  fi
  mkdir -p "$(dirname "$dst")"
  logInfo "SOPS: encrypting $target -> $dst"
  sops -e --input-type binary --output-type binary "$target" > "$dst"
}
