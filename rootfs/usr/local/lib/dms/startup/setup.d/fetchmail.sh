#!/bin/bash

# Docs - Config:
# https://www.fetchmail.info/fetchmail-man.html#the-run-control-file
# Docs - CLI:
# https://www.fetchmail.info/fetchmail-man.html#general-operation
# https://www.fetchmail.info/fetchmail-man.html#daemon-mode

function _setup_fetchmail() {
  if [[ ${DMS_ENABLE_FETCHMAIL} -eq 1 ]]; then
    _log 'trace' 'Enabling and configuring Fetchmail'

    local CONFIGURATION FETCHMAILRC

    CONFIGURATION='/tmp/docker-mailserver/fetchmail.cf'
    FETCHMAILRC='/etc/fetchmailrc'

    # Create `/etc/fetchmailrc` with default global config, optionally appending user-provided config:
    if [[ -f ${CONFIGURATION} ]]; then
      cat /etc/fetchmailrc_general "${CONFIGURATION}" >"${FETCHMAILRC}"
    else
      cat /etc/fetchmailrc_general >"${FETCHMAILRC}"
    fi

    chmod 700 "${FETCHMAILRC}"
    chown fetchmail:root "${FETCHMAILRC}"
  else
    _log 'debug' 'Fetchmail is disabled'
  fi
}

# NOTE: This feature is only actually relevant for entries polling via IMAP (to support leveraging the "IMAP IDLE" extension):
# - With either the `--idle` CLI or `idle` config option present
# - With a constraint on one fetchmail instance per server polled (and only for a single mailbox folder to monitor from that poll entry)
# - Reference: https://otremba.net/wiki/Fetchmail_(Debian)#Immediate_Download_via_IMAP_IDLE
function _setup_fetchmail_parallel() {
  if [[ ${DMS_ENABLE_FETCHMAIL} -eq 1 ]] && [[ ${DMS_FETCHMAIL_PARALLEL} -eq 1 ]]; then
    _log 'trace' 'Enabling and configuring Fetchmail parallel'

    local RC INSTANCE=0
    mkdir -p /etc/fetchmailrc.d

    # Split `/etc/fetchmailrc` into one `/etc/fetchmailrc.d/fetchmail-*.rc` per server (`poll` entry),
    # each of them starts with the global options (all lines before the first `poll` entry):
    _get_valid_lines_from_file /etc/fetchmailrc | awk '
      /^[[:space:]]*poll([[:space:]]|$)/ { COUNTER++ ; RC = "/etc/fetchmailrc.d/fetchmail-" COUNTER ".rc" ; printf "%s", GLOBAL >RC }
      RC == "" { GLOBAL = GLOBAL $0 "\n" ; next }
      { print >RC }
    '

    while [[ -f /etc/fetchmailrc.d/fetchmail-$(( INSTANCE + 1 )).rc ]]; do
      INSTANCE=$(( INSTANCE + 1 ))
      RC="/etc/fetchmailrc.d/fetchmail-${INSTANCE}.rc"

      chmod 700 "${RC}"
      chown fetchmail:root "${RC}"

      # Of an option that is given twice, fetchmail uses the last one.
      # `--idfile`: Every instance replaces the whole file, see `_merge_fetchmail_uidl_caches`.
      _create_service_instance 'fetchmail' "${INSTANCE}" \
        "--verbose --fetchmailrc ${RC} --idfile /var/lib/fetchmail/.fetchmail-UIDL-cache-${INSTANCE}"
    done

    supervisorctl update
  else
    _log 'debug' 'Fetchmail parallel is disabled'
  fi
}
