load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[SMTP] (local postmaster, bare domain) '
CONTAINER_NAME='dms-test_local-postmaster-loop'

function setup_file() {
  _init_with_defaults

  # The default `DMS_POSTMASTER_ADDRESS` is `postmaster@example.test`, which is a local recipient here:
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_FQDN=example.test
  )
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container
}

function teardown_file() { _default_teardown ; }

@test "does not loop between the aliases 'root' and 'postmaster'" {
  _run_in_container postalias -q postmaster /etc/aliases
  assert_failure

  local RECIPIENT
  for RECIPIENT in root amavis clamav; do
    _run_in_container_bash "printf 'Subject: test\n\nx\n' | sendmail -f user1@localhost.localdomain ${RECIPIENT}"
    assert_success
    _wait_for_empty_mail_queue_in_container

    _service_log_should_contain_string 'mail' "orig_to=<${RECIPIENT}>"
    assert_output --partial 'status=sent'
  done

  _service_log_should_not_contain_string 'mail' 'recipient nesting limit exceeded'
}
