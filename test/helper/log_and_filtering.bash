#!/bin/bash

# ? ABOUT: Functions defined here aid in working with logs and filtering them.

# ! ATTENTION: This file is loaded by `common.sh` - do not load it yourself!
# ! ATTENTION: This file requires helper functions from `common.sh`!

# shellcheck disable=SC2034,SC2155

# Assert that the number of lines output by a previous command matches the given amount (${1}).
# `lines` is a special BATS variable updated via `run`.
#
# @param ${1} = number of lines that the output should have
function _should_output_number_of_lines() {
  # shellcheck disable=SC2154
  assert_equal "${#lines[@]}" "${1:?Number of lines not provided}"
}

# Filters a service's logs (under `/var/log/supervisor/<SERVICE>.log`) given a specific string.
#
# @param ${1} = service name
# @param ${2} = string to filter by
# @param ...  = options given to `grep` (which is used to filter logs)
function _filter_service_log() {
  local SERVICE=${1:?Service name must be provided}
  local STRING=${2:?String to match must be provided}
  shift 2

  local FILE="/var/log/supervisor/${SERVICE}.log"
  # Alternative log location fallback:
  [[ -f ${FILE} ]] || FILE="/var/log/mail/${SERVICE}.log"
  _run_in_container grep "${@}" "${STRING}" "${FILE}"
}

# Prints the entirety of the primary mail log.
# Avoid using this method when you could filter more specific log lines with:
#
# 1. _filter_service_log
# 2. _service_log_should[_not]_contain_string
function _show_complete_mail_log() {
  _run_in_container cat /var/log/mail/mail.log
}

# Like `_filter_service_log` but asserts that the string was found.
#
# @param ${1} = service name
# @param ${2} = string to filter by
function _service_log_should_contain_string() {
  _filter_service_log "${1}" "${2}" --fixed-strings
  assert_success
}

# Like `_filter_service_log` but asserts that the string was _not_ found.
#
# @param ${1} = service name
# @param ${2} = string to filter by
function _service_log_should_not_contain_string() {
  _filter_service_log "${1}" "${2}" --fixed-strings
  assert_failure
}

# Like `_filter_service_log` but asserts that the string was found.
# Uses regular expressions under the hood for pattern matching.
#
# @param ${1} = service name
# @param ${2} = regular expression to filter by
function _service_log_should_contain_string_regexp() {
  _filter_service_log "${1}" "${2}" --extended-regexp
  assert_success
}

# Like `_filter_service_log` but asserts that the string was _not_ found.
# Uses regular expressions under the hood for pattern matching.
#
# @param ${1} = service name
# @param ${2} = regular expression to filter by
function _service_log_should_not_contain_string_regexp() {
  _filter_service_log "${1}" "${2}" --extended-regexp
  assert_failure
}

# Asserts that the mail log has no lines which indicate a problem with the configuration, permissions or a service.
function _should_have_error_free_mail_log() {
  local ERRORS=(
    # Postfix: https://serverfault.com/questions/934703/postfix-451-4-3-0-temporary-lookup-failure
    'non-null host address bits in'
    # Postfix delivery failure: https://github.com/docker-mailserver/docker-mailserver/issues/230
    'mail system configuration error'
    # Dovecot, and the reply to Postfix when Dovecot cannot store a mail:
    ': Error:'
    'Internal error occurred'
    # Unknown error source: https://github.com/docker-mailserver/docker-mailserver/pull/320
    'not writable'
    'Permission denied'
    # Amavis: https://forum.howtoforge.com/threads/postfix-smtp-error-caused-by-clamav-cant-connect-to-a-unix-socket-var-run-clamav-clamd-ctl.81002/
    '(!)connect'
    # Postfix: https://github.com/docker-mailserver/docker-mailserver/pull/2597
    # Log line match example: https://github.com/docker-mailserver/docker-mailserver/pull/2598#issuecomment-1141176633
    'using backwards-compatible default setting'
    # Postgrey: https://github.com/docker-mailserver/docker-mailserver/pull/612#discussion_r117635774
    'connect to 127.0.0.1:10023: Connection refused'
  )

  # `grep` treats each line of the pattern as a separate string to match:
  _filter_service_log 'mail' "$(printf '%s\n' "${ERRORS[@]}")" --fixed-strings
  # `1` means no match, a missing log file has a different exit code:
  assert_failure 1
  # `docker exec` also fails with `1` when the container is not running, but prints an error:
  assert_output ''
}

# Waits until Postfix has passed a mail for the recipient to Dovecot (LMTP) and asserts that Dovecot has stored it.
# This fails at the first failed attempt to pass it to Dovecot and shows the log line, which has the reason.
# If the mail does not get that far (e.g., because of Amavis), this times out and the mail queue is printed.
#
# ## Attention
#
# Use this only when the log has a single mail for the given parameters.
# Otherwise use `_wait_for_empty_mail_queue_in_container` and check the logs or the mailbox.
# With Amavis, the matched log line has no `orig_to`, so do not provide the second parameter.
#
# @param ${1} = mail address of the account that receives the mail
# @param ${2} = address the mail was sent to, if an alias was resolved [OPTIONAL]
function _should_have_delivered_mail_to() {
  local RECIPIENT="to=<${1:?Recipient must be provided}>"
  [[ -z ${2:-} ]] || RECIPIENT+=", orig_to=<${2}>"

  # Example of a matching log line:
  # postfix/lmtp[1274]: 0EA424ABE7D9: to=<user1@localhost.localdomain>, relay=127.0.0.1[127.0.0.1]:24, delay=0.13, delays=0.07/0.01/0.01/0.05, dsn=2.0.0, status=sent (250 2.0.0 <user1@localhost.localdomain> ixPpB+Zvv2P7BAAAUi6ngw Saved)
  run _repeat_in_container_until_success_or_timeout "${TEST_TIMEOUT_IN_SECONDS}" "${CONTAINER_NAME}" \
    grep "postfix/lmtp.* ${RECIPIENT}, .*status=" /var/log/mail/mail.log
  # shellcheck disable=SC2154
  [[ ${status} -eq 0 ]] || _exec_in_container mailq >&2
  assert_success
  assert_output --regexp 'status=sent .* Saved\)$'
  _should_output_number_of_lines 1
}

# Filters the mail log by the given MSG_ID (Message-ID) parameter,
# printing log lines which include the associated Postfix Queue ID.
#
# @param ${1} = The local-part of a Message-ID header value (`<local-part@domain-part>`)
function _print_mail_log_of_queue_id_from_msgid() {
  # A unique ID Postfix generates for tracking queued mail as it's processed.
  # The length can vary (as per the postfix docs). Hence, we use a range to safely capture it.
  # https://github.com/docker-mailserver/docker-mailserver/pull/3747#discussion_r1446679671
  local QUEUE_ID_REGEX='[A-Z0-9]{9,12}'

  local MSG_ID=$(__construct_msgid "${1:?The local-part for MSG_ID was not provided}")
  shift 1

  _wait_for_empty_mail_queue_in_container

  QUEUE_ID=$(_exec_in_container tac /var/log/mail.log                    \
    | grep -E "postfix/cleanup.*: ${QUEUE_ID_REGEX}:.*message-id=${MSG_ID}" \
    | grep -E --only-matching --max-count 1 "${QUEUE_ID_REGEX}" || :)

  # We perform plausibility checks on the IDs.
  assert_not_equal "${QUEUE_ID}" ''
  run echo "${QUEUE_ID}"
  assert_line --regexp "^${QUEUE_ID_REGEX}$"

  # Postfix specific logs:
  _filter_service_log 'mail' "${QUEUE_ID}"
}

# A convenience method that filters for Dovecot specific logs with a `msgid` field that matches the MSG_ID input.
#
# @param ${1} = The local-part of a Message-ID header value (`<local-part@domain-part>`)
function _print_mail_log_for_msgid() {
  local MSG_ID=$(__construct_msgid "${1:?The local-part for MSG_ID was not provided}")
  shift 1

  # Dovecot specific logs:
  _filter_service_log 'mail' "msgid=${MSG_ID}"
}

# Filters a service's logs (under `/var/log/supervisor/<SERVICE>.log`) given a specific string.
#
# @param ${1} = service name
# @param ${2} = string to filter by
# @param ...  = options given to `grep` (which is used to filter logs)
function _filter_container_service_log() {
  local SERVICE=${1:?Service name must be provided}
  local STRING=${2:?String to match must be provided}
  shift 2

  local FILE="/var/log/supervisor/${SERVICE}.log"
  # Alternative log location fallback:
  _exec_in_container test -f "${FILE}" || FILE="/var/log/mail/${SERVICE}.log"
  _run_in_container grep "${@}" "${STRING}" "${FILE}"
}

# Like `_filter_container_service_log` but asserts that the string was found.
#
# @param ${1} = service name
# @param ${2} = string to filter by
function _container_service_log_should_contain_string() {
  _filter_container_service_log "${1}" "${2}" --fixed-strings
  assert_success
}

# Like `_filter_container_service_log` but asserts that the string was _not_ found.
#
# @param ${1} = service name
# @param ${2} = string to filter by
function _container_service_log_should_not_contain_string() {
  _filter_container_service_log "${1}" "${2}" --fixed-strings
  assert_failure
}
