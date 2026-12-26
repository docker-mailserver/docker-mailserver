load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[Relay Host] '
CONTAINER_NAME='dms-test_relay'

function setup_file() {
  _init_with_defaults

  mv "${TEST_TMP_CONFIG}/relay-hosts/"* "${TEST_TMP_CONFIG}/"
  # The last line lacks a newline, the default mappings are appended after it:
  printf '%s' '@no-newline.tld [other.relay.com]:587' >>"${TEST_TMP_CONFIG}/postfix-relaymap.cf"

  # Two MTAs that receive directly delivered mail, only one supports TLS (own hostnames avoid Postfix's loop detection):
  cat >"${TEST_TMP_CONFIG}/user-patches.sh" <<'USER_PATCHES'
#!/bin/bash
for MTA in '127.0.0.2 plaintext-mta.test none' '127.0.0.3 tls-mta.test may'; do
  read -r IP NAME LEVEL <<<"${MTA}"
  SERVICE="${IP}:12525/inet"
  postconf -M "${SERVICE}=${IP}:12525 inet n - n - - smtpd"
  postconf -P \
    "${SERVICE}/myhostname=${NAME}" \
    "${SERVICE}/smtpd_tls_security_level=${LEVEL}" \
    "${SERVICE}/smtpd_recipient_restrictions=permit_mynetworks,reject" \
    "${SERVICE}/smtpd_milters=" \
    "${SERVICE}/content_filter=discard:"
done
postconf -P \
  'smtp-direct/unix/smtp_tcp_port=12525' \
  'smtp-direct/unix/smtp_dns_support_level=disabled' \
  'smtp-direct/unix/smtp_host_lookup=native'
USER_PATCHES

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_RELAY_HOST=default.relay.com
    --env DMS_RELAY_PORT=2525
    --env DMS_RELAY_USER=smtp_user
    --env DMS_RELAY_PASSWORD=smtp_password
    --env DMS_TRUSTED_NETWORKS=subnet
    --add-host plaintext-mta.test:127.0.0.2
    --add-host tls-mta.test:127.0.0.3
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
}

function teardown_file() { _default_teardown ; }

@test 'default mapping is added from ENV variables' {
  _run_in_container grep 'domainone.tld' /etc/postfix/relayhost_map
  assert_success
  assert_output --regexp '^@domainone.tld[[:space:]]+\[default.relay.com\]:2525$'
}

@test 'default mapping is added from ENV variables for virtual user entry' {
  _run_in_container grep 'domain1.tld' /etc/postfix/relayhost_map
  assert_success
  assert_output --regexp '^@domain1.tld[[:space:]]+\[default.relay.com\]:2525$'
}

# Before any change is detected, as DMS adds the missing newline to the file once the map was created:
@test 'custom mapping is added from file (without a final newline)' {
  _run_in_container grep 'no-newline.tld' /etc/postfix/relayhost_map
  assert_success
  assert_output '@no-newline.tld [other.relay.com]:587'
}

@test 'default mapping is added from ENV variables for new user entry' {
  _run_in_container grep 'domainzero.tld' /etc/postfix/relayhost_map
  assert_failure

  _add_mail_account_then_wait_until_ready 'user0@domainzero.tld' 'password123'
  _run_until_success_or_timeout 20 _exec_in_container grep 'domainzero.tld' /etc/postfix/relayhost_map
  assert_success
  assert_output --regexp '^@domainzero.tld[[:space:]]+\[default.relay.com\]:2525$'
}

@test 'default mapping is added from ENV variables for new virtual user (alias) entry' {
  _run_in_container grep 'domain2.tld' /etc/postfix/relayhost_map
  assert_failure

  run ./setup.sh -c "${CONTAINER_NAME}" alias add 'user2@domain2.tld' 'user2@domaintwo.tld'
  assert_success
  _run_until_success_or_timeout 10 _exec_in_container grep 'domain2.tld' /etc/postfix/relayhost_map
  assert_success
  assert_output --regexp '^@domain2.tld[[:space:]]+\[default.relay.com\]:2525$'
}

@test 'custom mapping is added from file' {
  _run_in_container grep 'domaintwo.tld' /etc/postfix/relayhost_map
  assert_success
  assert_output --regexp '^@domaintwo.tld[[:space:]]+\[other.relay.com\]:587$'
}

@test 'ignored domain is not added' {
  _run_in_container grep domainthree.tld /etc/postfix/relayhost_map
  assert_failure
}

@test 'only the ignored domain uses the transport for direct delivery' {
  _run_in_container postmap -q '@domainthree.tld' texthash:/etc/postfix/sender_transport_map
  assert_success
  assert_output 'smtp-direct:'

  local SENDER
  for SENDER in '@domainone.tld' '@domaintwo.tld'; do
    _run_in_container postmap -q "${SENDER}" texthash:/etc/postfix/sender_transport_map
    assert_success
    assert_output 'DUNNO'
  done
}

@test 'mail from the ignored domain is delivered with optional TLS, TLS remains mandatory for relay hosts' {
  _run_in_container postconf -hx smtp_tls_security_level
  assert_success
  assert_output 'encrypt'

  _run_in_container_bash 'printf "Subject: Direct\n\nTest mail.\n" | sendmail -f user3@domainthree.tld user@plaintext-mta.test user@tls-mta.test'
  assert_success

  local MTA
  for MTA in 'plaintext-mta.test[127.0.0.2]' 'tls-mta.test[127.0.0.3]'; do
    run _repeat_in_container_until_success_or_timeout 20 "${CONTAINER_NAME}" \
      grep "postfix/smtp-direct/smtp\[.*to=<user@${MTA%[*}>.*status=" /var/log/mail/mail.log
    assert_success
    assert_output --partial "relay=${MTA}:12525"
    assert_output --partial 'status=sent'
  done

  _run_in_container grep 'postfix/smtp-direct/smtp\[.*TLS connection established' /var/log/mail/mail.log
  assert_success
  assert_output --partial 'to tls-mta.test[127.0.0.3]:12525'
}

@test 'credentials are not used for direct delivery' {
  _run_in_container postconf -P smtp-direct/unix/smtp_sasl_auth_enable
  assert_success
  # shellcheck disable=SC2016 # Expanded by Postfix
  assert_output 'smtp-direct/unix/smtp_sasl_auth_enable = ${relayhost?yes}${relayhost:no}'

  _run_in_container postconf -h relayhost
  assert_success
  assert_output ''
}

@test '/etc/postfix/sasl_passwd exists' {
  _run_in_container_bash '[[ -f /etc/postfix/sasl_passwd ]]'
  assert_success
}

@test 'auth entry is added' {
  _run_in_container grep '^@domaintwo.tld\s\+smtp_user_2:smtp_password_2' /etc/postfix/sasl_passwd
  assert_success
  _should_output_number_of_lines 1
}

@test 'default auth entry is added' {
  _run_in_container grep '^\[default.relay.com\]:2525\s\+smtp_user:smtp_password' /etc/postfix/sasl_passwd
  assert_success
  _should_output_number_of_lines 1
}

@test 'credentials from file take precedence over ENV for the same relay host' {
  _run_in_container_bash "echo '[default.relay.com]:2525 file_user:file_password' >>/tmp/docker-mailserver/postfix-sasl-password.cf"
  _run_until_success_or_timeout 20 _exec_in_container grep 'file_user' /etc/postfix/sasl_passwd
  assert_success

  _run_in_container postmap -q '[default.relay.com]:2525' texthash:/etc/postfix/sasl_passwd
  assert_success
  assert_output 'file_user:file_password'

  # The ignored ENV credentials are reported, without logging any password:
  _run_in_container cat /var/log/supervisor/changedetector.log
  assert_success
  assert_output --partial "Ignoring 'DMS_RELAY_USER' and 'DMS_RELAY_PASSWORD'"
  refute_output --partial 'smtp_password'
  refute_output --partial 'file_password'
}

@test 'change detection keeps the TLS level from postfix-main.cf' {
  _run_in_container_bash "echo 'smtp_tls_security_level = verify' >>/tmp/docker-mailserver/postfix-main.cf"
  assert_success
  _run_in_container_bash "echo '# trigger change detection' >>/tmp/docker-mailserver/postfix-sasl-password.cf"
  assert_success

  _run_until_success_or_timeout 20 _exec_in_container grep '^smtp_tls_security_level = verify$' /etc/postfix/main.cf
  assert_success
}
