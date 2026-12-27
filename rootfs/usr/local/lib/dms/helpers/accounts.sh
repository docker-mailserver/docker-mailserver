#!/bin/bash

# Support for Postfix accounts managed via Dovecot

# It looks like the DOMAIN in below logic is being stored in /etc/postfix/vhost,
# even if it's a value used for Postfix `main.cf:mydestination`, which apparently isn't good?
# Only an issue when $myhostname is an exact match (eg: bare domain FQDN).

DOVECOT_USERDB_FILE=/etc/dovecot/userdb
DOVECOT_MASTERDB_FILE=/etc/dovecot/masterdb

function _create_accounts() {
  : >/etc/postfix/vmailbox
  : >"${DOVECOT_USERDB_FILE}"

  [[ ${DMS_ACCOUNT_PROVISIONER} == 'FILE' ]] || return 0

  local DATABASE_ACCOUNTS='/tmp/docker-mailserver/postfix-accounts.cf'

  if [[ -f ${DATABASE_ACCOUNTS} ]]; then
    _log 'trace' "Regenerating postfix user list"
    echo "# WARNING: this file is auto-generated. Modify ${DATABASE_ACCOUNTS} to edit the user list." > /etc/postfix/vmailbox

    chown dovecot:dovecot "${DOVECOT_USERDB_FILE}"
    chmod 640 "${DOVECOT_USERDB_FILE}"

    # creating users ; 'pass' is encrypted
    # comments and empty lines are ignored
    local LOGIN PASS USER_ATTRIBUTES
    while IFS=$'|' read -r LOGIN PASS USER_ATTRIBUTES; do
      # Setting variables for better readability
      USER=$(echo "${LOGIN}" | cut -d @ -f1)
      DOMAIN=$(echo "${LOGIN}" | cut -d @ -f2)

      USER_ATTRIBUTES="$(_add_attribute_dovecot_quota "${LOGIN}" "${USER_ATTRIBUTES}")"
      if [[ -z ${USER_ATTRIBUTES} ]]; then
        _log 'debug' "Creating user '${USER}' for domain '${DOMAIN}'"
      else
        _log 'debug' "Creating user '${USER}' for domain '${DOMAIN}' with attributes '${USER_ATTRIBUTES}'"
      fi

      local POSTFIX_VMAILBOX_LINE DOVECOT_USERDB_LINE

      POSTFIX_VMAILBOX_LINE="${LOGIN} ${DOMAIN}/${USER}/"
      if grep -qF "${POSTFIX_VMAILBOX_LINE}" /etc/postfix/vmailbox; then
        _log 'warn' "User '${USER}@${DOMAIN}' will not be added to '/etc/postfix/vmailbox' twice"
      else
        echo "${POSTFIX_VMAILBOX_LINE}" >>/etc/postfix/vmailbox
      fi

      # Dovecot's userdb has the following format
      # user:password:uid:gid:(gecos):home:(shell):extra_fields
      DOVECOT_USERDB_LINE="${LOGIN}:${PASS}:${DMS_VMAIL_UID}:${DMS_VMAIL_GID}::/var/mail/${DOMAIN}/${USER}/home::${USER_ATTRIBUTES}"
      if grep -qF "${DOVECOT_USERDB_LINE}" "${DOVECOT_USERDB_FILE}"; then
        _log 'warn' "Login '${LOGIN}' will not be added to '${DOVECOT_USERDB_FILE}' twice"
      else
        echo "${DOVECOT_USERDB_LINE}" >>"${DOVECOT_USERDB_FILE}"
      fi

      # Dovecot mail_path is /var/mail/<domain>/<user> (mail_home is .../home).
      local MAILBOX="/var/mail/${DOMAIN}/${USER}"
      local MAILBOX_HOME="${MAILBOX}/home"
      mkdir -p "${MAILBOX_HOME}"

      # copy user provided sieve file, if present
      if [[ -e "/tmp/docker-mailserver/${LOGIN}.dovecot.sieve" ]]; then
        _install_account_sieve_script "${LOGIN}" "${MAILBOX_HOME}"
      fi

      # Avoid redundant ownership writes for existing mail, especially on NFS.
      # Like chown -R, do not follow symlinks or change their targets.
      find "${MAILBOX}" \( \! -uid "${DMS_VMAIL_UID}" -o \! -gid "${DMS_VMAIL_GID}" \) \
        -exec chown -h -- "${DMS_VMAIL_UID}:${DMS_VMAIL_GID}" {} +
    done < <(_get_valid_lines_from_file "${DATABASE_ACCOUNTS}")

    _create_dovecot_alias_dummy_accounts
  fi
}

# Required when using Dovecot Quotas to avoid blacklisting risk from backscatter.
# Note: This is a workaround only suitable for basic aliases that map to a single real address,
# not multiple addresses (real accounts or additional aliases), those will not work with
# the Postfix `quota-status` policy service and remain at risk of backscatter.
#
# for more details on this method, see:
# https://github.com/docker-mailserver/docker-mailserver/pull/2248#issuecomment-953313852
function _create_dovecot_alias_dummy_accounts() {
  local DATABASE_VIRTUAL='/tmp/docker-mailserver/postfix-virtual.cf'
  # NOTE: `DATABASE_ACCOUNTS` should be in scope (provided from the expected caller: `_create_accounts()`)

  # Add aliases associated to DMS mailbox accounts as dummy entries into Dovecot's userdb,
  # These will share the same storage as a real account for the `quota-status` check to query (via the field `userdb_user`).
  if [[ -f ${DATABASE_VIRTUAL} ]] && [[ ${DMS_ENABLE_QUOTAS} -eq 1 ]]; then
    local ALIAS ALIASED RECIPIENTS DOVECOT_USERDB_LINE
    while read -r ALIAS ALIASED; do
      # Skip any alias lacking `@` (aka local-part only) or is a catch-all domain (starts with `@`):
      [[ ! ${ALIAS} =~ .+@.+ ]] && continue

      # Postfix ignores the case of an address, Dovecot looks up accounts in lower case (`auth_username_format`):
      ALIAS=${ALIAS,,}

      # ${REAL_FQUN} is a user's fully-qualified username
      unset REAL_FQUN
      local REAL_FQUN REAL_USERNAME REAL_DOMAINNAME REAL_ACC_LINE

      # Support checking multiple aliased addresses (split by `,` delimiter):
      # - The first local account matched will be associated to the alias
      # - Does not support resolving FQUN if it were also an alias
      read -r -a RECIPIENTS <<< "${ALIASED//,/ }"
      for FQUN in "${RECIPIENTS[@]}"
      do
        # Compare the whole address, `jimbob@example.com` must not match `bob@example.com`:
        REAL_ACC_LINE=$(awk -F '|' -v account="${FQUN}" 'tolower($1) == tolower(account) { print; exit }' "${DATABASE_ACCOUNTS}")
        if [[ -n ${REAL_ACC_LINE} ]]; then
          REAL_FQUN="${REAL_ACC_LINE%%|*}"
          REAL_USERNAME=$(cut -d '@' -f 1 <<< "${REAL_FQUN}")
          REAL_DOMAINNAME=$(cut -d '@' -f 2 <<< "${REAL_FQUN}")
          break
        fi
      done

      if [[ -z ${REAL_FQUN} ]]; then
        _log 'debug' "Alias '${ALIAS}' is non-local (or mapped to a non-existing account) and will not be added to Dovecot's userdb"
        continue
      fi

      _log 'debug' "Adding alias '${ALIAS}' for user '${REAL_FQUN}' to Dovecot's userdb"

      # Clear possibly already filled arrays (do not remove the following line of code)
      unset REAL_ACC USER_QUOTA
      declare -a REAL_ACC USER_QUOTA

      # ${REAL_ACC[0]} => real account name (e-mail address) == ${REAL_FQUN}
      # ${REAL_ACC[1]} => password hash
      # ${REAL_ACC[2]} => optional user attributes
      IFS='|' read -r -a REAL_ACC <<< "${REAL_ACC_LINE}"

      if [[ -z ${REAL_ACC[1]} ]]; then
        _dms_panic__misconfigured 'postfix-accounts.cf' 'alias configuration'
      fi

      # Use the mailbox and custom quota (if found) of the `REAL_FQUN`, but only when it is the single recipient.
      # Otherwise the quota of one account would block the mail for all recipients:
      if [[ ${#RECIPIENTS[@]} -eq 1 ]]; then
        REAL_ACC[2]="userdb_user=${REAL_FQUN} $(_add_attribute_dovecot_quota "${REAL_FQUN}" "${REAL_ACC[2]}")"
      fi

      DOVECOT_USERDB_LINE="${ALIAS}:${REAL_ACC[1]}:${DMS_VMAIL_UID}:${DMS_VMAIL_GID}::/var/mail/${REAL_DOMAINNAME}/${REAL_USERNAME}/home::${REAL_ACC[2]:-}"
      # The alias may also be an account (e.g. to keep a copy of forwarded mail), Dovecot only supports one entry per name.
      # Compare the whole name, `ALIAS` must not match as a substring or regex:
      if awk -F ':' -v alias="${ALIAS}" 'tolower($1) == alias { found = 1; exit } END { exit !found }' "${DOVECOT_USERDB_FILE}"; then
        _log 'warn' "Alias '${ALIAS}' will not be added to '${DOVECOT_USERDB_FILE}' twice"
      else
        echo "${DOVECOT_USERDB_LINE}" >>"${DOVECOT_USERDB_FILE}"
      fi
    # Postfix continues an entry on the next line if that starts with whitespace, join these to get all recipients:
    done < <(_get_valid_lines_from_file "${DATABASE_VIRTUAL}" | sed -z -E 's|\n[[:space:]]+| |g')
  fi
}

# Support Dovecot master user: https://doc.dovecot.org/2.4.1/core/config/auth/master_users.html
function _create_masters() {
  : >"${DOVECOT_MASTERDB_FILE}"

  local DATABASE_DOVECOT_MASTERS='/tmp/docker-mailserver/dovecot-masters.cf'
  if [[ -f ${DATABASE_DOVECOT_MASTERS} ]]; then
    _log 'trace' "Regenerating dovecot masters list"

    chown dovecot:dovecot "${DOVECOT_MASTERDB_FILE}"
    chmod 640 "${DOVECOT_MASTERDB_FILE}"

    # creating users ; 'pass' is encrypted
    # comments and empty lines are ignored
    local LOGIN PASS
    while IFS=$'|' read -r LOGIN PASS; do
      _log 'debug' "Creating master user '${LOGIN}'"

      local DOVECOT_MASTERDB_LINE

      # Dovecot's masterdb has the following format
      # user:password
      DOVECOT_MASTERDB_LINE="${LOGIN}:${PASS}"
      if grep -qF "${DOVECOT_MASTERDB_LINE}" "${DOVECOT_MASTERDB_FILE}"; then
        _log 'warn' "Login '${LOGIN}' will not be added to '${DOVECOT_MASTERDB_FILE}' twice"
      else
        echo "${DOVECOT_MASTERDB_LINE}" >>"${DOVECOT_MASTERDB_FILE}"
      fi
    done < <(_get_valid_lines_from_file "${DATABASE_DOVECOT_MASTERS}")
  fi
}

function _add_attribute_dovecot_quota() {
  local MAIL_ACCOUNT="${1}"
  local USER_ATTRIBUTES="${2}"

  if [[ -f /tmp/docker-mailserver/dovecot-quotas.cf ]]; then
    declare -a USER_QUOTA
    # Compare the whole address, `jimbob@example.com` must not match `bob@example.com`:
    IFS=':' read -r -a USER_QUOTA < <(awk -F ':' -v account="${MAIL_ACCOUNT}" \
      'tolower($1) == tolower(account) { print; exit }' /tmp/docker-mailserver/dovecot-quotas.cf)

    if [[ ${#USER_QUOTA[@]} -eq 2 ]]; then
      USER_ATTRIBUTES="${USER_ATTRIBUTES:+${USER_ATTRIBUTES} }userdb_quota_storage_size=${USER_QUOTA[1]}"
      # Dovecot 2.4 quota_storage_grace is a size, not a percentage. Keep the 2.3 10% of this mailbox.
      # Calculate it in bytes, as 10% of `5G` is not a whole number of gigabytes (`B` is no unit for `numfmt`).
      if [[ ${USER_QUOTA[1]} =~ ^[1-9][0-9]*[BkMGT]$ ]]; then
        local QUOTA_IN_BYTES=${USER_QUOTA[1]%B}
        QUOTA_IN_BYTES=$(numfmt --from=iec "${QUOTA_IN_BYTES^^}")
        USER_ATTRIBUTES+=" userdb_quota_storage_grace=$(( QUOTA_IN_BYTES / 10 ))B"
      fi
    fi
  fi

  echo "${USER_ATTRIBUTES}"
}
