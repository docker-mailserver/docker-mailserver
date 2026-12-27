load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/change-detection"
load "${REPOSITORY_ROOT}/test/helper/setup"

# TODO: These tests date back to the very beginning of DMS and therefore
# TODO: lack the more advanced test suite functions that make tests more
# TODO: robust. As a consequence, the tests should be adjusted.

BATS_TEST_NAME_PREFIX='[General] '
CONTAINER_NAME='mail'

function setup_file() {
  _init_with_defaults

  mv "${TEST_TMP_CONFIG}/user-patches/user-patches.sh" "${TEST_TMP_CONFIG}/user-patches.sh"

  local CONTAINER_ARGS_ENV_CUSTOM=(
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_AMAVIS_LOGLEVEL=2
    --env DMS_ENABLE_SRS=1
    --env DMS_TRUSTED_NETWORKS=subnet
    --env DMS_LOGWATCH_INTERVAL=daily
    --env DMS_PFLOGSUMM_TRIGGER=logrotate
    --env DMS_REPORT_RECIPIENT=user1@localhost.localdomain
    --env DMS_REPORT_SENDER=report1@mail.example.test
    --env DMS_SPOOF_PROTECTION=1
    --env DMS_SSL_TYPE='snakeoil'
    --ulimit "nofile=$(ulimit -Sn):$(ulimit -Hn)"
    --health-cmd "ss --listening --ipv4 --tcp | grep --silent ':smtp' || exit 1"
  )
  _common_container_setup 'CONTAINER_ARGS_ENV_CUSTOM'

  _add_mail_account_then_wait_until_ready 'added@localhost.localdomain' 'mypassword'

  _wait_for_service postfix
  _wait_for_smtp_port_in_container
}

function teardown_file() { _default_teardown ; }

#
# configuration checks
#

@test "configuration: user-patches.sh executed" {
  run docker logs "${CONTAINER_NAME}"
  assert_output --partial "Default user-patches.sh successfully executed"
}

#
# healthcheck
#

# NOTE: Healthcheck defaults an interval of 30 seconds
# If Postfix is temporarily down (eg: restart triggered by `check-for-changes.sh`),
# it may result in a false-positive `unhealthy` state.
# Be careful with re-locating this test if earlier tests could potentially fail it by
# triggering the `changedetector` service.
@test "container healthcheck" {
  # ensure, that at least 30 seconds have passed since container start
  while [[ "$(docker inspect --format='{{.State.Health.Status}}' "${CONTAINER_NAME}")" == "starting" ]]; do
    sleep 1
  done
  run docker inspect --format='{{.State.Health.Status}}' "${CONTAINER_NAME}"
  assert_output "healthy"
  assert_success
}

#
# imap
#

@test "imap: server is ready with STARTTLS" {
  _run_in_container_bash "nc -w 2 0.0.0.0 143 | grep '* OK' | grep 'STARTTLS' | grep 'ready'"
  assert_success
}

@test "imap: authentication works" {
  _send_raw_transaction 'transactions/imap/imap-auth.txt' '-w 1 0.0.0.0 143'
  assert_success
}

@test "imap: added user authentication works" {
  _send_raw_transaction 'transactions/imap/added-imap-auth.txt' '-w 1 0.0.0.0 143'
  assert_success
}

#
# sasl
#

@test "sasl: doveadm auth test works with good password" {
  _run_in_container_bash "doveadm auth test -x service=smtp user2@otherdomain.tld mypassword | grep 'auth succeeded'"
  assert_success
}

@test "sasl: doveadm auth test fails with bad password" {
  _run_in_container_bash "doveadm auth test -x service=smtp user2@otherdomain.tld BADPASSWORD | grep 'auth failed'"
  assert_success
}

#
# logs
#

@test "logs: mail related logs should be located in a subdirectory" {
  _run_in_container_bash "ls -1 /var/log/mail/ | grep -E 'mail.log'"
  assert_success
}

#
# postfix
#

@test "postfix: vhost file is correct" {
  _run_in_container cat /etc/postfix/vhost
  assert_success
  assert_line --index 0 "localdomain2.com"
  assert_line --index 1 "localhost.localdomain"
  assert_line --index 2 "otherdomain.tld"
}

#
# postsrsd
#

@test "SRS: main.cf entries" {
  _run_in_container grep "sender_canonical_maps = tcp:localhost:10001" /etc/postfix/main.cf
  assert_success
  _run_in_container grep "sender_canonical_classes = envelope_sender" /etc/postfix/main.cf
  assert_success
  _run_in_container grep "recipient_canonical_maps = tcp:localhost:10002" /etc/postfix/main.cf
  assert_success
  _run_in_container grep "recipient_canonical_classes = envelope_recipient,header_recipient" /etc/postfix/main.cf
  assert_success
  _run_in_container postconf -h lmtp_generic_maps
  assert_output 'tcp:localhost:10002'
}

@test "SRS: fallback to the domain of DMS_FQDN is handled correctly" {
  _run_in_container grep "SRS_DOMAIN=example.test" /etc/default/postsrsd
  assert_success
}

#
# system
#

# Configs such as `master.cf` and Fail2Ban jails refer to ports by the names from `/etc/services`,
# which can change with a new release of the base image (`submissions` is a recent addition).
@test "system: service names used in configs are known in /etc/services" {
  local SERVICE
  for SERVICE in smtp:25 submission:587 submissions:465 imap:143 imaps:993 pop3:110 pop3s:995 sieve:4190; do
    _run_in_container getent services "${SERVICE%:*}/tcp"
    assert_success
    assert_output --regexp " ${SERVICE#*:}/tcp"
  done
}

@test "system: freshclam cron is disabled" {
  _run_in_container_bash "grep '/usr/bin/freshclam' -r /etc/cron.d"
  assert_failure
}

@test "amavis: virusmail wiper cron exists" {
  _run_in_container_bash "crontab -l | grep '/usr/local/bin/virus-wiper'"
  assert_success
}

@test "amavis: DMS_VIRUSMAILS_DELETE_DELAY override works as expected" {
  # shellcheck disable=SC2016
  run docker run --rm -e DMS_VIRUSMAILS_DELETE_DELAY=2 "${IMAGE_NAME:?}" /bin/bash -c 'echo "${DMS_VIRUSMAILS_DELETE_DELAY}"'
  assert_output 2
}

@test "amavis: old virusmail is wipped by cron" {
  # shellcheck disable=SC2016
  _exec_in_container_bash 'touch -d "`date --date=2000-01-01`" /var/lib/amavis/virusmails/should-be-deleted'
  _run_in_container_bash '/usr/local/bin/virus-wiper'
  assert_success
  _run_in_container_bash 'ls -la /var/lib/amavis/virusmails/ | grep should-be-deleted'
  assert_failure
}

@test "amavis: recent virusmail is not wipped by cron" {
  # shellcheck disable=SC2016
  _exec_in_container_bash 'touch -d "`date`"  /var/lib/amavis/virusmails/should-not-be-deleted'
  _run_in_container_bash '/usr/local/bin/virus-wiper'
  assert_success
  _run_in_container_bash 'ls -la /var/lib/amavis/virusmails/ | grep should-not-be-deleted'
  assert_success
}

@test "system: Mail log is error free" {
  _should_have_error_free_mail_log
}

@test "system: /var/log/auth.log is error free" {
  # The error is only logged when a cron job runs, so also check its cause:
  _run_in_container test -f /etc/default/locale
  assert_success

  _run_in_container grep 'Unable to open env file: /etc/default/locale' /var/log/auth.log
  assert_failure
}

@test "system: postfix should not log to syslog" {
  _run_in_container grep 'postfix' /var/log/syslog
  assert_failure
}

@test "system: amavis decoders installed and available" {
  _service_log_should_contain_string_regexp 'mail' '.*(Internal decoder|Found decoder) for\s+\..*'
  run bash -c "grep -Eo '(mail|Z|gz|bz2|xz|lzma|lrz|lzo|lz4|rpm|cpio|tar|deb|rar|arj|arc|zoo|doc|cab|tnef|zip|kmz|7z|jar|swf|lha|iso|exe)' <<< '${output}' | sort | uniq"
  assert_success
  # Support for doc and zoo removed in buster
  cat <<'EOF' | assert_output
7z
Z
arc
arj
bz2
cab
cpio
deb
exe
gz
iso
jar
kmz
lha
lrz
lz4
lzma
lzo
mail
rar
rpm
swf
tar
tnef
xz
zip
EOF
}

#
# DMS_TRUSTED_NETWORKS mynetworks
#

@test "DMS_TRUSTED_NETWORKS: 'subnet' trusts the network the container is connected to" {
  local SUBNET
  SUBNET=$(docker network inspect bridge --format '{{(index .IPAM.Config 0).Subnet}}')

  _run_in_container postconf -h mynetworks
  assert_success
  assert_output --partial "${SUBNET}"
}

#
# amavis
#

@test "amavis: config overrides" {
  _run_in_container_bash "grep -c 'Test Verification' /etc/amavis/conf.d/50-user"
  assert_success
  assert_output 1
}

#
# LDAP
#

# postfix

@test "dovecot: postmaster address" {
  _run_in_container_bash "grep 'postmaster_address = postmaster@example.test' /etc/dovecot/dovecot.conf"
  assert_success
}

@test "spoofing: rejects sender forging" {
  # rejection of spoofed sender
  _wait_for_smtp_port_in_container_to_respond

  # An authenticated user cannot use an envelope sender (MAIL FROM)
  # address they do not own according to `main.cf:smtpd_sender_login_maps` lookup
  _send_email --expect-rejection \
    --port 465 -tlsc --auth PLAIN \
    --auth-user added@localhost.localdomain \
    --auth-password mypassword \
    --ehlo mail \
    --from user2@localhost.localdomain \
    --data 'auth/added-smtp-auth-spoofed.txt'
  assert_output --partial 'Sender address rejected: not owned by user'
}

@test "spoofing: accepts sending as alias" {
  # An authenticated account should be able to send mail from an alias,
  # Verifies `main.cf:smtpd_sender_login_maps` includes /etc/postfix/virtual
  # The envelope sender address (MAIL FROM) is the lookup key
  # to each table. Address is authorized when a result that maps to
  # the DMS account is returned.
  _send_email \
    --port 465 -tlsc --auth PLAIN \
    --auth-user user1@localhost.localdomain \
    --auth-password mypassword \
    --ehlo mail \
    --from alias1@localhost.localdomain \
    --data 'auth/added-smtp-auth-spoofed-alias.txt'
  assert_success
  assert_output --partial 'End data with'
}

#
# Pflogsumm delivery check
#

@test "pflogsum delivery" {
  # logrotation working and report being sent
  _exec_in_container logrotate --force /etc/logrotate.d/maillog
  _repeat_in_container_until_success_or_timeout 30 "${CONTAINER_NAME}" \
    grep -R 'Subject: Postfix Summary for ' /var/mail/localhost.localdomain/user1/new/
  # check sender is the one specified in DMS_REPORT_SENDER
  _run_in_container grep "From: report1@mail.example.test" /var/mail/localhost.localdomain/user1/new/ -R
  assert_success
  # check sender is not the default one.
  _run_in_container grep "From: mailserver-report@mail.example.test" /var/mail/localhost.localdomain/user1/new/ -R
  assert_failure
}

#
# Logwatch and Pflogsumm
#

@test "logwatch uses DMS_REPORT_RECIPIENT and DMS_REPORT_SENDER" {
  _run_in_container grep -F 'MailFrom = report1@mail.example.test' /etc/logwatch/conf/logwatch.conf
  assert_success
  _run_in_container grep -F -- '--mailto user1@localhost.localdomain' /etc/cron.daily/logwatch
  assert_success
}

@test "logwatch and pflogsumm count each mail once" {
  # One mail submitted on port 465, scanned by Amavis and sent to another server.
  # Another mail is rejected on port 465, and a third one can not be passed to Amavis.
  # The log of this container has no other lines from yesterday.
  _run_in_container_bash "sed \"s|^|\$(date --date=yesterday +%FT%T.%6N%:z) mail |\" >>/var/log/mail/mail.log << 'EOF'
postfix/submissions/smtpd[1]: connect from client.example.net[192.0.2.1]
postfix/submissions/smtpd[1]: 4ABCDEF123: client=client.example.net[192.0.2.1], sasl_method=PLAIN, sasl_username=user@example.test
postfix/sender-cleanup/cleanup[2]: 4ABCDEF123: message-id=<1@example.test>
postfix/qmgr[3]: 4ABCDEF123: from=<user@example.test>, size=400, nrcpt=1 (queue active)
postfix/submissions/smtpd[1]: disconnect from client.example.net[192.0.2.1] ehlo=1 auth=1 mail=1 rcpt=1 data=1 quit=1 commands=6
postfix/smtpd-amavis/smtpd[4]: connect from localhost[127.0.0.1]
postfix/smtpd-amavis/smtpd[4]: 4ABCDEF456: client=localhost[127.0.0.1]
postfix/cleanup[5]: 4ABCDEF456: message-id=<1@example.test>
postfix/smtpd-amavis/smtpd[4]: disconnect from localhost[127.0.0.1] ehlo=1 mail=1 rcpt=1 data=1 quit=1 commands=5
postfix/qmgr[3]: 4ABCDEF456: from=<user@example.test>, size=1200, nrcpt=1 (queue active)
postfix/smtp-amavis/smtp[6]: 4ABCDEF123: to=<user@example.org>, relay=127.0.0.1[127.0.0.1]:10024, delay=0.2, delays=0.1/0/0/0.1, dsn=2.0.0, status=sent (250 2.0.0 from MTA(smtp:[127.0.0.1]:10025): 250 2.0.0 Ok: queued as 4ABCDEF456)
postfix/qmgr[3]: 4ABCDEF123: removed
postfix/smtp[7]: 4ABCDEF456: to=<user@example.org>, relay=mail.example.org[192.0.2.2]:25, delay=0.3, delays=0.1/0/0.1/0.1, dsn=2.0.0, status=sent (250 2.0.0 Ok)
postfix/qmgr[3]: 4ABCDEF456: removed
postfix/submissions/smtpd[1]: NOQUEUE: reject: RCPT from client.example.net[192.0.2.1]: 554 5.7.1 <user@example.org>: Relay access denied; from=<user@example.test> to=<user@example.org> proto=ESMTP helo=<client.example.net>
postfix/smtp-amavis/smtp[6]: 4ABCDEF789: to=<user@example.org>, relay=none, delay=0.2, delays=0.1/0/0.1/0, dsn=4.4.1, status=deferred (connect to 127.0.0.1[127.0.0.1]:10024: Connection refused)
EOF"
  assert_success

  _run_in_container logwatch --range Yesterday --service postfix --output stdout
  assert_success
  assert_line --regexp '^ +1 +Accepted '
  assert_line --regexp '^ +1 +Connections +1 *$'
  assert_line --regexp '^ +1 +Removed from queue +1 *$'
  assert_line --regexp '^ +1 +Sent via SMTP +1 *$'
  assert_line --regexp '^ +1 +Rejected '
  assert_line --regexp '^ +1 +Deferred '
  refute_output --partial 'Unmatched Entries'

  # The report is printed instead of sent
  _run_in_container_bash 'function sendmail() { cat; }; export -f sendmail; report-pflogsumm-yesterday mail.example.test to@example.test from@example.test'
  assert_success
  assert_line --regexp '^ +1 +received$'
  assert_line --regexp '^ +1 +delivered$'
  assert_line --regexp '^ +1 +deferred '
  assert_line --regexp '^ +1 +rejected '
}
