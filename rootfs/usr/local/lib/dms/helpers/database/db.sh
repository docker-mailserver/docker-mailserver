#!/bin/bash

# Matches relative path to this scripts parent directory,
# Must be defined above any function that would source relative to it:
# shellcheck source-path=rootfs/usr/local/lib/dms/helpers/database

DMS_CONFIG='/tmp/docker-mailserver'
# Modifications are supported for the following databases:
#
# Accounts and Aliases (The 'virtual' kind):
DATABASE_ACCOUNTS="${DMS_CONFIG}/postfix-accounts.cf"
DATABASE_DOVECOT_MASTERS="${DMS_CONFIG}/dovecot-masters.cf"
DATABASE_VIRTUAL="${DMS_CONFIG}/postfix-virtual.cf"
# Dovecot Quota support:
DATABASE_QUOTA="${DMS_CONFIG}/dovecot-quotas.cf"
# Dovecot shared mailboxes (DMS_ENABLE_SHARED_MAILBOXES):
DATABASE_SHARES="${DMS_CONFIG}/dovecot-shares.cf"
# Relay-Host support:
DATABASE_PASSWD="${DMS_CONFIG}/postfix-sasl-password.cf"
DATABASE_RELAY="${DMS_CONFIG}/postfix-relaymap.cf"

# Individual scripts with convenience methods to manage operations easier:
function _db_import_scripts() {
  # This var is stripped by shellcheck from source paths below,
  # like the shellcheck source-path above, it should match this scripts
  # parent directory, with the rest of the relative path in the source lines:
  local PATH_TO_SCRIPTS='/usr/local/lib/dms/helpers/database'

  source "${PATH_TO_SCRIPTS}/manage/dovecot-quotas.sh"
  source "${PATH_TO_SCRIPTS}/manage/dovecot-shares.sh"
  source "${PATH_TO_SCRIPTS}/manage/postfix-accounts.sh"
  source "${PATH_TO_SCRIPTS}/manage/postfix-virtual.sh"
}
_db_import_scripts

function _db_entry_add_or_append  { _db_operation 'append'  "${@}" ; } # Only used by addalias
function _db_entry_add_or_replace { _db_operation 'replace' "${@}" ; }
function _db_entry_remove         { _db_operation 'remove'  "${@}" ; }

function _db_operation() {
  local DB_ACTION=${1}
  local DATABASE=${2}
  local KEY=${3}
  # Optional arg:
  local VALUE=${4}

  # Released when the script exits, a command may change several entries:
  _create_lock

  # K_DELIMITER provides a match boundary to avoid accidentally matching substrings:
  local K_DELIMITER KEY_LOOKUP
  K_DELIMITER=$(__db_get_delimiter_for "${DATABASE}")
  # Due to usage in regex pattern, KEY needs to be escaped:
  KEY_LOOKUP="$(_escape "${KEY}")${K_DELIMITER}"

  # Support for adding or replacing an entire entry (line):
  # White-space delimiter should be written into DATABASE as 'space' character:
  local V_DELIMITER="${K_DELIMITER}"
  [[ ${V_DELIMITER} == *'\s'* ]] && V_DELIMITER=' '
  local ENTRY="${KEY}${V_DELIMITER}${VALUE}"

  # Support for 'append' + 'remove' operations on value lists:
  # NOTE: Presently only required for `postfix-virtual.cf`.
  local _VALUE_
  _VALUE_=$(_escape "${VALUE}")
  # `postfix-virtual.cf` is using `,` for delimiting a list of recipients:
  [[ ${DATABASE} == "${DATABASE_VIRTUAL}" ]] && V_DELIMITER=','

  # Perform requested operation (`I` in the `sed` expressions, as `_db_has_entry_with_key` ignores case):
  if _db_has_entry_with_key "${KEY}" "${DATABASE}"; then
    # Find entry for key and return status code:
    case "${DB_ACTION}" in
      ( 'append' )
        __db_list_already_contains_value && return 1

        # The first expression is for a KEY without any value, where the line may end right after the KEY:
        sedfile --strict -i \
          -e "s/^\($(_escape "${KEY}")\)\s*$/\1 $(_escape_for_sed "${VALUE}")/I;t" \
          -e "/^${KEY_LOOKUP}/Is/$/${V_DELIMITER}$(_escape_for_sed "${VALUE}")/" \
          "${DATABASE}"
        ;;

      ( 'replace' )
        sedfile --strict -i "s/^${KEY_LOOKUP}.*/$(_escape_for_sed "${ENTRY}")/I" "${DATABASE}"
        ;;

      ( 'remove' )
        if [[ -z ${VALUE} ]]; then # Remove entry for KEY:
          sedfile --strict -i "/^${KEY_LOOKUP}/Id" "${DATABASE}"
        else # Remove target VALUE from entry:
          __db_list_already_contains_value || return 0

          # Postfix accepts V_DELIMITER, white-space or both between the values of a list:
          local SEPARATOR="[[:space:]${V_DELIMITER}]"
          # If an entry for KEY contains an exact match for VALUE (also several times in a row, hence the groups):
          # - If VALUE is the only value => Remove entry (line)
          # - If VALUE is the last value => Remove VALUE
          # - Otherwise => Collapse value to the SEPARATOR in front of it (\1)
          sedfile --strict -i \
            -e "/^${KEY_LOOKUP}${SEPARATOR}*${_VALUE_}\(${SEPARATOR}\+${_VALUE_}\)*${SEPARATOR}*$/Id" \
            -e "/^${KEY_LOOKUP}/Is/\(${SEPARATOR}\+${_VALUE_}\)\+${SEPARATOR}*$//I" \
            -e "/^${KEY_LOOKUP}/Is/\(${SEPARATOR}\)\(${_VALUE_}${SEPARATOR}\+\)\+/\1/Ig" \
            "${DATABASE}"
          fi
        ;;

      ( * ) # Should only fail for developer using this API:
        _exit_with_error "Unsupported DB operation: '${DB_ACTION}'"
        ;;

    esac
  else
    # Entry for key does not exist, DATABASE may be empty, or DATABASE does not exist
    case "${DB_ACTION}" in
      # Fallback action 'Add new entry':
      ( 'append' | 'replace' )
        [[ ! -d ${DMS_CONFIG} ]] && mkdir -p "${DMS_CONFIG}"
        __db_append_entry
        ;;

      # Nothing to remove, return success status
      ( 'remove' )
        return 0
        ;;

      ( * ) # This should not happen if using convenience wrapper methods:
        _exit_with_error "Unsupported DB operation: '${DB_ACTION}'"
        ;;

    esac
  fi
}

# Internal method for: _db_operation
# Files with credentials or aliases are created without access for others (`umask` is scoped to the subshell).
# The mode of an existing file is never changed.
function __db_append_entry() {
  # Without a final newline, the new entry would become part of the last line:
  [[ -s ${DATABASE} ]] && _append_final_newline_if_missing "${DATABASE}"

  case "${DATABASE}" in
    ( "${DATABASE_ACCOUNTS}" | "${DATABASE_DOVECOT_MASTERS}" | "${DATABASE_PASSWD}" | "${DATABASE_VIRTUAL}" )
      ( umask 027 && echo "${ENTRY}" >>"${DATABASE}" )
      ;;

    ( * )
      echo "${ENTRY}" >>"${DATABASE}"
      ;;
  esac
}

# Internal method for: _db_operation
function __db_list_already_contains_value() {
  # Avoids accidentally matching a substring (case-insensitive acceptable):
  # 1. Extract the current value of the entry (`\1`),
  # 2. Value list support: Split values into separate lines (`\n`+`g`) at V_DELIMITER or white-space,
  # 3. Check each line for an exact match of the target VALUE
  sed -ne "s/^${KEY_LOOKUP}\+\(.*\)/\1/Ip" "${DATABASE}" \
    | sed -e "s/[[:space:]${V_DELIMITER}]\+/\n/g" \
    | grep -qi "^${_VALUE_}$"
}


# Internal method for: _db_operation + _db_has_entry_with_key
# References global vars `DATABASE_*`:
function __db_get_delimiter_for() {
  local DATABASE=${1}

  case "${DATABASE}" in
    ( "${DATABASE_ACCOUNTS}" | "${DATABASE_DOVECOT_MASTERS}" )
      echo "|"
      ;;

    # NOTE: These files support white-space delimiters, we have not
    # historically enforced a specific value; as a workaround
    # `_db_operation` will convert to ` ` (space) for writing.
    ( "${DATABASE_PASSWD}" | "${DATABASE_VIRTUAL}" )
      echo "\s"
      ;;

    # An opt-out from relaying is a key without a value, the line may end right after it:
    ( "${DATABASE_RELAY}" )
      echo '\(\s\|$\)'
      ;;

    ( "${DATABASE_QUOTA}" )
      echo ":"
      ;;

    ( * )
      _exit_with_error "Unsupported DB '${DATABASE}'"
      ;;

    esac
}

#
# Validation Methods
#

function _db_has_entry_with_key() {
  local KEY=${1}
  local DATABASE=${2}

  # Fail early if the database file exists but has no content:
  [[ -s ${DATABASE} ]] || return 1

  # K_DELIMITER provides a match boundary to avoid accidentally matching substrings:
  local K_DELIMITER KEY_LOOKUP
  K_DELIMITER=$(__db_get_delimiter_for "${DATABASE}")
  # Due to usage in regex pattern, KEY needs to be escaped:
  KEY_LOOKUP="$(_escape "${KEY}")${K_DELIMITER}"
  # The recipients of an alias may all be on the next lines:
  [[ ${DATABASE} == "${DATABASE_VIRTUAL}" ]] && KEY_LOOKUP="$(_escape "${KEY}")\(\s\|$\)"

  # NOTE:
  # --quiet --no-messages, only return a status code of success/failure.
  # --ignore-case as we don't want duplicate keys that vary by case.
  # --extended-regexp not used, most regex escaping should be forbidden.
  grep --quiet --no-messages --ignore-case "^${KEY_LOOKUP}" "${DATABASE}"
}

function _db_should_exist_with_content() {
  local DATABASE=${1}

  [[ -f ${DATABASE} ]] || _exit_with_error "'${DATABASE}' does not exist"
  [[ -s ${DATABASE} ]] || _exit_with_error "'${DATABASE}' is empty, nothing to list"
}
