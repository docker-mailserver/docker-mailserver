load "${REPOSITORY_ROOT}/test/helper/change-detection"
load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[SMTP] (local service accounts) '
CONTAINER_NAME='dms-test_local-service-accounts'

function setup_file() {
  _init_with_defaults
  local CUSTOM_SETUP_ARGUMENTS=(
    --env POSTMASTER_ADDRESS=user1@localhost.localdomain
  )
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container
}

function teardown_file() { _default_teardown ; }

@test "delivers mail for 'amavis' and 'clamav' to 'POSTMASTER_ADDRESS'" {
  local SERVICE_ACCOUNT
  for SERVICE_ACCOUNT in amavis clamav; do
    _run_in_container_bash "printf 'Subject: test\n\nx\n' | sendmail -f user1@localhost.localdomain ${SERVICE_ACCOUNT}"
    assert_success
    _wait_for_empty_mail_queue_in_container

    _service_log_should_contain_string 'mail' "to=<user1@localhost.localdomain>, orig_to=<${SERVICE_ACCOUNT}>"
    assert_output --partial 'status=sent'
  done
}

@test "keeps an alias for a service account from 'postfix-aliases.cf'" {
  _run_in_container_bash 'printf "clamav: user2@otherdomain.tld\n" >/tmp/docker-mailserver/postfix-aliases.cf'
  _wait_until_change_detection_event_completes

  _run_in_container postalias -q clamav /etc/aliases
  assert_success
  assert_output 'user2@otherdomain.tld'
  _run_in_container postalias -q amavis /etc/aliases
  assert_success
  assert_output 'root'
}
