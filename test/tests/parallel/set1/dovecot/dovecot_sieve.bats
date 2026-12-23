load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/change-detection"
load "${REPOSITORY_ROOT}/test/helper/setup"

# Docs:
# https://docker-mailserver.github.io/docker-mailserver/edge/config/advanced/mail-sieve/

BATS_TEST_NAME_PREFIX='[Dovecot] (Sieve support) '
CONTAINER_NAME='dms-test_dovecot-sieve'

function setup_file() {
  _init_with_defaults

  # Move sieve configs into main `/tmp/docker-mailserver` config location:
  mv "${TEST_TMP_CONFIG}/dovecot-sieve/"* "${TEST_TMP_CONFIG}/"

  local CONTAINER_ARGS_ENV_CUSTOM=(
    # Required by the change detection test helpers:
    --env LOG_LEVEL=debug
    --env ENABLE_MANAGESIEVE=1
    # Required for mail delivery via nc:
    --env DMS_TRUSTED_NETWORKS=host
    # Mount into home dir for user1 to treat as a user-sieve:
    # NOTE: Cannot use ':ro', 'start-mailserver.sh' attempts to 'chown -R' /var/mail:
    --volume "${TEST_TMP_CONFIG}/dovecot.sieve:/var/mail/localhost.localdomain/user1/home/.dovecot.sieve"
  )
  _common_container_setup 'CONTAINER_ARGS_ENV_CUSTOM'

  _wait_for_smtp_port_in_container

  # Single mail sent from 'spam@spam.com' that is handled by User (relocate) and Global (copy) sieves for user1:
  _send_email --data 'sieve/spam-folder.txt'
  # Mail for user2 triggers the sieve-pipe:
  _send_email --to 'user2@otherdomain.tld' --data 'sieve/pipe.txt'

  _wait_for_empty_mail_queue_in_container
}

function teardown_file() { _default_teardown ; }

# dovecot-sieve/dovecot.sieve
@test "User Sieve - should store mail from 'spam@spam.com' into recipient (user1) mailbox 'INBOX.spam'" {
  _count_files_in_directory_in_container /var/mail/localhost.localdomain/user1/.INBOX.spam/new 1
}

# dovecot-sieve/before.dovecot.sieve
@test "Global Sieve - should have copied mail from 'spam@spam.com' to recipient (user1) inbox" {
  _run_in_container grep -R 'Spambot <spam@spam.com>' /var/mail/localhost.localdomain/user1/new/
  assert_success
}

# dovecot-sieve/user-patches.sh
# Regression test for https://github.com/docker-mailserver/docker-mailserver/issues/4847
@test "Global Sieve - should run additional scripts added to the 'sieve-global/before' directory" {
  _count_files_in_directory_in_container /var/mail/localhost.localdomain/user1/.INBOX.drop-in/new 1
}

# dovecot-sieve/sieve-pipe + dovecot-sieve/user2@otherdomain.tld.dovecot.sieve
@test "Sieve Pipe - should pipe mail received for user2 into '/tmp/pipe-test.out'" {
  _run_in_container_bash '[[ -f /tmp/pipe-test.out ]]'
  assert_success
}

# Only test coverage for feature is to check that the service is listening on the expected port:
# https://doc.dovecot.org/admin_manual/pigeonhole_managesieve_server/
@test "ENV 'ENABLE_MANAGESIEVE' - should have enabled service on port 4190" {
  _run_in_container nc -z 0.0.0.0 4190
  assert_success
}

# Debian's packaged config added a deprecated listener on port 2000, DMS ships its own `dovecot.conf` instead:
@test "ENV 'ENABLE_MANAGESIEVE' - should not have a service on the deprecated port 2000" {
  _run_in_container nc -z 0.0.0.0 2000
  assert_failure
}

@test "Dovecot config - should be valid and enable the protocols according to ENV" {
  _run_in_container doveconf -n
  assert_success

  _run_in_container_bash "doveconf -n | sed -n '/^protocols {/,/^}/p'"
  assert_success
  assert_line --partial 'lmtp = yes'
  assert_line --partial 'imap = yes'
  assert_line --partial 'pop3 = no'
  assert_line --partial 'sieve = yes'
}

# The next tests change the Sieve scripts in the config volume, so they must run after the ones above.
@test "Change Detection - should apply a changed global Sieve script" {
  printf 'require ["copy", "fileinto", "mailbox"];\n# :copy keeps the mail for the scripts that run after this one\nfileinto :copy :create "INBOX.changed-global";\n' >"${TEST_TMP_CONFIG}/before.dovecot.sieve"
  _wait_until_change_detection_event_completes

  _send_email --to 'user1@localhost.localdomain'
  _wait_for_empty_mail_queue_in_container
  _count_files_in_directory_in_container /var/mail/localhost.localdomain/user1/.INBOX.changed-global/new 1
}

@test "Change Detection - should apply a changed user Sieve script" {
  printf 'require ["fileinto", "mailbox"];\nfileinto :create "INBOX.changed-user";\n' >"${TEST_TMP_CONFIG}/user2@otherdomain.tld.dovecot.sieve"
  _wait_until_change_detection_event_completes

  _send_email --to 'user2@otherdomain.tld'
  _wait_for_empty_mail_queue_in_container
  _count_files_in_directory_in_container /var/mail/otherdomain.tld/user2/.INBOX.changed-user/new 1
}
