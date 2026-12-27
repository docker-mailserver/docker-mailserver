load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[ClamAV] '
CONTAINER_NAME='dms-test_clamav'

function setup_file() {
  _init_with_defaults
  _provide_clamav_database

  # Comment for maintainers about `DMS_TRUSTED_NETWORKS=subnet`:
  # https://github.com/docker-mailserver/docker-mailserver/pull/2815/files#r991087509
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_CLAMAV=1
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_TRUSTED_NETWORKS=subnet
    --env DMS_AMAVIS_LOGLEVEL=2
    --env DMS_CLAMAV_MESSAGE_SIZE_LIMIT=30M
    --env DMS_LOG_LEVEL=trace
    --volume "${CLAMAV_DATABASE}:/var/lib/clamav:ro"
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  # wait for ClamAV to be fully setup or we will get errors on the log
  _repeat_in_container_until_success_or_timeout 60 "${CONTAINER_NAME}" test -e /var/run/clamav/clamd.ctl

  _wait_for_service postfix
  _wait_for_smtp_port_in_container
  _send_email --from 'virus@external.tld' --data 'amavis/virus.txt'
  _wait_for_empty_mail_queue_in_container
}

function teardown_file() { _default_teardown ; }

@test 'log files exist at /var/log/mail directory' {
  _run_in_container_bash "ls -1 /var/log/mail/ | grep -c -E 'clamav|freshclam|mail.log'"
  assert_success
  assert_output 3
}

@test 'should be identified by Amavis' {
  _service_log_should_contain_string 'mail' 'Found secondary av scanner ClamAV-clamscan'
}

@test 'freshclam cron is enabled' {
  _run_in_container_bash "grep '/usr/bin/freshclam' -r /etc/cron.d"
  assert_success
}

@test 'freshclam cron runs every 6 hours at a randomized time' {
  _run_in_container grep -E '^([1-9]|[1-5][0-9]) [0-5]-23/6 \* \* \* clamav \[ -d /var/lib/clamav/first-download \] \|\| /usr/bin/freshclam --quiet$' /etc/cron.d/clamav-freshclam
  assert_success
}

@test 'env DMS_CLAMAV_MESSAGE_SIZE_LIMIT is set correctly' {
  _run_in_container grep -c -E '^(MaxFileSize|MaxScanSize|StreamMaxLength) 30M$' /etc/clamav/clamd.conf
  assert_output '3'
}

@test 'rejects virus' {
  _service_log_should_contain_string 'mail' 'Blocked INFECTED'
  assert_output --partial '<virus@external.tld> -> <user1@localhost.localdomain>'
}

@test 'does not download an existing signature database' {
  _service_log_should_not_contain_string 'mail' 'Downloading the signature database'
}

# These tests must come last, because they stop ClamAV and the container:
@test 'should restart clamd when killed' {
  _should_restart_when_killed 'clamd'
}

@test 'should stop cleanly' {
  _should_stop_cleanly
}
