load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[Privacy] '
CONTAINER_NAME='dms-test_privacy'

function setup_file() {
  _init_with_defaults

  # Delivers mail for `forwarded.test` to a local SMTP server that writes it to `/tmp/smtp-sink.txt`:
  echo 'transport_maps = inline:{forwarded.test=smtp:[127.0.0.1]:2525}' >"${TEST_TMP_CONFIG}/postfix-main.cf"

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_MANAGESIEVE=1
    # `user1` submits mail with the default sender of `_send_email` (`user@external.tld`):
    --env DMS_SPOOF_PROTECTION=0
    --env DMS_TRUSTED_NETWORKS=subnet
    --env DMS_SSL_TYPE='snakeoil'
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  # Port 10024 (Amavis)
  _wait_for_tcp_port_in_container 10024
  _wait_for_smtp_port_in_container

  _exec_in_container_bash 'setsid smtp-sink -u postfix -D /tmp/smtp-sink.txt 127.0.0.1:2525 10 &>/dev/null &'
  _wait_for_tcp_port_in_container 2525
}

function teardown_file() { _default_teardown ; }

# this test covers https://github.com/docker-mailserver/docker-mailserver/issues/681
@test "(Postfix) remove privacy details of the sender" {
  _send_email \
    --port 587 -tls --auth PLAIN \
    --auth-user user1@localhost.localdomain \
    --auth-password mypassword \
    --data 'privacy.txt'

  _should_have_delivered_mail_to 'user1@localhost.localdomain'
  _count_files_in_directory_in_container '/var/mail/localhost.localdomain/user1/new/' '1'

  _run_in_container_bash 'grep -rE "^User-Agent:" /var/mail/localhost.localdomain/user1/new'
  _should_output_number_of_lines 0
  _run_in_container_bash 'grep -r "ESMTPSA" /var/mail/localhost.localdomain/user1/new'
  _should_output_number_of_lines 0
}

# Headers inside MIME parts can be covered by a signature (PGP/MIME protected headers),
# so only the top-level headers of the message may be filtered.
# This test covers https://github.com/docker-mailserver/docker-mailserver/issues/4830
@test "(Postfix) does not modify headers inside MIME parts" {
  _send_email \
    --port 587 -tls --auth PLAIN \
    --auth-user user1@localhost.localdomain \
    --auth-password mypassword \
    --to user2@otherdomain.tld \
    --data 'privacy-protected-headers.txt'

  _should_have_delivered_mail_to 'user2@otherdomain.tld'
  _count_files_in_directory_in_container '/var/mail/otherdomain.tld/user2/new/' '1'

  # Top-level headers are filtered:
  _run_in_container_bash 'grep -rhE "^(User-Agent|X-Mailer): Outer" /var/mail/otherdomain.tld/user2/new'
  _should_output_number_of_lines 0

  # Headers inside the signed MIME part are untouched, `MIME-Version` still has its comment:
  _run_in_container_bash 'grep -rhE "^(User-Agent|X-Mailer): Inner|^MIME-Version: 1.0 \(inner\)" /var/mail/otherdomain.tld/user2/new'
  _should_output_number_of_lines 3

  # Only the top-level `Message-ID` triggers the header to be prepended (regardless of the casing):
  _run_in_container_bash 'grep -rhE "^X-MS-Reactions: disallow" /var/mail/otherdomain.tld/user2/new'
  _should_output_number_of_lines 1
}

# Headers of mail from other servers can be covered by the DKIM signature of the sender.
# These tests cover https://github.com/docker-mailserver/docker-mailserver/issues/4607
@test "(Postfix) does not modify headers of received mail" {
  _send_email --to user3@localhost.localdomain --data 'privacy-protected-headers.txt'

  _should_have_delivered_mail_to 'user3@localhost.localdomain'
  _count_files_in_directory_in_container '/var/mail/localhost.localdomain/user3/new/' '1'

  _run_in_container_bash 'grep -rhE "^(User-Agent|X-Mailer): Outer" /var/mail/localhost.localdomain/user3/new'
  _should_output_number_of_lines 2
  _run_in_container_bash 'grep -rhE "^X-MS-Reactions:" /var/mail/localhost.localdomain/user3/new'
  _should_output_number_of_lines 0
}

@test "(Postfix) does not modify headers of forwarded mail" {
  _run_in_container setup alias add forward@localhost.localdomain user@forwarded.test
  assert_success
  _repeat_until_success_or_timeout 30 _exec_in_container postmap -q forward@localhost.localdomain texthash:/etc/postfix/virtual

  _send_email --to forward@localhost.localdomain --data 'privacy-protected-headers.txt'
  _wait_for_empty_mail_queue_in_container

  _run_in_container grep -E '^(User-Agent|X-Mailer): Outer' /tmp/smtp-sink.txt
  _should_output_number_of_lines 2
  _run_in_container grep -E '^X-MS-Reactions:|amavisd-new|\(localhost \[127\.0\.0\.1\]\)' /tmp/smtp-sink.txt
  _should_output_number_of_lines 0
}

@test "(Postfix) removes privacy details from submitted mail to other servers" {
  # `smtp-sink` appends to its dump file, created by the previous test:
  _exec_in_container truncate --no-create --size 0 /tmp/smtp-sink.txt

  _send_email \
    --port 587 -tls --auth PLAIN \
    --auth-user user1@localhost.localdomain \
    --auth-password mypassword \
    --to user@forwarded.test \
    --data 'privacy-protected-headers.txt'
  _wait_for_empty_mail_queue_in_container

  _run_in_container grep -E '^(User-Agent|X-Mailer): Inner' /tmp/smtp-sink.txt
  _should_output_number_of_lines 2
  _run_in_container grep -E '^(User-Agent|X-Mailer): Outer|amavisd-new|\(localhost \[127\.0\.0\.1\]\)' /tmp/smtp-sink.txt
  _should_output_number_of_lines 0
}
