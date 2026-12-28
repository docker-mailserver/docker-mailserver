load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[Security] (TLS) (DMS_SSL_TYPE=manual) '
CONTAINER_NAME='dms-test_tls-manual'

function setup_file() {
  # Internal copies made by `rootfs/usr/local/lib/dms/helpers/ssl.sh`:
  export PRIMARY_KEY='/etc/dms/tls/key'
  export PRIMARY_CERT='/etc/dms/tls/cert'
  export FALLBACK_KEY='/etc/dms/tls/fallback_key'
  export FALLBACK_CERT='/etc/dms/tls/fallback_cert'

  # Volume mounted certs (`*` is a common name for the directory of a wildcard cert, and has a meaning in a regex):
  export DMS_SSL_KEY_PATH='/config/*.example.test/key.ecdsa.pem'
  export DMS_SSL_CERT_PATH='/config/*.example.test/cert.ecdsa.pem'
  export DMS_SSL_ALT_KEY_PATH='/config/ssl/key.rsa.pem'
  export DMS_SSL_ALT_CERT_PATH='/config/ssl/cert.rsa.pem'

  export TEST_DOMAIN='example.test'

  local CUSTOM_SETUP_ARGUMENTS=(
    --volume "${PWD}/test/fixtures/tls/${TEST_DOMAIN}/with_ca/ecdsa/:/config/ssl/:ro"
    --volume "${PWD}/test/fixtures/tls/${TEST_DOMAIN}/with_ca/ecdsa/:/config/*.example.test/:ro"
    --env DMS_LOG_LEVEL='trace'
    --env DMS_SSL_TYPE='manual'
    --env DMS_TLS_LEVEL='modern'
    --env DMS_SSL_KEY_PATH="${DMS_SSL_KEY_PATH}"
    --env DMS_SSL_CERT_PATH="${DMS_SSL_CERT_PATH}"
    --env DMS_SSL_ALT_KEY_PATH="${DMS_SSL_ALT_KEY_PATH}"
    --env DMS_SSL_ALT_CERT_PATH="${DMS_SSL_ALT_CERT_PATH}"
  )

  _init_with_defaults
  # Override the default set in `_common_container_setup`:
  export TEST_FQDN="mail.${TEST_DOMAIN}"
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
}

function teardown_file() { _default_teardown ; }

@test "ENV vars provided are valid files" {
  _run_in_container [ -f "${DMS_SSL_CERT_PATH}" ]
  assert_success

  _run_in_container [ -f "${DMS_SSL_KEY_PATH}" ]
  assert_success

  _run_in_container [ -f "${DMS_SSL_ALT_CERT_PATH}" ]
  assert_success

  _run_in_container [ -f "${DMS_SSL_ALT_KEY_PATH}" ]
  assert_success
}

@test "manual configuration is correct" {
  local DOVECOT_CONFIG_SSL='/etc/dovecot/dovecot.conf'

  _run_in_container grep '^smtpd_tls_chain_files =' '/etc/postfix/main.cf'
  assert_success
  assert_output "smtpd_tls_chain_files = ${PRIMARY_KEY} ${PRIMARY_CERT} ${FALLBACK_KEY} ${FALLBACK_CERT}"

  _run_in_container grep '^ssl_server_key_file =' "${DOVECOT_CONFIG_SSL}"
  assert_success
  assert_output "ssl_server_key_file = ${PRIMARY_KEY}"

  _run_in_container grep '^ssl_server_cert_file =' "${DOVECOT_CONFIG_SSL}"
  assert_success
  assert_output "ssl_server_cert_file = ${PRIMARY_CERT}"

  _run_in_container grep '^ssl_server_alt_key_file =' "${DOVECOT_CONFIG_SSL}"
  assert_success
  assert_output "ssl_server_alt_key_file = ${FALLBACK_KEY}"

  _run_in_container grep '^ssl_server_alt_cert_file =' "${DOVECOT_CONFIG_SSL}"
  assert_success
  assert_output "ssl_server_alt_cert_file = ${FALLBACK_CERT}"
}

@test "manual configuration copied files correctly " {
  _run_in_container cmp -s "${PRIMARY_KEY}" "${DMS_SSL_KEY_PATH}"
  assert_success
  _run_in_container cmp -s "${PRIMARY_CERT}" "${DMS_SSL_CERT_PATH}"
  assert_success

  # Fallback cert
  _run_in_container cmp -s "${FALLBACK_KEY}" "${DMS_SSL_ALT_KEY_PATH}"
  assert_success
  _run_in_container cmp -s "${FALLBACK_CERT}" "${DMS_SSL_ALT_CERT_PATH}"
  assert_success
}

@test "startup should fail when only one of the fallback files exists" {
  run docker run --rm \
    --env DMS_SSL_TYPE='manual' \
    --env DMS_SSL_KEY_PATH='/etc/hostname' \
    --env DMS_SSL_CERT_PATH='/etc/hostname' \
    --env DMS_SSL_ALT_KEY_PATH='/etc/hostname' \
    --env DMS_SSL_ALT_CERT_PATH='/missing.pem' \
    --entrypoint /bin/bash "${IMAGE_NAME}" \
    -c 'source /usr/local/lib/dms/helpers/index.sh; _shutdown() { echo "${1}"; exit 1; }; _setup_ssl'
  assert_failure
  assert_output --partial 'Missing expected file(s): (ALT) /etc/hostname or /missing.pem'
}

@test "manual cert works correctly" {
  _wait_for_tcp_port_in_container 587

  local TEST_COMMAND=(timeout 1 openssl s_client -connect mail.example.test:587 -starttls smtp)
  local RESULT

  # Should fail as a chain of trust is required to verify successfully:
  RESULT=$(docker exec "${CONTAINER_NAME}" "${TEST_COMMAND[@]}" | grep 'Verification error:')
  assert_equal "${RESULT}" 'Verification error: unable to verify the first certificate'

  # Provide the Root CA cert for successful verification:
  local CA_CERT='/config/ssl/ca-cert.ecdsa.pem'
  assert docker exec "${CONTAINER_NAME}" [ -f "${CA_CERT}" ]
  RESULT=$(docker exec "${CONTAINER_NAME}" "${TEST_COMMAND[@]}" -CAfile "${CA_CERT}" | grep 'Verification: OK')
  assert_equal "${RESULT}" 'Verification: OK'
}

@test "post-quantum key exchange is preferred by Postfix and Dovecot" {
  _wait_for_tcp_port_in_container 25
  _wait_for_tcp_port_in_container 993

  # The client supports both groups, but only sends a key share for the first one (`X25519`).
  # The server has to prefer `X25519MLKEM768` and request it (HelloRetryRequest), tolerating it is not enough.
  local CLIENT_COMMAND='openssl s_client -groups X25519:X25519MLKEM768'

  _run_in_container_bash "${CLIENT_COMMAND} -connect localhost:25 -starttls smtp </dev/null 2>&1"
  assert_success
  assert_output --partial 'Negotiated TLS1.3 group: X25519MLKEM768'

  _run_in_container_bash "${CLIENT_COMMAND} -connect localhost:993 </dev/null 2>&1"
  assert_success
  assert_output --partial 'Negotiated TLS1.3 group: X25519MLKEM768'
}

@test "manual cert changes are picked up by check-for-changes" {
  # Emulate `user-patches.sh` style TLS customizations, which must not be reverted by change detection:
  local CUSTOM_CIPHERS='ECDHE-RSA-AES256-GCM-SHA384:DHE-RSA-AES256-GCM-SHA384'
  _run_in_container postconf "tls_high_cipherlist=${CUSTOM_CIPHERS}"
  assert_success
  _run_in_container sed -i -r "s|^(ssl_cipher_list =).*|\1 ${CUSTOM_CIPHERS}|" '/etc/dovecot/dovecot.conf'
  assert_success

  printf '%s' 'someThingsChangedHere' \
    >>"$(pwd)/test/fixtures/tls/${TEST_DOMAIN}/with_ca/ecdsa/key.ecdsa.pem"

  # Read from the start of the log, so that lines written before `tail` attaches are not missed:
  run timeout 15 docker exec "${CONTAINER_NAME}" bash -c "tail -n +1 -F /var/log/supervisor/changedetector.log | sed -n '/Manual certificates have changed/,/Completed handling of detected change/ { /Completed handling of detected change/ q }'"
  assert_success
  _run_in_container cmp "${PRIMARY_KEY}" "${DMS_SSL_KEY_PATH}"
  assert_success

  sed -i '/someThingsChangedHere/d' "$(pwd)/test/fixtures/tls/${TEST_DOMAIN}/with_ca/ecdsa/key.ecdsa.pem"

  _run_in_container postconf -h tls_high_cipherlist
  assert_output "${CUSTOM_CIPHERS}"
  _run_in_container grep '^ssl_cipher_list =' '/etc/dovecot/dovecot.conf'
  assert_output "ssl_cipher_list = ${CUSTOM_CIPHERS}"
}
