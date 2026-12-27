load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/change-detection"

BATS_TEST_NAME_PREFIX='[Relay Host] '
CONTAINER1_NAME='dms-test_relay-default'
CONTAINER2_NAME='dms-test_relay-no-default'

function setup_file() {
  export CONTAINER_NAME

  # The default relay host is an MTA in the same container:
  CONTAINER_NAME=${CONTAINER1_NAME}
  __setup_container \
    --env DMS_DEFAULT_RELAY_HOST='[tls-mta.test]:12525' \
    --env DMS_RELAY_USER=smtp_user \
    --env DMS_RELAY_PASSWORD__FILE=/tmp/docker-mailserver/relay-password.txt

  # Only has the relay hosts and credentials from the config files:
  CONTAINER_NAME=${CONTAINER2_NAME}
  __setup_container
}

function setup() { CONTAINER_NAME=${CONTAINER1_NAME} ; }

function teardown_file() { docker rm -f "${CONTAINER1_NAME}" "${CONTAINER2_NAME}" ; }

function __setup_container() {
  _init_with_defaults

  mv "${TEST_TMP_CONFIG}/relay-hosts/"* "${TEST_TMP_CONFIG}/"
  echo '@own-relay.test [tls-mta.test]:12525' >>"${TEST_TMP_CONFIG}/postfix-relaymap.cf"

  echo 'smtp_password' >"${TEST_TMP_CONFIG}/relay-password.txt"

  # Two MTAs that receive outbound mail, only one supports TLS (own hostnames avoid Postfix's loop detection):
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
postconf 'smtp_dns_support_level = disabled' 'smtp_host_lookup = native'
postconf -P 'smtp-direct/unix/smtp_tcp_port=12525'
USER_PATCHES

  local CUSTOM_SETUP_ARGUMENTS=(
    "${@}"
    --env DMS_TRUSTED_NETWORKS=subnet
    --add-host plaintext-mta.test:127.0.0.2
    --add-host tls-mta.test:127.0.0.3
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
}

# Sends a mail to `user@<RECIPIENT DOMAIN>`, and asserts that Postfix delivered it with the given service to the given MTA
function __assert_delivery() {
  local SENDER=${1}
  local RECIPIENT_DOMAIN=${2}
  local SERVICE=${3}
  local MTA=${4}
  # A unique recipient for each mail identifies it in the log:
  local RECIPIENT="${BATS_TEST_NUMBER}-${SENDER%@*}@${RECIPIENT_DOMAIN}"

  _run_in_container_bash "printf 'Subject: Test\n\nTest mail.\n' | sendmail -f '${SENDER}' '${RECIPIENT}'"
  assert_success

  run _repeat_in_container_until_success_or_timeout 20 "${CONTAINER_NAME}" \
    grep "to=<${RECIPIENT}>.*relay=.*status=" /var/log/mail/mail.log
  assert_success
  assert_output --partial " postfix/${SERVICE}["
  assert_output --partial "relay=${MTA}:12525"
  assert_output --partial 'status=sent'
}

@test 'mail is sent through the default relay host, whatever the sender' {
  __assert_delivery 'user1@domainone.tld' 'plaintext-mta.test' 'smtp' 'tls-mta.test[127.0.0.3]'
  __assert_delivery 'external@unmanaged.test' 'plaintext-mta.test' 'smtp' 'tls-mta.test[127.0.0.3]'
  __assert_delivery '' 'plaintext-mta.test' 'smtp' 'tls-mta.test[127.0.0.3]'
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
  _run_in_container cat /etc/postfix/sender_transport_map
  assert_success
  assert_output - <<'EOF'
@domaintwo.tld smtp:
@own-relay.test smtp:
@domainthree.tld smtp-direct:
EOF
}

@test 'mail from the ignored domain is delivered with optional TLS, TLS remains mandatory for relay hosts' {
  _run_in_container postconf -hx smtp_tls_security_level
  assert_success
  assert_output 'encrypt'

  __assert_delivery 'user3@domainthree.tld' 'plaintext-mta.test' 'smtp-direct/smtp' 'plaintext-mta.test[127.0.0.2]'
  __assert_delivery 'user3@domainthree.tld' 'tls-mta.test' 'smtp-direct/smtp' 'tls-mta.test[127.0.0.3]'

  _run_in_container grep 'postfix/smtp-direct/smtp\[.*TLS connection established' /var/log/mail/mail.log
  assert_success
  assert_output --partial 'to tls-mta.test[127.0.0.3]:12525'
}

@test 'without a default relay host, other mail is delivered directly with optional TLS' {
  CONTAINER_NAME=${CONTAINER2_NAME}

  _run_in_container postconf -hx smtp_tls_security_level
  assert_success
  assert_output 'encrypt'

  __assert_delivery 'user1@domainone.tld' 'plaintext-mta.test' 'smtp-direct/smtp' 'plaintext-mta.test[127.0.0.2]'
  __assert_delivery '' 'plaintext-mta.test' 'smtp-direct/smtp' 'plaintext-mta.test[127.0.0.2]'
}

@test 'without a default relay host, mail is sent through the relay host of the sender domain' {
  CONTAINER_NAME=${CONTAINER2_NAME}

  __assert_delivery 'user@own-relay.test' 'plaintext-mta.test' 'smtp' 'tls-mta.test[127.0.0.3]'
}

@test 'change detection keeps the default transport from postfix-main.cf' {
  CONTAINER_NAME=${CONTAINER2_NAME}

  _run_in_container postconf 'default_transport = smtp:[custom.relay.com]'
  assert_success
  _run_in_container_bash "echo '@domainfour.tld' >>/tmp/docker-mailserver/postfix-relaymap.cf"
  assert_success
  _run_until_success_or_timeout 20 _exec_in_container grep '^@domainfour.tld smtp-direct:$' /etc/postfix/sender_transport_map
  assert_success

  # The change was processed completely once Postfix is reloaded:
  _run_until_success_or_timeout 20 _exec_in_container grep 'Completed handling of detected change' /var/log/supervisor/changedetector.log
  assert_success
  _run_in_container postconf -h default_transport
  assert_success
  assert_output 'smtp:[custom.relay.com]'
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
  _run_in_container grep '^\[tls-mta.test\]:12525\s\+smtp_user:smtp_password' /etc/postfix/sasl_passwd
  assert_success
  _should_output_number_of_lines 1
}

@test 'change detection keeps the default auth entry' {
  _run_in_container setup relay add-auth domainfive.tld smtp_user_5 smtp_password_5
  assert_success
  _wait_until_change_detection_event_completes

  _run_in_container cat /etc/postfix/sasl_passwd
  assert_success
  assert_line '@domainfive.tld smtp_user_5:smtp_password_5'
  assert_line --regexp '^\[tls-mta.test\]:12525\s+smtp_user:smtp_password$'
}

@test 'the password of the default relay host is not logged with the other settings' {
  run docker logs "${CONTAINER_NAME}"
  assert_success
  assert_line --partial "DMS_RELAY_USER='smtp_user'"
  assert_line --partial "DMS_RELAY_PASSWORD='<hidden>'"
  assert_line --partial "DMS_SRS_SECRET=''"
  refute_output --partial 'smtp_password'
}

@test 'credentials from file take precedence over ENV for the same relay host' {
  _run_in_container_bash "echo '[tls-mta.test]:12525 file_user:file_password' >>/tmp/docker-mailserver/postfix-sasl-password.cf"
  _run_until_success_or_timeout 20 _exec_in_container grep 'file_user' /etc/postfix/sasl_passwd
  assert_success

  _run_in_container postmap -q '[tls-mta.test]:12525' texthash:/etc/postfix/sasl_passwd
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
