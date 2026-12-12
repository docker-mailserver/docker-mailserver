load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[Dovecot Shared Mailboxes] '
CONTAINER_NAME='dms-test_dovecot-shared-mailboxes'

function setup_file() {
  _init_with_defaults

  local CONTAINER_ARGS_ENV_CUSTOM=(--env ENABLE_SHARED_MAILBOXES=1)
  _common_container_setup 'CONTAINER_ARGS_ENV_CUSTOM'
}

function teardown_file() { _default_teardown ; }

# `user1` is the owner, `user2` (other domain) is the user that gets access to the shared mailbox.
function __imap_as_user2() {
  _send_raw_transaction 'transactions/imap/imap_shared_mailboxes.txt' '-w 3 0.0.0.0 143'
}

@test 'feature is enabled' {
  _file_exists_in_container /etc/dovecot/features.d/shared-mailboxes.conf

  _run_in_container_bash "stat -c '%U' /var/lib/dovecot/shared-mailboxes"
  assert_success
  assert_output 'docker'
}

@test 'mailbox is not visible before it is shared' {
  __imap_as_user2
  assert_output --partial 'ACL'
  assert_line --regexp '^a3 OK '
  refute_line --regexp '^\* LIST .* "/" "?shared/'
}

@test 'user can read but cannot append to the shared INBOX' {
  _run_in_container doveadm acl set -u user1@localhost.localdomain INBOX user=user2@otherdomain.tld lookup read
  assert_success

  __imap_as_user2
  assert_output --partial '* LIST (\HasNoChildren) "/" shared/user1@localhost.localdomain'
  assert_output --partial '* MYRIGHTS shared/user1@localhost.localdomain/INBOX lr'
  assert_output --partial 'a5 OK [READ-ONLY] Select completed'
  assert_output --partial 'a6 NO [NOPERM]'
}

@test 'mailbox is not visible after the rights are removed' {
  _run_in_container doveadm acl delete -u user1@localhost.localdomain INBOX user=user2@otherdomain.tld
  assert_success

  __imap_as_user2
  assert_line --regexp '^a3 OK '
  refute_line --regexp '^\* LIST .* "/" "?shared/'
}

@test 'marking a shared message as seen does not change the owner read state' {
  local OWNER='user1@localhost.localdomain' READER='user2@otherdomain.tld'
  local SHARED_INBOX="shared/${OWNER}/INBOX"

  _run_in_container_bash "doveadm save -u '${OWNER}' -m INBOX < /tmp/docker-mailserver-test/emails/test-email.txt"
  assert_success
  _run_in_container doveadm acl set -u "${OWNER}" INBOX "user=${READER}" lookup read write-seen
  assert_success

  _run_in_container doveadm flags add -u "${READER}" '\Seen' mailbox "${SHARED_INBOX}" all
  assert_success
  _run_in_container doveadm search -u "${READER}" mailbox "${SHARED_INBOX}" seen
  assert_success
  refute_output ''

  _run_in_container doveadm search -u "${OWNER}" mailbox INBOX seen
  assert_success
  assert_output ''
}
