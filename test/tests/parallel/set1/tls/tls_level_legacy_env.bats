load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[Security] (TLS) (legacy ENV) '
CONTAINER_NAME='dms-test_tls-level-legacy-env'

function setup_file() {
  _init_with_defaults
  local CUSTOM_SETUP_ARGUMENTS=(--env TLS_LEVEL=intermediate)
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
}

function teardown_file() { _default_teardown ; }

@test 'the old TLS_LEVEL variable logs an error and does not change the default profile' {
  run docker logs "${CONTAINER_NAME}"
  assert_success
  assert_output --partial "'TLS_LEVEL' has been renamed to 'DMS_TLS_LEVEL'"

  _run_in_container postconf -h tls_high_cipherlist
  assert_success
  assert_output 'ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256'
}
