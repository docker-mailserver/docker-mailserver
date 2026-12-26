load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[Fetchmail] '
CONTAINER1_NAME='dms-test_fetchmail'
CONTAINER2_NAME='dms-test_fetchmail_parallel'

function setup_file() {
  export CONTAINER_NAME

  CONTAINER_NAME=${CONTAINER1_NAME}
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_FETCHMAIL=1
  )
  _init_with_defaults
  mv "${TEST_TMP_CONFIG}/fetchmail/fetchmail.cf" "${TEST_TMP_CONFIG}/fetchmail.cf"
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  CONTAINER_NAME=${CONTAINER2_NAME}
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_FETCHMAIL=1
    --env DMS_FETCHMAIL_PARALLEL=1
  )
  _init_with_defaults
  mv "${TEST_TMP_CONFIG}/fetchmail/fetchmail.cf" "${TEST_TMP_CONFIG}/fetchmail.cf"
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
}

function teardown_file() {
  docker rm -f "${CONTAINER1_NAME}" "${CONTAINER2_NAME}"
}

# ENV `FETCHMAIL=1` runs `setup-stack.sh:_setup_fetchmail()`:
@test "(ENV DMS_ENABLE_FETCHMAIL=1) should configure /etc/fetchmailrc with fetchmail.cf contents" {
  export CONTAINER_NAME=${CONTAINER1_NAME}
  # /etc/fetchmailrc was created with general options copied from /etc/fetchmailrc_general:
  _should_have_in_config 'set syslog' /etc/fetchmailrc
  # fetchmail.cf content is appended into /etc/fetchmailrc:
  # NOTE: FQDN value ends with a dot intentionally to avoid misleading DNS response:
  # https://github.com/docker-mailserver/docker-mailserver/pull/1324
  _should_have_in_config 'pop3.third-party.test.' /etc/fetchmailrc
}

# ENV `FETCHMAIL=1` runs `setup-stack.sh:_setup_fetchmail_parallel()`:
# fetchmail.cf should be parsed and split into multiple separate fetchmail configs:
# NOTE: Parallel fetchmail instances are checked in the `process-check-restart.bats` test.
@test "(ENV DMS_FETCHMAIL_PARALLEL=1) should create config fetchmail-1.rc" {
  export CONTAINER_NAME=${CONTAINER2_NAME}

  _should_have_in_config     'set syslog'                /etc/fetchmailrc.d/fetchmail-1.rc
  _should_have_in_config     'pop3.third-party.test.'    /etc/fetchmailrc.d/fetchmail-1.rc
  _should_not_have_in_config 'imap.remote-service.test.' /etc/fetchmailrc.d/fetchmail-1.rc
}

@test "(ENV DMS_FETCHMAIL_PARALLEL=1) should create config fetchmail-2.rc" {
  export CONTAINER_NAME=${CONTAINER2_NAME}

  _should_have_in_config     'set syslog'                /etc/fetchmailrc.d/fetchmail-2.rc
  _should_have_in_config     'imap.remote-service.test.' /etc/fetchmailrc.d/fetchmail-2.rc
  _should_not_have_in_config 'pop3.third-party.test. '   /etc/fetchmailrc.d/fetchmail-2.rc
}

@test "(ENV DMS_FETCHMAIL_PARALLEL=1) should not have logs emitted into fetchmail-x.rc" {
  export CONTAINER_NAME=${CONTAINER2_NAME}

  _should_not_have_in_config      'INFO'                      /etc/fetchmailrc.d/fetchmail-1.rc
  _should_not_have_in_config      'INFO'                      /etc/fetchmailrc.d/fetchmail-2.rc
}

# The word `poll` in the password of the first entry must not start another entry:
@test "(ENV DMS_FETCHMAIL_PARALLEL=1) should only split at poll entries" {
  export CONTAINER_NAME=${CONTAINER2_NAME}

  _should_have_in_config "is 'local_username' here" /etc/fetchmailrc.d/fetchmail-1.rc
  _run_in_container test -e /etc/fetchmailrc.d/fetchmail-3.rc
  assert_failure
}

# The instances would overwrite the entries of each other in a shared UIDL cache:
@test "(ENV DMS_FETCHMAIL_PARALLEL=1) should start each instance with the UIDL cache entries of all instances" {
  export CONTAINER_NAME=${CONTAINER2_NAME}
  local CACHE='/var/lib/fetchmail/.fetchmail-UIDL-cache'

  _run_in_container pgrep --full -- "--idfile ${CACHE}-1( |$)"
  assert_success
  _run_in_container pgrep --full -- "--idfile ${CACHE}-2( |$)"
  assert_success

  # Without the services running, no poll can replace the caches before the restart:
  _run_in_container supervisorctl stop fetchmail-1 fetchmail-2
  assert_success
  _run_in_container_bash "echo 'user1@server uid1' >${CACHE}-1 ; echo 'user2@server uid2' >${CACHE}-2"
  assert_success
  docker restart "${CONTAINER_NAME}"
  _repeat_until_success_or_timeout 60 _exec_in_container pgrep --full 'fetchmail-2.rc'

  for INSTANCE in 1 2; do
    _should_have_in_config 'user1@server uid1' "${CACHE}-${INSTANCE}"
    _should_have_in_config 'user2@server uid2' "${CACHE}-${INSTANCE}"
  done
}

function _should_have_in_config() {
  local MATCH_CONTENT=$1
  local MATCH_IN_FILE=$2

  _run_in_container grep -F "${MATCH_CONTENT}" "${MATCH_IN_FILE}"
  assert_success
}

function _should_not_have_in_config() {
  local MATCH_CONTENT=$1
  local MATCH_IN_FILE=$2

  _run_in_container grep -F "${MATCH_CONTENT}" "${MATCH_IN_FILE}"
  assert_failure
}
