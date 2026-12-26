load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

# Docs: https://docker-mailserver.github.io/docker-mailserver/edge/examples/tutorials/mailserver-behind-proxy/

BATS_TEST_NAME_PREFIX='[Network - PROXY protocol] '

CONTAINER_NAME='dms-test_proxy-protocol'
CLIENT_TRUSTED='dms-test_proxy-protocol_client-trusted'
CLIENT_UNTRUSTED='dms-test_proxy-protocol_client-untrusted'

# Forged client IPs (documentation range) sent in the PROXY header, one per port to tie the log lines to the port
declare -A PROXIED_IP=(
  [12525]=198.51.100.21 [10587]=198.51.100.22 [10465]=198.51.100.23
  [10143]=198.51.100.31 [10993]=198.51.100.32 [10110]=198.51.100.33 [10995]=198.51.100.34 [14190]=198.51.100.35
)

function setup_file() {
  # Two clients (only `nc` is needed): one is trusted to send PROXY headers, the other is not.
  local NAME
  for NAME in "${CLIENT_TRUSTED}" "${CLIENT_UNTRUSTED}"; do
    docker run --rm --detach --name "${NAME}" --entrypoint sleep "${IMAGE_NAME}" infinity
  done
  CLIENT_TRUSTED_IP=$(_get_container_ip "${CLIENT_TRUSTED}")
  export CLIENT_UNTRUSTED_IP
  CLIENT_UNTRUSTED_IP=$(_get_container_ip "${CLIENT_UNTRUSTED}")

  _init_with_defaults
  local CUSTOM_SETUP_ARGUMENTS=(
    --cap-add=NET_ADMIN
    --env DMS_SSL_TYPE=manual
    --env DMS_SSL_CERT_PATH="${TEST_FIXTURES_CONTAINER_PATH}/tls/example.test/with_ca/ecdsa/cert.ecdsa.pem"
    --env DMS_SSL_KEY_PATH="${TEST_FIXTURES_CONTAINER_PATH}/tls/example.test/with_ca/ecdsa/key.ecdsa.pem"
    --env DMS_ENABLE_IMAP=1
    --env DMS_ENABLE_POP3=1
    --env DMS_ENABLE_MANAGESIEVE=1
    --env DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS="${CLIENT_TRUSTED_IP}/32"
  )
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  export CLIENT_TRUSTED_IP
  export DMS_IP
  DMS_IP=$(_get_container_ip)
}

function teardown_file() {
  docker rm -f "${CLIENT_TRUSTED}" "${CLIENT_UNTRUSTED}" "${CONTAINER_NAME}"
}

# Sends a PROXY protocol v1 header (claiming to forward `PROXIED_IP`) to a port of DMS, from the given client container.
# The connection is kept open shortly, so that the service logs it.
#
# @param ${1} = client container
# @param ${2} = port
function __send_proxy_header() {
  local CLIENT=${1} PORT=${2}
  run docker exec "${CLIENT}" bash -c "{ printf 'PROXY TCP4 ${PROXIED_IP[${PORT}]} 192.0.2.1 54321 ${PORT}\r\n'; sleep 1; } | nc -w 3 ${DMS_IP} ${PORT}"
}

@test "should listen on the PROXY ports next to the standard ports" {
  local PORT
  for PORT in 12525 10587 10465 10143 10993 10110 10995 14190 25 587 465 143 993 110 995 4190; do
    _run_in_container_bash "ss -tln | grep -E ':${PORT}\\b'"
    assert_success
  done
}

@test "Postfix should log the client IP of the PROXY header (smtp, submission, submissions)" {
  local PORT
  for PORT in 12525 10587 10465; do
    __send_proxy_header "${CLIENT_TRUSTED}" "${PORT}"
  done

  _run_until_success_or_timeout 20 _run_in_container grep -E "postfix/postscreen.*CONNECT from \[${PROXIED_IP[12525]}\]:.* to \[${DMS_IP}\]:12525" /var/log/mail/mail.log
  assert_success
  _run_until_success_or_timeout 20 _run_in_container grep -E "postfix/submission/smtpd.*connect from unknown\[${PROXIED_IP[10587]}\]" /var/log/mail/mail.log
  assert_success
  _run_until_success_or_timeout 20 _run_in_container grep -E "postfix/submissions/smtpd.*connect from unknown\[${PROXIED_IP[10465]}\]" /var/log/mail/mail.log
  assert_success
}

@test "Dovecot should log the client IP of the PROXY header (imap, imaps, pop3, pop3s, managesieve)" {
  local PORT
  declare -A SERVICE=([10143]=imap [10993]=imap [10110]=pop3 [10995]=pop3 [14190]=managesieve)
  for PORT in "${!SERVICE[@]}"; do
    __send_proxy_header "${CLIENT_TRUSTED}" "${PORT}"
  done

  # The login processes log the real client IP (`rip`), each port has its own forged IP:
  for PORT in "${!SERVICE[@]}"; do
    _run_until_success_or_timeout 20 _run_in_container_bash "grep -E '${SERVICE[${PORT}]}-login: .*rip=${PROXIED_IP[${PORT}]}, lip=${DMS_IP}' /var/log/mail/mail.log"
    assert_success
  done
}

@test "the standard ports should still work without the PROXY header" {
  run docker exec "${CLIENT_UNTRUSTED}" bash -c "{ sleep 1; printf 'QUIT\r\n'; } | nc -w 5 ${DMS_IP} 587"
  assert_output --partial '220 mail.example.test ESMTP'
  run docker exec "${CLIENT_UNTRUSTED}" bash -c "{ sleep 1; printf 'a1 LOGOUT\r\n'; } | nc -w 5 ${DMS_IP} 143"
  assert_output --partial '* OK'
  assert_output --partial 'Dovecot'
}

@test "the PROXY ports should reject connections without the PROXY header" {
  # The connection is accepted but gets closed by the service without a greeting (a timeout would take the full `-w 5`):
  local PORT
  for PORT in 10587 10143; do
    run docker exec "${CLIENT_TRUSTED}" bash -c "SECONDS=0; { sleep 1; printf 'QUIT\r\n'; } | nc -w 5 ${DMS_IP} ${PORT}; echo \"closed=\${SECONDS}\""
    refute_output --partial 'ESMTP'
    refute_output --partial '* OK'
    assert_output --regexp 'closed=[0-3]$'
  done
}

@test "Postfix should drop PROXY port connections from untrusted networks" {
  local PORT
  for PORT in 12525 10587 10465; do
    run docker exec "${CLIENT_UNTRUSTED}" nc -z -w 3 "${DMS_IP}" "${PORT}"
    assert_failure
    run docker exec "${CLIENT_TRUSTED}" nc -z -w 3 "${DMS_IP}" "${PORT}"
    assert_success
  done
}

@test "Dovecot should reject PROXY headers from untrusted networks" {
  local PORT
  for PORT in 10143 10993 10110 10995 14190; do
    run docker exec "${CLIENT_UNTRUSTED}" bash -c "{ printf 'PROXY TCP4 203.0.113.9 192.0.2.1 54321 ${PORT}\r\n'; sleep 1; } | nc -w 3 ${DMS_IP} ${PORT}"
  done

  _run_in_container_bash "grep -c 'rip=203.0.113.9' /var/log/mail/mail.log"
  assert_output 0
  _run_until_success_or_timeout 20 _run_in_container_bash "grep -E 'managesieve-login: .*haproxy: Client not trusted \\(rip=${CLIENT_UNTRUSTED_IP}\\)' /var/log/mail/mail.log"
  assert_success
}

@test "should refuse to start when the value is not a CIDR range" {
  export CONTAINER_NAME='dms-test_proxy-protocol_invalid-value'

  local CUSTOM_SETUP_ARGUMENTS=(--env DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS='any')
  _init_with_defaults
  _common_container_create 'CUSTOM_SETUP_ARGUMENTS'
  _common_container_start

  _repeat_until_success_or_timeout 60 bash -c "docker logs ${CONTAINER_NAME} 2>&1 | grep -F \"Invalid value for DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS ('any' is not a CIDR range)\""
  _repeat_until_success_or_timeout 60 bash -c "[[ \$(docker inspect -f '{{.State.Running}}' ${CONTAINER_NAME}) == 'false' ]]"
  _default_teardown
}

@test "should only open the PROXY ports of enabled protocols" {
  export CONTAINER_NAME='dms-test_proxy-protocol_enabled-protocols'

  _init_with_defaults
  local CUSTOM_SETUP_ARGUMENTS=(--cap-add=NET_ADMIN --env DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS='192.0.2.0/24, 2001:DB8::/32')
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  _run_in_container_bash "ss -tln | grep -E ':(12525|10587|10465|10143)\\b'"
  assert_success
  _run_in_container_bash "ss -tln | grep -E ':(10110|10995|14190)\\b'"
  assert_failure

  # Normalized, for Dovecot's `haproxy_trusted_networks`:
  _run_in_container doveconf -h haproxy_trusted_networks
  assert_output '192.0.2.0/24 2001:db8::/32'
  _default_teardown
}

@test "should not open the PROXY ports by default" {
  export CONTAINER_NAME='dms-test_proxy-protocol_default'

  _init_with_defaults
  _common_container_setup
  _wait_for_smtp_port_in_container

  _run_in_container_bash 'ss -tln | grep -E ":(12525|10587|10465|10143|10993)\b"'
  assert_failure
  _default_teardown
}

@test "should keep restricting the Postfix PROXY ports after a restart" {
  run docker restart "${CONTAINER_NAME}"
  assert_success
  _repeat_until_success_or_timeout 60 _exec_in_container_bash 'ss -tln | grep -q :12525'

  _run_in_container nft list table inet dms-proxy-protocol
  assert_success
  assert_output --partial 'tcp dport { 10465, 10587, 12525 } drop'

  DMS_IP=$(_get_container_ip)
  run docker exec "${CLIENT_UNTRUSTED}" nc -z -w 3 "${DMS_IP}" 12525
  assert_failure
  run docker exec "${CLIENT_TRUSTED}" nc -z -w 3 "${DMS_IP}" 12525
  assert_success
}

@test "should refuse to start without NET_ADMIN, unless the firewall is disabled" {
  export CONTAINER_NAME='dms-test_proxy-protocol_no-net-admin'

  _init_with_defaults
  local CUSTOM_SETUP_ARGUMENTS=(--env DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS='192.0.2.0/24')
  _common_container_create 'CUSTOM_SETUP_ARGUMENTS'
  _common_container_start

  _repeat_until_success_or_timeout 60 bash -c "docker logs ${CONTAINER_NAME} 2>&1 | grep -F 'the container needs the NET_ADMIN capability'"
  _repeat_until_success_or_timeout 60 bash -c "[[ \$(docker inspect -f '{{.State.Running}}' ${CONTAINER_NAME}) == 'false' ]]"
  _default_teardown

  export CONTAINER_NAME='dms-test_proxy-protocol_no-firewall'
  _init_with_defaults
  CUSTOM_SETUP_ARGUMENTS+=(--env DMS_PROXY_PROTOCOL_FIREWALL=0)
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _repeat_until_success_or_timeout 60 _exec_in_container_bash 'ss -tln | grep -q :12525'

  run docker logs "${CONTAINER_NAME}"
  assert_output --partial 'DMS_PROXY_PROTOCOL_FIREWALL=0'
  _default_teardown
}

@test "should install the firewall for multiple ranges of the same address family" {
  export CONTAINER_NAME='dms-test_proxy-protocol_multiple-ranges'

  _init_with_defaults
  local CUSTOM_SETUP_ARGUMENTS=(--cap-add=NET_ADMIN --env DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS='192.0.2.5, 192.0.2.9, 2001:DB8::/32, 2001:DBA::/32')
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  _run_in_container nft list table inet dms-proxy-protocol
  assert_success
  assert_output --partial '192.0.2.5'
  assert_output --partial '192.0.2.9'
  assert_output --partial '2001:db8::/32'
  assert_output --partial '2001:dba::/32'
  _default_teardown
}

@test "should refuse to start when DMS_PROXY_PROTOCOL_FIREWALL is not 0 or 1" {
  export CONTAINER_NAME='dms-test_proxy-protocol_invalid-firewall'

  _init_with_defaults
  local CUSTOM_SETUP_ARGUMENTS=(--cap-add=NET_ADMIN --env DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS='192.0.2.0/24' --env DMS_PROXY_PROTOCOL_FIREWALL=true)
  _common_container_create 'CUSTOM_SETUP_ARGUMENTS'
  _common_container_start

  _repeat_until_success_or_timeout 60 bash -c "docker logs ${CONTAINER_NAME} 2>&1 | grep -F \"Invalid value for DMS_PROXY_PROTOCOL_FIREWALL ('true' is not 0 or 1)\""
  _repeat_until_success_or_timeout 60 bash -c "[[ \$(docker inspect -f '{{.State.Running}}' ${CONTAINER_NAME}) == 'false' ]]"
  _default_teardown
}
