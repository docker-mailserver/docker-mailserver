#!/bin/bash

# Manage DB writes for: DATABASE_VIRTUAL

# A virtual alias may be any of `user@domain`, `user`, `@domain`.
# Recipients are local (internal services), hosted (managed accounts), remote (third-party MTA), or aliases themselves,
# An alias may redirect mail to one or more recipients. If a recipient is an alias Postfix will recursively resolve it.
#
# WARNING: Support for multiple and recursive recipients may not be well supported by this projects scripts/features.
# One of those features is Dovecot Quota support, which uses a naive workaround for supporting quota checks for inbound
# mail to an alias address.

# Logic to perform for requested operations handled here:
function _manage_virtual_aliases() {
  local ACTION=${1}
  local MAIL_ALIAS=${2}
  local RECIPIENT=${3}

  # Validation error handling expects that the caller has defined a '__usage' method:
  [[ -z ${MAIL_ALIAS} ]] && { __usage ; _exit_with_error 'No alias specified'     ; }
  [[ -z ${RECIPIENT}  ]] && { __usage ; _exit_with_error 'No recipient specified' ; }

  local DATABASE_VIRTUAL='/tmp/docker-mailserver/postfix-virtual.cf'
  # RECIPIENT may be a list, handle each address on its own:
  local RECIPIENTS ADDRESS
  IFS=$', \t' read -r -a RECIPIENTS <<< "${RECIPIENT}"

  # `_db_operation` changes single lines. It would e.g. remove only the first line of an entry that continues on the
  # next line, then Postfix adds the recipients of the remaining lines to the alias above:
  _create_lock
  if grep --quiet --no-messages '^[[:blank:]]\+[^#[:space:]]' "${DATABASE_VIRTUAL}"; then
    local ENTRIES
    ENTRIES=$(_join_continued_lines "${DATABASE_VIRTUAL}") || _exit_with_error "Could not read '${DATABASE_VIRTUAL}'"
    echo "${ENTRIES}" >"${DATABASE_VIRTUAL}"
  fi

  case "${ACTION}" in
    # Associate RECIPIENT to MAIL_ALIAS:
    ( 'update' )
      if _db_has_entry_with_key "${MAIL_ALIAS}" "${DATABASE_ACCOUNTS}"; then
        _exit_with_error "'${MAIL_ALIAS}' is already defined as an account"
      fi
      # Fails only when no recipient was added:
      local STATUS=1
      for ADDRESS in "${RECIPIENTS[@]}"; do
        [[ -n ${ADDRESS} ]] || continue
        _db_entry_add_or_append "${DATABASE_VIRTUAL}" "${MAIL_ALIAS}" "${ADDRESS}" && STATUS=0
      done
      return "${STATUS}"
      ;;

    # Removes RECIPIENT from MAIL_ALIAS - or all aliases when MAIL_ALIAS='_':
    # NOTE: If a matched alias has no additional recipients, it is also removed.
    ( 'delete' )
      # Any alias, but not comment lines:
      [[ ${MAIL_ALIAS} == '_' ]] && MAIL_ALIAS='[^#[:space:]]\S*'
      for ADDRESS in "${RECIPIENTS[@]}"; do
        [[ -n ${ADDRESS} ]] || continue
        _db_entry_remove "${DATABASE_VIRTUAL}" "${MAIL_ALIAS}" "${ADDRESS}" || return 1
      done
      ;;

    ( * ) # This should not happen if using convenience wrapper methods:
      _exit_with_error "Unsupported Action: '${ACTION}'"
      ;;

  esac
}

# Convenience wrappers:
function _manage_virtual_aliases_update { _manage_virtual_aliases 'update' "${@}" ; } # addalias
function _manage_virtual_aliases_delete { _manage_virtual_aliases 'delete' "${@}" ; } # delalias, delmailuser
