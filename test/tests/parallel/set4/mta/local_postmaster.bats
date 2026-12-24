load "${REPOSITORY_ROOT}/test/helper/change-detection"
load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

# https://github.com/docker-mailserver/docker-mailserver/issues/3769
BATS_TEST_NAME_PREFIX='[SMTP] (local postmaster) '
CONTAINER_NAME='dms-test_local-postmaster'

function setup_file() {
  _init_with_defaults

  # Its `/^postmaster@/` rule would redirect the mail before it reaches local delivery:
  rm "${TEST_TMP_CONFIG}/postfix-regexp.cf"

  local CUSTOM_SETUP_ARGUMENTS=(
    --env POSTMASTER_ADDRESS=user1@localhost.localdomain
  )
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container
}

function teardown_file() { _default_teardown ; }

@test "delivers mail for 'postmaster' to 'POSTMASTER_ADDRESS'" {
  _run_in_container_bash 'printf "Subject: test\n\nx\n" | sendmail -f user1@localhost.localdomain postmaster'
  assert_success
  _wait_for_empty_mail_queue_in_container

  _service_log_should_contain_string 'mail' 'to=<user1@localhost.localdomain>, orig_to=<postmaster>'
  assert_output --partial 'status=sent'
  _service_log_should_not_contain_string 'mail' 'required alias not found'
}

@test "keeps a 'postmaster' alias from 'postfix-aliases.cf'" {
  _run_in_container_bash 'printf "postmaster: user2@otherdomain.tld" >/tmp/docker-mailserver/postfix-aliases.cf'
  _wait_until_change_detection_event_completes

  _run_in_container postalias -q postmaster /etc/aliases
  assert_success
  assert_output 'user2@otherdomain.tld'
}
