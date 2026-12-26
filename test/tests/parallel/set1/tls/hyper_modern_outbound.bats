load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[Security] (TLS) (hyper-modern outbound) '
CONTAINER_NAME='dms-test_tls-hyper-modern-outbound'

function setup_file() {
  _init_with_defaults
  cat >"${TEST_TMP_CONFIG}/user-patches.sh" <<'USER_PATCHES'
#!/bin/bash
set -e

# Give each loopback peer its own greeting hostname to avoid Postfix's loop detection.
for PORT in 12525 12526 12527; do
  SERVICE="127.0.0.1:${PORT}/inet"
  postconf -M "${SERVICE}=127.0.0.1:${PORT} inet n - n - - smtpd"
  postconf -P \
    "${SERVICE}/myhostname=tls-peer-${PORT}.test" \
    "${SERVICE}/syslog_name=postfix/tls-peer-${PORT}" \
    "${SERVICE}/mynetworks=127.0.0.1/32" \
    "${SERVICE}/smtpd_tls_security_level=may" \
    "${SERVICE}/smtpd_relay_restrictions=permit_mynetworks,reject" \
    "${SERVICE}/smtpd_recipient_restrictions=permit" \
    "${SERVICE}/smtpd_milters=" \
    "${SERVICE}/content_filter=discard:"
done

postconf -P '127.0.0.1:12525/inet/smtpd_tls_protocols=>=TLSv1.2,<=TLSv1.2'
postconf -P \
  '127.0.0.1:12526/inet/smtpd_tls_protocols=>=TLSv1.3' \
  '127.0.0.1:12526/inet/tls_config_file=/etc/postfix/peer-aes128.cf' \
  '127.0.0.1:12526/inet/tls_config_name=peer'
cat >/etc/postfix/peer-aes128.cf <<'OPENSSL'
peer = peer_settings
[peer_settings]
ssl_conf = peer_ssl
[peer_ssl]
system_default = peer_ciphers
[peer_ciphers]
Ciphersuites = TLS_AES_128_GCM_SHA256
OPENSSL

TRANSPORT_MAP='/etc/postfix/transport_test'
: >"${TRANSPORT_MAP}"
for LEVEL in may encrypt; do
  postconf -M "smtp-${LEVEL}/unix=smtp-${LEVEL} unix - - n - - smtp"
  postconf -P "smtp-${LEVEL}/unix/smtp_tls_security_level=${LEVEL}" \
    "smtp-${LEVEL}/unix/syslog_name=postfix/smtp-${LEVEL}"
  printf '%s\n' \
    "tls12-${LEVEL}.test smtp-${LEVEL}:[127.0.0.1]:12525" \
    "aes128-${LEVEL}.test smtp-${LEVEL}:[127.0.0.1]:12526" \
    "allowed-${LEVEL}.test smtp-${LEVEL}:[127.0.0.1]:12527" >>"${TRANSPORT_MAP}"
done
postconf "transport_maps = texthash:${TRANSPORT_MAP}"

# Exercise fallback on a retry without the default five-minute queue delay.
postconf 'minimal_backoff_time = 1s' 'queue_run_delay = 1s'
USER_PATCHES

  local CUSTOM_SETUP_ARGUMENTS=(--env DMS_TLS_LEVEL=hyper-modern --env DMS_SSL_TYPE=snakeoil)
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
}

function teardown_file() { _default_teardown ; }

@test 'opportunistic TLS retries incompatible peers in plaintext and encrypts permitted connections' {
  _check_outbound_delivery 'may' 'tls12' 12525 'status=sent'
  _check_outbound_delivery 'may' 'aes128' 12526 'status=sent'
  _check_outbound_delivery 'may' 'allowed' 12527 'status=sent'
}

@test 'mandatory TLS defers incompatible peers and encrypts permitted connections' {
  _check_outbound_delivery 'encrypt' 'tls12' 12525 'status=deferred (Cannot start TLS: handshake failure)'
  _check_outbound_delivery 'encrypt' 'aes128' 12526 'status=deferred (Cannot start TLS: handshake failure)'
  _check_outbound_delivery 'encrypt' 'allowed' 12527 'status=sent'
}

function _check_outbound_delivery() {
  local LEVEL=$1 PEER=$2 PORT=$3 EXPECTED_STATUS=$4
  local RECIPIENT="outbound@${PEER}-${LEVEL}.test"
  local CONNECTION="127.0.0.1[127.0.0.1]:${PORT}"
  local SMTP_LOG_TAG="postfix/smtp-${LEVEL}/smtp["
  local MAIL_LOG='/var/log/mail/mail.log'
  local ATTEMPTS=1

  # A first deferral alone cannot distinguish the two policies.
  if [[ ${PEER} != 'allowed' ]]; then
    ATTEMPTS=2
  fi

  # shellcheck disable=SC2016 # The positional parameter is expanded inside the container.
  _run_in_container_bash 'printf "Subject: Outbound TLS\n\nTest mail.\n" | sendmail -f "<>" "${1}"' _ "${RECIPIENT}"
  assert_success

  # shellcheck disable=SC2016 # $0 is the awk input record.
  run _repeat_in_container_until_success_or_timeout "${TEST_TIMEOUT_IN_SECONDS}" "${CONTAINER_NAME}" \
    awk -v "transport=${SMTP_LOG_TAG}" -v "recipient=to=<${RECIPIENT}>," -v "attempts=${ATTEMPTS}" '
      index($0, transport) && index($0, recipient) && / status=/ && (++seen == attempts || !/ status=deferred /) {
        found = 1
        print
        exit
      }
      END { exit !found }
    ' "${MAIL_LOG}"
  assert_success
  assert_output --partial "relay=${CONNECTION},"
  assert_output --partial "${EXPECTED_STATUS}"

  _run_in_container grep -F "${SMTP_LOG_TAG}" "${MAIL_LOG}"
  assert_success
  if [[ ${PEER} == 'allowed' ]]; then
    assert_output --partial "TLS connection established to ${CONNECTION}: TLSv1.3 with cipher TLS_AES_256_GCM_SHA384"
  else
    assert_output --partial "SSL_connect error to ${CONNECTION}:"
    refute_output --partial "TLS connection established to ${CONNECTION}:"
  fi
}
