load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[SRS] '
CONTAINER_NAME='dms-test_srs'

function setup_file() {
  _init_with_defaults

  # Delivers mail for `forwarded.test` to a local SMTP server that writes it to `/tmp/smtp-sink.txt`:
  echo 'transport_maps = inline:{forwarded.test=smtp:[127.0.0.1]:2525}' >"${TEST_TMP_CONFIG}/postfix-main.cf"
  echo 'lmtp_generic_maps = inline:{custom@external.tld=mapped@external.tld}' >>"${TEST_TMP_CONFIG}/postfix-main.cf"
  # One local and one external recipient:
  echo 'both@localhost.localdomain user1@localhost.localdomain,user@forwarded.test' >>"${TEST_TMP_CONFIG}/postfix-virtual.cf"

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_SRS=1
    --env DMS_TRUSTED_NETWORKS=host
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_service postsrsd
  _wait_for_smtp_port_in_container

  _exec_in_container_bash 'setsid smtp-sink -u postfix -D /tmp/smtp-sink.txt 127.0.0.1:2525 10 &>/dev/null &'
  _wait_for_tcp_port_in_container 2525
}

function teardown_file() { _default_teardown ; }

# This test covers https://github.com/docker-mailserver/docker-mailserver/issues/3349
@test "should only rewrite the sender of mail that leaves DMS" {
  _send_email --from 'user@external.tld' --to 'both@localhost.localdomain'
  _wait_for_empty_mail_queue_in_container

  _run_in_container grep '^X-Mail-Args:' /tmp/smtp-sink.txt
  assert_success
  assert_output --regexp '<SRS0=.*=external\.tld=user@example\.test>'

  _run_in_container_bash 'cat /var/mail/localhost.localdomain/user1/new/*'
  assert_success
  assert_line 'Return-Path: <user@external.tld>'
  refute_output --partial 'SRS0='
}

@test "should keep 'lmtp_generic_maps' from 'postfix-main.cf'" {
  _run_in_container postconf -h lmtp_generic_maps
  assert_success
  assert_output 'inline:{custom@external.tld=mapped@external.tld} tcp:localhost:10002'
}
