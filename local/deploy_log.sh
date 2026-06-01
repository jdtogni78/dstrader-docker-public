#!/usr/bin/env bash
# deploy_log.sh - shared deploy logging utility
#
# Usage (from a deploy script):
#   source "$(dirname "$0")/deploy_log.sh"
#   deploy_log_start <target> [<git_repo_path>]
#   # ... rest of the deploy script ...
#
# On exit, an EXIT trap writes a markdown log, updates INDEX.md, and
# emails redacted2@users.noreply. Exit code 0 => status=success, else failure.
#
# Email credentials are discovered by send_deploy_email.py from (in order):
#   1. env vars EMAIL_USER + EMAIL_PASSWORD
#   2. dstrader/stage/mail.properties
#   3. dstrader/prod/mail.properties
# Use local/update_email_credentials.sh to (re)generate mail.properties.
# If no credentials are found, email is skipped (non-fatal, logged).

# Resolve own directory so relative paths work regardless of caller CWD.
_DEPLOY_LOG_SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_LOG_DIR="${_DEPLOY_LOG_SELF_DIR}/deploy_logs"
DEPLOY_LOG_MAIL_TO="${DEPLOY_LOG_MAIL_TO:-redacted2@users.noreply}"
DEPLOY_LOG_MAIL_SENDER="${_DEPLOY_LOG_SELF_DIR}/send_deploy_email.py"

deploy_log_start() {
  DEPLOY_LOG_TARGET="$1"
  DEPLOY_LOG_GIT_REPO="${2:-}"

  if [ -z "$DEPLOY_LOG_TARGET" ]; then
    echo "deploy_log_start: target name required" >&2
    return 1
  fi

  # Refuse to deploy from a dirty tree. rsync ships the working tree verbatim,
  # so uncommitted or untracked files would land on prod unreviewed. Override
  # for emergencies with DEPLOY_ALLOW_DIRTY=1.
  if [ -n "$DEPLOY_LOG_GIT_REPO" ] && \
     git -C "$DEPLOY_LOG_GIT_REPO" rev-parse --git-dir >/dev/null 2>&1; then
    if ! _deploy_log_check_clean "$DEPLOY_LOG_GIT_REPO"; then
      return 1
    fi
  fi

  mkdir -p "$DEPLOY_LOG_DIR"

  DEPLOY_LOG_START_EPOCH="$(date +%s)"
  DEPLOY_LOG_START_ISO="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  DEPLOY_LOG_STAMP="$(date +%Y-%m-%d-%H%M%S)"
  DEPLOY_LOG_FILE="${DEPLOY_LOG_DIR}/${DEPLOY_LOG_STAMP}-${DEPLOY_LOG_TARGET}.md"
  DEPLOY_LOG_CAPTURE="$(mktemp -t deploy-log-capture.XXXXXX)"
  DEPLOY_LOG_LAST_FILE="${DEPLOY_LOG_DIR}/.last-${DEPLOY_LOG_TARGET}"
  DEPLOY_LOG_FINALIZED=0

  DEPLOY_LOG_HEAD=""
  DEPLOY_LOG_BRANCH=""
  DEPLOY_LOG_HEAD_SUBJECT=""
  DEPLOY_LOG_PREV_HEAD=""
  if [ -n "$DEPLOY_LOG_GIT_REPO" ] && \
     git -C "$DEPLOY_LOG_GIT_REPO" rev-parse --git-dir >/dev/null 2>&1; then
    DEPLOY_LOG_HEAD="$(git -C "$DEPLOY_LOG_GIT_REPO" rev-parse HEAD 2>/dev/null)"
    DEPLOY_LOG_BRANCH="$(git -C "$DEPLOY_LOG_GIT_REPO" rev-parse --abbrev-ref HEAD 2>/dev/null)"
    DEPLOY_LOG_HEAD_SUBJECT="$(git -C "$DEPLOY_LOG_GIT_REPO" log -1 --format='%s' 2>/dev/null)"
    [ -f "$DEPLOY_LOG_LAST_FILE" ] && DEPLOY_LOG_PREV_HEAD="$(cat "$DEPLOY_LOG_LAST_FILE" 2>/dev/null)"
  fi

  # Install EXIT trap so any exit path (normal, error, signal) writes the log.
  trap '_deploy_log_on_exit' EXIT

  # Mirror all stdout/stderr into the capture file.
  exec > >(tee -a "$DEPLOY_LOG_CAPTURE") 2>&1

  echo "=== Deploy log: $DEPLOY_LOG_FILE ==="
  [ -n "$DEPLOY_LOG_HEAD" ] && echo "=== HEAD: ${DEPLOY_LOG_HEAD:0:10} (${DEPLOY_LOG_BRANCH}) — ${DEPLOY_LOG_HEAD_SUBJECT} ==="
  [ -n "$DEPLOY_LOG_PREV_HEAD" ] && echo "=== Previous deploy HEAD: ${DEPLOY_LOG_PREV_HEAD:0:10} ==="
  return 0
}

_deploy_log_check_clean() {
  local repo="$1"
  if [ "${DEPLOY_ALLOW_DIRTY:-0}" = "1" ]; then
    echo "deploy_log: DEPLOY_ALLOW_DIRTY=1 — skipping git-clean check" >&2
    return 0
  fi

  local has_unstaged=0 has_staged=0 has_untracked=0
  git -C "$repo" diff --quiet 2>/dev/null || has_unstaged=1
  git -C "$repo" diff --cached --quiet 2>/dev/null || has_staged=1
  if [ -n "$(git -C "$repo" ls-files --others --exclude-standard 2>/dev/null | head -1)" ]; then
    has_untracked=1
  fi

  if [ $has_unstaged -eq 0 ] && [ $has_staged -eq 0 ] && [ $has_untracked -eq 0 ]; then
    return 0
  fi

  echo "ERROR: refusing to deploy — git repo is dirty" >&2
  echo "  repo: $repo" >&2
  [ $has_unstaged -eq 1 ]  && echo "  - uncommitted changes to tracked files" >&2
  [ $has_staged -eq 1 ]    && echo "  - staged but uncommitted changes" >&2
  [ $has_untracked -eq 1 ] && echo "  - untracked files present (not in .gitignore)" >&2
  echo "" >&2
  git -C "$repo" status --short 2>&1 | head -30 >&2
  echo "" >&2
  echo "Commit, stash, or .gitignore the above, then retry." >&2
  echo "To override (not recommended): DEPLOY_ALLOW_DIRTY=1 $0" >&2
  return 1
}

_deploy_log_on_exit() {
  local ec=$?
  [ "${DEPLOY_LOG_FINALIZED:-0}" = "1" ] && return
  if [ "$ec" -eq 0 ]; then
    _deploy_log_write success
  else
    _deploy_log_write failure
  fi
}

_deploy_log_write() {
  local status="$1"
  DEPLOY_LOG_FINALIZED=1
  trap - EXIT

  local end_epoch end_iso duration_sec
  end_epoch="$(date +%s)"
  end_iso="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  duration_sec=$((end_epoch - DEPLOY_LOG_START_EPOCH))

  local changelog
  if [ -z "$DEPLOY_LOG_HEAD" ]; then
    changelog="(no git repo tracked for this deploy)"
  elif [ -z "$DEPLOY_LOG_PREV_HEAD" ]; then
    changelog="(first recorded deploy — no previous HEAD to diff against)"
  elif [ "$DEPLOY_LOG_PREV_HEAD" = "$DEPLOY_LOG_HEAD" ]; then
    changelog="(no change — same HEAD as previous deploy)"
  else
    changelog="$(git -C "$DEPLOY_LOG_GIT_REPO" log --oneline "${DEPLOY_LOG_PREV_HEAD}..${DEPLOY_LOG_HEAD}" 2>/dev/null)"
    [ -z "$changelog" ] && changelog="(no commits between previous deploy and current HEAD — may indicate rebase or divergence)"
  fi

  local captured=""
  if [ -s "$DEPLOY_LOG_CAPTURE" ]; then
    captured="$(tail -200 "$DEPLOY_LOG_CAPTURE")"
  fi

  {
    echo "# Deploy: ${DEPLOY_LOG_TARGET} — ${DEPLOY_LOG_STAMP}"
    echo
    echo "| Field | Value |"
    echo "|---|---|"
    echo "| Target | \`${DEPLOY_LOG_TARGET}\` |"
    echo "| Status | **${status}** |"
    echo "| Started (UTC) | ${DEPLOY_LOG_START_ISO} |"
    echo "| Finished (UTC) | ${end_iso} |"
    echo "| Duration | ${duration_sec}s |"
    echo "| Deployer | ${USER}@$(hostname -s) |"
    echo "| Repo | \`${DEPLOY_LOG_GIT_REPO:-n/a}\` |"
    echo "| Branch | \`${DEPLOY_LOG_BRANCH:-?}\` |"
    echo "| HEAD | \`${DEPLOY_LOG_HEAD:-?}\` |"
    echo "| HEAD subject | ${DEPLOY_LOG_HEAD_SUBJECT:-?} |"
    echo "| Previous HEAD | \`${DEPLOY_LOG_PREV_HEAD:-none}\` |"
    echo
    echo "## Changelog"
    echo
    echo '```'
    echo "$changelog"
    echo '```'
    echo
    echo "## Deploy output (last 200 lines)"
    echo
    echo '```'
    echo "$captured"
    echo '```'
  } > "$DEPLOY_LOG_FILE"

  # Only advance the "last deployed HEAD" pointer on success.
  if [ "$status" = "success" ] && [ -n "$DEPLOY_LOG_HEAD" ]; then
    echo "$DEPLOY_LOG_HEAD" > "$DEPLOY_LOG_LAST_FILE"
  fi

  _deploy_log_update_index "$status" "${duration_sec}s"
  _deploy_log_send_email "$status"

  rm -f "$DEPLOY_LOG_CAPTURE"

  echo "=== Deploy log written: $DEPLOY_LOG_FILE (status=${status}) ==="
}

_deploy_log_update_index() {
  local status="$1"
  local duration="$2"
  local index="${DEPLOY_LOG_DIR}/INDEX.md"
  local basename
  basename="$(basename "$DEPLOY_LOG_FILE")"
  local head_short="${DEPLOY_LOG_HEAD:0:10}"
  [ -z "$head_short" ] && head_short="n/a"
  local row="| ${DEPLOY_LOG_START_ISO} | \`${DEPLOY_LOG_TARGET}\` | ${status} | \`${head_short}\` | ${duration} | [${basename}](${basename}) |"

  if [ ! -f "$index" ]; then
    {
      echo "# Deploy log index"
      echo
      echo "Auto-generated by \`deploy_log.sh\`. Newest entries at top."
      echo
      echo "| Started (UTC) | Target | Status | HEAD | Duration | Log |"
      echo "|---|---|---|---|---|---|"
      echo "$row"
    } > "$index"
  else
    local tmp
    tmp="$(mktemp -t deploy-log-index.XXXXXX)"
    awk -v row="$row" '
      BEGIN { inserted = 0 }
      { print }
      /^\|---/ && !inserted { print row; inserted = 1 }
    ' "$index" > "$tmp" && mv "$tmp" "$index"
  fi
}

_deploy_log_send_email() {
  local status="$1"
  if [ ! -f "$DEPLOY_LOG_MAIL_SENDER" ]; then
    echo "deploy_log: sender script missing at $DEPLOY_LOG_MAIL_SENDER — skipping email"
    return 0
  fi
  local head_short="${DEPLOY_LOG_HEAD:0:10}"
  [ -z "$head_short" ] && head_short="n/a"
  local subject="[deploy:${DEPLOY_LOG_TARGET}] ${status} — ${head_short} @ ${DEPLOY_LOG_START_ISO}"
  python3 "$DEPLOY_LOG_MAIL_SENDER" \
      --to "$DEPLOY_LOG_MAIL_TO" \
      --subject "$subject" \
      --body-file "$DEPLOY_LOG_FILE" \
    || echo "deploy_log: email send failed (non-fatal)"
}
