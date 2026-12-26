load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[Network - Hostname] '
CONTAINER1_NAME='dms-test_hostname_fqdn-with-subdomain'
CONTAINER2_NAME='dms-test_hostname_bare-domain'
CONTAINER3_NAME='dms-test_hostname_differs-from-fqdn'
CONTAINER4_NAME='dms-test_hostname_without-hosts-entry'
CONTAINER5_NAME='dms-test_hostname_env-srs-domainname'
CONTAINER6_NAME='dms-test_hostname_invalid-fqdn'

# NOTE: Required until postsrsd package updated:
# `--ulimit` is a workaround for some environments when using DMS_ENABLE_SRS=1:
# PR 2730: https://github.com/docker-mailserver/docker-mailserver/commit/672e9cf19a3bb1da309e8cea6ee728e58f905366

function teardown() { _default_teardown ; }

@test "should update configuration correctly (Standard FQDN setup)" {
  export CONTAINER_NAME="${CONTAINER1_NAME}"

  # Uses the default `DMS_FQDN=mail.example.test`, and the hostname that Docker assigns (container ID):
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_OPENDKIM=1
    --env DMS_ENABLE_OPENDMARC=1
    --env DMS_ENABLE_POLICYD_SPF=1
    --env DMS_ENABLE_SRS=1
    --env DMS_TRUSTED_NETWORKS='host'
    --ulimit "nofile=$(ulimit -Sn):$(ulimit -Hn)"
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  _should_have_canonical_name 'mail.example.test'

  _should_be_configured_to_domainname 'example.test'
  _should_be_configured_to_fqdn 'mail.example.test'

  _should_have_correct_mail_headers 'mail.example.test'
}

@test "should update configuration correctly (Bare Domain)" {
  export CONTAINER_NAME="${CONTAINER2_NAME}"

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_FQDN='bare-domain.test'
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_OPENDKIM=1
    --env DMS_ENABLE_OPENDMARC=1
    --env DMS_ENABLE_POLICYD_SPF=1
    --env DMS_ENABLE_SRS=1
    --env DMS_TRUSTED_NETWORKS='host'
    --ulimit "nofile=$(ulimit -Sn):$(ulimit -Hn)"
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  _should_have_canonical_name 'bare-domain.test'

  _should_be_configured_to_domainname 'bare-domain.test'
  # Bare domain configured, thus no subdomain:
  _should_be_configured_to_fqdn 'bare-domain.test'

  _should_have_correct_mail_headers 'bare-domain.test'
}

@test "should update configuration correctly (--hostname differs from DMS_FQDN)" {
  export CONTAINER_NAME="${CONTAINER3_NAME}"

  local CUSTOM_SETUP_ARGUMENTS=(
    --hostname 'original.example.test'
    --env DMS_FQDN='mail.override.test'
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_OPENDKIM=1
    --env DMS_ENABLE_OPENDMARC=1
    --env DMS_ENABLE_POLICYD_SPF=1
    --env DMS_ENABLE_SRS=1
    --env DMS_TRUSTED_NETWORKS='host'
    --ulimit "nofile=$(ulimit -Sn):$(ulimit -Hn)"
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  _run_in_container hostname
  assert_output 'original.example.test'
  _should_have_canonical_name 'mail.override.test'

  _should_be_configured_to_domainname 'override.test'
  _should_be_configured_to_fqdn 'mail.override.test'

  _should_have_correct_mail_headers 'mail.override.test'
  # Container hostname should not be found in received mail (due to `DMS_FQDN`):
  _run_in_container grep -R 'original.example.test' /var/mail/localhost.localdomain/user1/new/
  assert_failure
}

# The container has neither `--hostname` nor an entry for its hostname in `/etc/hosts` (like with `--network host`):
@test "should make DMS_FQDN the canonical name of the container without an entry in /etc/hosts" {
  export CONTAINER_NAME="${CONTAINER4_NAME}"

  local CUSTOM_SETUP_ARGUMENTS=(--network none)
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  _should_have_canonical_name 'mail.example.test'
  _run_in_container grep -c 'mail.example.test' /etc/hosts
  assert_output '1'

  # Not every container runtime writes the file anew when the container restarts:
  _run_in_container_bash 'cp /etc/hosts /tmp/hosts && source /usr/local/lib/dms/helpers/index.sh && _add_fqdn_to_etc_hosts && diff /tmp/hosts /etc/hosts'
  assert_success
  assert_output ''
}

@test "should refuse to start without a valid DMS_FQDN" {
  export CONTAINER_NAME="${CONTAINER6_NAME}"
  _init_with_defaults

  local INVALID_FQDN
  for INVALID_FQDN in '' 'mail'; do
    # The hostname must not be used as a fallback:
    local CUSTOM_SETUP_ARGUMENTS=(
      --hostname 'mail.example.test'
      --env DMS_FQDN="${INVALID_FQDN}"
    )
    _common_container_create 'CUSTOM_SETUP_ARGUMENTS'
    _common_container_start
    _repeat_until_success_or_timeout 60 bash -c "[[ \$(docker inspect -f '{{.State.Running}}' ${CONTAINER_NAME}) == 'false' ]]"

    run docker logs "${CONTAINER_NAME}"
    assert_success
    assert_output --partial "DMS_FQDN must be the FQDN of your mail server (e.g. 'mail.example.com'), but is '${INVALID_FQDN}'"
    refute_output --partial 'is up and running'
    _default_teardown
  done
}

# This test is purely for testing the ENV `DMS_SRS_DOMAINNAME` (not relevant to these tests?)
@test "should give priority to ENV in postsrsd config (ENV DMS_SRS_DOMAINNAME)" {
  export CONTAINER_NAME="${CONTAINER5_NAME}"

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_SRS=1
    --env DMS_SRS_DOMAINNAME='srs.example.test'
    --env DMS_TRUSTED_NETWORKS='host'
    --ulimit "nofile=$(ulimit -Sn):$(ulimit -Hn)"
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  # PostSRSd should be configured correctly:
  _run_in_container grep '^SRS_DOMAIN=' /etc/default/postsrsd
  assert_output "SRS_DOMAIN=srs.example.test"
  assert_success
}

# Software without a setting for its hostname (eg: Fetchmail) uses this name:
function _should_have_canonical_name() {
  _run_in_container hostname -f
  assert_success
  assert_output "${1}"
}

function _should_be_configured_to_domainname() {
  local EXPECTED_DOMAIN=${1}

  # setup-stack.sh:_setup_mailname
  _run_in_container cat /etc/mailname
  assert_output "${EXPECTED_DOMAIN}"
  assert_success

  # Postfix
  _run_in_container postconf mydomain
  assert_output "mydomain = ${EXPECTED_DOMAIN}"
  assert_success

  # PostSRSd
  _run_in_container grep '^SRS_DOMAIN=' /etc/default/postsrsd
  assert_output "SRS_DOMAIN=${EXPECTED_DOMAIN}"
  assert_success

  # Dovecot
  _run_in_container grep '^postmaster_address' /etc/dovecot/dovecot.conf
  assert_output "postmaster_address = postmaster@${EXPECTED_DOMAIN}"
  assert_success
}

function _should_be_configured_to_fqdn() {
  local EXPECTED_FQDN=${1}

  # Postfix
  _run_in_container postconf myhostname
  assert_output "myhostname = ${EXPECTED_FQDN}"
  assert_success
  # Postfix HELO message should contain FQDN (hostname)
  _run_in_container nc -w 1 0.0.0.0 25
  assert_output --partial "220 ${EXPECTED_FQDN} ESMTP"
  assert_success

  # Dovecot
  _run_in_container doveconf hostname
  assert_output "hostname = ${EXPECTED_FQDN}"
  assert_success

  # OpenDMARC
  _run_in_container grep '^AuthservID' /etc/opendmarc.conf
  assert_output --partial " ${EXPECTED_FQDN}"
  assert_success
  _run_in_container grep '^TrustedAuthservIDs' /etc/opendmarc.conf
  assert_output --partial " ${EXPECTED_FQDN}"
  assert_success

  # Amavis
  # shellcheck disable=SC2016
  _run_in_container grep '^\$myhostname' /etc/amavis/conf.d/05-node_id
  assert_output "\$myhostname = \"${EXPECTED_FQDN}\";"
  assert_success
}

function _should_have_correct_mail_headers() {
  local EXPECTED_FQDN=${1}

  _send_email --from 'user@external.tld'
  _should_have_delivered_mail_to 'user1@localhost.localdomain'
  _count_files_in_directory_in_container '/var/mail/localhost.localdomain/user1/new/' '1'

  # The hostname of the container (not `DMS_FQDN`) is used in filename of stored mail:
  local MAIL_FILEPATH=$(_exec_in_container find /var/mail/localhost.localdomain/user1/new -maxdepth 1 -type f)

  run echo "${MAIL_FILEPATH}"
  assert_success
  assert_output --partial ".$(_exec_in_container hostname),"

  # Mail headers should contain EXPECTED_FQDN for lines Received + by + Message-Id
  # `DMS_ENABLE_SRS=1` should not affect the lines Return-Path + envelope-from (local delivery)
  _run_in_container cat "${MAIL_FILEPATH}"
  assert_success
  assert_line --index 0 --partial 'Return-Path: <user@external.tld>'
  # Passed on from Postfix to Dovecot via LMTP:
  assert_line --index 2 --partial "Received: from ${EXPECTED_FQDN}"
  assert_line --index 3 --partial "by ${EXPECTED_FQDN} with LMTP"
  assert_line --index 5 --partial '(envelope-from <user@external.tld>)'
  # Arrived via Postfix:
  # NOTE: This is the hop from Amavis back to Postfix.
  assert_line --index 7 --partial 'Received: from localhost (localhost [127.0.0.1])'
  assert_line --index 8 --partial "by ${EXPECTED_FQDN} (Postfix) with ESMTP id"
  assert_line --index 10 --partial 'Received: from mail.external.tld (localhost [127.0.0.1])'
  assert_line --index 17 --partial 'Message-Id:'
  assert_line --index 17 --partial "@${EXPECTED_FQDN}>"

  # Mail contents example:
  #
  # Return-Path: <user@external.tld>
  # Delivered-To: user1@localhost.localdomain
  # Received: from mail.example.test
  #   by mail.example.test with LMTP
  #   id jvJfJk23zGPeBgAAUi6ngw
  #   (envelope-from <user@external.tld>)
  #   for <user1@localhost.localdomain>; Sun, 22 Jan 2023 04:10:53 +0000
  # Received: from localhost (localhost [127.0.0.1])
  #   by mail.example.test (Postfix) with ESMTP id 8CFC4C30F9C4
  #   for <user1@localhost.localdomain>; Sun, 22 Jan 2023 04:10:53 +0000 (UTC)
  # Received: from mail.external.tld (localhost [127.0.0.1])
  #   by mail.example.test (Postfix) with ESMTP id 5A5F1C2F608E
  #   for <user1@localhost.localdomain>; Sun, 22 Jan 2023 04:10:53 +0000 (UTC)
  # From: Docker Mail Server <dockermailserver@external.tld>
  # To: Existing Local User <user1@localhost.localdomain>
  # Date: Sat, 22 May 2010 07:43:25 -0400
  # Subject: Test Message existing-user1.txt
  # Message-Id: <20230122041053.5A5F1C2F608E@mail.example.test>
  #
  # This is a test mail.
}
