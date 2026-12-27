load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

# This file tests the first start with ClamAV, when the signature database has to be downloaded.
BATS_TEST_NAME_PREFIX='[ClamAV] (first start) '
CONTAINER_NAME='dms-test_clamav-first-start'

function setup_file() {
  _init_with_defaults
  _provide_clamav_database
  # A copy, because a test removes a file from it:
  cp -R "${CLAMAV_DATABASE}" "${TEST_TMP_CONFIG}/clamav"
  mkdir "${TEST_TMP_CONFIG}/mail-state"

  # Download from a server in the container, which is not running yet, instead of the ClamAV servers:
  cat >"${TEST_TMP_CONFIG}/user-patches.sh" <<'EOF'
#!/bin/bash
sedfile -i 's|^MaxAttempts.*|MaxAttempts 1|' /etc/clamav/freshclam.conf
echo 'PrivateMirror http://127.0.0.1:8000' >>/etc/clamav/freshclam.conf
EOF

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_CLAMAV=1
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_TRUSTED_NETWORKS=subnet
    --volume "${TEST_TMP_CONFIG}/mail-state:/var/mail-state"
  )
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container
}

function teardown_file() { _default_teardown ; }

@test 'keeps running and logs an error when the download fails' {
  _repeat_in_container_until_success_or_timeout 30 "${CONTAINER_NAME}" \
    grep -F 'The download of the signature database failed' /var/log/mail/mail.log

  _run_in_container supervisorctl status clamav
  assert_success
  assert_output --partial 'RUNNING'
}

@test 'Amavis defers mail while there is no database' {
  _send_email

  _repeat_in_container_until_success_or_timeout 60 "${CONTAINER_NAME}" \
    grep -E 'status=deferred .*ALL VIRUS SCANNERS FAILED' /var/log/mail/mail.log
}

@test 'does not use an incomplete database' {
  mv "${TEST_TMP_CONFIG}/clamav/main.cvd" "${TEST_TMP_CONFIG}/main.cvd"
  _run_in_container_bash 'python3 -m http.server --directory /tmp/docker-mailserver/clamav 8000 &>/dev/null &'
  _wait_for_tcp_port_in_container 8000
  # One that was already there must not stay in use either:
  _run_in_container cp /tmp/docker-mailserver/clamav/daily.cvd /var/lib/clamav/
  assert_success

  # Do not wait for the next attempt:
  _run_in_container supervisorctl restart clamav
  assert_success
  _repeat_in_container_until_success_or_timeout 60 "${CONTAINER_NAME}" \
    bash -c '[[ $(grep -c "The download of the signature database failed" /var/log/mail/mail.log) -eq 2 ]]'

  _run_in_container_bash 'ls /var/lib/clamav/first-download/daily.cvd'
  assert_success
  # `clamscan`, which Amavis falls back to, would find a database here:
  _run_in_container_bash 'ls /var/lib/clamav/*.cvd'
  assert_failure
}

@test 'starts ClamAV once the database is downloaded to the state volume' {
  mv "${TEST_TMP_CONFIG}/main.cvd" "${TEST_TMP_CONFIG}/clamav/main.cvd"
  _run_in_container supervisorctl restart clamav
  assert_success

  _repeat_in_container_until_success_or_timeout 90 "${CONTAINER_NAME}" test -S /var/run/clamav/clamd.ctl
  _service_log_should_contain_string 'mail' 'The signature database is complete'

  _run_in_container_bash 'ls /var/mail-state/lib-clamav/{daily,main}.cvd'
  assert_success
  _run_in_container test -d /var/mail-state/lib-clamav/first-download
  assert_failure

  # The deferred mail is delivered now:
  _run_in_container postqueue -f
  assert_success
  _wait_for_empty_mail_queue_in_container
  _service_log_should_contain_string 'mail' 'Passed CLEAN'
}

@test 'does not download the database again after a restart' {
  _run_in_container supervisorctl restart clamav
  assert_success

  _run_in_container grep -c 'Downloading the signature database' /var/log/mail/mail.log
  assert_output '3'
}
