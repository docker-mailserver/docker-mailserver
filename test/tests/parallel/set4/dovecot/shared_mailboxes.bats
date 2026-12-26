load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/change-detection"

BATS_TEST_NAME_PREFIX='[Dovecot Shared Mailboxes] '
CONTAINER_NAME='dms-test_dovecot-shared-mailboxes'

function setup_file() {
  _init_with_defaults

  # Declarative grant that must be applied by the change detector when the container starts:
  echo 'user3@localhost.localdomain|INBOX|user1@localhost.localdomain|lookup read' >"${TEST_TMP_CONFIG}/dovecot-shares.cf"

  local CONTAINER_ARGS_ENV_CUSTOM=(
    --env DMS_ENABLE_SHARED_MAILBOXES=1
    --env DMS_TRUSTED_NETWORKS=host
  )
  _common_container_setup 'CONTAINER_ARGS_ENV_CUSTOM'
}

function teardown_file() { _default_teardown ; }

OWNER='user3@localhost.localdomain'
GRANTEE='user2@otherdomain.tld'
SHARES_FILE='/tmp/docker-mailserver/dovecot-shares.cf'

# Runs the given command (must succeed), then waits for the change detector to finish handling the resulting change.
function __run_and_wait_for_change_detection() {
  local COUNT
  COUNT=$(_exec_in_container grep --count 'Completed handling of detected change' /var/log/supervisor/changedetector.log || true)

  _run_in_container "${@}"
  assert_success
  _wait_until_change_detection_event_completes "$(( COUNT + 1 ))"
  # Dovecot may still be reloading:
  _repeat_in_container_until_success_or_timeout 20 "${CONTAINER_NAME}" doveadm user user1@localhost.localdomain
}

function __acl_get() { _run_in_container doveadm acl get -u "${1}" "${2}" ; }

function __acl_has() { _exec_in_container_bash "doveadm acl get -u '${1}' '${2}' | grep -q '${3}'" ; }

# Fails while the ACL still lists the ID, or while the ACL cannot be read (container or Dovecot not ready yet).
function __acl_has_not() {
  _exec_in_container_bash "doveadm acl get -u '${1}' '${2}' >/tmp/acl.out && ! grep -q '${3}' /tmp/acl.out"
}

# `user1` is the owner, `user2` (other domain) is the user that gets access to the shared mailbox.
function __imap_as_user2() {
  _send_raw_transaction 'transactions/imap/imap_shared_mailboxes.txt' '-w 3 0.0.0.0 143'
}

@test 'feature is enabled' {
  _file_exists_in_container /etc/dovecot/features.d/shared-mailboxes.conf

  _run_in_container_bash "stat -c '%U' /var/lib/dovecot/shared-mailboxes"
  assert_success
  assert_output 'vmail'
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

@test 'declarative grant from dovecot-shares.cf is applied at startup' {
  _repeat_until_success_or_timeout 30 __acl_has "${OWNER}" INBOX 'user=user1@localhost.localdomain'

  __acl_get "${OWNER}" INBOX
  assert_success
  assert_output --partial 'user=user1@localhost.localdomain'
  assert_output --partial 'lookup'
  assert_output --partial 'read'

  _run_in_container_bash "grep -F 'user3@localhost.localdomain|INBOX|user1@localhost.localdomain' /var/lib/dovecot/shared-mailboxes/dms-shares.cf"
  assert_success
}

@test 'setup share add: default rights' {
  __run_and_wait_for_change_detection setup share add "${OWNER}" INBOX "${GRANTEE}"

  _run_in_container grep -F "${OWNER}|INBOX|${GRANTEE}|lookup read write-seen" "${SHARES_FILE}"
  assert_success

  _repeat_until_success_or_timeout 20 __acl_has "${OWNER}" INBOX "user=${GRANTEE}"
  __acl_get "${OWNER}" INBOX
  assert_output --partial 'write-seen'
}

@test 'setup share add: shared mailbox is listed for the grantee' {
  _run_in_container doveadm mailbox list -u "${GRANTEE}"
  assert_success
  assert_output --partial "shared/${OWNER}"
}

@test 'setup share add: explicit rights replace the existing entry' {
  _run_in_container doveadm mailbox create -u "${OWNER}" Team
  assert_success
  __run_and_wait_for_change_detection setup share add "${OWNER}" INBOX "${GRANTEE}" lookup read write insert

  _run_in_container_bash "grep -c -F '${OWNER}|INBOX|${GRANTEE}|' '${SHARES_FILE}'"
  assert_output 1
  _run_in_container grep -F "${OWNER}|INBOX|${GRANTEE}|lookup read write insert" "${SHARES_FILE}"
  assert_success

  _repeat_until_success_or_timeout 20 __acl_has "${OWNER}" INBOX 'insert'
  __acl_get "${OWNER}" INBOX
  refute_output --partial 'write-seen'
}

@test 'setup share add: addresses are normalised to lower case' {
  __run_and_wait_for_change_detection setup share add 'USER3@LOCALHOST.localdomain' Team "${GRANTEE^^}" lookup read

  _run_in_container grep -F "${OWNER}|Team|${GRANTEE}|lookup read" "${SHARES_FILE}"
  assert_success
  _repeat_until_success_or_timeout 20 __acl_has "${OWNER}" Team "user=${GRANTEE}"
}

@test 'setup share add: validation failures' {
  local USER1='user1@localhost.localdomain'

  _run_in_container setup share add unknown@localhost.localdomain INBOX "${GRANTEE}"
  assert_failure
  _run_in_container setup share add "${OWNER}" INBOX unknown@localhost.localdomain
  assert_failure
  _run_in_container setup share add "${OWNER}" INBOX "${OWNER}"
  assert_failure
  _run_in_container setup share add "${OWNER}" '' "${USER1}"
  assert_failure
  _run_in_container setup share add "${OWNER}" 'Te|am' "${USER1}"
  assert_failure
  _run_in_container setup share add "${OWNER}" 'Team*' "${USER1}"
  assert_failure
  _run_in_container setup share add "${OWNER}" 'Team%' "${USER1}"
  assert_failure
  _run_in_container setup share add "${OWNER}" INBOX "${USER1}" lookup bogus
  assert_failure
  _run_in_container setup share add "${OWNER}" INBOX "${USER1}" LOOKUP
  assert_failure
  _run_in_container setup share add "${OWNER}"
  assert_failure

  # None of the rejected calls wrote anything:
  _run_in_container_bash "test -f '${SHARES_FILE}' && grep -c -e bogus -e 'unknown@' -e 'Te|am' -e 'Team\*' -e 'Team%' '${SHARES_FILE}'"
  assert_output 0
}

@test 'setup share add: authenticated is accepted as grantee' {
  __run_and_wait_for_change_detection setup share add "${OWNER}" Team authenticated lookup

  _run_in_container grep -F "${OWNER}|Team|authenticated|lookup" "${SHARES_FILE}"
  assert_success
  _repeat_until_success_or_timeout 20 __acl_has "${OWNER}" Team 'authenticated'
}

@test 'setup share list' {
  _run_in_container setup share list
  assert_success
  assert_output --partial "* ${OWNER} INBOX -> ${GRANTEE}: lookup read write insert"
  assert_output --partial "* ${OWNER} Team -> authenticated: lookup"

  _run_in_container setup share list "${OWNER}"
  assert_success
  assert_output --partial "* ${OWNER} INBOX -> ${GRANTEE}:"

  _run_in_container setup share list user1@localhost.localdomain
  assert_success
  refute_output --partial "* ${OWNER}"
}

@test 'setup share del: revokes the grant' {
  __run_and_wait_for_change_detection setup share del "${OWNER}" Team authenticated
  _repeat_until_success_or_timeout 20 __acl_has_not "${OWNER}" Team 'authenticated'

  __run_and_wait_for_change_detection setup share del "${OWNER}" INBOX "${GRANTEE}"
  _repeat_until_success_or_timeout 20 __acl_has_not "${OWNER}" INBOX "user=${GRANTEE}"

  _run_in_container grep -F "${OWNER}|INBOX|${GRANTEE}|" "${SHARES_FILE}"
  assert_failure
  _run_in_container_bash "grep -F '${OWNER}|INBOX|${GRANTEE}' /var/lib/dovecot/shared-mailboxes/dms-shares.cf"
  assert_failure

  # The grant from the fixture is still in place:
  _run_in_container_bash "grep -c -F '${OWNER}|INBOX|user1@localhost.localdomain' '${SHARES_FILE}'"
  assert_output 1
  __acl_has "${OWNER}" INBOX 'user=user1@localhost.localdomain'
}

@test 'setup share del: unknown entry fails' {
  _run_in_container setup share del "${OWNER}" INBOX "${GRANTEE}"
  assert_failure
}

@test 'grants made via doveadm for keys not in the file survive a reconcile' {
  _run_in_container doveadm acl set -u "${GRANTEE}" INBOX user=user1@localhost.localdomain lookup
  assert_success
  _run_in_container doveadm acl set -u user1@localhost.localdomain INBOX "user=${GRANTEE}" lookup read
  assert_success

  # Any change of the file triggers a reconcile:
  __run_and_wait_for_change_detection setup share add "${OWNER}" INBOX "${GRANTEE}" lookup
  _repeat_until_success_or_timeout 20 __acl_has "${OWNER}" INBOX "user=${GRANTEE}"
  __run_and_wait_for_change_detection setup share del "${OWNER}" INBOX "${GRANTEE}"
  _repeat_until_success_or_timeout 20 __acl_has_not "${OWNER}" INBOX "user=${GRANTEE}"

  __acl_has "${GRANTEE}" INBOX 'user=user1@localhost.localdomain'
  __acl_has user1@localhost.localdomain INBOX "user=${GRANTEE}"
}

@test 'setup email del removes shares of the account as owner and as user' {
  local TMP_ACCOUNT='share_tmp@localhost.localdomain'

  __run_and_wait_for_change_detection setup email add "${TMP_ACCOUNT}" 'secret_password'
  __run_and_wait_for_change_detection setup share add "${TMP_ACCOUNT}" INBOX user1@localhost.localdomain
  __run_and_wait_for_change_detection setup share add "${OWNER}" Team "${TMP_ACCOUNT}"
  _repeat_until_success_or_timeout 20 __acl_has "${TMP_ACCOUNT}" INBOX 'user=user1@localhost.localdomain'
  _repeat_until_success_or_timeout 20 __acl_has "${OWNER}" Team "user=${TMP_ACCOUNT}"
  # A grant made outside of the file (like IMAP SETACL) must be revoked too:
  _run_in_container doveadm acl set -u user2@otherdomain.tld INBOX "user=${TMP_ACCOUNT}" lookup read
  assert_success

  # Keep the mailbox data, its ACLs must not come back with a new account of the same address:
  __run_and_wait_for_change_detection setup email del -n "${TMP_ACCOUNT}"
  _run_in_container grep -F "${TMP_ACCOUNT}" "${SHARES_FILE}"
  assert_failure
  __acl_has_not "${OWNER}" Team "user=${TMP_ACCOUNT}"
  __acl_has_not user2@otherdomain.tld INBOX "user=${TMP_ACCOUNT}"
  # Unrelated entries remain:
  _run_in_container grep -F "${OWNER}|INBOX|user1@localhost.localdomain" "${SHARES_FILE}"
  assert_success

  __run_and_wait_for_change_detection setup email add "${TMP_ACCOUNT}" 'secret_password'
  __acl_has_not "${TMP_ACCOUNT}" INBOX 'user=user1@localhost.localdomain'
}

@test 'folders keep the maildir layout on disk with the "/" separator' {
  _run_in_container doveadm mailbox create -u user1@localhost.localdomain Archive/2025
  assert_success
  _run_in_container test -d /var/mail/localhost.localdomain/user1/.Archive.2025
  assert_success
}

@test 'owner shares via IMAP SETACL, "authenticated" is refused there' {
  _run_in_container doveadm mailbox create -u user1@localhost.localdomain SharedViaImap
  assert_success

  _send_raw_transaction 'transactions/imap/imap_shared_mailboxes_setacl.txt' '-w 3 0.0.0.0 143'
  assert_line --regexp '^a2 OK '
  assert_output --partial 'user2@otherdomain.tld lr'
  assert_line --regexp '^a4 (BAD|NO) '

  _run_in_container doveadm mailbox list -u user2@otherdomain.tld
  assert_success
  assert_line 'shared/user1@localhost.localdomain/SharedViaImap'
}

@test 'user with insert and expunge rights can change a shared mailbox (quotas enabled)' {
  local OWNER='user1@localhost.localdomain' READER='user2@otherdomain.tld'
  local SHARED_INBOX="shared/${OWNER}/INBOX"
  _file_exists_in_container /etc/dovecot/features.d/quota.conf

  _run_in_container doveadm acl set -u "${OWNER}" INBOX "user=${READER}" lookup read write-deleted insert expunge
  assert_success
  _run_in_container doveadm -f flow mailbox status -u "${OWNER}" messages INBOX
  assert_success
  local BEFORE=${output##*=}

  _run_in_container_bash "doveadm save -u '${READER}' -m '${SHARED_INBOX}' < /tmp/docker-mailserver-test/emails/test-email.txt"
  assert_success
  _run_in_container doveadm -f flow mailbox status -u "${OWNER}" messages INBOX
  assert_output "INBOX messages=$(( BEFORE + 1 ))"

  _run_in_container doveadm expunge -u "${READER}" mailbox "${SHARED_INBOX}" all
  assert_success
  _run_in_container doveadm -f flow mailbox status -u "${OWNER}" messages INBOX
  assert_output 'INBOX messages=0'
}

@test 'delivered mail is visible to the user it is shared with' {
  local OWNER='user1@localhost.localdomain' READER='user2@otherdomain.tld'

  _run_in_container doveadm acl set -u "${OWNER}" INBOX "user=${READER}" lookup read
  assert_success
  _send_email_with_msgid 'dms-test-shared-delivery' --to "${OWNER}"
  _wait_for_empty_mail_queue_in_container

  _repeat_until_success_or_timeout 30 _exec_in_container_bash \
    "doveadm search -u '${READER}' mailbox 'shared/${OWNER}/INBOX' header Message-ID dms-test-shared-delivery | grep -q ."
}

function __state_has() { _exec_in_container grep -qF "${1}" /var/lib/dovecot/shared-mailboxes/dms-shares.cf ; }
function __state_has_not() { ! __state_has "${1}" ; }

# Any change of the file makes the change detector reconcile all entries:
function __touch_shares_file() {
  __run_and_wait_for_change_detection bash -c "echo '# change' >>'${SHARES_FILE}'"
}

@test 'a failed revocation is retried with the next change' {
  local LINE="${OWNER}|Locked|${GRANTEE}|lookup"
  local MAILBOX_DIR="/var/mail/localhost.localdomain/user3/.Locked"

  _run_in_container doveadm mailbox create -u "${OWNER}" Locked
  assert_success
  __run_and_wait_for_change_detection setup share add "${OWNER}" Locked "${GRANTEE}" lookup
  _repeat_until_success_or_timeout 20 __acl_has "${OWNER}" Locked "user=${GRANTEE}"
  _repeat_until_success_or_timeout 20 __state_has "${LINE}"

  # The ACL file cannot be updated (doveadm exits with 75, which is not "unknown account / mailbox"):
  _run_in_container chmod 555 "${MAILBOX_DIR}"
  assert_success
  __run_and_wait_for_change_detection setup share del "${OWNER}" Locked "${GRANTEE}"

  __acl_has "${OWNER}" Locked "user=${GRANTEE}"
  __state_has "${LINE}"
  _run_in_container_bash "grep -c 'Revoking .Locked. of .${OWNER}. from .${GRANTEE}. failed (exit code 75)' /var/log/supervisor/changedetector.log"
  assert_output --regexp '^[1-9]'

  _run_in_container chmod 755 "${MAILBOX_DIR}"
  assert_success
  __touch_shares_file
  _repeat_until_success_or_timeout 20 __acl_has_not "${OWNER}" Locked "user=${GRANTEE}"
  __state_has_not "${LINE}"
}

@test 'a grant that cannot be applied again is kept and still revoked later' {
  local LINE="${OWNER}|Gone|${GRANTEE}|lookup"

  _run_in_container doveadm mailbox create -u "${OWNER}" Gone
  assert_success
  __run_and_wait_for_change_detection setup share add "${OWNER}" Gone "${GRANTEE}" lookup
  _repeat_until_success_or_timeout 20 __acl_has "${OWNER}" Gone "user=${GRANTEE}"
  _repeat_until_success_or_timeout 20 __state_has "${LINE}"

  # Applying the line fails now, as the mailbox does not exist anymore:
  _run_in_container doveadm mailbox delete -u "${OWNER}" Gone
  assert_success
  __touch_shares_file
  _run_in_container_bash "grep -c \"Could not share 'Gone' of '${OWNER}' with '${GRANTEE}'\" /var/log/supervisor/changedetector.log"
  assert_output --regexp '^[1-9]'
  __state_has "${LINE}"

  # Removing the line still reaches the revocation (nothing left to revoke), then the entry is dropped:
  __run_and_wait_for_change_detection setup share del "${OWNER}" Gone "${GRANTEE}"
  __state_has_not "${LINE}"
  _run_in_container grep -F "|Gone|" "${SHARES_FILE}"
  assert_failure
}

@test 'a line removed from the config while the container is stopped is revoked at startup' {
  local LINE="${OWNER}|Restart|${GRANTEE}|lookup"

  _run_in_container doveadm mailbox create -u "${OWNER}" Restart
  assert_success
  __run_and_wait_for_change_detection setup share add "${OWNER}" Restart "${GRANTEE}" lookup
  _repeat_until_success_or_timeout 20 __acl_has "${OWNER}" Restart "user=${GRANTEE}"
  _repeat_until_success_or_timeout 20 __state_has "${LINE}"

  run docker stop -t 60 "${CONTAINER_NAME}"
  assert_success
  sed -i '/|Restart|/d' "${TEST_TMP_CONFIG}/dovecot-shares.cf"
  run grep -F '|Restart|' "${TEST_TMP_CONFIG}/dovecot-shares.cf"
  assert_failure
  run docker start "${CONTAINER_NAME}"
  assert_success

  _repeat_until_success_or_timeout 120 __acl_has_not "${OWNER}" Restart "user=${GRANTEE}"
  _repeat_until_success_or_timeout 20 __state_has_not "${LINE}"

  # Grants that are still configured stay in place:
  __acl_has "${OWNER}" INBOX 'user=user1@localhost.localdomain'
}

@test 'setup email del -n revokes grants made via IMAP on the mailboxes of the owner' {
  local TMP_ACCOUNT='share_owner@localhost.localdomain'

  __run_and_wait_for_change_detection setup email add "${TMP_ACCOUNT}" 'secret_password'
  _run_in_container doveadm acl set -u "${TMP_ACCOUNT}" INBOX "user=${GRANTEE}" lookup read
  assert_success
  _run_in_container doveadm acl set -u "${TMP_ACCOUNT}" INBOX authenticated lookup
  assert_success

  __run_and_wait_for_change_detection setup email del -n "${TMP_ACCOUNT}"
  __run_and_wait_for_change_detection setup email add "${TMP_ACCOUNT}" 'secret_password'
  __acl_has_not "${TMP_ACCOUNT}" INBOX "user=${GRANTEE}"
  __acl_has_not "${TMP_ACCOUNT}" INBOX 'authenticated'
}

@test 'setup share add: INBOX is stored in one spelling' {
  local SHARE_OWNER='user1@localhost.localdomain'

  __run_and_wait_for_change_detection setup share add "${SHARE_OWNER}" inbox "${OWNER}"
  _run_in_container_bash "grep -c '^${SHARE_OWNER}|INBOX|${OWNER}|' '${SHARES_FILE}'"
  assert_output 1
  __run_and_wait_for_change_detection setup share del "${SHARE_OWNER}" Inbox "${OWNER}"
  _run_in_container grep -F "${SHARE_OWNER}|INBOX|${OWNER}|" "${SHARES_FILE}"
  assert_failure
}

@test 'setup share add: prints the usage for an account without a domain' {
  _run_in_container setup share add owner INBOX "${GRANTEE}"
  assert_failure
  assert_output --partial 'USAGE'
  assert_output --partial "'owner' should include the domain"
}
