load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[Scripts] (mailbox ownership) '
CONTAINER_NAME='dms-test_mailbox-ownership'

function setup_file() {
  _init_with_defaults
  printf '# Mailbox ownership test\n' > "${TEST_TMP_CONFIG}/user1@localhost.localdomain.dovecot.sieve"

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_VMAIL_UID=9042
    --env DMS_VMAIL_GID=9043
  )
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  # Record mailbox ownership writes while still performing the real chown.
  # shellcheck disable=SC2016 # The chown wrapper expands these variables when it runs.
  _run_in_container_bash '
    mkdir -p /tmp/mailbox-ownership-bin
    cat > /tmp/mailbox-ownership-bin/chown << "EOF"
#!/bin/bash
for ARG in "${@}"; do
  case "${ARG}" in
    /var/mail/*)
      printf "%s\n" "${ARG}" >> /tmp/mailbox-ownership-writes
      [[ ${MAILBOX_OWNERSHIP_FAIL:-0} -eq 1 ]] && exit 1
      ;;
  esac
done
exec /usr/bin/chown "${@}"
EOF
    chmod +x /tmp/mailbox-ownership-bin/chown
  '
  assert_success
}

function teardown_file() { _default_teardown ; }

function setup() {
  _run_in_container_bash '
    rm -rf /var/mail/localhost.localdomain/user1/ownership-test /tmp/mailbox-ownership-external
    mkdir -p /var/mail/localhost.localdomain/user1/ownership-test/nested
    touch "/var/mail/localhost.localdomain/user1/ownership-test/nested/message with spaces"
    chown -R 9042:9043 /var/mail/localhost.localdomain/user1
    rm -f /tmp/mailbox-ownership-writes
  '
  assert_success
}

function _regenerate_accounts() {
  # shellcheck disable=SC2016 # PATH is expanded inside the container.
  _run_in_container_bash '
    set -e
    source /etc/dms-settings
    source /usr/local/lib/dms/helpers/index.sh
    export PATH="/tmp/mailbox-ownership-bin:${PATH}"
    _create_accounts
  '
}

@test 'correctly owned mailboxes do not receive ownership writes' {
  _regenerate_accounts
  assert_success

  _run_in_container test ! -s /tmp/mailbox-ownership-writes
  assert_success
}

@test 'repairs nested UID and GID mismatches without rewriting correctly owned entries' {
  _run_in_container_bash '
    chown 0:9043 "/var/mail/localhost.localdomain/user1/ownership-test/nested/message with spaces"
    chown 9042:0 /var/mail/localhost.localdomain/user1/ownership-test/nested
  '
  assert_success

  _regenerate_accounts
  assert_success

  _run_in_container_bash '
    find /var/mail/localhost.localdomain/user1 \( ! -uid 9042 -o ! -gid 9043 \) -print
  '
  assert_success
  assert_output ''

  _run_in_container cat /tmp/mailbox-ownership-writes
  assert_success
  assert_output $'/var/mail/localhost.localdomain/user1/ownership-test/nested\n/var/mail/localhost.localdomain/user1/ownership-test/nested/message with spaces'
}

@test 'repairs the mailbox root, a newly created home directory and copied sieve script' {
  _run_in_container_bash '
    rm -rf /var/mail/localhost.localdomain/user1/home
    chown 0:0 /var/mail/localhost.localdomain/user1
  '
  assert_success

  _regenerate_accounts
  assert_success

  _run_in_container stat -c '%u:%g' /var/mail/localhost.localdomain/user1 /var/mail/localhost.localdomain/user1/home /var/mail/localhost.localdomain/user1/home/.dovecot.sieve
  assert_success
  assert_output $'9042:9043\n9042:9043\n9042:9043'
}

@test 'repairs symlink ownership without following file, directory or dangling links' {
  _run_in_container_bash '
    mkdir -p /tmp/mailbox-ownership-external/directory
    touch /tmp/mailbox-ownership-external/file /tmp/mailbox-ownership-external/directory/file
    ln -s /tmp/mailbox-ownership-external/file /var/mail/localhost.localdomain/user1/ownership-test/link-file
    ln -s /tmp/mailbox-ownership-external/directory /var/mail/localhost.localdomain/user1/ownership-test/link-directory
    ln -s /tmp/mailbox-ownership-external/missing /var/mail/localhost.localdomain/user1/ownership-test/link-dangling
  '
  assert_success

  _regenerate_accounts
  assert_success

  _run_in_container_bash '
    stat -c "%u:%g" /var/mail/localhost.localdomain/user1/ownership-test/link-*
    stat -c "%u:%g" /tmp/mailbox-ownership-external/file /tmp/mailbox-ownership-external/directory /tmp/mailbox-ownership-external/directory/file
  '
  assert_success
  assert_output $'9042:9043\n9042:9043\n9042:9043\n0:0\n0:0\n0:0'
}

@test 'ownership update failures are not swallowed by find' {
  _run_in_container chown 0:0 /var/mail/localhost.localdomain/user1/ownership-test/nested
  assert_success

  # shellcheck disable=SC2016 # PATH is expanded inside the container.
  _run_in_container_bash '
    set -e
    source /etc/dms-settings
    source /usr/local/lib/dms/helpers/index.sh
    export PATH="/tmp/mailbox-ownership-bin:${PATH}"
    export MAILBOX_OWNERSHIP_FAIL=1
    _create_accounts
  '
  assert_failure
}
