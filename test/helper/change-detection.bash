#!/bin/bash

# TODO: Functions need documentation (adhere to doc conventions!)
# ? ABOUT: Functions defined here aid with the change-detection functionality of DMS.

# ! -------------------------------------------------------------------
# ? >> Miscellaneous initialization functionality

# shellcheck disable=SC2155

load "${REPOSITORY_ROOT}/test/helper/common"

# ? << Miscellaneous initialization functionality
# ! -------------------------------------------------------------------
# ? >> Change-detection helpers

# TODO documentation @polarathene
#
# ## Note
#
# Relies on ENV `DMS_LOG_LEVEL=debug` or higher
#
# @param ${1} = expected count
# @param ${2} = container name [OPTIONAL]
function _wait_until_expected_count_is_matched() {
  # WARNING: Keep in mind it is a '>=' comparison.
  # If you provide an explicit count to match, ensure it is not too low to cause a false-positive.
  # shellcheck disable=SC2329
  function __has_expected_count() {
    # NOTE: `|| true` required due to `set -e` usage:
    # https://github.com/docker-mailserver/docker-mailserver/pull/2997#discussion_r1070583876
    [[ $(_exec_in_container grep --count "${MATCH_CONTENT}" "${MATCH_IN_LOG}" || true) -ge "${EXPECTED_COUNT}" ]]
  }

  local EXPECTED_COUNT=${1:?Expected count must be provided}
  local CONTAINER_NAME=$(__handle_container_name "${2:-}")

  # Ensure the container is configured with the required `DMS_LOG_LEVEL` ENV:
  assert_regex "$(_exec_in_container env | grep '^DMS_LOG_LEVEL=')" '=(debug|trace)$'

  _repeat_until_success_or_timeout 20 __has_expected_count
}

function _wait_until_change_detection_event_begins() {
  local MATCH_CONTENT='Change detected'
  local MATCH_IN_LOG='/var/log/supervisor/changedetector.log'

  _wait_until_expected_count_is_matched "${@}"
}

# Without an expected count, waits until the current content of all monitored files has been applied.
#
# ## Note
#
# Change events can start and finish all within < 1 sec, possibly before this function is called.
# Hence do not wait for "one more event than now" here, that event may never happen.
#
# `dovecot reload` may still be in progress afterwards, retry `doveadm` queries that follow.
#
# @param ${1} = expected count [OPTIONAL]
# @param ${2} = container name [OPTIONAL]
function _wait_until_change_detection_event_completes() {
  if [[ -z ${1:-} ]]; then
    # Same environment as in `check-for-changes.sh`, which updates the checksum file once a change is applied:
    # shellcheck disable=SC2016
    _repeat_in_container_until_success_or_timeout 60 "$(__handle_container_name "${2:-}")" /bin/bash -c '
      source /usr/local/lib/dms/helpers/index.sh
      source /etc/dms-settings
      _obtain_hostname_and_domainname
      _rspamd_get_envs
      _monitored_files_checksums | cmp --silent -- - "${CHKSUM_FILE}"'
    return
  fi

  # shellcheck disable=SC2034
  local MATCH_CONTENT='Completed handling of detected change'
  # shellcheck disable=SC2034
  local MATCH_IN_LOG='/var/log/supervisor/changedetector.log'

  _wait_until_expected_count_is_matched "${@}"
}

function _get_logs_since_last_change_detection() {
  # shellcheck disable=SC2034
  local CONTAINER_NAME=$(__handle_container_name "${1:-}")
  local MATCH_IN_FILE='/var/log/supervisor/changedetector.log'
  local MATCH_STRING='Change detected'

  # Read file in reverse, collect lines until match with sed is found,
  # then stop and return these lines back in original order (flipped again through tac):
  _exec_in_container_bash "tac ${MATCH_IN_FILE} | sed '/${MATCH_STRING}/q' | tac"
}

# ? << Change-detection helpers
# ! -------------------------------------------------------------------
