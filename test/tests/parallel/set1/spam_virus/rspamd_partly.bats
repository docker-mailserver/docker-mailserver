load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

# This file tests Rspamd when some of its features are enabled, and
# some other interfering features are enabled.
BATS_TEST_NAME_PREFIX='[Rspamd] (partly) '
CONTAINER_NAME='dms-test_rspamd-partly'

function setup_file() {
  _init_with_defaults

  # Comment for maintainers about `DMS_TRUSTED_NETWORKS=subnet`:
  # https://github.com/docker-mailserver/docker-mailserver/pull/2815/files#r991087509
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_SPAMASSASSIN=1
    --env DMS_ENABLE_CLAMAV=0
    --env DMS_ENABLE_RSPAMD=1
    --env DMS_ENABLE_OPENDKIM=1
    --env DMS_ENABLE_OPENDMARC=1
    --env DMS_ENABLE_POLICYD_SPF=1
    --env DMS_ENABLE_POSTGREY=0
    --env DMS_TRUSTED_NETWORKS=subnet
    --env DMS_LOG_LEVEL=trace
    --env DMS_MOVE_SPAM_TO_JUNK=0
    --env DMS_RSPAMD_LEARN=0
    --env DMS_RSPAMD_CHECK_AUTHENTICATED=1
    --env DMS_RSPAMD_GREYLISTING=0
    --env DMS_RSPAMD_HFILTER=0
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  _wait_for_service rspamd-valkey
  _wait_for_service rspamd
  _wait_for_rspamd_port_in_container
  _wait_for_service amavis
  _wait_for_service postfix
  _wait_for_smtp_port_in_container
}

function teardown_file() { _default_teardown ; }

@test "log warns about interfering features" {
  run docker logs "${CONTAINER_NAME}"
  assert_success
  for SERVICE in 'Amavis/SA' 'OpenDKIM' 'OpenDMARC' 'policyd-spf'; do
    assert_output --regexp ".*WARN.*Running ${SERVICE} & Rspamd at the same time is discouraged"
  done
}

@test 'log shows all features as properly disabled' {
  run docker logs "${CONTAINER_NAME}"
  assert_success
  assert_line --partial 'Rspamd will not use ClamAV (which has not been enabled)'
  assert_line --partial 'Intelligent learning of spam and ham is disabled'
  assert_line --partial 'Greylisting is disabled'
  assert_line --partial 'DMARC aggregate reports are disabled'
  assert_line --partial 'Disabling Hfilter (group) module'
  assert_line --partial 'Spam subject is not set'
}

@test 'antivirus maximum size was not adjusted unnecessarily' {
  _run_in_container grep 'max_size = 25000000' /etc/rspamd/local.d/antivirus.conf
  assert_success

  # By default, every mail that Postfix accepts must be small enough to be scanned:
  _run_in_container postconf -h message_size_limit
  assert_output 25000000
}

@test 'learning is properly disabled' {
  for FILE in learn-{ham,spam}.{sieve,svbin}; do
    _file_does_not_exist_in_container "/usr/lib/dovecot/sieve-pipe/${FILE}"
  done

  _file_does_not_exist_in_container /etc/dovecot/features.d/rspamd-learn.conf
  _run_in_container doveconf -n
  assert_success
  refute_output --partial 'imap_sieve = yes'
  refute_output --partial 'imapsieve_from Junk'
}

@test 'DMARC aggregate reports are properly disabled' {
  _file_does_not_exist_in_container /etc/cron.d/rspamd-dmarc-report
  _file_does_not_exist_in_container /etc/rspamd/local.d/dmarc.conf
}

@test 'greylisting is properly disabled' {
  _run_in_container grep -F 'enabled = false;' '/etc/rspamd/local.d/greylist.conf'
  assert_success
}

@test 'hfilter group module configuration is deleted' {
  _file_does_not_exist_in_container /etc/rspamd/local.d/hfilter_group.conf
  assert_failure
}

@test 'checks on authenticated users are enabled' {
  local MODULE_FILE='/etc/rspamd/local.d/settings.conf'
  _file_exists_in_container "${MODULE_FILE}"

  _run_in_container grep -E 'authenticated \{' "${MODULE_FILE}"
  assert_failure
}
