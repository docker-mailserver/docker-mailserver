load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[Shared Mailboxes Disabled] '
CONTAINER_NAME='dms-test_shared-mailboxes-disabled'

function setup_file() {
  _init_with_defaults
  _common_container_setup
}

function teardown_file() { _default_teardown ; }

@test 'ACL plugin and shared namespace are not part of the Dovecot config' {
  _run_in_container doveconf -n
  assert_success
  refute_output --partial 'acl'
  refute_output --partial 'type = shared'

  _file_does_not_exist_in_container /etc/dovecot/features.d/shared-mailboxes.conf
}

@test 'IMAP does not advertise the ACL capability' {
  _send_raw_transaction 'transactions/imap/imap_shared_mailboxes.txt' '-w 3 0.0.0.0 143'
  assert_output --partial 'CAPABILITY'
  refute_output --partial ' ACL'
}

@test 'setup share add fails when the feature is disabled' {
  _run_in_container setup share add user1@localhost.localdomain INBOX user2@otherdomain.tld
  assert_failure

  _run_in_container_bash 'grep -s . /tmp/docker-mailserver/dovecot-shares.cf'
  assert_failure
}
