load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

# DMARC aggregate reports are sent to a local mailbox. The mail never leaves the container:
# a DNS stub provides the DMARC record of the (fictional) sender domain.
BATS_TEST_NAME_PREFIX='[Rspamd] (DMARC reports) '
CONTAINER_NAME='dms-test_rspamd-dmarc-reports'
CONTAINER_NAME_NO_VALKEY="${CONTAINER_NAME}-no-valkey"

REPORTED_DOMAIN='sender.example.com'
REPORT_MAILBOX="/var/mail/${REPORTED_DOMAIN}/rua/new"

function setup_file() {
  _init_with_defaults

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_RSPAMD=1
    --env DMS_RSPAMD_DMARC_REPORTS=1
    --env DMS_POSTMASTER_ADDRESS=postmaster@example.test
  )

  # User overrides are applied after the setup of the report service
  echo '127.0.0.1:10026/inet/smtpd_banner=dmarc-reports-test' >>"${TEST_TMP_CONFIG}/postfix-master.cf"

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_service rspamd-valkey
  _wait_for_service rspamd
  _wait_for_rspamd_port_in_container
  _wait_for_service postfix
  _wait_for_smtp_port_in_container

  # Without Valkey, there is nowhere to store the report data
  local TEST_TMP_CONFIG_NO_VALKEY
  TEST_TMP_CONFIG_NO_VALKEY=$(_duplicate_config_for_container . "${CONTAINER_NAME_NO_VALKEY}")
  # A read-only file that was not written by DMS must be kept
  local USER_DMARC_CONF="${TEST_TMP_CONFIG_NO_VALKEY}/user-dmarc.conf"
  echo '# user config' >"${USER_DMARC_CONF}"
  docker run -d --tty \
    --volume "${USER_DMARC_CONF}:/etc/rspamd/local.d/dmarc.conf:ro" \
    --name "${CONTAINER_NAME_NO_VALKEY}" \
    --env DMS_FQDN=mail.example.test \
    --volume "${TEST_TMP_CONFIG_NO_VALKEY}:/tmp/docker-mailserver" \
    --env DMS_ENABLE_RSPAMD=1 \
    --env DMS_ENABLE_RSPAMD_VALKEY=0 \
    --env DMS_RSPAMD_DMARC_REPORTS=1 \
    --env DMS_ENABLE_CLAMAV=0 \
    --env DMS_ENABLE_FAIL2BAN=0 \
    --env DMS_ENABLE_UPDATE_CHECK=0 \
    --env DMS_POSTFIX_INET_PROTOCOLS=ipv4 \
    --env DMS_DOVECOT_INET_PROTOCOLS=ipv4 \
    --env DMS_LOG_LEVEL=debug \
    --env DMS_SSL_TYPE=none \
    "${IMAGE_NAME}"
  _wait_for_finished_setup_in_container "${CONTAINER_NAME_NO_VALKEY}"
}

function teardown_file() {
  _default_teardown
  _default_teardown "${CONTAINER_NAME_NO_VALKEY}"
}

@test 'reporting is configured from the ENV values' {
  _run_in_container rspamadm configdump dmarc
  assert_success
  assert_output --partial 'enabled = true;'
  assert_output --partial 'email = "postmaster@example.test";'
  assert_output --partial 'domain = "example.test";'
  assert_output --partial 'org_name = "example.test";'
}

@test 'a daily cron job is installed' {
  _run_in_container cat /etc/cron.d/rspamd-dmarc-report
  assert_success
  assert_output --regexp '^30 0 \* \* \* _rspamd \{ /usr/bin/rspamadm dmarc_report '
}

@test 'a warning is logged when Valkey is disabled' {
  run docker logs "${CONTAINER_NAME_NO_VALKEY}"
  assert_success
  assert_output --partial "'DMS_RSPAMD_DMARC_REPORTS=1' requires Valkey (or Redis)"

  run docker logs "${CONTAINER_NAME}"
  assert_success
  refute_output --partial "'DMS_RSPAMD_DMARC_REPORTS=1' requires Valkey (or Redis)"
}

@test 'a user provided dmarc.conf is kept and startup succeeds' {
  run docker logs "${CONTAINER_NAME_NO_VALKEY}"
  assert_output --partial "dmarc.conf' already exists and is kept"

  run docker exec "${CONTAINER_NAME_NO_VALKEY}" cat /etc/rspamd/local.d/dmarc.conf
  assert_output '# user config'
}

@test 'user overrides in postfix-master.cf can adjust the report service' {
  _run_in_container postconf -P '127.0.0.1:10026/inet/smtpd_banner'
  assert_success
  assert_output --partial 'dmarc-reports-test'
}

@test 'the report service relays for loopback only, and only for the sender of the reports' {
  # Quits before sending data, nothing is delivered
  _run_in_container swaks --server 127.0.0.1:10026 --from postmaster@example.test --to rua@sender.example.net --quit-after RCPT
  assert_success
  assert_output --partial '250 2.1.5 Ok'

  _run_in_container swaks --server 127.0.0.1:10026 --from postmaster@unknown.example.test --to rua@sender.example.net --quit-after RCPT
  assert_failure
  assert_output --partial 'Sender address rejected: Access denied'

  _run_in_container swaks --server 127.0.0.1:25 --from postmaster@example.test --to rua@sender.example.net --quit-after RCPT
  assert_failure
}

@test 'the report is delivered and signed, and the job is silent without data' {
  _run_in_container setup config dkim domain example.test
  assert_success
  # The sandboxed test has no public key in DNS, so skip the check for it.
  # Retry, as the change detection service may be rebuilding `/etc/rspamd/override.d/` (the file is missing for a moment).
  _repeat_until_success_or_timeout 30 _exec_in_container_bash "sed -i 's/^check_pubkey = true/check_pubkey = false/' /tmp/docker-mailserver/rspamd/override.d/dkim_signing.conf /etc/rspamd/override.d/dkim_signing.conf"
  _repeat_until_success_or_timeout 30 _exec_in_container supervisorctl restart rspamd
  _wait_for_service rspamd
  _wait_for_rspamd_port_in_container


  # Rspamd's command resolves the DNS records through `/etc/resolv.conf`:
  _run_in_container bash -c 'echo "nameserver 127.0.0.1" >/etc/resolv.conf'
  assert_success
  docker exec -d "${CONTAINER_NAME}" python3 "${TEST_FIXTURES_CONTAINER_PATH}/rspamd/dmarc-dns-stub.py"
  _add_mail_account_then_wait_until_ready "rua@${REPORTED_DOMAIN}"

  # No data was collected yet, the cron command must not output anything:
  _run_in_container bash -c "$(docker exec "${CONTAINER_NAME}" sed -E 's/^([^ ]+ +){5}_rspamd +//' /etc/cron.d/rspamd-dmarc-report)"
  assert_success
  assert_output ''
  # ... but leaves a trace in the mail log:
  _repeat_in_container_until_success_or_timeout 10 "${CONTAINER_NAME}" grep -E 'rspamd-dmarc-report.*No reports for' /var/log/mail/mail.log

  # Store data for one message from the reported domain, as Rspamd does when scanning mail (yesterday's report):
  local DAY KEY
  DAY=$(docker exec "${CONTAINER_NAME}" date -d yesterday +%Y%m%d)
  KEY="dmarc_rpt;${REPORTED_DOMAIN};mailto:rua@${REPORTED_DOMAIN};${DAY}"
  _run_in_container valkey-cli SADD "dmarc_idx;${DAY}" "${KEY}"
  assert_success
  _run_in_container valkey-cli ZINCRBY "${KEY}" 3 "192.0.2.1,pass,fail,none,,${REPORTED_DOMAIN},,example.com,,,${REPORTED_DOMAIN},pass"
  assert_success

  _run_in_container su _rspamd -s /bin/bash -c "/usr/bin/rspamadm dmarc_report ${DAY}"
  assert_success
  assert_output --partial '1 reports: 1 completed, 0 failed'

  _repeat_in_container_until_success_or_timeout 30 "${CONTAINER_NAME}" bash -c "ls ${REPORT_MAILBOX}/*"
  _run_in_container bash -c "cat ${REPORT_MAILBOX}/*"
  assert_success
  assert_output --partial 'From: "Rspamd" <postmaster@example.test>'
  assert_output --partial "Subject: Report Domain: ${REPORTED_DOMAIN}"
  assert_output --partial 'Content-Type: application/gzip'
  assert_output --regexp 'DKIM-Signature: .*d=example\.test;'
}

@test 'the report service does not get other sender addresses signed' {
  _run_in_container swaks --server 127.0.0.1:10026 --from postmaster@example.test --to "rua@${REPORTED_DOMAIN}" \
    --h-From 'boss@example.test' --header 'Subject: not-a-report'
  assert_success
  _repeat_in_container_until_success_or_timeout 30 "${CONTAINER_NAME}" grep -rqF 'Subject: not-a-report' "${REPORT_MAILBOX}"
  _run_in_container_bash "cat \$(grep -rlF 'Subject: not-a-report' ${REPORT_MAILBOX})"
  assert_success
  refute_output --partial 'DKIM-Signature:'
}

@test 'a reporting override in override.d is used to send to other domains' {
  # Same settings as the example in the docs. It replaces the section that DMS writes.
  _run_in_container_bash "mkdir -p /etc/rspamd/override.d && printf '%s\\n' 'reporting {' 'enabled = true;' \
    'email = \"postmaster@example.test\";' 'domain = \"example.test\";' 'org_name = \"Example Mail\";' \
    'smtp = \"127.0.0.1\";' 'smtp_port = 10026;' '}' >/etc/rspamd/override.d/dmarc.conf"
  assert_success

  _run_in_container rspamadm configdump dmarc
  assert_success
  assert_output --partial 'org_name = "Example Mail";'

  # A domain that DMS does not host, only the report service relays for it:
  local DAY KEY
  DAY=$(docker exec "${CONTAINER_NAME}" date -d yesterday +%Y%m%d)
  KEY="dmarc_rpt;remote.example.net;mailto:rua@remote.example.net;${DAY}"
  _run_in_container valkey-cli SADD "dmarc_idx;${DAY}" "${KEY}"
  assert_success
  _run_in_container valkey-cli ZINCRBY "${KEY}" 1 '192.0.2.1,pass,fail,none,,remote.example.net,,example.com,,,remote.example.net,pass'
  assert_success

  _run_in_container su _rspamd -s /bin/bash -c "/usr/bin/rspamadm dmarc_report ${DAY}"
  assert_success
  assert_output --partial '1 reports: 1 completed, 0 failed'
  _repeat_in_container_until_success_or_timeout 30 "${CONTAINER_NAME}" grep -F 'to=<rua@remote.example.net>' /var/log/mail/mail.log
  _run_in_container rm /etc/rspamd/override.d/dmarc.conf
}

@test 'a container restart does not duplicate the service or the cron job' {
  run docker restart "${CONTAINER_NAME}"
  assert_success
  _wait_for_service postfix
  _wait_for_smtp_port_in_container

  _run_in_container grep -c '^127.0.0.1:10026 ' /etc/postfix/master.cf
  assert_output 1
  _run_in_container bash -c 'ls /etc/cron.d/rspamd-dmarc-report | wc -l; grep -c . /etc/cron.d/rspamd-dmarc-report'
  assert_output $'1\n1'
  _run_in_container swaks --server 127.0.0.1:10026 --from postmaster@example.test --to b@example.net --quit-after RCPT
  assert_success
}
