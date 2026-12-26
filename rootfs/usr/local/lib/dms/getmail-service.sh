#!/bin/bash

# Runs getmail every `DMS_GETMAIL_POLL` minutes:
# - Without an argument: for all configs in `/etc/getmailrc.d/`, one after the other
# - With the path of a config as the argument (`DMS_GETMAIL_PARALLEL=1`): only for this config, optionally with IMAP IDLE

# shellcheck source=./helpers/log.sh
source /usr/local/lib/dms/helpers/log.sh
# shellcheck source=/dev/null
source /etc/dms-settings

# Kill all child processes on EXIT.
# Otherwise 'supervisorctl restart getmail' leads to zombie 'sleep' processes.
trap 'pkill --parent ${$}' EXIT

function _stop_service_with_error() {
  local SERVICE=${SUPERVISOR_PROCESS_NAME:-getmail} # set by supervisord

  logger --priority mail.err --tag "${SERVICE}" "${1}"
  logger --priority mail.err --tag "${SERVICE}" "Stopping service ${SERVICE}"
  exec supervisorctl stop "${SERVICE}"
}

# Prints the mailbox to watch if `DMS_GETMAIL_IDLE` enables IMAP IDLE for a config, otherwise fails.
# `DMS_GETMAIL_IDLE` is `auto` (all IMAP configs) or a list like `account1,account2:MYINBOX`.
function _get_idle_mailbox() {
  local RC_FILE=${1} ELEMENT ELEMENTS ACCOUNT MAILBOX

  grep -qE '^[[:space:]]*type[[:space:]]*[=:][[:space:]]*[^[:space:]]*IMAP[^[:space:]]*Retriever' "${RC_FILE}" || return 1

  IFS=',' read -ra ELEMENTS <<< "${DMS_GETMAIL_IDLE}"
  for ELEMENT in "${ELEMENTS[@]}"; do
    ACCOUNT=${ELEMENT%%:*}
    if [[ ${DMS_GETMAIL_IDLE} == 'auto' || ${ACCOUNT} == "${RC_FILE##*/}" ]]; then
      MAILBOX=${ELEMENT#"${ACCOUNT}"}
      MAILBOX=${MAILBOX#:}
      echo "${MAILBOX:-INBOX}"
      return 0
    fi
  done

  return 1
}

[[ ${DMS_GETMAIL_POLL} =~ ^0*[1-9][0-9]*$ ]] || _stop_service_with_error "Invalid value for DMS_GETMAIL_POLL: ${DMS_GETMAIL_POLL}"

GETMAIL_OPTIONS=()
if [[ -n ${1:-} ]]; then
  if IDLE_MAILBOX=$(_get_idle_mailbox "${1}"); then
    _log 'debug' "Enabling IMAP IDLE for ${1} for mailbox ${IDLE_MAILBOX}"
    GETMAIL_OPTIONS+=("--idle=${IDLE_MAILBOX}")
  else
    _log 'debug' "IMAP IDLE not enabled for ${1}"
  fi
fi

while :; do
  # Unquoted to expand the glob, which is repeated because `setup debug getmail` updates the configs:
  for RC_FILE in ${1:-/etc/getmailrc.d/*}; do
    [[ -f ${RC_FILE} ]] || _stop_service_with_error "No configuration found: ${RC_FILE}"

    _log 'debug' "Start processing ${RC_FILE} with options '${GETMAIL_OPTIONS[*]}'"
    # `--getmaildir`: where getmail stores which mail it has already seen (the "oldmail" files)
    getmail --getmaildir /var/lib/getmail --rcfile "${RC_FILE}" "${GETMAIL_OPTIONS[@]}"
  done

  sleep "${DMS_GETMAIL_POLL}m"
done
