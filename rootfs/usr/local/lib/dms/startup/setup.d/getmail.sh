#!/bin/bash

function _setup_getmail() {
  if [[ ${DMS_ENABLE_GETMAIL} -eq 1 ]]; then
    _log 'trace' 'Preparing Getmail configuration'

    local FILE GETMAIL_RC ID GETMAIL_DIR INSTANCE=0

    local GETMAIL_CONFIG_DIR='/tmp/docker-mailserver/getmail'
    local GETMAIL_RC_DIR='/etc/getmailrc.d'
    local GETMAIL_RC_GENERAL_CF="${GETMAIL_CONFIG_DIR}/getmailrc_general.cf"
    local GETMAIL_RC_GENERAL='/etc/getmailrc_general'

    # Create the directory /etc/getmailrc.d to place the user config in later.
    mkdir -p "${GETMAIL_RC_DIR}"

    # Check if custom getmailrc_general.cf file is present.
    if [[ -f "${GETMAIL_RC_GENERAL_CF}" ]]; then
      _log 'debug' "Custom 'getmailrc_general.cf' found"
      cp "${GETMAIL_RC_GENERAL_CF}" "${GETMAIL_RC_GENERAL}"
      # The config of each account is appended to it:
      _append_final_newline_if_missing "${GETMAIL_RC_GENERAL}"
    fi

    # Generate getmailrc configs, starting with the `/etc/getmailrc_general` base config, then appending users own config to the end.
    for FILE in "${GETMAIL_CONFIG_DIR}"/*.cf; do
      [[ -f ${FILE} ]] && [[ ${FILE} != "${GETMAIL_RC_GENERAL_CF}" ]] || continue
      ID=$(basename "${FILE}" .cf)

      # The ID is embedded into a supervisord `command=` line, where quotes, spaces and `%` break parsing.
      if [[ ${DMS_GETMAIL_PARALLEL} -eq 1 ]] && [[ ! ${ID} =~ ^[A-Za-z0-9._-]+$ ]]; then
        _log 'warn' "Skipping getmail config '${ID}': with DMS_GETMAIL_PARALLEL=1, names may only contain 'A-Z', 'a-z', '0-9', '.', '_' and '-'"
        continue
      fi

      _log 'debug' "Processing getmail config '${ID}'"

      GETMAIL_RC=${GETMAIL_RC_DIR}/${ID}
      cat "${GETMAIL_RC_GENERAL}" "${FILE}" >"${GETMAIL_RC}"

      # A separate service for each config enables the use of the "IMAP IDLE" extension for the immediate download of new mail.
      if [[ ${DMS_GETMAIL_PARALLEL} -eq 1 ]]; then
        INSTANCE=$(( INSTANCE + 1 ))
        _create_service_instance 'getmail' "${INSTANCE}" "${GETMAIL_RC}"
      fi
    done

    # Strip read access from non-root due to files containing secrets:
    chmod -R 600 "${GETMAIL_RC_DIR}"

    if [[ ${DMS_GETMAIL_PARALLEL} -eq 1 ]]; then
      supervisorctl update
    elif [[ -n ${DMS_GETMAIL_IDLE} ]]; then
      _log 'warn' "DMS_GETMAIL_IDLE is set but has no effect unless DMS_GETMAIL_PARALLEL=1"
    fi

    # Directory, where "oldmail" files are stored.
    # For more information see: https://getmail6.org/faq.html#faq-about-oldmail
    # The debug command for getmail expects this location to exist.
    GETMAIL_DIR=/var/lib/getmail
    _log 'debug' "Creating getmail state-dir '${GETMAIL_DIR}'"
    mkdir -p "${GETMAIL_DIR}"
  else
    _log 'debug' 'Getmail is disabled'
  fi
}
