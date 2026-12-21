load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[Dovecot Sockets] '
CONTAINER_NAME='dms-test_dovecot-sockets'

function setup_file() {
  _init_with_defaults
  _common_container_setup
  _wait_for_service dovecot
}

function teardown_file() { _default_teardown ; }

# Processes that use `auth-master` start as root, so it does not need the `docker` (vmail) user or `CAP_DAC_OVERRIDE`.
@test 'auth-master socket is owned by root and only accessible by root' {
  _run_in_container stat --format '%U:%G %a' /run/dovecot/auth-master
  assert_success
  assert_output 'root:root 600'
}
