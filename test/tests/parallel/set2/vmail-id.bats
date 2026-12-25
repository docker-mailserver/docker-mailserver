load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[ENV] (DMS_VMAIL_UID + DMS_VMAIL_GID) '
CONTAINER_NAME='dms-test_env-change-vmail-id'

function setup_file() {
  _init_with_defaults

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_TRUSTED_NETWORKS=host
    --env DMS_VMAIL_UID=9042
    --env DMS_VMAIL_GID=9042
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container
}

function teardown_file() { _default_teardown ; }

@test 'vmail user has the custom IDs and cannot log in' {
  _run_in_container getent passwd vmail
  assert_success
  assert_output 'vmail:x:9042:9042::/nonexistent:/usr/sbin/nologin'

  _run_in_container getent shadow vmail
  assert_success
  assert_output --regexp '^vmail:!:'
}

@test 'should successfully deliver mail' {
  _send_email --header 'Subject: Test Message existing-user1'
  _should_have_delivered_mail_to 'user1@localhost.localdomain'

  # Verify successful delivery via Dovecot to `/var/mail` account by searching for the subject:
  _run_in_container grep -R \
    'Subject: Test Message existing-user1' \
    '/var/mail/localhost.localdomain/user1/new/'
  assert_success
  _should_output_number_of_lines 1
}

@test 'Mail log is error free' {
  _should_have_error_free_mail_log
}
