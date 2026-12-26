load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[Relay] (ENV) '
CONTAINER_NAME='dms-test_default-relay-host'

function setup_file() {
  _init_with_defaults

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_DEFAULT_RELAY_HOST=default.relay.host.invalid:25
    --env DMS_RELAY_USER=smtp_user
    --env DMS_RELAY_PASSWORD=smtp_password
    --env DMS_TRUSTED_NETWORKS=subnet
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
}

function teardown_file() { _default_teardown ; }

@test "'DMS_DEFAULT_RELAY_HOST' should configure 'main.cf:relayhost'" {
  _run_in_container_bash 'grep -e "^relayhost =" /etc/postfix/main.cf'
  assert_output 'relayhost = default.relay.host.invalid:25'
}

@test "'DMS_DEFAULT_RELAY_HOST' with credentials should not use the transport for direct delivery" {
  _run_in_container postconf -hx smtp_tls_security_level
  assert_success
  assert_output 'encrypt'

  _run_in_container postconf -h sender_dependent_default_transport_maps
  assert_success
  assert_output ''
}
