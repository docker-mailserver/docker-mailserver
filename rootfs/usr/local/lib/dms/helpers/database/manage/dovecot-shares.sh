#!/bin/bash

# Manage DB writes for: DATABASE_SHARES
#
# An entry is `<OWNER>|<MAILBOX>|<USER>|<RIGHTS>`, keyed by the first three fields.
# Mailbox names may contain `/`, which the generic `_db_operation` (sed) cannot match safely.

function _manage_dovecot_shares() {
  local ACTION=${1}
  local OWNER=${2,,}
  # Only for ACTION 'update' and 'delete':
  local MAILBOX=${3}
  local USER=${4,,}
  # Only for ACTION 'update':
  local RIGHTS=${5}

  _create_lock

  if [[ ! -f ${DATABASE_SHARES} ]]; then
    [[ ${ACTION} == 'update' ]] || return 0
    : >"${DATABASE_SHARES}" || return 1
  fi

  local KEEP_LINES
  case "${ACTION}" in
    ( 'update' | 'delete' )
      # Keep every line except the one for this owner, mailbox and user:
      # Values via ENVIRON, `awk -v` would interpret backslash escapes:
      KEEP_LINES=$(O="${OWNER}" M="${MAILBOX}" U="${USER}" awk -F '|' \
        'tolower($1) != ENVIRON["O"] || $2 != ENVIRON["M"] || tolower($3) != ENVIRON["U"]' "${DATABASE_SHARES}")
      ;;

    ( 'delete-account' )
      # Remove the account both as owner and as user:
      KEEP_LINES=$(A="${OWNER}" awk -F '|' \
        'tolower($1) != ENVIRON["A"] && tolower($3) != ENVIRON["A"]' "${DATABASE_SHARES}")
      ;;

    ( * ) # This should not happen if using convenience wrapper methods:
      _exit_with_error "Unsupported Action: '${ACTION}'"
      ;;

  esac

  local CONTENT=''
  [[ -n ${KEEP_LINES} ]] && CONTENT+="${KEEP_LINES}"$'\n'
  [[ ${ACTION} == 'update' ]] && CONTENT+="${OWNER}|${MAILBOX}|${USER}|${RIGHTS}"$'\n'

  # One write in place (the file can be a bind mount), so the change detector never reads a partial file:
  printf '%s' "${CONTENT}" >"${DATABASE_SHARES}"
}

# Convenience wrappers:
function _manage_dovecot_shares_update         { _manage_dovecot_shares 'update' "${@}" ; }         # addshare
function _manage_dovecot_shares_delete         { _manage_dovecot_shares 'delete' "${@}" ; }         # delshare
function _manage_dovecot_shares_delete_account { _manage_dovecot_shares 'delete-account' "${@}" ; } # delmailuser
