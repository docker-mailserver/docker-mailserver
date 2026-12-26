load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

# Originally contributed Jan 2017:
# https://github.com/docker-mailserver/docker-mailserver/pull/461
# Refactored with additional insights:
# https://github.com/docker-mailserver/docker-mailserver/pull/3004

# NOTE: Purpose of feature is to use an ENV instead of providing a `postfix-main.cf`
# to configure a URI for sending mail to an alternative LMTP server.
# TODO: A more appropriate test if keeping this feature would be to run Dovecot via a
# separate container to deliver mail to, and verify it was stored in the expected mail dir.

BATS_TEST_NAME_PREFIX='[ENV] (DMS_POSTFIX_DAGENT) '
CONTAINER_NAME='dms-test_env_postfix-dagent'

function setup_file() {
  export LMTP_URI='lmtp:127.0.0.1:24'
  _init_with_defaults

  local CONTAINER_ARGS_ENV_CUSTOM=(
    --env DMS_TRUSTED_NETWORKS='host'
    --env DMS_POSTFIX_DAGENT="${LMTP_URI}"
  )

  # Add a TCP listener on port 24 to the LMTP service, via a Dovecot config drop-in (`/etc/dovecot/conf.d/`):
  mv "${TEST_TMP_CONFIG}/dovecot-lmtp/user-patches.sh" "${TEST_TMP_CONFIG}/"

  _common_container_setup 'CONTAINER_ARGS_ENV_CUSTOM'
}

function teardown_file() { _default_teardown ; }

@test "should have updated the value of 'main.cf:virtual_transport'" {
  _run_in_container grep "virtual_transport = ${LMTP_URI}" /etc/postfix/main.cf
  assert_success
}

@test "delivers mail to existing account" {
  _wait_for_smtp_port_in_container
  _send_email
  _should_have_delivered_mail_to 'user1@localhost.localdomain'
}
