load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[Security] (TLS) (legacy protocols) '
CONTAINER_NAME='dms-test_tls-legacy-versions'

function setup_file() {
  _init_with_defaults
  # Keep the patch identical to the legacy TLS example in docs/content/config/security/ssl.md.
  cat >"${TEST_TMP_CONFIG}/user-patches.sh" <<'USER_PATCHES'
#!/bin/bash
set -e

postconf \
  'smtpd_tls_protocols = >=TLSv1' \
  'smtpd_tls_mandatory_protocols = >=TLSv1' \
  'smtpd_tls_ciphers = medium' \
  'smtpd_tls_mandatory_ciphers = medium' \
  'smtpd_tls_exclude_ciphers = aNULL, SEED, CAMELLIA, RSA+AES'

LEGACY_TLS_CONFIG='/etc/postfix/openssl-legacy.cf'
cp /etc/postfix/openssl.cf "${LEGACY_TLS_CONFIG}"
sedfile --strict -i '/^\[baseline_postfix_settings\]$/a CipherString = DEFAULT@SECLEVEL=0' "${LEGACY_TLS_CONFIG}"

# Give postscreen on port 25 its own proxy so outbound SMTP cannot use the legacy settings.
postconf -M 'tlsproxy-legacy/unix=tlsproxy-legacy unix - - n - 0 tlsproxy'
postconf -P 'smtp/inet/tlsproxy_service_name=tlsproxy-legacy'
for SERVICE in tlsproxy-legacy/unix smtpd/pass submission/inet submissions/inet; do
  postconf -P "${SERVICE}/tls_config_file=${LEGACY_TLS_CONFIG}"
done

sedfile -i \
  -e 's/^ssl_min_protocol = .*/ssl_min_protocol = TLSv1/' \
  -e 's/^ssl_cipher_list = .*/ssl_cipher_list = DEFAULT@SECLEVEL=0/' \
  /etc/dovecot/dovecot.conf
USER_PATCHES

  local CUSTOM_SETUP_ARGUMENTS=(--env DMS_SSL_TYPE=snakeoil)
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
}

function teardown_file() { _default_teardown ; }

@test 'SMTP accepts TLS 1.0 and 1.1 with the documented override' {
  _check_legacy_protocols 25 -starttls smtp
}

@test 'submission accepts TLS 1.0 and 1.1 with the documented override' {
  _check_legacy_protocols 587 -starttls smtp
}

@test 'implicit TLS submission accepts TLS 1.0 and 1.1 with the documented override' {
  _check_legacy_protocols 465
}

@test 'IMAPS accepts TLS 1.0 and 1.1 with the documented override' {
  _check_legacy_protocols 993
}

function _check_legacy_protocols() {
  local PORT=${1}
  shift
  _wait_for_tcp_port_in_container "${PORT}"

  local CLIENT_ARGS=(-brief -connect "127.0.0.1:${PORT}" -cipher 'DEFAULT@SECLEVEL=0')
  _run_in_container timeout 15 openssl s_client "${CLIENT_ARGS[@]}" -tls1 "${@}"
  assert_success
  assert_line 'Protocol version: TLSv1'

  _run_in_container timeout 15 openssl s_client "${CLIENT_ARGS[@]}" -tls1_1 "${@}"
  assert_success
  assert_line 'Protocol version: TLSv1.1'
}
