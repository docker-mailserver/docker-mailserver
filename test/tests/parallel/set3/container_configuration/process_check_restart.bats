load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[Process Management] '
CONTAINER1_NAME='dms-test_process-check-restart_disabled'
CONTAINER2_NAME='dms-test_process-check-restart_enabled'

function teardown() { _default_teardown ; }

# Process matching notes:
# opendkim (/usr/sbin/opendkim) - x2 of the same process are found running (1 is the parent)
# opendmarc (/usr/sbin/opendmarc)
# postfix (/usr/lib/postfix/sbin/master) - Postfix main process (two ancestors, launched via pidproxy python3 script)
# check-for-changes.sh (/bin/bash /usr/local/lib/dms/check-for-changes.sh) - The changedetector service
# cron (/usr/sbin/cron)
# rsyslogd (/usr/sbin/rsyslogd)
#
# amavisd (usr/sbin/amavisd)
# dovecot (/usr/sbin/dovecot)
# fetchmail (/usr/bin/fetchmail)
# fail2ban-server (/usr/bin/python3 /usr/bin/fail2ban-server) - NOTE: python3 is due to the shebang
# getmail (/bin/bash /usr/local/lib/dms/getmail-service.sh)
# mta-sts-daemon (/usr/bin/bin/python3 /usr/bin/mta-sts-daemon)
# postgrey (postgrey) - NOTE: This process command uses perl via shebang, but unlike python3 the context is missing
# postsrsd (/usr/sbin/postsrsd)
# rspamd (rspamd: main process) - NOTE: The workers (`rspamd: <type> process`) are killed too
# saslauthd (/usr/sbin/saslauthd) - x5 of the same process are found running (1 is a parent of 4);
# skip restart check because SIGTERM does not reliably reap the parent process
# update-check.sh (/bin/bash /usr/local/lib/dms/update-check.sh)
# valkey-server (valkey-server 127.0.0.1:6379)

# Delays:
# (An old process may still be running: `pkill -e opendkim && sleep 3 && pgrep -a --older 5 opendkim`)
# dovecot + fail2ban, take approx 1 sec to kill properly
# opendkim + opendmarc can take up to 6 sec to kill properly
# postsrsd sometimes takes 1-3 sec to restart after old process is killed.

# These processes should always be running:
CORE_PROCESS_LIST=(
  check-for-changes.sh
  cron
  postfix
  rsyslogd
)

# These processes can be toggled via ENV:
# NOTE: clamd is handled in `set1/spam_virus/clamav.bats`, where the ClamAV database is available
ENV_PROCESS_LIST=(
  amavisd
  dovecot
  fail2ban-server
  fetchmail
  getmail
  mta-sts-daemon
  opendkim
  opendmarc
  postgrey
  postsrsd
  rspamd
  saslauthd
  update-check.sh
  valkey-server
)

@test "(disabled ENV) should only run expected processes" {
  export CONTAINER_NAME=${CONTAINER1_NAME}
  local CONTAINER_ARGS_ENV_CUSTOM=(
    --env DMS_ENABLE_AMAVIS=0
    --env DMS_ENABLE_CLAMAV=0
    --env DMS_ENABLE_FAIL2BAN=0
    --env DMS_ENABLE_FETCHMAIL=0
    --env DMS_ENABLE_GETMAIL=0
    --env DMS_ENABLE_MTA_STS=0
    --env DMS_ENABLE_OPENDKIM=0
    --env DMS_ENABLE_OPENDMARC=0
    --env DMS_ENABLE_POSTGREY=0
    --env DMS_ENABLE_RSPAMD=0
    --env DMS_ENABLE_SASLAUTHD=0
    --env DMS_ENABLE_SRS=0
    --env DMS_ENABLE_UPDATE_CHECK=0
    # The update check never runs for `edge` images, regardless of `DMS_ENABLE_UPDATE_CHECK`:
    --env DMS_RELEASE=v999.0.0
    # Disable Dovecot:
    --env DMS_SMTP_ONLY=1
  )
  _init_with_defaults
  _common_container_setup 'CONTAINER_ARGS_ENV_CUSTOM'

  # Required for Postfix (when launched by wrapper script which is slow to start)
  _wait_for_smtp_port_in_container

  for PROCESS in "${CORE_PROCESS_LIST[@]}"; do
    run _check_if_process_is_running "${PROCESS}"
    assert_success
    assert_output --partial "${PROCESS}"
    refute_output --partial "is not running"
  done

  for PROCESS in "${ENV_PROCESS_LIST[@]}" clamd; do
    run _check_if_process_is_running "${PROCESS}"
    assert_failure
    assert_output --partial "'${PROCESS}' is not running"
  done
}

# Average time: 65 seconds
@test "(enabled ENV) should restart processes when killed" {
  export CONTAINER_NAME=${CONTAINER2_NAME}
  local CONTAINER_ARGS_ENV_CUSTOM=(
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_FAIL2BAN=1
    --env DMS_ENABLE_FETCHMAIL=1
    --env DMS_ENABLE_GETMAIL=1
    --env DMS_ENABLE_MTA_STS=1
    --env DMS_ENABLE_OPENDKIM=1
    --env DMS_ENABLE_OPENDMARC=1
    --env DMS_FETCHMAIL_PARALLEL=1
    --env DMS_ENABLE_POSTGREY=1
    # Also enables Valkey:
    --env DMS_ENABLE_RSPAMD=1
    --env DMS_ENABLE_SASLAUTHD=1
    --env DMS_ENABLE_SRS=1
    --env DMS_ENABLE_UPDATE_CHECK=1
    # The update check does not run for `edge` images, and exits once it found a newer release:
    --env DMS_RELEASE=v999.0.0
    --env DMS_SMTP_ONLY=0
    # Required workaround for some environments when using DMS_ENABLE_SRS=1:
    # PR 2730: https://github.com/docker-mailserver/docker-mailserver/commit/672e9cf19a3bb1da309e8cea6ee728e58f905366
    --ulimit "nofile=$(ulimit -Sn):$(ulimit -Hn)"
  )
  _init_with_defaults
  mv "${TEST_TMP_CONFIG}/fetchmail/fetchmail.cf" "${TEST_TMP_CONFIG}/fetchmail.cf"
  # Average time: 6 seconds
  _common_container_setup 'CONTAINER_ARGS_ENV_CUSTOM'

  local ENABLED_PROCESS_LIST=(
    "${CORE_PROCESS_LIST[@]}"
    "${ENV_PROCESS_LIST[@]}"
  )

  for PROCESS in "${ENABLED_PROCESS_LIST[@]}"; do
    if [[ ${PROCESS} == 'saslauthd' ]]; then
      # saslauthd forks workers, and SIGTERM does not reliably reap its parent.
      _run_until_success_or_timeout 30 _check_if_process_is_running "${PROCESS}"
      assert_success
      continue
    fi
    _should_restart_when_killed "${PROCESS}"
  done

  # By this point the fetchmail processes have been verified to exist and restart,
  # For DMS_FETCHMAIL_PARALLEL=1 coverage, match full commandline for COUNTER values:
  _run_in_container pgrep --full 'fetchmail-1.rc'
  assert_success
  _run_in_container pgrep --full 'fetchmail-2.rc'
  assert_success

  _should_stop_cleanly
}
