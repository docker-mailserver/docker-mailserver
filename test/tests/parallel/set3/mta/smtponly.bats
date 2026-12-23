load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[SMTP-Only] '
CONTAINER_NAME='dms-test_smtp-only-alias-domains'

function setup_file() {
  _init_with_defaults

  local CUSTOM_SETUP_ARGUMENTS=(
    --env SMTP_ONLY=1
    --env DMS_TRUSTED_NETWORKS=none
    --env ENABLE_QUOTAS=1
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  _wait_for_smtp_port_in_container
}

function teardown_file() { _default_teardown ; }

@test "Dovecot quota absent in postconf" {
  _run_in_container postconf
  assert_success
  refute_output --partial "check_policy_service inet:localhost:65265'"
}

@test "(ENV ENABLE_QUOTAS=1) 'setup email list' should not query quotas" {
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

# TODO: needs complete rework when proper DNS container is running for tests
@test "sending mail should work" {
  skip 'TODO: This test is absolutely broken and needs reworking!'

  assert_success

  # it looks as if someone tries to send mail to another domain outside of DMS
  _send_email \
    --ehlo mail.origin.test \
    --protocol SSMTPA \
    --server mail.origin.test \
    --from user@origin.test \
    --to user@destination.test \
    --auth PLAIN \
    --auth-user user@origin.test \
    --auth-password secret
  assert_success
  _wait_for_empty_mail_queue_in_container

  # this seemingly succeeds, but looking at the logs, it doesn't
  _run_in_container_bash 'grep -cE "to=<user2\@external.tld>.*status\=sent" /var/log/mail/mail.log'
  # this is absolutely useless! `grep -c` count 0 but also returns 0; the mail was never properly sent!
  [[ ${status} -ge 0 ]]
}
