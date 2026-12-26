load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[Configuration] (old ENV names) '
CONTAINER_NAME='dms-test_old-env-names'

function teardown() { _default_teardown ; }

@test "should refuse to start and name the replacement of each old ENV" {
  local CUSTOM_SETUP_ARGUMENTS=(
    --env ENABLE_RSPAMD=1
    --env RELAY_PORT=
    --env RELAY_HOST=mail.example.test
    --env DEFAULT_RELAY_HOST=
    --env RELAY_PASSWORD__FILE=/path/to/file
    --env LDAP_TLS_REQUIRE_CERT=yes
    --env POSTFIX_GROUPS_LEAF_RESULT_ATTRIBUTE=mail
    --env DOVECOT_USER_FILTER='(mail=%{user})'
    --env OVERRIDE_HOSTNAME=mail.example.test
    --env LOGWATCH_SENDER=
    --env PFLOGSUMM_RECIPIENT=user@example.test
    --env NETWORK_INTERFACE=eth0
    --env SSL_DOMAIN='*.example.test'
    # Similar names which do not belong to DMS:
    --env LDAP_PORT=tcp://127.0.0.1:389
    --env TZ=Etc/UTC
  )
  _init_with_defaults
  _common_container_create 'CUSTOM_SETUP_ARGUMENTS'
  _common_container_start
  _repeat_until_success_or_timeout 60 bash -c "[[ \$(docker inspect -f '{{.State.Running}}' ${CONTAINER_NAME}) == 'false' ]]"

  run docker logs "${CONTAINER_NAME}"
  assert_success
  assert_line --partial "'ENABLE_RSPAMD' is not supported anymore, use 'DMS_ENABLE_RSPAMD' instead"
  assert_line --partial "'RELAY_PORT' is not supported anymore, use 'DMS_DEFAULT_RELAY_HOST=[<HOST>]:<PORT>' instead"
  assert_line --partial "'RELAY_HOST' is not supported anymore, use 'DMS_DEFAULT_RELAY_HOST=[<HOST>]:<PORT>' instead"
  assert_line --partial "'DEFAULT_RELAY_HOST' is not supported anymore, use 'DMS_DEFAULT_RELAY_HOST' instead"
  assert_line --partial "'RELAY_PASSWORD__FILE' is not supported anymore, use 'DMS_RELAY_PASSWORD__FILE' instead"
  assert_line --partial "'LDAP_TLS_REQUIRE_CERT' is not supported anymore, use 'DMS_LDAP_TLS_REQUIRE_CERT' instead"
  assert_line --partial "'POSTFIX_GROUPS_LEAF_RESULT_ATTRIBUTE' is not supported anymore, use 'DMS_POSTFIX_GROUPS_LEAF_RESULT_ATTRIBUTE' instead"
  assert_line --partial "'DOVECOT_USER_FILTER' is not supported anymore, use 'DMS_DOVECOT_USERDB_LDAP_FILTER' instead"
  assert_line --partial "'OVERRIDE_HOSTNAME' is not supported anymore, use 'DMS_FQDN' instead"
  assert_line --partial "'LOGWATCH_SENDER' is not supported anymore, use 'DMS_REPORT_SENDER' instead"
  assert_line --partial "'PFLOGSUMM_RECIPIENT' is not supported anymore, use 'DMS_REPORT_RECIPIENT' instead"
  assert_line --partial "'NETWORK_INTERFACE' has been removed"
  assert_line --partial "'SSL_DOMAIN' has been removed"
  refute_output --partial 'LDAP_PORT'
  refute_output --partial "'TZ'"
  refute_output --partial 'is up and running'
}
