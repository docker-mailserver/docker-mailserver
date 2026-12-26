load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[SMTP-Only] '
CONTAINER1_NAME='dms-test_smtp-only-alias-domains'
# Receives the mail which the SMTP-only container sends out:
CONTAINER2_NAME='dms-test_smtp-only-sink'

function setup_file() {
  export CONTAINER_NAME
  export DMS_TEST_NETWORK='test-network-smtp-only'
  # No DNS records or internet access are needed, the sink is reached by its network alias:
  docker network create --internal "${DMS_TEST_NETWORK}"

  CONTAINER_NAME=${CONTAINER2_NAME}
  _init_with_defaults
  # Give the sink a mailbox for a domain that the SMTP-only container does not manage:
  sed -n 's|^user1@localhost.localdomain|user1@destination.test|p' \
    "${TEST_TMP_CONFIG}/postfix-accounts.cf" >"${TEST_TMP_CONFIG}/accounts.tmp"
  mv "${TEST_TMP_CONFIG}/accounts.tmp" "${TEST_TMP_CONFIG}/postfix-accounts.cf"
  local CUSTOM_SETUP_ARGUMENTS=(
    --network "${DMS_TEST_NETWORK}"
    --network-alias sink.test
    --env DMS_FQDN=mail.sink.test
    --env DMS_TRUSTED_NETWORKS=subnet
  )
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  CONTAINER_NAME=${CONTAINER1_NAME}
  _init_with_defaults
  CUSTOM_SETUP_ARGUMENTS=(
    --network "${DMS_TEST_NETWORK}"
    --env DMS_SMTP_ONLY=1
    --env DMS_ENABLE_QUOTAS=1
    # Without SASL only trusted clients may send outbound mail, here the container itself:
    --env DMS_TRUSTED_NETWORKS=host
    --env DMS_DEFAULT_RELAY_HOST='[sink.test]:25'
  )
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container
}

function teardown_file() {
  docker rm -f "${CONTAINER1_NAME}" "${CONTAINER2_NAME}"
  docker network rm "${DMS_TEST_NETWORK}"
}

@test "Dovecot quota absent in postconf" {
  _run_in_container postconf
  assert_success
  refute_output --partial "check_policy_service inet:localhost:65265'"
}

@test "(ENV DMS_ENABLE_QUOTAS=1) 'setup email list' should not query quotas" {
  _run_in_container setup email list
  assert_success
  assert_line --index 0 '* user1@localhost.localdomain'
  refute_output --partial 'quota'
}

@test "managed domains are virtual alias domains" {
  _run_in_container postconf -h virtual_alias_domains
  assert_success
  assert_output '/etc/postfix/vhost'

  _run_in_container postconf -h virtual_mailbox_domains
  assert_success
  assert_output ''
}

@test "rejects an unknown recipient at RCPT" {
  _send_email --expect-rejection --from '<>' --to unknown@localhost.localdomain --quit-after RCPT
  assert_failure
  assert_output --partial 'User unknown in virtual alias table'
}

@test "accepts a known forwarding alias at RCPT" {
  _send_email --from '<>' --to alias2@localhost.localdomain --quit-after RCPT
  assert_output --partial '250 2.1.5 Ok'
}

@test "sending mail should work" {
  _send_email --from 'user@origin.test' --to 'user1@destination.test'
  assert_success
  _wait_for_empty_mail_queue_in_container

  _run_in_container grep 'to=<user1@destination.test>, relay=sink.test' /var/log/mail/mail.log
  assert_success
  assert_output --partial 'status=sent'

  _repeat_in_container_until_success_or_timeout 20 "${CONTAINER2_NAME}" \
    bash -c 'grep -q "^To: .*user1@destination.test" /var/mail/destination.test/user1/new/*'
}
