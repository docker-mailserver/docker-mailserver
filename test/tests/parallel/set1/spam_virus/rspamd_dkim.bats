load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

BATS_TEST_NAME_PREFIX='[Rspamd] (DKIM) '
CONTAINER_NAME='dms-test_rspamd-dkim'

DOMAIN_NAME='example.test'
SIGNING_CONF_FILE='/tmp/docker-mailserver/rspamd/override.d/dkim_signing.conf'
SELECTOR_MAP_FILE='/tmp/docker-mailserver/rspamd/dkim_selectors.map'

function setup_file() {
  _init_with_defaults

  # Comment for maintainers about `DMS_TRUSTED_NETWORKS=subnet`:
  # https://github.com/docker-mailserver/docker-mailserver/pull/2815/files#r991087509
  local CUSTOM_SETUP_ARGUMENTS=(
    --env ENABLE_RSPAMD=1
    --env ENABLE_OPENDKIM=0
    --env ENABLE_OPENDMARC=0
    --env ENABLE_POLICYD_SPF=0
    --env LOG_LEVEL=trace
    --env OVERRIDE_HOSTNAME="mail.${DOMAIN_NAME}"
  )

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_service rspamd-valkey
  _wait_for_service rspamd
  _wait_for_rspamd_port_in_container
}

# We want each test to start with a clean state.
function teardown() {
  __remove_signing_config_file
  __remove_selector_map
  _run_in_container rm -rf /tmp/docker-mailserver/rspamd/dkim
  assert_success
  # Also after a failed test, a rule must not stay active for the next one.
  __remove_lua_rule
}

function teardown_file() { _default_teardown ; }

@test 'log level is applied correctly' {
  _run_in_container setup config dkim -vv help
  __log_is_free_of_warnings_and_errors
  assert_output --partial 'Enabled trace-logging'

  _run_in_container setup config dkim -v help
  __log_is_free_of_warnings_and_errors
  assert_output --partial 'Enabled debug-logging'
}

@test 'help message is properly shown' {
  _run_in_container setup config dkim help
  __log_is_free_of_warnings_and_errors
  assert_output --partial 'Showing usage message now'
  assert_output --partial 'rspamd-dkim - Configure DKIM (DomainKeys Identified Mail)'
}

# https://github.com/docker-mailserver/docker-mailserver/issues/5061
@test 'keys can be created in a container that did not start DMS' {
  # Without a network, `hostname -f` fails. The hostname is not needed when a domain is given:
  run docker run --rm --network none "${IMAGE_NAME:?}" bash -c "setup config dkim domain ${DOMAIN_NAME} && find /tmp/docker-mailserver -type f"
  assert_success
  assert_line "/tmp/docker-mailserver/rspamd/dkim/${DOMAIN_NAME}-mail.private"
  assert_line "${SIGNING_CONF_FILE}"
  refute_output --partial '/tmp/docker-mailserver/opendkim'

  run docker run --rm "${IMAGE_NAME}" setup config dkim
  assert_failure
  assert_output --partial 'No domain to create a key for'

  # The config directory is not accessible for `_rspamd` at first:
  run docker run --rm --tmpfs /tmp/docker-mailserver:mode=0700 "${IMAGE_NAME}" \
    bash -c "setup config dkim domain ${DOMAIN_NAME} && find /tmp/docker-mailserver -type f"
  assert_success
  assert_line "/tmp/docker-mailserver/rspamd/dkim/${DOMAIN_NAME}-mail.private"

  run docker run --rm --env ENABLE_RSPAMD=0 --env ENABLE_OPENDKIM=1 "${IMAGE_NAME}" \
    bash -c "setup config dkim domain ${DOMAIN_NAME} && find /tmp/docker-mailserver -type f"
  assert_success
  assert_line "/tmp/docker-mailserver/opendkim/keys/${DOMAIN_NAME}/mail.private"
  refute_output --partial '/tmp/docker-mailserver/rspamd'
}

@test 'a key that cannot be written is an error and does not block the next attempt' {
  # Root creates the directories, but `_rspamd` cannot access the parent directory:
  _run_in_container_bash "mkdir -p /tmp/docker-mailserver/rspamd && chmod 0700 /tmp/docker-mailserver/rspamd"
  __create_key
  # Before the assertions, for the tests that follow if one of them fails:
  _exec_in_container chmod 0755 /tmp/docker-mailserver/rspamd
  assert_failure
  assert_output --partial 'Permission denied'
  assert_output --partial 'Creating keys failed'

  __create_key
  assert_success
}

@test "a failed attempt with '--force' keeps the existing key" {
  local CHECKSUMS_COMMAND='sha256sum /tmp/docker-mailserver/rspamd/dkim/*'

  __create_key
  assert_success
  local INITIAL_CHECKSUMS=$(_exec_in_container_bash "${CHECKSUMS_COMMAND}")

  # `rspamadm` cannot create a key of this size:
  __create_key 'rsa' 'mail' "${DOMAIN_NAME}" '7' '--force'
  assert_failure
  assert_output --partial 'Creating keys failed'
  # The glob also covers files that are left over:
  _run_in_container_bash "${CHECKSUMS_COMMAND}"
  assert_output "${INITIAL_CHECKSUMS}"

  __create_key 'rsa' 'mail' "${DOMAIN_NAME}" '2048' '--force'
  assert_success
  _run_in_container_bash "${CHECKSUMS_COMMAND}"
  _should_output_number_of_lines 3
  refute_output "${INITIAL_CHECKSUMS}"
}

@test 'more than one domain is rejected' {
  __create_key 'rsa' 'mail' 'a.test,b.test'
  assert_failure
  assert_output --partial 'Only one domain can be given at a time'
}

@test 'default signing config is created if it does not exist and not overwritten' {
  # Required pre-condition: no default configuration is present
  __remove_signing_config_file

  __create_key
  assert_success
  __log_is_free_of_warnings_and_errors
  assert_output --partial "Supplying a default configuration (to '${SIGNING_CONF_FILE}')"
  refute_output --partial "'${SIGNING_CONF_FILE}' exists, not supplying a default"
  assert_output --partial "Finished DKIM key creation"
  __check_default_signing_config
  __check_selector_map_entry "${DOMAIN_NAME}" 'mail'
  _exec_in_container_bash "echo 'blabla' >${SIGNING_CONF_FILE}"
  local INITIAL_SHA512_SUM=$(_exec_in_container sha512sum "${SIGNING_CONF_FILE}")

  __create_key
  assert_failure
  assert_output --partial "Not overwriting existing files (use '--force' to overwrite existing files)"

  # the same as before, but with the '--force' option
  __create_key 'rsa' 'mail' "${DOMAIN_NAME}" '2048' '--force'
  assert_success
  refute_output --partial "Supplying a default configuration ('${SIGNING_CONF_FILE}')"
  assert_output --partial "Overwriting existing files as the '--force' option was supplied"
  assert_output --partial "'${SIGNING_CONF_FILE}' exists, not supplying a default"
  assert_output --partial "Finished DKIM key creation"
  local SECOND_SHA512_SUM=$(_exec_in_container sha512sum "${SIGNING_CONF_FILE}")
  assert_equal "${INITIAL_SHA512_SUM}" "${SECOND_SHA512_SUM}"
}

@test 'existing signing config is not changed, a warning is logged when it does not use the new key' {
  # The config that DMS v16 and earlier supplied, with a block for the first domain only:
  _exec_in_container_bash "printf '%s\n' 'try_fallback = false;' 'domain {' '  ${DOMAIN_NAME} {' \
    '    path = \"/tmp/docker-mailserver/rspamd/dkim/${DOMAIN_NAME}-mail.private\";' '    selector = \"mail\";' '  }' '}' \
    | tee ${SIGNING_CONF_FILE} /etc/rspamd/override.d/dkim_signing.conf"
  local INITIAL_SHA512_SUM=$(_exec_in_container sha512sum "${SIGNING_CONF_FILE}")

  __create_key
  __log_is_free_of_warnings_and_errors

  __create_key 'rsa' 'mail' 'second.test'
  assert_success
  assert_output --partial "does not seem to use the new key, mail for 'second.test' may not be signed with it"
  assert_output --partial 'path = "/tmp/docker-mailserver/rspamd/dkim/second.test-mail.private";'
  assert_equal "${INITIAL_SHA512_SUM}" "$(_exec_in_container sha512sum "${SIGNING_CONF_FILE}")"

  _exec_in_container rm -f /etc/rspamd/override.d/dkim_signing.conf
}

@test 'no warning for additional domains and selectors with the default signing config' {
  __create_key
  __log_is_free_of_warnings_and_errors

  __create_key 'rsa' 'mail' 'second.test'
  __log_is_free_of_warnings_and_errors

  __create_key 'rsa' 'other' 'second.test'
  assert_success
  refute_output --partial 'does not seem to use the new key'
}

@test 'default directories and files are created' {
  __create_key
  assert_success

  _count_files_in_directory_in_container /tmp/docker-mailserver/rspamd/dkim/ 3
  _file_exists_in_container "${SIGNING_CONF_FILE}"
  _file_exists_in_container "${SELECTOR_MAP_FILE}"
}

@test "argument 'domain' is applied correctly" {
  local FIRST=1
  for DOMAIN in 'blabla.org' 'someother.com' 'random.de'; do
    _run_in_container setup config dkim domain "${DOMAIN}"
    assert_success
    assert_line --partial "Domain set to '${DOMAIN}'"
    if [[ ${FIRST} -eq 1 ]]; then
      assert_output --partial "Supplying a default configuration"
      FIRST=0
    else
      assert_output --partial "exists, not supplying a default"
    fi

    __check_key_files_are_present "/tmp/docker-mailserver/rspamd/dkim/${DOMAIN}-mail"
    __check_selector_map_entry "${DOMAIN}" 'mail'
  done

  __check_default_signing_config
}

@test "argument 'keytype' is applied correctly" {
  _run_in_container setup config dkim keytype foobar
  assert_failure
  assert_line --partial "Unknown keytype 'foobar'"

  for KEYTYPE in 'rsa' 'ed25519'; do
    _run_in_container setup config dkim keytype "${KEYTYPE}"
    assert_success
    assert_line --partial "Keytype set to '${KEYTYPE}'"

    local BASE_FILE_NAME="/tmp/docker-mailserver/rspamd/dkim/${DOMAIN_NAME}-mail"
    __check_key_files_are_present "${BASE_FILE_NAME}"

    _run_in_container grep ".*k=${KEYTYPE};.*" "${BASE_FILE_NAME}.public.txt"
    assert_success
    _run_in_container grep ".*k=${KEYTYPE};.*" "${BASE_FILE_NAME}.public.dns.txt"
    assert_success
    __remove_signing_config_file
    _exec_in_container rm -f "${BASE_FILE_NAME}.public.txt"
    _exec_in_container rm -f "${BASE_FILE_NAME}.public.dns.txt"
    _exec_in_container rm -f "${BASE_FILE_NAME}.private"
  done
}

@test "argument 'selector' is applied correctly" {
  for SELECTOR in 'foo' 'bar' 'baz'; do
    __create_key 'rsa' "${SELECTOR}"
    assert_success
    assert_line --partial "Selector set to '${SELECTOR}'"

    local BASE_FILE_NAME="/tmp/docker-mailserver/rspamd/dkim/${DOMAIN_NAME}-${SELECTOR}"
    __check_key_files_are_present "${BASE_FILE_NAME}"
    _run_in_container grep "^${SELECTOR}\._domainkey.*" "${BASE_FILE_NAME}.public.txt"
    assert_success

    __check_rsa_keys 2048 "${DOMAIN_NAME}-${SELECTOR}"
    __check_default_signing_config
    __check_selector_map_entry "${DOMAIN_NAME}" "${SELECTOR}"
    __remove_selector_map
  done
}

@test "argument 'keysize' is applied correctly for RSA keys" {
  for KEYSIZE in 1024 2048 4096; do
    __create_key 'rsa' 'mail' "${DOMAIN_NAME}" "${KEYSIZE}"
    assert_success
    __log_is_free_of_warnings_and_errors
    assert_line --partial "Keysize set to '${KEYSIZE}'"
    __check_rsa_keys "${KEYSIZE}" "${DOMAIN_NAME}-mail"
    __remove_signing_config_file
    local BASE_FILE_NAME="/tmp/docker-mailserver/rspamd/dkim/${DOMAIN_NAME}-mail"
    _exec_in_container rm -f "${BASE_FILE_NAME}.public.txt"
    _exec_in_container rm -f "${BASE_FILE_NAME}.public.dns.txt"
    _exec_in_container rm -f "${BASE_FILE_NAME}.private"
  done
}

@test "when 'keytype=ed25519' is set, setting custom 'keysize' is rejected" {
  __create_key 'ed25519' 'mail' "${DOMAIN_NAME}" 4096
  assert_failure
  assert_line --partial "Chosen keytype does not accept the 'keysize' argument"
}

@test "setting all arguments to a custom value works" {
  local KEYTYPE='ed25519'
  local SELECTOR='someselector'
  local DOMAIN='dms.org'

  __create_key "${KEYTYPE}" "${SELECTOR}" "${DOMAIN}"
  assert_success
  __log_is_free_of_warnings_and_errors

  assert_line --partial "Keytype set to '${KEYTYPE}'"
  assert_line --partial "Selector set to '${SELECTOR}'"
  assert_line --partial "Domain set to '${DOMAIN}'"

  __check_key_files_are_present "/tmp/docker-mailserver/rspamd/dkim/${DOMAIN}-${SELECTOR}"
  __check_default_signing_config
  __check_selector_map_entry "${DOMAIN}" "${SELECTOR}"
}

@test "same selector cannot hold both RSA and Ed25519 keys" {
  __create_key 'rsa' 'mail'
  assert_success
  __create_key 'ed25519' 'mail'
  assert_failure
  assert_output --partial "Not overwriting existing files"
}

@test "RSA and Ed25519 keys coexist when selectors differ" {
  __create_key 'rsa' 'mail'
  assert_success
  __create_key 'ed25519' 'mail-ed25519'
  assert_success
  assert_output --partial "replacing with 'mail-ed25519'"

  __check_key_files_are_present "/tmp/docker-mailserver/rspamd/dkim/${DOMAIN_NAME}-mail"
  __check_key_files_are_present "/tmp/docker-mailserver/rspamd/dkim/${DOMAIN_NAME}-mail-ed25519"
  __check_default_signing_config
  __check_selector_map_entry "${DOMAIN_NAME}" 'mail-ed25519'
}

# Mail that is created inside the container (`sendmail`, Sieve vacation replies) or authenticated
# by a user is signed, mail from elsewhere is not, even when it is re-injected locally.
@test 'mail created inside the container is signed' {
  __prepare_local_mail_signing

  _run_in_container_bash "printf 'From: sender@${DOMAIN_NAME}\nTo: user1@localhost.localdomain\nSubject: dkim-sendmail\n\nBody\n' | sendmail -f sender@${DOMAIN_NAME} user1@localhost.localdomain"
  assert_success
  # A vacation reply has an empty envelope sender and is created by Dovecot (via `sendmail`).
  _send_email --from 'user1@localhost.localdomain' --to "carol@${DOMAIN_NAME}" --header 'Subject: dkim-vacation-trigger'

  __assert_signature_count 'dkim-sendmail' 1
  __assert_signature_count 'dkim-vacation-reply' 1
}

# A content rule of the user with a score above the reject limit, mail from `sendmail` must not be checked by it.
@test 'mail from sendmail is not rejected for its content' {
  __prepare_local_mail_signing
  __add_lua_rule "rspamd_config:register_symbol({ name = 'USER_SPAM', score = 100, group = 'user', callback = function(task)
    return tostring(task:get_header('Subject')):find('dkim-spammy', 1, true) ~= nil end })"

  _run_in_container_bash "printf 'From: sender@${DOMAIN_NAME}\nTo: user1@localhost.localdomain\nSubject: dkim-spammy-sendmail\n\nBody\n' | sendmail -f sender@${DOMAIN_NAME} user1@localhost.localdomain"
  assert_success
  __assert_signature_count 'dkim-spammy-sendmail' 1
  # The rule works, the same mail is rejected from an SMTP client:
  _send_email --expect-rejection --from "bob@${DOMAIN_NAME}" --to 'user1@localhost.localdomain' --header 'Subject: dkim-spammy-smtp'
  assert_failure
}

# A prefilter of the user sets a result before the one of DMS runs, `DKIM_SIGNED` runs regardless.
@test 'mail from SMTP clients on loopback is not signed after a passthrough result' {
  __prepare_local_mail_signing
  __add_lua_rule "rspamd_config:register_symbol({ name = 'USER_PASSTHROUGH', type = 'prefilter', priority = 5, callback = function(task)
    task:set_pre_result('no action', 'test') end })"

  _send_email --from "bob@${DOMAIN_NAME}" --to 'user1@localhost.localdomain' \
    --header "From: bob@${DOMAIN_NAME}" --header 'Subject: dkim-passthrough'
  __assert_signature_count 'dkim-passthrough' 0
}

@test 'mail from an authenticated user is signed' {
  __prepare_local_mail_signing

  __send_authenticated_submission 'dkim-submission'
  __assert_signature_count 'dkim-submission' 1
}

# The test client connects from loopback and chooses its EHLO name, as any client does in rootless
# Podman. Fetchmail is the same: an SMTP client on loopback, with the hostname as EHLO name.
@test 'mail from SMTP clients on loopback is not signed, nor is mail redirected by Sieve' {
  # A settings rule of the user which matches some of the mails must not allow signing them, not even if it
  # limits Rspamd to signing. Both directories, as change detection replaces `/etc/rspamd/override.d` with a link
  # to the other one:
  _exec_in_container_bash "mkdir -p /tmp/docker-mailserver/rspamd/override.d /etc/rspamd/override.d
    printf 'user_rule_own_sender {\\n  priority = high;\\n  from = \"bob@${DOMAIN_NAME}\";\\n  apply { symbols_enabled = [\"DKIM_SIGNED\"]; symbols = [\"USER_RULE_APPLIED\"]; }\\n}\\n' \
      | tee /tmp/docker-mailserver/rspamd/override.d/settings.conf >/etc/rspamd/override.d/settings.conf"
  __prepare_local_mail_signing

  # Sender address of the own domain, with the same or an empty envelope sender:
  local EHLO
  for EHLO in 'rspamd.localhost' "mail.${DOMAIN_NAME}" 'mail.external.tld'; do
    _send_email --ehlo "${EHLO}" --from "bob@${DOMAIN_NAME}" --to 'user1@localhost.localdomain' \
      --header "From: bob@${DOMAIN_NAME}" --header "Subject: dkim-direct-own-${EHLO}"
    _send_email --ehlo "${EHLO}" --from '<>' --to 'user1@localhost.localdomain' \
      --header "From: bob@${DOMAIN_NAME}" --header "Subject: dkim-direct-null-${EHLO}"
  done
  # `alice` redirects all mail to `user1`:
  _send_email --from "bob@${DOMAIN_NAME}" --to "alice@${DOMAIN_NAME}" \
    --header "From: bob@${DOMAIN_NAME}" --header 'Subject: dkim-redirect-own'
  _send_email --from '<>' --to "alice@${DOMAIN_NAME}" \
    --header "From: bob@${DOMAIN_NAME}" --header 'Subject: dkim-redirect-null'

  for EHLO in 'rspamd.localhost' "mail.${DOMAIN_NAME}" 'mail.external.tld'; do
    __assert_signature_count "dkim-direct-own-${EHLO}" 0
    __assert_signature_count "dkim-direct-null-${EHLO}" 0
  done
  __assert_signature_count 'dkim-redirect-own' 0
  __assert_signature_count 'dkim-redirect-null' 0
  # The rule was not only loaded, but also applied to the mail:
  _run_in_container grep -E 'rspamd_task_write_log.*USER_RULE_APPLIED' /var/log/mail/rspamd.log
  assert_success
  _exec_in_container rm -f /tmp/docker-mailserver/rspamd/override.d/settings.conf /etc/rspamd/override.d/settings.conf
}

# The same without the settings rule for authenticated users.
@test 'mail from an authenticated user is signed with RSPAMD_CHECK_AUTHENTICATED=1' {
  __prepare_local_mail_signing

  # The same as what DMS does for `RSPAMD_CHECK_AUTHENTICATED=1`:
  _exec_in_container sed -i -E '/DMS::SED_TAG::1::START/,/DMS::SED_TAG::1::END/d' /etc/rspamd/local.d/settings.conf
  _repeat_until_success_or_timeout 30 _exec_in_container supervisorctl restart rspamd
  _wait_for_service rspamd
  _wait_for_rspamd_port_in_container

  __send_authenticated_submission 'dkim-submission-check-authenticated'
  __assert_signature_count 'dkim-submission-check-authenticated' 1
}

function __add_lua_rule() {
  _exec_in_container_bash "mkdir -p /etc/rspamd/lua.local.d && cat >/etc/rspamd/lua.local.d/user_test.lua <<'EOF'
${1:?Lua code must be provided}
EOF"
  __restart_rspamd
}

function __remove_lua_rule() {
  _exec_in_container test -f /etc/rspamd/lua.local.d/user_test.lua || return 0
  _exec_in_container rm /etc/rspamd/lua.local.d/user_test.lua
  __restart_rspamd
}

function __restart_rspamd() {
  _repeat_until_success_or_timeout 30 _exec_in_container supervisorctl restart rspamd
  _wait_for_service rspamd
  _wait_for_rspamd_port_in_container
}

function __send_authenticated_submission() {
  _send_email --port 587 --ehlo 'webmail.external.tld' --from "bob@${DOMAIN_NAME}" --to 'user1@localhost.localdomain' \
    --auth LOGIN --auth-user "bob@${DOMAIN_NAME}" --auth-password 'password_not_relevant_to_test' \
    --header "Subject: ${1:?Subject must be provided}"
}

# Creates a key, signs without checking DNS, adds accounts and Sieve scripts for the tests of local mail.
function __prepare_local_mail_signing() {
  __create_key 'rsa' 'mail'
  assert_success

  # The sandboxed test has no public key in DNS, so skip the check for it.
  # Retry, as the change detection service may be rebuilding `/etc/rspamd/override.d/` (the file is missing for a moment).
  _repeat_until_success_or_timeout 30 _exec_in_container sed -i 's/^check_pubkey = true/check_pubkey = false/' "${SIGNING_CONF_FILE}" /etc/rspamd/override.d/dkim_signing.conf
  _repeat_until_success_or_timeout 30 _exec_in_container supervisorctl restart rspamd
  _wait_for_service rspamd
  _wait_for_rspamd_port_in_container

  local ACCOUNT
  for ACCOUNT in alice bob carol; do
    _run_in_container setup email list
    if [[ ${output} != *"${ACCOUNT}@${DOMAIN_NAME}"* ]]; then
      _add_mail_account_then_wait_until_ready "${ACCOUNT}@${DOMAIN_NAME}" 'password_not_relevant_to_test'
    fi
  done

  _exec_in_container_bash "mkdir -p /var/mail/${DOMAIN_NAME}/{alice,carol}/home
    echo 'redirect \"user1@localhost.localdomain\";' >/var/mail/${DOMAIN_NAME}/alice/home/.dovecot.sieve
    printf 'require [\"vacation\"];\nvacation :days 1 :subject \"dkim-vacation-reply\" :addresses [\"carol@${DOMAIN_NAME}\"] \"away\";\n' >/var/mail/${DOMAIN_NAME}/carol/home/.dovecot.sieve
    chown -R 5000:5000 /var/mail/${DOMAIN_NAME}/{alice,carol}/home"
}

# Waits until a mail with the subject is delivered to `user1` and checks how many DKIM signatures it has.
#
# @param ${1} = subject
# @param ${2} = expected number of `DKIM-Signature` headers
function __assert_signature_count() {
  local SUBJECT=${1:?Subject must be provided}
  local EXPECTED=${2:?Expected count must be provided}

  # shellcheck disable=SC2329
  function __delivered() {
    _run_in_container_bash "FILE=\$(grep -l '^Subject: ${SUBJECT}\$' /var/mail/localhost.localdomain/user1/{new,cur}/* 2>/dev/null | head -1)
      [[ -n \${FILE} ]] && { sed '/^\r\?\$/q' \"\${FILE}\" | grep -c '^DKIM-Signature:' || true ; }"
    # `run` always succeeds, so return the status of the command to retry until the mail is delivered:
    [[ ${status} -eq 0 ]]
  }

  _repeat_until_success_or_timeout 60 __delivered
  assert_output "${EXPECTED}"
}

# Create DKIM keys.
#
# @param ${1} = keytype (default: rsa)
# @param ${2} = selector (default: mail)
# @param ${3} = domain (default: ${DOMAIN})
# @param ${4} = keysize (default: 2048)
function __create_key() {
  local KEYTYPE=${1:-rsa}
  local SELECTOR=${2:-mail}
  local DOMAIN=${3:-${DOMAIN_NAME}}
  local KEYSIZE=${4:-2048}
  local FORCE=${5:-}

  # Not quoting is intended here as we would otherwise provide
  # the argument "''" (empty string), which would cause errors
  # shellcheck disable=SC2086
  _run_in_container setup config dkim ${FORCE} \
    keytype "${KEYTYPE}"   \
    keysize "${KEYSIZE}"   \
    selector "${SELECTOR}" \
    domain "${DOMAIN}"
}

# Check whether an RSA key is created successfully and correctly
# for a specific key size.
#
# @param ${1} = key size
# @param ${2} = name of the selector and domain name (as one string)
function __check_rsa_keys() {
  local KEYSIZE=${1:?Keysize must be supplied to __check_rsa_keys}
  local SELECTOR_AND_DOMAIN=${2:?Selector and domain name must be supplied to __check_rsa_keys}
  local BASE_FILE_NAME="/tmp/docker-mailserver/rspamd/dkim/${SELECTOR_AND_DOMAIN}"

  # Check the private key matches the specification
  _run_in_container_bash "openssl rsa -in '${BASE_FILE_NAME}.private' -noout -text"
  assert_success
  assert_line --index 0 "Private-Key: (${KEYSIZE} bit, 2 primes)"

  # Check the public key matches the specification
  #
  # We utilize the file for the DNS record contents which is already created
  # by the Rspamd DKIM helper script. This makes parsing easier here.
  local PUBKEY PUBKEY_INFO
  PUBKEY=$(_exec_in_container_bash "grep -o 'p=.*' ${BASE_FILE_NAME}.public.dns.txt")
  _run_in_container_bash "openssl enc -base64 -d <<< ${PUBKEY#p=} | openssl pkey -inform DER -pubin -noout -text"
  assert_success
  assert_line --index 0 "Public-Key: (${KEYSIZE} bit)"
}

# Verify that all DKIM key files are present.
#
# @param ${1} = base file name that all DKIM key files have
function __check_key_files_are_present() {
  local BASE_FILE_NAME="${1:?Base file name must be supplied to __check_key_files_are_present}"
  for FILE in ${BASE_FILE_NAME}.{public.txt,public.dns.txt,private}; do
    _file_exists_in_container "${FILE}"
  done
}

# Check the generated default signing config uses the path template.
function __check_default_signing_config() {
  _file_exists_in_container "${SIGNING_CONF_FILE}"
  _run_in_container grep -F 'try_fallback = true;' "${SIGNING_CONF_FILE}"
  assert_success
  _run_in_container grep -F 'selector = "mail";' "${SIGNING_CONF_FILE}"
  assert_success
  _run_in_container grep -F 'selector_map = "/tmp/docker-mailserver/rspamd/dkim_selectors.map";' "${SIGNING_CONF_FILE}"
  assert_success
  # shellcheck disable=SC2016
  _run_in_container grep -F 'path = "/tmp/docker-mailserver/rspamd/dkim/$domain-$selector.private";' "${SIGNING_CONF_FILE}"
  assert_success
}

# Check whether DOMAIN maps to SELECTOR in the persisted selector map.
#
# @param ${1} = domain
# @param ${2} = selector
function __check_selector_map_entry() {
  local DOMAIN=${1:?Domain must be supplied to __check_selector_map_entry}
  local SELECTOR=${2:?Selector must be supplied to __check_selector_map_entry}
  _file_exists_in_container "${SELECTOR_MAP_FILE}"
  # shellcheck disable=SC2016
  _run_in_container awk -v domain="${DOMAIN}" -v selector="${SELECTOR}" \
    '$1 == domain && $2 == selector { found = 1 } END { exit found ? 0 : 1 }' \
    "${SELECTOR_MAP_FILE}"
  assert_success
}

# Check whether the script output is free of warnings and errors.
function __log_is_free_of_warnings_and_errors() {
  assert_success
  refute_output --partial '[  WARN   ]'
  refute_output --partial '[  ERROR  ]'
}

# Remove the signing configuration file inside the container.
function __remove_signing_config_file() {
  _exec_in_container rm -f "${SIGNING_CONF_FILE}"
}

# Remove the persisted selector map inside the container.
function __remove_selector_map() {
  _exec_in_container rm -f "${SELECTOR_MAP_FILE}"
}
