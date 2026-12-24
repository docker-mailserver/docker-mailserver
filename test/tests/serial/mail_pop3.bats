load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[POP3] '
CONTAINER_NAME='dms-test_pop3'

function setup_file() {
  _init_with_defaults

  local CUSTOM_SETUP_ARGUMENTS=(
    --env ENABLE_POP3=1
    --env DMS_TRUSTED_NETWORKS=host
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
}

function teardown_file() { _default_teardown ; }

@test 'server is ready' {
  _run_in_container nc -w 1 0.0.0.0 110
  assert_success
  assert_output --partial '+OK'
}

@test 'authentication works' {
  _send_raw_transaction 'transactions/pop3/pop3-auth.txt' '-w 1 0.0.0.0 110'
  assert_success
}

@test 'added user authentication works' {
  _send_raw_transaction 'transactions/pop3/added-pop3-auth.txt' '-w 1 0.0.0.0 110'
  assert_success
}

# TODO: Remove in favor of a common helper method, as described in vmail-id.bats equivalent test-case
@test 'Mail log is error free' {
  _service_log_should_not_contain_string 'mail' 'non-null host address bits in'
  _service_log_should_not_contain_string 'mail' ': Error:'
}

@test 'no warning about spam in the Junk folder while IMAP is enabled' {
  run docker logs "${CONTAINER_NAME}"
  assert_success
  refute_output --partial 'POP3 clients cannot retrieve spam'
}

@test 'warns about spam in the Junk folder when IMAP is disabled' {
  export CONTAINER_NAME='dms-test_pop3_without-imap'
  local CUSTOM_SETUP_ARGUMENTS=(
    --env ENABLE_POP3=1
    --env ENABLE_IMAP=0
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  run docker logs "${CONTAINER_NAME}"
  assert_success
  assert_output --partial 'POP3 clients cannot retrieve spam'

  _default_teardown
}

@test '(Manage Sieve) disabled per default' {
  _run_in_container nc -z 0.0.0.0 4190
  assert_failure
}
