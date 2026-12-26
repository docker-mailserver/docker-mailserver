#!/bin/bash

declare -a FUNCS_CHECK

function _register_check_function() {
  FUNCS_CHECK+=("${1}")
  _log 'trace' "${1}() registered"
}

function _check() {
  _log 'info' 'Checking configuration'
  for FUNC in "${FUNCS_CHECK[@]}"; do
    ${FUNC}
  done
}

function _check_hostname() {
  _log 'debug' 'Checking that hostname/domainname is provided or overridden'

  _log 'debug' "Domain has been set to ${DOMAINNAME}"
  _log 'debug' "Hostname has been set to ${HOSTNAME}"

  # HOSTNAME should be an FQDN (eg: hostname.domain)
  if ! grep -q -E '^(\S+[.]\S+)$' <<< "${HOSTNAME}"; then
    _dms_panic__general 'Setting hostname/domainname is required'
  fi
}

function _check_ssl_type() {
  if [[ -z ${DMS_SSL_TYPE} ]]; then
    _dms_panic__general "'DMS_SSL_TYPE' is required, set it to 'none' to run without TLS (insecure)"
  fi
}

function _check_spam_prefix() {
  # This check should be independent of DMS_ENABLE_POP3 and DMS_ENABLE_IMAP
  if [[ ${DMS_MOVE_SPAM_TO_JUNK} -eq 0 ]] \
  && [[ -z ${DMS_SPAM_SUBJECT} ]]; then
    _log 'warn' "'DMS_MOVE_SPAM_TO_JUNK=0' and 'DMS_SPAM_SUBJECT' is empty - make sure this is intended: spam e-mails might not be immediately recognizable in this configuration"
  fi
}

function _check_pop3_spam_to_junk() {
  # POP3 only retrieves the inbox, without IMAP nothing else can access the Junk folder
  if [[ ${DMS_ENABLE_POP3} -eq 1 ]] \
  && [[ ${DMS_ENABLE_IMAP} -eq 0 ]] \
  && [[ ${DMS_MOVE_SPAM_TO_JUNK} -eq 1 ]]; then
    _log 'warn' "'DMS_ENABLE_IMAP=0' and 'DMS_MOVE_SPAM_TO_JUNK=1' - POP3 clients cannot retrieve spam from the Junk folder, set 'DMS_MOVE_SPAM_TO_JUNK=0' to deliver it to the inbox"
  fi
}
