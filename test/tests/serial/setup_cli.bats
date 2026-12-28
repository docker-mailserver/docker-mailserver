load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/change-detection"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[setup.sh] '
CONTAINER_NAME='dms-test_setup-cli'

# This file must run serially because setup.sh auto-selects any running DMS container.
# This is a bare minimal container setup.
# All test-cases run sequentially against the same container instance,
# no state is reset between test-cases.
function setup_file() {
  # Initializes common default vars to prepare a DMS container with:
  _init_with_defaults
  mv "${TEST_TMP_CONFIG}/fetchmail/fetchmail.cf" "${TEST_TMP_CONFIG}/fetchmail.cf"

  # Creates and starts the container with additional ENV needed:
  # `DMS_LOG_LEVEL=debug` required for using `wait_until_change_detection_event_completes()`
  # shellcheck disable=SC2034
  local CONTAINER_ARGS_ENV_CUSTOM=(
    --env DMS_LOG_LEVEL='debug'
  )

  _common_container_setup 'CONTAINER_ARGS_ENV_CUSTOM'
}

function teardown_file() { _default_teardown ; }

@test "show usage when no arguments provided" {
  run ./setup.sh
  assert_success
  assert_output --partial "This is the main administration command that you use for all your interactions with"
}

@test "exit with error when wrong arguments provided" {
  run ./setup.sh lol troll
  assert_failure
  assert_line --index 0 --partial "The command 'lol troll' is invalid."
}

# Create a new account for subsequent tests to depend upon
@test "email add (with login)" {
  local MAIL_ACCOUNT='user@example.com'
  local MAIL_PASS='test_password'
  local DATABASE_ACCOUNTS="${TEST_TMP_CONFIG}/postfix-accounts.cf"

  # Create an account
  run ./setup.sh -c "${CONTAINER_NAME}" email add "${MAIL_ACCOUNT}" "${MAIL_PASS}"
  assert_success

  # Verify account was added to `postfix-accounts.cf`:
  local ACCOUNT
  ACCOUNT=$(grep "${MAIL_ACCOUNT}" "${DATABASE_ACCOUNTS}" | awk -F '|' '{print $1}')
  assert_equal "${ACCOUNT}" "${MAIL_ACCOUNT}"

  # Ensure you wait until `changedetector` is finished.
  # Mail account and storage directory should now be valid
  _wait_until_change_detection_event_completes

  # Verify mail storage directory exists (polls if storage is slow, eg remote mount):
  _wait_until_account_maildir_exists "${MAIL_ACCOUNT}"

  # Verify account authentication is successful (account added to Dovecot UserDB+PassDB):
  # Dovecot may still be reloading:
  _repeat_in_container_until_success_or_timeout 20 "${CONTAINER_NAME}" doveadm user "${MAIL_ACCOUNT}"
  local RESPONSE
  RESPONSE=$(docker exec "${CONTAINER_NAME}" doveadm auth test "${MAIL_ACCOUNT}" "${MAIL_PASS}" | grep 'passdb')
  assert_equal "${RESPONSE}" "passdb: ${MAIL_ACCOUNT} auth succeeded"
}

@test "email list" {
  run ./setup.sh -c "${CONTAINER_NAME}" email list
  assert_success
}

# `setup.sh` falls back to a temporary container when no DMS container is running:
@test "email list (without running DMS container)" {
  run docker run --rm -v "${TEST_TMP_CONFIG}:/tmp/docker-mailserver" "${IMAGE_NAME}" setup email list
  assert_success
  assert_output --partial 'user@example.com'
}

# The mode of existing files is kept:
@test "files with credentials or aliases are created without access for others" {
  local CONFIG_DIR
  CONFIG_DIR=$(mktemp -d)
  local DOCKER_RUN=(docker run --rm -v "${CONFIG_DIR}:/tmp/docker-mailserver")
  local SETUP=("${DOCKER_RUN[@]}" "${IMAGE_NAME}" setup)
  local CHMOD=("${DOCKER_RUN[@]}" --entrypoint chmod "${IMAGE_NAME}")

  run "${SETUP[@]}" email add user@example.com test_password
  assert_success
  run "${SETUP[@]}" dovecot-master add master test_password
  assert_success
  run "${SETUP[@]}" relay add-auth example.org smtp_user smtp_pass
  assert_success
  run "${SETUP[@]}" alias add alias@example.com user@example.com
  assert_success

  local FILE
  for FILE in postfix-accounts.cf dovecot-masters.cf postfix-sasl-password.cf postfix-virtual.cf; do
    assert_equal "$(stat -c '%a' "${CONFIG_DIR}/${FILE}")" '640'
  done

  # Mode survives update + delete (sed rewrites the file), and is not changed on an existing file:
  "${CHMOD[@]}" 664 /tmp/docker-mailserver/postfix-accounts.cf
  run "${SETUP[@]}" email add other@example.com test_password
  assert_success
  run "${SETUP[@]}" email update user@example.com new_password
  assert_success
  assert_equal "$(stat -c '%a' "${CONFIG_DIR}/postfix-accounts.cf")" '664'
  "${CHMOD[@]}" 600 /tmp/docker-mailserver/postfix-accounts.cf
  run "${SETUP[@]}" email del -n other@example.com
  assert_success
  assert_equal "$(stat -c '%a' "${CONFIG_DIR}/postfix-accounts.cf")" '600'

  # Other files, unchanged behaviour:
  run "${SETUP[@]}" relay add-domain example.org smtp.example.org
  assert_success
  assert_equal "$(stat -c '%a' "${CONFIG_DIR}/postfix-relaymap.cf")" '644'

  # Files are owned by root:
  "${DOCKER_RUN[@]}" --entrypoint sh "${IMAGE_NAME}" -c 'rm -rf /tmp/docker-mailserver/*'
  rmdir "${CONFIG_DIR}"
}

# Update an existing account
@test "email update" {
  local MAIL_ACCOUNT='user@example.com'
  local MAIL_PASS='test_password'
  local DATABASE_ACCOUNTS="${TEST_TMP_CONFIG}/postfix-accounts.cf"

  # `postfix-accounts.cf` should already have an account with a non-empty hashed password:
  local MAIL_PASS_HASH
  MAIL_PASS_HASH=$(grep "${MAIL_ACCOUNT}" "${DATABASE_ACCOUNTS}" | awk -F '|' '{print $2}')
  assert_not_equal "${MAIL_PASS_HASH}" ""

  # Update the password should be successful:
  local NEW_PASS='new_password'
  run ./setup.sh -c "${CONTAINER_NAME}" email update "${MAIL_ACCOUNT}" "${NEW_PASS}"
  refute_output --partial 'Password must not be empty'
  assert_success

  # NOTE: this was put in place for the next test `setup.sh email del` to properly work.
  _wait_until_change_detection_event_completes

  # `postfix-accounts.cf` should have an updated password hash stored:
  local NEW_PASS_HASH
  NEW_PASS_HASH=$(grep "${MAIL_ACCOUNT}" "${DATABASE_ACCOUNTS}" | awk -F '|' '{print $2}')
  assert_not_equal "${NEW_PASS_HASH}" ""
  assert_not_equal "${NEW_PASS_HASH}" "${MAIL_PASS_HASH}"

  # Verify Dovecot derives NEW_PASS_HASH from NEW_PASS:
  run docker exec "${CONTAINER_NAME}" doveadm pw -t "${NEW_PASS_HASH}" -p "${NEW_PASS}"
  refute_output 'Fatal: reverse password verification check failed: Password mismatch'
  assert_output "${NEW_PASS_HASH} (verified)"
}

# Delete an existing account
# WARNING: While this feature works via the internal `setup` command, the external `setup.sh`
# has no support to mount a volume to `/var/mail` (only via `-c` to use a running container),
# thus the `-y` option to delete the account maildir has no effect nor informs the user.
# https://github.com/docker-mailserver/docker-mailserver/issues/949
@test "email del" {
  local MAIL_ACCOUNT='user@example.com'
  local MAIL_PASS='test_password'

  # Account deletion is successful:
  run ./setup.sh -c "${CONTAINER_NAME}" email del -y "${MAIL_ACCOUNT}"
  assert_success

  # NOTE: Sometimes the directory still exists, possibly from change detection
  # of the previous test (`email update`) triggering. Therefore, the function
  # `wait_until_change_detection_event_completes was added to the
  # `setup.sh email update` test.
  _repeat_in_container_until_success_or_timeout 60 "${CONTAINER_NAME}" bash -c '[[ ! -d /var/mail/example.com/user ]]'

  # Account is not present in `postfix-accounts.cf`:
  run grep "${MAIL_ACCOUNT}" "${TEST_TMP_CONFIG}/postfix-accounts.cf"
  assert_failure

  # NOTE: Actual account will still exist briefly in Dovecot UserDB+PassDB
  # until `changedetector` service is triggered by `postfix-accounts.cf`
  # which will rebuild Dovecots accounts from scratch.
}

@test "email restrict" {
  run ./setup.sh -c "${CONTAINER_NAME}" email restrict
  assert_failure
  run ./setup.sh -c "${CONTAINER_NAME}" email restrict add
  assert_failure
  ./setup.sh -c "${CONTAINER_NAME}" email restrict add send lorem@impsum.org
  run ./setup.sh -c "${CONTAINER_NAME}" email restrict list send
  assert_output --regexp "^lorem@impsum.org.*REJECT"

  # Mail submitted on ports 587 and 465 uses `mua_sender_restrictions`, which only
  # contains the check when it was added to `dms_smtpd_sender_restrictions`:
  run docker exec "${CONTAINER_NAME}" postconf -x mua_sender_restrictions
  assert_success
  assert_output --partial 'check_sender_access texthash:/tmp/docker-mailserver/postfix-send-access.cf'

  run ./setup.sh -c "${CONTAINER_NAME}" email restrict del send lorem@impsum.org
  assert_success
  run ./setup.sh -c "${CONTAINER_NAME}" email restrict list send
  assert_output --partial "Everyone is allowed"

  ./setup.sh -c "${CONTAINER_NAME}" email restrict add receive rec_lorem@impsum.org
  run ./setup.sh -c "${CONTAINER_NAME}" email restrict list receive
  assert_output --regexp "^rec_lorem@impsum.org.*REJECT"
  run ./setup.sh -c "${CONTAINER_NAME}" email restrict del receive rec_lorem@impsum.org
  assert_success
}

# An idle `smtpd` process is reused for the next connection and only knows the content of the list from when it started:
@test "email restrict (only affects the given address and applies right away)" {
  __recipient_restriction() { run ./setup.sh -c "${CONTAINER_NAME}" email restrict "${1}" receive "${2}" ; }
  __deliver_to() { _run_in_container swaks --server 0.0.0.0 --from user2@otherdomain.tld --to "${1}" --quit-after RCPT ; }

  __recipient_restriction add juser1@localhost.localdomain
  assert_success
  __deliver_to user1@localhost.localdomain
  assert_success

  # `user1@…` is part of the address that is already listed:
  __recipient_restriction add user1@localhost.localdomain
  assert_success
  __deliver_to user1@localhost.localdomain
  assert_failure
  assert_output --partial 'Access denied'
  __recipient_restriction add User1@localhost.localdomain
  assert_failure
  assert_output --partial 'already denied'

  # Only a part of a listed address:
  __recipient_restriction del user1@localhost
  assert_failure
  assert_output --partial 'not found'
  __deliver_to user1@localhost.localdomain
  assert_failure

  __recipient_restriction del user1@localhost.localdomain
  assert_success
  __deliver_to user1@localhost.localdomain
  assert_success

  run ./setup.sh -c "${CONTAINER_NAME}" email restrict list receive
  assert_output --regexp '^juser1@localhost.localdomain.*REJECT'
  __recipient_restriction del juser1@localhost.localdomain
  assert_success
}

@test "email restrict add (file without a final newline)" {
  local DATABASE_ACCESS='/tmp/docker-mailserver/postfix-send-access.cf'
  _run_in_container_bash "printf '%s' 'newline@impsum.org REJECT' >>${DATABASE_ACCESS}"
  assert_success

  run ./setup.sh -c "${CONTAINER_NAME}" email restrict add send newline2@impsum.org
  assert_success
  _run_in_container postmap -q newline@impsum.org "texthash:${DATABASE_ACCESS}"
  assert_output 'REJECT'
  _run_in_container postmap -q newline2@impsum.org "texthash:${DATABASE_ACCESS}"
  assert_output 'REJECT'

  ./setup.sh -c "${CONTAINER_NAME}" email restrict del send newline@impsum.org
  ./setup.sh -c "${CONTAINER_NAME}" email restrict del send newline2@impsum.org
}

@test "email restrict add fails when the Postfix parameter is missing" {
  _run_in_container cp /etc/postfix/main.cf /tmp/main.cf.bak
  _run_in_container sed -i '/^smtpd_recipient_restrictions =/d' /etc/postfix/main.cf

  run ./setup.sh -c "${CONTAINER_NAME}" email restrict add receive missing@impsum.org
  assert_failure
  assert_output --partial "Failed to add the restriction to 'smtpd_recipient_restrictions'"

  _run_in_container cp /tmp/main.cf.bak /etc/postfix/main.cf
  ./setup.sh -c "${CONTAINER_NAME}" email restrict del receive missing@impsum.org
}

# alias
@test "alias list" {
  run ./setup.sh -c "${CONTAINER_NAME}" alias list
  assert_success
  assert_output --partial "alias1@localhost.localdomain user1@localhost.localdomain"
  assert_output --partial "@localdomain2.com user1@localhost.localdomain"
}

@test "alias add" {
  ./setup.sh -c "${CONTAINER_NAME}" alias add alias@example.com target1@forward.com
  ./setup.sh -c "${CONTAINER_NAME}" alias add alias@example.com target2@forward.com
  ./setup.sh -c "${CONTAINER_NAME}" alias add alias2@example.org target3@forward.com
  run grep "alias@example.com target1@forward.com,target2@forward.com" "${TEST_TMP_CONFIG}/postfix-virtual.cf"
  assert_success
}

@test "alias del" {
  ./setup.sh -c "${CONTAINER_NAME}" alias del alias@example.com target1@forward.com
  run grep "target1@forward.com" "${TEST_TMP_CONFIG}/postfix-virtual.cf"
  assert_failure

  run grep "target2@forward.com" "${TEST_TMP_CONFIG}/postfix-virtual.cf"
  assert_output "alias@example.com target2@forward.com"

  ./setup.sh -c "${CONTAINER_NAME}" alias del alias@example.org target2@forward.com
  run grep "alias@example.org" "${TEST_TMP_CONFIG}/postfix-virtual.cf"
  assert_failure

  run grep "alias2@example.org" "${TEST_TMP_CONFIG}/postfix-virtual.cf"
  assert_success

  ./setup.sh -c "${CONTAINER_NAME}" alias del alias2@example.org target3@forward.com
  run grep "alias2@example.org" "${TEST_TMP_CONFIG}/postfix-virtual.cf"
  assert_failure
}

# https://github.com/docker-mailserver/docker-mailserver/issues/4489
@test "alias del (address or recipient with a slash)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  echo 'slash@example.com |/usr/local/bin/script.sh,target1@forward.com' >>"${DATABASE_VIRTUAL}"

  run ./setup.sh -c "${CONTAINER_NAME}" alias del slash@example.com '|/usr/local/bin/script.sh'
  assert_success
  run grep '^slash@' "${DATABASE_VIRTUAL}"
  assert_output 'slash@example.com target1@forward.com'

  ./setup.sh -c "${CONTAINER_NAME}" alias add sla/sh@example.com target1@forward.com
  run ./setup.sh -c "${CONTAINER_NAME}" alias del sla/sh@example.com target1@forward.com
  assert_success
  run grep '^sla/sh@' "${DATABASE_VIRTUAL}"
  assert_failure
}

# The `setup` CLI refuses to create an alias and an account with the same address.
# DMS itself adds the alias to itself that accounts on a catch-all domain need (see `catch_all.bats`):
@test "alias add (rejects an address that is already an account)" {
  run ./setup.sh -c "${CONTAINER_NAME}" alias add user1@localhost.localdomain target1@forward.com
  assert_failure
  assert_output --partial "'user1@localhost.localdomain' is already defined as an account"
}

@test "email add (rejects an address that is already an alias)" {
  run ./setup.sh -c "${CONTAINER_NAME}" email add alias1@localhost.localdomain test_password
  assert_failure
  assert_output --partial "'alias1@localhost.localdomain' is already defined as an alias"
}

# Regression test for https://github.com/docker-mailserver/docker-mailserver/issues/4856
# The overlap check must not match an address that is only a prefix of another one:
@test "alias add + email add (accepts an address that is only a prefix of an existing one)" {
  # Prefix of the account `user1@localhost.localdomain`:
  run ./setup.sh -c "${CONTAINER_NAME}" alias add user1@localhost.localdomai target1@forward.com
  assert_success
  ./setup.sh -c "${CONTAINER_NAME}" alias del user1@localhost.localdomai target1@forward.com

  # Prefix of the alias `alias1@localhost.localdomain`:
  run ./setup.sh -c "${CONTAINER_NAME}" email add alias1@localhost.localdomai test_password
  assert_success
  # The maildir is created by the change detector, `email del -y` fails without it:
  _wait_until_account_maildir_exists 'alias1@localhost.localdomai'
  ./setup.sh -c "${CONTAINER_NAME}" email del -y alias1@localhost.localdomai
}

@test "alias add (file without a final newline)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  printf '%s' 'newline@example.com target1@forward.com' >>"${DATABASE_VIRTUAL}"
  run ./setup.sh -c "${CONTAINER_NAME}" alias add newline2@example.com target2@forward.com
  assert_success

  run grep '^newline' "${DATABASE_VIRTUAL}"
  assert_line --index 0 'newline@example.com target1@forward.com'
  assert_line --index 1 'newline2@example.com target2@forward.com'
}

@test "alias add (recipient with an ampersand)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  ./setup.sh -c "${CONTAINER_NAME}" alias add amp@example.com target1@forward.com
  run ./setup.sh -c "${CONTAINER_NAME}" alias add amp@example.com 'r&d@forward.com'
  assert_success

  run grep '^amp@' "${DATABASE_VIRTUAL}"
  assert_output 'amp@example.com target1@forward.com,r&d@forward.com'
}

@test "alias add + del (recipient list with white-space)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  ./setup.sh -c "${CONTAINER_NAME}" alias add list@example.com 'target1@forward.com, target2@forward.com'

  run ./setup.sh -c "${CONTAINER_NAME}" alias add list@example.com target2@forward.com
  assert_failure
  assert_output --partial "'list@example.com' is already an alias for recipient: 'target2@forward.com'"

  # Only the recipient that is missing is added:
  run ./setup.sh -c "${CONTAINER_NAME}" alias add list@example.com 'target1@forward.com,target3@forward.com'
  assert_success
  run grep '^list@' "${DATABASE_VIRTUAL}"
  assert_output 'list@example.com target1@forward.com,target2@forward.com,target3@forward.com'

  run ./setup.sh -c "${CONTAINER_NAME}" alias del list@example.com 'target1@forward.com, target3@forward.com'
  assert_success
  run grep '^list@' "${DATABASE_VIRTUAL}"
  assert_output 'list@example.com target2@forward.com'

  # A hand-written entry with white-space around the delimiter:
  echo 'spaced@example.com target1@forward.com , target2@forward.com, target3@forward.com' >>"${DATABASE_VIRTUAL}"
  ./setup.sh -c "${CONTAINER_NAME}" alias del spaced@example.com target2@forward.com
  ./setup.sh -c "${CONTAINER_NAME}" alias del spaced@example.com target1@forward.com
  run grep '^spaced@' "${DATABASE_VIRTUAL}"
  assert_output 'spaced@example.com target3@forward.com'

  # Postfix also accepts a list with only white-space between the recipients:
  echo 'nocomma@example.com target1@forward.com target2@forward.com  target3@forward.com target4@forward.com' >>"${DATABASE_VIRTUAL}"
  run ./setup.sh -c "${CONTAINER_NAME}" alias del nocomma@example.com 'target1@forward.com target3@forward.com target4@forward.com'
  assert_success
  run grep '^nocomma@' "${DATABASE_VIRTUAL}"
  assert_output 'nocomma@example.com target2@forward.com'
}

@test "alias del (recipient that is listed several times in a row)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  {
    echo 'twice@example.com target1@forward.com,target1@forward.com,target2@forward.com target1@forward.com target1@forward.com'
    echo 'twice_only@example.com target1@forward.com target1@forward.com,'
    echo 'local@example.com b bb'
  } >>"${DATABASE_VIRTUAL}"

  run ./setup.sh -c "${CONTAINER_NAME}" alias del twice@example.com target1@forward.com
  assert_success
  run ./setup.sh -c "${CONTAINER_NAME}" alias del twice_only@example.com target1@forward.com
  assert_success
  run grep '^twice' "${DATABASE_VIRTUAL}"
  assert_output 'twice@example.com target2@forward.com'

  # Another recipient that only repeats the same characters is kept:
  run ./setup.sh -c "${CONTAINER_NAME}" alias del local@example.com b
  assert_success
  run grep '^local@' "${DATABASE_VIRTUAL}"
  assert_output 'local@example.com bb'
}

# Postfix continues an entry on the next line, if that starts with white-space (also after a comment):
@test "alias entries that continue on the next line" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  cp "${DATABASE_VIRTUAL}" "${TEST_TMP_CONFIG}/postfix-virtual.bak"
  __aliases() { run grep -E '^(above|lines|below)@' "${DATABASE_VIRTUAL}" ; }
  {
    echo 'above@lines.test user1@localhost.localdomain'
    echo 'lines@lines.test user1@localhost.localdomain,'
    echo '  target1@continued-1.test,'
    echo '# Comment'
    printf '\t%s\n' 'user2@otherdomain.tld target2@continued-2.test'
    echo 'below@lines.test'
    echo '  user2@otherdomain.tld'
    echo 'empty@lines.test'
  } >>"${DATABASE_VIRTUAL}"
  _wait_until_change_detection_event_completes

  # DMS only manages the domain of the aliases, not those of the recipients:
  _run_in_container grep -E 'lines|continued' /etc/postfix/vhost
  assert_output 'lines.test'

  run ./setup.sh -c "${CONTAINER_NAME}" alias list
  assert_success
  assert_line --partial '* lines@lines.test user1@localhost.localdomain, target1@continued-1.test, user2@otherdomain.tld target2@continued-2.test'
  assert_line --partial '* below@lines.test user2@otherdomain.tld'
  refute_line --partial '* target'

  run ./setup.sh -c "${CONTAINER_NAME}" email list
  assert_success
  assert_line --regexp 'aliases -> .*lines@lines.test, below@lines.test'

  run ./setup.sh -c "${CONTAINER_NAME}" email add below@lines.test test_password
  assert_failure
  assert_output --partial "'below@lines.test' is already defined as an alias"

  # The recipients on the next lines stay with their alias:
  run ./setup.sh -c "${CONTAINER_NAME}" alias del lines@lines.test user1@localhost.localdomain
  assert_success
  __aliases
  assert_line --index 0 'above@lines.test user1@localhost.localdomain'
  assert_line --index 1 'lines@lines.test target1@continued-1.test, user2@otherdomain.tld target2@continued-2.test'
  assert_line --index 2 'below@lines.test user2@otherdomain.tld'
  run grep '^# Comment$' "${DATABASE_VIRTUAL}"
  assert_success

  run ./setup.sh -c "${CONTAINER_NAME}" alias del lines@lines.test target2@continued-2.test
  assert_success
  run ./setup.sh -c "${CONTAINER_NAME}" alias add below@lines.test target1@continued-1.test
  assert_success
  __aliases
  assert_line --index 1 'lines@lines.test target1@continued-1.test, user2@otherdomain.tld'
  assert_line --index 2 'below@lines.test user2@otherdomain.tld,target1@continued-1.test'

  # The first recipient of an alias that has none yet:
  run ./setup.sh -c "${CONTAINER_NAME}" alias add empty@lines.test user1@localhost.localdomain
  assert_success
  run grep '^empty@' "${DATABASE_VIRTUAL}"
  assert_output 'empty@lines.test user1@localhost.localdomain'

  _run_in_container_bash 'cd /tmp/docker-mailserver && cat postfix-virtual.bak >postfix-virtual.cf && rm postfix-virtual.bak'
  assert_success
  _wait_until_change_detection_event_completes
}

@test "alias add + del (addresses in a different case)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  ./setup.sh -c "${CONTAINER_NAME}" alias add case@example.com target1@forward.com

  run ./setup.sh -c "${CONTAINER_NAME}" alias add Case@Example.com target2@forward.com
  assert_success
  run grep '^case@' "${DATABASE_VIRTUAL}"
  assert_output 'case@example.com target1@forward.com,target2@forward.com'

  run ./setup.sh -c "${CONTAINER_NAME}" alias del CASE@example.com Target1@Forward.com
  assert_success
  run grep '^case@' "${DATABASE_VIRTUAL}"
  assert_output 'case@example.com target2@forward.com'
}

@test "email del (keeps comments in postfix-virtual.cf)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  ./setup.sh -c "${CONTAINER_NAME}" email add comment_user@example.com test_password
  echo '# comment_user@example.com' >>"${DATABASE_VIRTUAL}"
  echo 'comment@example.com comment_user@example.com' >>"${DATABASE_VIRTUAL}"

  run ./setup.sh -c "${CONTAINER_NAME}" email del -n comment_user@example.com
  assert_success
  run grep -E 'comment(_user)?@' "${DATABASE_VIRTUAL}"
  assert_output '# comment_user@example.com'
}

# If the aliases cannot be updated, the command fails after it already deleted the mailbox:
@test "email del -y (address in a different case, recipients separated by white-space)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  ./setup.sh -c "${CONTAINER_NAME}" email add shared_user@example.com test_password
  _wait_until_account_maildir_exists 'shared_user@example.com'
  echo 'shared@example.com shared_user@example.com target1@forward.com' >>"${DATABASE_VIRTUAL}"

  run ./setup.sh -c "${CONTAINER_NAME}" email del -y Shared_User@Example.com
  assert_success
  _run_in_container_bash '[[ ! -d /var/mail/example.com/shared_user ]]'
  assert_success
  run grep '^shared_user@' "${TEST_TMP_CONFIG}/postfix-accounts.cf"
  assert_failure
  run grep '^shared@' "${DATABASE_VIRTUAL}"
  assert_output 'shared@example.com target1@forward.com'
}

@test "email list (aliases of an address with a plus sign)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  ./setup.sh -c "${CONTAINER_NAME}" email add plus+tag@example.com test_password
  ./setup.sh -c "${CONTAINER_NAME}" alias add plus@example.com plus+tag@example.com

  run ./setup.sh -c "${CONTAINER_NAME}" email list
  assert_success
  assert_output --partial '[ aliases -> plus@example.com ]'
  ./setup.sh -c "${CONTAINER_NAME}" email del -n plus+tag@example.com
}

@test "email list (recipients separated by white-space, aliases in comments)" {
  local DATABASE_VIRTUAL="${TEST_TMP_CONFIG}/postfix-virtual.cf"
  ./setup.sh -c "${CONTAINER_NAME}" email add listed_user@example.com test_password
  {
    echo '#disabled@example.com listed_user@example.com'
    echo 'first@example.com listed_user@example.com target1@forward.com'
    echo 'last@example.com target1@forward.com listed_user@example.com'
    echo 'other@example.com unlisted_user@example.com'
  } >>"${DATABASE_VIRTUAL}"

  run ./setup.sh -c "${CONTAINER_NAME}" email list
  assert_success
  assert_output --partial '[ aliases -> first@example.com, last@example.com ]'
  ./setup.sh -c "${CONTAINER_NAME}" email del -n listed_user@example.com
}

# quota
@test "setquota" {
  ./setup.sh -c "${CONTAINER_NAME}" email add quota_user@example.com test_password
  ./setup.sh -c "${CONTAINER_NAME}" email add quota_user2@example.com test_password

  run ./setup.sh -c "${CONTAINER_NAME}" quota set quota_user@example.com 12M
  assert_success
  run ./setup.sh -c "${CONTAINER_NAME}" quota set 51M quota_user@example.com
  assert_failure
  run ./setup.sh -c "${CONTAINER_NAME}" quota set unknown@domain.com 150M
  assert_failure

  run ./setup.sh -c "${CONTAINER_NAME}" quota set quota_user2 51M
  assert_failure

  run /bin/sh -c "cat ${TEST_TMP_CONFIG}/dovecot-quotas.cf | grep -c -E '^quota_user@example.com\:12M\$' | grep 1"
  assert_success

  run ./setup.sh -c "${CONTAINER_NAME}" quota set quota_user@example.com 26M
  assert_success
  run /bin/sh -c "cat ${TEST_TMP_CONFIG}/dovecot-quotas.cf | grep -c -E '^quota_user@example.com\:26M\$' | grep 1"
  assert_success

  run grep "quota_user2@example.com" "${TEST_TMP_CONFIG}/dovecot-quotas.cf"
  assert_failure
}

# `quota_user@example.com` created in previous `setquota` test
@test "delquota" {
  run ./setup.sh -c "${CONTAINER_NAME}" quota set quota_user@example.com 12M
  assert_success
  run /bin/sh -c "cat ${TEST_TMP_CONFIG}/dovecot-quotas.cf | grep -c -E '^quota_user@example.com\:12M\$' | grep 1"
  assert_success

  run ./setup.sh -c "${CONTAINER_NAME}" quota del unknown@domain.com
  assert_failure
  run /bin/sh -c "cat ${TEST_TMP_CONFIG}/dovecot-quotas.cf | grep -c -E '^quota_user@example.com\:12M\$' | grep 1"
  assert_success

  run ./setup.sh -c "${CONTAINER_NAME}" quota del quota_user@example.com
  assert_success
  run grep "quota_user@example.com" "${TEST_TMP_CONFIG}/dovecot-quotas.cf"
  assert_failure
}

@test "config dkim (help correctly displayed)" {
  run ./setup.sh -c "${CONTAINER_NAME}" config dkim help
  assert_success
  assert_line --index 3 --partial "open-dkim - Configure DKIM (DomainKeys Identified Mail)"
}

# debug

@test "debug fetchmail" {
  run ./setup.sh -c "${CONTAINER_NAME}" debug fetchmail
  assert_failure
  assert_output --partial "fetchmail: normal termination, status 11"
}

@test "debug login ls" {
  run ./setup.sh -c "${CONTAINER_NAME}" debug login ls
  assert_success

  # The arguments of the command are kept:
  run ./setup.sh -c "${CONTAINER_NAME}" debug login echo one two
  assert_success
  assert_output --partial 'one two'
}

@test "relay add-domain" {
  ./setup.sh -c "${CONTAINER_NAME}" relay add-domain example1.org smtp.relay1.com 2525
  ./setup.sh -c "${CONTAINER_NAME}" relay add-domain example2.org smtp.relay2.com
  ./setup.sh -c "${CONTAINER_NAME}" relay add-domain example3.org smtp.relay3.com 2525
  ./setup.sh -c "${CONTAINER_NAME}" relay add-domain example3.org smtp.relay.com 587

  # check adding
  run /bin/sh -c "cat ${TEST_TMP_CONFIG}/postfix-relaymap.cf | grep -c -e '^@example1.org\s\+\[smtp.relay1.com\]:2525' | grep 1"
  assert_success
  # test default port
  run /bin/sh -c "cat ${TEST_TMP_CONFIG}/postfix-relaymap.cf | grep -c -e '^@example2.org\s\+\[smtp.relay2.com\]:25' | grep 1"
  assert_success
  # test modifying
  run /bin/sh -c "cat ${TEST_TMP_CONFIG}/postfix-relaymap.cf | grep -c -e '^@example3.org\s\+\[smtp.relay.com\]:587' | grep 1"
  assert_success
}

@test "relay add-auth" {
  ./setup.sh -c "${CONTAINER_NAME}" relay add-auth example.org smtp_user smtp_pass
  ./setup.sh -c "${CONTAINER_NAME}" relay add-auth example2.org smtp_user2 smtp_pass2
  ./setup.sh -c "${CONTAINER_NAME}" relay add-auth example2.org smtp_user2 smtp_pass_new

  # The file is created by root without access for others, so it is read inside the container:
  # test adding
  run /bin/sh -c "docker exec ${CONTAINER_NAME} cat /tmp/docker-mailserver/postfix-sasl-password.cf | grep -c -e '^@example.org\s\+smtp_user:smtp_pass' | grep 1"
  assert_success
  # test updating
  run /bin/sh -c "docker exec ${CONTAINER_NAME} cat /tmp/docker-mailserver/postfix-sasl-password.cf | grep -c -e '^@example2.org\s\+smtp_user2:smtp_pass_new' | grep 1"
  assert_success
}

@test "relay add-auth (password with special characters)" {
  # shellcheck disable=SC2016
  local PASSWORD='a\1b\\c&d/e|f$g.h'
  # The first command adds the entry, the second one replaces it:
  _run_in_container setup relay add-auth special.example.org user old_password
  assert_success
  _run_in_container setup relay add-auth special.example.org user "${PASSWORD}"
  assert_success

  _run_in_container grep -Fx "@special.example.org user:${PASSWORD}" /tmp/docker-mailserver/postfix-sasl-password.cf
  assert_success
  _run_in_container setup relay del special.example.org
  assert_success
}

@test "relay exclude-domain" {
  ./setup.sh -c "${CONTAINER_NAME}" relay exclude-domain example.org

  run /bin/sh -c "cat ${TEST_TMP_CONFIG}/postfix-relaymap.cf | grep -c -e '^@example.org\s*$' | grep 1"
  assert_success
}

# Uses the entries of the previous `relay` tests:
@test "relay list" {
  local RELAY_CONFIG=/tmp/docker-mailserver/postfix-relaymap.cf
  local SASL_CONFIG=/tmp/docker-mailserver/postfix-sasl-password.cf

  # Entries that were not added by `setup`. Postfix continues an entry on a line that starts with white-space:
  _run_in_container_bash "echo '@manual.example.org' >>${RELAY_CONFIG}"
  assert_success
  _run_in_container_bash "printf '[smtp.relay1.com]:2525\n  host_user:host_pass:word\n@invalid.example.org user pass\n' >>${SASL_CONFIG}"
  assert_success

  _run_in_container setup relay list
  assert_success
  assert_line '* @example1.org: relay host [smtp.relay1.com]:2525'
  assert_line '* @example3.org: relay host [smtp.relay.com]:587'
  assert_line '* @example.org: excluded'
  assert_line '* @manual.example.org: excluded'
  assert_line '* @example2.org: credentials of smtp_user2'
  assert_line '* [smtp.relay1.com]:2525: credentials of host_user'
  assert_line '* @invalid.example.org: credentials of <invalid entry>'
  refute_output --partial 'pass'
}

@test "relay del" {
  # An unknown domain, also if it is part of a configured one:
  run ./setup.sh -c "${CONTAINER_NAME}" relay del ample2.org
  assert_failure
  assert_output --partial "No relay configuration for 'ample2.org' exists"
  run ./setup.sh -c "${CONTAINER_NAME}" relay del example
  assert_failure

  # Relay host and credentials, regardless of case:
  run ./setup.sh -c "${CONTAINER_NAME}" relay del Example2.org
  assert_success
  # Exclusion with credentials:
  run ./setup.sh -c "${CONTAINER_NAME}" relay del example.org
  assert_success
  # Exclusion without white-space after the domain:
  run ./setup.sh -c "${CONTAINER_NAME}" relay del @manual.example.org
  assert_success

  # Credentials that continue on the next line are not removed partially:
  _run_in_container_bash "printf '@multiline.example.org \n  user:pass\n' >>/tmp/docker-mailserver/postfix-sasl-password.cf"
  assert_success
  run ./setup.sh -c "${CONTAINER_NAME}" relay del multiline.example.org
  assert_failure
  assert_output --partial 'spans multiple lines'

  _run_in_container setup relay list
  assert_success
  refute_output --partial '@example2.org'
  refute_output --partial '@example.org'
  refute_output --partial '@manual.example.org'
  assert_line '* @example1.org: relay host [smtp.relay1.com]:2525'
  assert_line '* @example3.org: relay host [smtp.relay.com]:587'
}

@test "relay del (last credentials)" {
  # Only the credentials added below should exist:
  _run_in_container_bash ': >/tmp/docker-mailserver/postfix-sasl-password.cf'
  assert_success

  run ./setup.sh -c "${CONTAINER_NAME}" relay add-auth example1.org smtp_user smtp_pass
  assert_success
  _run_until_success_or_timeout 20 _exec_in_container_bash 'postconf -hx smtp_tls_security_level | grep -x encrypt'
  assert_success

  local DOMAIN
  # The credentials are removed last, the wait below then covers both changes:
  for DOMAIN in example3.org example1.org; do
    run ./setup.sh -c "${CONTAINER_NAME}" relay del "${DOMAIN}"
    assert_success
  done

  # Mail can be delivered to servers without TLS support again:
  _run_until_success_or_timeout 20 _exec_in_container_bash 'postconf -hx smtp_tls_security_level | grep -x may'
  assert_success
  _run_in_container_bash 'cat /etc/postfix/{sasl_passwd,relayhost_map}'
  assert_success
  assert_output ''

  _run_in_container setup relay list
  assert_failure
  assert_output --partial 'nothing to list'
}
