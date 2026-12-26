load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[Security] (TLS) (DMS_SSL_TYPE) '
CONTAINER1_NAME='dms-test_tls-ssl-type_empty'
CONTAINER2_NAME='dms-test_tls-ssl-type_none'

function teardown() { _default_teardown ; }

@test "startup should fail without a value" {
  export CONTAINER_NAME=${CONTAINER1_NAME}
  local CUSTOM_SETUP_ARGUMENTS=(--env DMS_SSL_TYPE=)
  _init_with_defaults
  # Must fail before DMS waits for the first account:
  rm "${TEST_TMP_CONFIG}/postfix-accounts.cf"
  _common_container_create 'CUSTOM_SETUP_ARGUMENTS'
  _common_container_start
  _repeat_until_success_or_timeout 60 bash -c "[[ \$(docker inspect -f '{{.State.Running}}' ${CONTAINER_NAME}) == 'false' ]]"

  run docker logs "${CONTAINER_NAME}"
  assert_success
  assert_output --partial "'DMS_SSL_TYPE' is required"
}

@test "'none' should disable TLS for inbound connections only" {
  export CONTAINER_NAME=${CONTAINER2_NAME}
  _init_with_defaults
  _common_container_setup

  _run_in_container postconf smtpd_tls_security_level smtp_tls_security_level
  assert_success
  assert_line 'smtpd_tls_security_level = none'
  assert_line 'smtp_tls_security_level = may'

  _run_in_container postconf -P submission/inet/smtpd_tls_security_level submissions/inet/smtpd_tls_wrappermode
  assert_success
  assert_line 'submission/inet/smtpd_tls_security_level = none'
  assert_line 'submissions/inet/smtpd_tls_wrappermode = no'

  _run_in_container doveconf ssl auth_allow_cleartext
  assert_success
  assert_line 'ssl = no'
  assert_line 'auth_allow_cleartext = yes'
}
