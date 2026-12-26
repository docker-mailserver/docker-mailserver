load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/change-detection"
load "${REPOSITORY_ROOT}/test/helper/setup"

# Additional sender addresses: https://github.com/docker-mailserver/docker-mailserver/issues/2819
BATS_TEST_NAME_PREFIX='[Spoof Protection] (postfix-senders.cf) '
CONTAINER_NAME='dms-test_spoof-protection'

function setup_file() {
  _init_with_defaults

  cat >"${TEST_TMP_CONFIG}/postfix-senders.cf" <<'EOF'
# A comment
noreply@external.test user1@localhost.localdomain
shared@external.test  user1@localhost.localdomain, user2@otherdomain.tld
@wildcard.test        user1@localhost.localdomain
single@wildcard.test  user2@otherdomain.tld
EOF

  # `DMS_SPOOF_PROTECTION` is not set, it is enabled by default:
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_SSL_TYPE='snakeoil'
  )
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_service changedetector
  _wait_for_smtp_port_in_container_to_respond
}

function teardown_file() { _default_teardown ; }

# @param ${1} = account
# @param ${2} = envelope sender
function _send_as() {
  # `_send_email` fails when the mail is rejected, unless `--expect-rejection` is given:
  _send_email "${@:3}" \
    --port 465 -tlsc --auth PLAIN \
    --auth-user "${1}" \
    --auth-password mypassword \
    --from "${2}"
}

function _should_accept() {
  _send_as "${1}" "${2}"
  assert_success
  assert_output --partial 'End data with'
}

function _should_reject() {
  _send_as "${1}" "${2}" --expect-rejection
  assert_output --partial "<${2}>: Sender address rejected: not owned by user ${1}"
}

@test "accepts an additional sender address only for the listed account" {
  _should_accept 'user1@localhost.localdomain' 'noreply@external.test'
  _should_reject 'user2@otherdomain.tld' 'noreply@external.test'
}

@test "accepts an additional sender address for multiple accounts" {
  _should_accept 'user1@localhost.localdomain' 'shared@external.test'
  _should_accept 'user2@otherdomain.tld' 'shared@external.test'
}

@test "accepts all addresses of a domain only for the listed account" {
  _should_accept 'user1@localhost.localdomain' 'anything@wildcard.test'
  # The entry of the domain also applies if the address has its own entry:
  _should_accept 'user1@localhost.localdomain' 'single@wildcard.test'
  _should_accept 'user2@otherdomain.tld' 'single@wildcard.test'

  _should_reject 'user2@otherdomain.tld' 'anything@wildcard.test'
  _should_reject 'user1@localhost.localdomain' 'anything@sub.wildcard.test'
}

@test "still accepts the own address and rejects unlisted addresses" {
  _should_accept 'user1@localhost.localdomain' 'user1@localhost.localdomain'
  _should_reject 'user1@localhost.localdomain' 'other@external.test'
  _should_reject 'user1@localhost.localdomain' 'user2@otherdomain.tld'
}

@test "applies changes at runtime" {
  _run_in_container_bash 'echo "added@external.test user1@localhost.localdomain" >/tmp/docker-mailserver/postfix-senders.cf'
  assert_success
  _wait_until_change_detection_event_completes
  _wait_for_smtp_port_in_container_to_respond

  _should_accept 'user1@localhost.localdomain' 'added@external.test'
  _should_reject 'user1@localhost.localdomain' 'noreply@external.test'
}
