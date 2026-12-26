load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

# Docs: https://docker-mailserver.github.io/docker-mailserver/edge/config/security/rspamd/
# Regression tests for https://github.com/docker-mailserver/docker-mailserver/issues/4364

BATS_TEST_NAME_PREFIX='[Default security stack] '

function teardown() { _default_teardown ; }

@test "should run Rspamd and none of the legacy services by default" {
  export CONTAINER_NAME='dms-test_default-security-stack_defaults'

  # The test helpers pin `DMS_ENABLE_AMAVIS` and `DMS_ENABLE_RSPAMD`, an empty value makes DMS apply its default again:
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_AMAVIS=
    --env DMS_ENABLE_RSPAMD=
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_service rspamd-valkey
  _wait_for_service rspamd
  _wait_for_service postfix

  local SERVICE
  for SERVICE in amavis opendkim opendmarc; do
    _run_in_container /usr/bin/supervisorctl status "${SERVICE}"
    refute_output --partial 'RUNNING'
  done

  _run_in_container postconf -h smtpd_milters
  assert_success
  # shellcheck disable=SC2016
  assert_output '$rspamd_milter'

  _run_in_container postconf -h smtpd_recipient_restrictions
  assert_success
  refute_output --partial 'policyd-spf'
}
