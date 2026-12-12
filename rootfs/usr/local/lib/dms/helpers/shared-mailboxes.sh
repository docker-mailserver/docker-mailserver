#!/bin/bash

# Applies `dovecot-shares.cf` (DATABASE_SHARES) as Dovecot ACLs, used by:
# - check-for-changes.sh (changedetector start, and changes to dovecot-shares.cf / postfix-accounts.cf)
#
# The applied state is kept on the state volume, to revoke entries that were removed from the config
# while leaving grants that users made themselves (IMAP SETACL) untouched.

SHARES_APPLIED_STATE='/var/lib/dovecot/shared-mailboxes/dms-shares.cf'

# `doveadm` needs the auth service of Dovecot (userdb lookup), which may not be ready yet
function _shares_wait_for_dovecot_auth() {
  local ATTEMPT
  for (( ATTEMPT = 0 ; ATTEMPT < 30 ; ATTEMPT++ )); do
    [[ -S /run/dovecot/auth-userdb ]] && return 0
    sleep 2
  done

  return 1
}

# Prints the doveadm identifier: `authenticated` or `user=<USER>`
function _shares_identifier() {
  local USER=${1}
  if [[ ${USER} == 'authenticated' ]]
  then printf '%s' 'authenticated'
  else printf '%s' "user=${USER}"
  fi
}

function _apply_dovecot_shares() {
  [[ -f /etc/dovecot/features.d/shared-mailboxes.conf ]] || return 0

  if ! _shares_wait_for_dovecot_auth; then
    _log 'warn' 'Shared mailboxes - Dovecot auth service is not available, not applying'
    return 0
  fi

  local -A CONFIGURED=()
  local OWNER MAILBOX USER RIGHTS
  if [[ -f ${DATABASE_SHARES} ]]; then
    while IFS='|' read -r OWNER MAILBOX USER RIGHTS; do
      CONFIGURED["${OWNER,,}|${MAILBOX}|${USER,,}"]=1
    done < <(_get_valid_lines_from_file "${DATABASE_SHARES}")
  fi

  local NEW_STATE
  NEW_STATE=$(mktemp) || return 0

  # Revoke what was applied before and is no longer configured:
  local -A APPLIED=()
  if [[ -f ${SHARES_APPLIED_STATE} ]]; then
    while IFS='|' read -r OWNER MAILBOX USER RIGHTS; do
      [[ -z ${OWNER} ]] && continue
      APPLIED["${OWNER}|${MAILBOX}|${USER}"]="${OWNER}|${MAILBOX}|${USER}|${RIGHTS}"
      [[ -n ${CONFIGURED["${OWNER}|${MAILBOX}|${USER}"]+set} ]] && continue

      # Exit code is 0 for an absent entry; a failure means the account or mailbox is gone, nothing left to revoke
      _log 'debug' "Shared mailboxes - Revoking '${MAILBOX}' of '${OWNER}' from '${USER}'"
      if ! doveadm acl delete -u "${OWNER}" "${MAILBOX}" "$(_shares_identifier "${USER}")" &>/dev/null; then
        _log 'debug' "Shared mailboxes - Revoking '${MAILBOX}' of '${OWNER}' from '${USER}' failed (ignored)"
      fi
    done <"${SHARES_APPLIED_STATE}"
  fi

  # Grant (`set` replaces the rights of the identifier):
  if [[ -f ${DATABASE_SHARES} ]]; then
    while IFS='|' read -r OWNER MAILBOX USER RIGHTS; do
      OWNER=${OWNER,,}
      USER=${USER,,}

      local -a RIGHTS_LIST
      read -r -a RIGHTS_LIST <<<"${RIGHTS}"
      if [[ ${#RIGHTS_LIST[@]} -eq 0 ]]; then
        _log 'warn' "Shared mailboxes - No rights given for '${MAILBOX}' of '${OWNER}' and '${USER}', skipping"
        continue
      fi

      if doveadm acl set -u "${OWNER}" "${MAILBOX}" "$(_shares_identifier "${USER}")" "${RIGHTS_LIST[@]}" &>/dev/null; then
        printf '%s|%s|%s|%s\n' "${OWNER}" "${MAILBOX}" "${USER}" "${RIGHTS}" >>"${NEW_STATE}"
      else
        _log 'warn' "Shared mailboxes - Could not share '${MAILBOX}' of '${OWNER}' with '${USER}' (unknown account or mailbox?)"
        # Keep a grant that was applied before, so that it is still revoked once the line is removed:
        if [[ -n ${APPLIED["${OWNER}|${MAILBOX}|${USER}"]+set} ]]; then
          printf '%s\n' "${APPLIED["${OWNER}|${MAILBOX}|${USER}"]}" >>"${NEW_STATE}"
        fi
      fi
    done < <(_get_valid_lines_from_file "${DATABASE_SHARES}")
  fi

  mkdir -p "${SHARES_APPLIED_STATE%/*}"
  cat "${NEW_STATE}" >"${SHARES_APPLIED_STATE}"
  rm -f "${NEW_STATE}"
}

# Used by delmailuser (while the account still exists): revokes the configured grants of ACCOUNT as owner
# (the ACLs stay in a kept maildir) and every grant to ACCOUNT, also those made via IMAP (SETACL),
# so that an account created later with the same address does not inherit access.
function _revoke_dovecot_shares_of_account() {
  local ACCOUNT=${1,,}
  local SHARING_MAP='/var/lib/dovecot/shared-mailboxes/sharing.db'
  [[ -f /etc/dovecot/features.d/shared-mailboxes.conf ]] || return 0

  local OWNER MAILBOX USER RIGHTS
  if [[ -f ${DATABASE_SHARES} ]]; then
    while IFS='|' read -r OWNER MAILBOX USER RIGHTS; do
      [[ ${OWNER,,} == "${ACCOUNT}" ]] || continue
      doveadm acl delete -u "${ACCOUNT}" "${MAILBOX}" "$(_shares_identifier "${USER,,}")" &>/dev/null \
        || _log 'warn' "Shared mailboxes - Could not revoke '${MAILBOX}' of '${ACCOUNT}' from '${USER}'"
    done < <(_get_valid_lines_from_file "${DATABASE_SHARES}")
  fi

  [[ -f ${SHARING_MAP} ]] || return 0
  USER=${ACCOUNT}
  # The sharing map has a line `shared/shared-boxes/user/<USER>/<OWNER>` for each owner that shares with USER:
  while read -r OWNER; do
    while read -r MAILBOX; do
      doveadm acl delete -u "${OWNER}" "${MAILBOX}" "user=${USER}" &>/dev/null \
        || _log 'warn' "Shared mailboxes - Could not revoke '${MAILBOX}' of '${OWNER}' from '${USER}'"
    done < <(doveadm mailbox list -u "${OWNER}" 2>/dev/null | grep -v '^shared/')
  done < <(P="shared/shared-boxes/user/${USER}/" awk 'index($0, ENVIRON["P"]) == 1 { print substr($0, length(ENVIRON["P"]) + 1) }' "${SHARING_MAP}")
}
