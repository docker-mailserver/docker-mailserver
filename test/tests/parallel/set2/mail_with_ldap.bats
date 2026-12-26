load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/change-detection"

BATS_TEST_NAME_PREFIX='[LDAP] '
CONTAINER1_NAME='dms-test_ldap'
CONTAINER2_NAME='dms-test_ldap_provider'
# Single test-case specific containers:
CONTAINER3_NAME='dms-test_ldap_custom-config'
CONTAINER4_NAME='dms-test_ldap_oauth2'
CONTAINER5_NAME='dms-test_ldap_oauth2_provider'

function setup_file() {
  export DMS_TEST_NETWORK='test-network-ldap'
  export DMS_DOMAIN='example.test'
  export FQDN_MAIL="mail.${DMS_DOMAIN}"
  export FQDN_LDAP="ldap.${DMS_DOMAIN}"
  # LDAP is provisioned with two domains (via `.ldif` files) unrelated to the FQDN of DMS:
  export FQDN_LOCALHOST_A='localhost.localdomain'
  export FQDN_LOCALHOST_B='localhost.otherdomain'

  # Link the test containers to separate network:
  # NOTE: If the network already exists, test will fail to start.
  docker network create "${DMS_TEST_NETWORK}"

  # Setup local openldap service:
  # The image only contains `slapd` without any setup scripts, hence the config and the entries are loaded here before `slapd` is started:
  # https://github.com/freifunkMUC/openldap-docker
  # shellcheck disable=SC2016
  docker run --rm -d --name "${CONTAINER2_NAME}" \
    --volume "${REPOSITORY_ROOT}/test/config/ldap/openldap/:/test/:ro" \
    --volume "${REPOSITORY_ROOT}/test/fixtures/tls/example.test/with_ca/ecdsa/:/tls/:ro" \
    --hostname "${FQDN_LDAP}" \
    --network "${DMS_TEST_NETWORK}" \
    --entrypoint sh \
    ghcr.io/freifunkmuc/openldap-docker:2.6.10-r12@sha256:c51d1502b4b49af79446385364ef5388853bf804e7ad738eb52142de3248363f -ec '
      slapadd -n0 -F /etc/ldap/slapd.d -l /test/slapd.ldif
      for LDIF in /test/ldifs/*.ldif; do slapadd -n1 -F /etc/ldap/slapd.d -l "${LDIF}"; done
      exec slapd -d stats -F /etc/ldap/slapd.d -h "ldap://0.0.0.0:389/ ldaps://0.0.0.0:636/"
    '

  _run_until_success_or_timeout 20 docker exec "${CONTAINER2_NAME}" ldapwhoami -x -H ldap://localhost -D 'cn=admin,dc=example,dc=test' -w secret

  #
  # Setup DMS container
  #

  # LDAP filter queries explained.
  # NOTE: All LDAP configs for Postfix (with the exception of `ldap/senders.cf`), return the `mail` attribute value of matched results.
  # This is through the config key `result_attribute`, which can be changed per config via ENV (e.g. `DMS_POSTFIX_GROUPS_RESULT_ATTRIBUTE`).
  # NOTE: The queries below rely specifically upon attributes and classes defined by the schema `postfix-book.ldif`. These are not compatible with all LDAP setups.

  # `mailAlias`` is supported by both classes provided from the schema `postfix-book.ldif`, but `mailEnabled` is only available to `PostfixBookMailAccount` class:
  local QUERY_ALIASES='(&(mailAlias=%s) (| (objectClass=PostfixBookMailForward) (&(objectClass=PostfixBookMailAccount)(mailEnabled=TRUE)) ))'

  # Postfix does domain lookups with the domain of the recipient to check if DMS manages the mail domain.
  # For this lookup `%s` only represents the domain, not a full email address. Hence the match pattern using a wildcard prefix `*@`.
  # For a breakdown, see QUERY_SENDERS comment.
  # NOTE: Although `result_attribute = mail` will return each accounts full email address, Postfix will only compare to domain-part.
  local QUERY_DOMAINS='(| (& (|(mail=*@%s) (mailAlias=*@%s) (mailGroupMember=*@%s)) (&(objectClass=PostfixBookMailAccount)(mailEnabled=TRUE)) ) (&(mailAlias=*@%s)(objectClass=PostfixBookMailForward)) )'

  # Simple queries for a single attribute that additionally requires `mailEnabled=TRUE` from the `PostfixBookMailAccount` class:
  # NOTE: `mail` attribute is not unique to `PostfixBookMailAccount`. The `mailEnabled` attribute is to further control valid mail accounts.
  # TODO: For tests, since `mailEnabled` is not relevant (always configured as TRUE currently),
  # a simpler query like `mail=%s` or `mailGroupMember=%s` would be sufficient. The additional constraints could be covered in our docs instead.
  local QUERY_GROUPS='(&(mailGroupMember=%s) (&(objectClass=PostfixBookMailAccount)(mailEnabled=TRUE)) )'
  local QUERY_USERS='(&(mail=%s) (&(objectClass=PostfixBookMailAccount)(mailEnabled=TRUE)) )'

  # Given the sender address `%s` from Postfix, query LDAP for accounts that meet the search filter,
  # the `result_attribute` is `mail` + `uid` (`userID`) attributes for login names that are authorized to use that sender address.
  # One of the result values returned must match the login name of the user trying to send mail with that sender address.
  #
  # Filter: Search for accounts that meet any of the following conditions:
  # - Has any attribute (`mail`, `mailAlias`, `mailGroupMember`) with a value of `%s`, AND is of class `PostfixBookMailAccount` with `mailEnabled=TRUE` attribute set.
  # - Has attribute `mailAlias` with value of `%s` AND is of class PostfixBookMailForward
  # - Has the attribute `userID` with value `some.user.id`
  local QUERY_SENDERS='(| (& (|(mail=%s) (mailAlias=%s) (mailGroupMember=%s)) (&(objectClass=PostfixBookMailAccount)(mailEnabled=TRUE)) ) (&(mailAlias=%s)(objectClass=PostfixBookMailForward)) (userID=some.user.id))'

  # NOTE: The remaining queries below have been left as they were instead of rewritten, `mailEnabled` has no associated class requirement, nor does the class requirement ensure `mailEnabled=TRUE`.

  # When using SASLAuthd for login auth (only valid to Postfix in DMS),
  # Postfix will pass on the login username and SASLAuthd will use it's backend to do a lookup.
  # The default filter of DMS (`DMS_SASLAUTHD_LDAP_FILTER`) is used here: `(&(uid=%U)(mailEnabled=TRUE))`.
  # `%U` is only the local-part of the login name: SASLAuthd receives the domain-part (if any) separately and ignores it.
  # As the `uid` (alias: `userID`) is not a mail address, a login name is not required to match the `mail` attribute of
  # the account (nor its local-part), they are distinct.
  # TODO: Docs should better cover this difference, as it does confuse some users of DMS (and past contributors to our tests..).

  # Dovecot looks up a user account by the login name. The default filter of DMS (`DMS_DOVECOT_USERDB_LDAP_FILTER`) is used here too:
  # `(&(objectClass=PostfixBookMailAccount)(uid=%{user | username}))`, where `%{user | username}` is the local-part of the login name.
  # There must be a unique match on `uid` (which there will be as each account is configured via LDIF to use it in their DN).

  local ENV_LDAP_CONFIG=(
    --env DMS_ACCOUNT_PROVISIONER=LDAP

    # Common LDAP ENV:
    # NOTE: `rootfs/usr/local/lib/dms/startup/setup.d/ldap.sh:_setup_ldap()` uses `_replace_by_env_in_file()` to configure settings (stripping `DOVECOT_` / `LDAP_` prefixes):
    --env DMS_LDAP_SERVER_HOST="ldap://${FQDN_LDAP}"
    --env DMS_LDAP_SEARCH_BASE='ou=users,dc=example,dc=test'
    --env DMS_LDAP_START_TLS=no
    # Credentials needed for read access to DMS_LDAP_SEARCH_BASE:
    --env DMS_LDAP_BIND_DN='cn=admin,dc=example,dc=test'
    --env DMS_LDAP_BIND_PW='secret'

    # Postfix SASL auth provider (SASLAuthd instead of default Dovecot provider):
    --env DMS_ENABLE_SASLAUTHD=1
    --env DMS_SASLAUTHD_MECHANISMS=ldap

    # ENV to configure LDAP configs for Dovecot + Postfix:
    # Dovecot:
    --env DMS_DOVECOT_TLS=no

    # Postfix:
    --env DMS_POSTFIX_ALIASES_QUERY_FILTER="${QUERY_ALIASES}"
    --env DMS_POSTFIX_DOMAINS_QUERY_FILTER="${QUERY_DOMAINS}"
    --env DMS_POSTFIX_GROUPS_QUERY_FILTER="${QUERY_GROUPS}"
    --env DMS_POSTFIX_SENDERS_QUERY_FILTER="${QUERY_SENDERS}"
    --env DMS_POSTFIX_USERS_QUERY_FILTER="${QUERY_USERS}"
  )

  # Extra ENV needed to support specific test-cases:
  local ENV_SUPPORT=(
    # Required for openssl commands to be successful:
    # NOTE: snakeoil cert is created (for `docker-mailserver.invalid`) via Debian post-install script for Postfix package.
    # TODO: Use proper TLS cert
    --env DMS_SSL_TYPE='snakeoil'

    # TODO; All below are questionable value to LDAP tests?
    --env DMS_POSTMASTER_ADDRESS="postmaster@${FQDN_LOCALHOST_A}" # TODO: Only required because LDAP accounts use unrelated domain part. FQDN_LOCALHOST_A / ldif files can be adjusted to FQDN_MAIL
    --env DMS_PFLOGSUMM_TRIGGER=logrotate
    --env DMS_REPORT_RECIPIENT=1 # TODO: Invalid value, should be a recipient address (if not default postmaster), remove?
    --env DMS_SPOOF_PROTECTION=1
  )

  export CONTAINER_NAME=${CONTAINER1_NAME}
  local CUSTOM_SETUP_ARGUMENTS=(
    "${ENV_LDAP_CONFIG[@]}"
    "${ENV_SUPPORT[@]}"
    # Verify the certificate of the LDAP server (the CA of the test certificate replaces the trusted CAs):
    --env DMS_LDAP_SERVER_HOST="ldaps://${FQDN_LDAP}"
    --volume "${REPOSITORY_ROOT}/test/fixtures/tls/example.test/with_ca/ecdsa/ca-cert.ecdsa.pem:/etc/ssl/certs/ca-certificates.crt:ro"
    --env DMS_ENABLE_SHARED_MAILBOXES=1
    # Quotas are opt-in with LDAP:
    --env DMS_ENABLE_QUOTAS=1
    # The default mapping extended with the per-account quota (`mailQuota` is in kibibytes) and a smaller grace:
    --env DMS_DOVECOT_USER_ATTRS='mailHomeDirectory=home,mailStorageDirectory=mail,=quota_storage_size=%{ldap:mailQuota | default(0)}k,=quota_storage_grace=1M'

    --env DMS_FQDN="${FQDN_MAIL}"
    --network "${DMS_TEST_NETWORK}"
  )

  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  # Single test-case containers below cannot be defined in a test-case when expanding arrays
  # defined in `setup()`. Those arrays would need to be hoisted up to the top of the file vars.
  # Alternatively for ENV overrides, separate `.env` files could be used. Better options
  # are available once switching to `compose.yaml` in tests.

  export CONTAINER_NAME=${CONTAINER3_NAME}
  # shellcheck disable=SC2016
  local CUSTOM_SETUP_ARGUMENTS=(
    "${ENV_LDAP_CONFIG[@]}"

    # Overrides the credentials above, the password is defined in `05_service-account.ldif`:
    --env DMS_LDAP_BIND_DN='cn=mail-service,dc=example,dc=test'
    --env DMS_LDAP_BIND_PW='p#ss "w'\''r\d %{x} $y'

    --env DMS_DOVECOT_PASSDB_LDAP_BIND=yes
    --env DMS_DOVECOT_PASS_ATTRS='userID=user,userPassword=password'
    --env DMS_DOVECOT_USER_ATTRS='=uid=5000,=gid=5000,=home=/var/mail/%{user | domain | lower}/%{user | username | lower},=mail=maildir:~/Maildir'
    # An empty `query_filter` disables the Postfix LDAP lookup table:
    --env DMS_POSTFIX_DOMAINS_QUERY_FILTER=

    --env DMS_FQDN="custom-config.${DMS_DOMAIN}"
    --network "${DMS_TEST_NETWORK}"
  )
  _init_with_defaults
  # NOTE: `test/config/` has now been duplicated, can move test specific files to host-side `/tmp/docker-mailserver`:
  mv "${TEST_TMP_CONFIG}/ldap/overrides/"*.cf "${TEST_TMP_CONFIG}/"
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  # LDAP provides the accounts, OAuth2 is an additional way to log in. This is like the documented config for an IdP that
  # provides both (`oauth2.md`, but with `mailEnabled` instead of `ak-active`): login with the `mail` attribute, LDAP does
  # not provide the mailbox location.
  docker run --rm -d --name "${CONTAINER5_NAME}" \
    --hostname "auth.${DMS_DOMAIN}" \
    --network "${DMS_TEST_NETWORK}" \
    --volume "${REPOSITORY_ROOT}/test/config/oauth2/Caddyfile:/etc/caddy/Caddyfile:ro" \
    --env OAUTH2_EMAIL="some.user.email@${FQDN_LOCALHOST_A}" \
    caddy:2.7
  _run_until_success_or_timeout 20 bash -c "docker logs ${CONTAINER5_NAME} 2>&1 | grep 'serving initial configuration'"

  export CONTAINER_NAME=${CONTAINER4_NAME}
  local CUSTOM_SETUP_ARGUMENTS=(
    "${ENV_LDAP_CONFIG[@]}"

    # Postfix must use Dovecot for authentication, SASLAuthd does not support OAuth2:
    --env DMS_ENABLE_SASLAUTHD=0

    --env DMS_POSTFIX_DOMAINS_QUERY_FILTER='(mail=*@%s)'
    --env DMS_POSTFIX_USERS_QUERY_FILTER='(&(mail=%s)(mailEnabled=TRUE))'
    --env DMS_POSTFIX_SENDERS_QUERY_FILTER='(mail=%s)'

    --env DMS_DOVECOT_USERDB_LDAP_FILTER='(&(mail=%{user})(mailEnabled=TRUE))'
    --env DMS_DOVECOT_PASSDB_LDAP_BIND=yes
    --env DMS_DOVECOT_PASS_ATTRS='mail=user'
    --env DMS_DOVECOT_USER_ATTRS='=home=/var/mail/%{user | domain}/%{user | username}/home'

    --env DMS_ENABLE_OAUTH2=1
    --env DMS_OAUTH2_INTROSPECTION_URL="http://auth.${DMS_DOMAIN}/userinfo"

    --env DMS_FQDN="oauth2.${DMS_DOMAIN}"
    --network "${DMS_TEST_NETWORK}"
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  # Set default implicit container fallback for helpers:
  export CONTAINER_NAME=${CONTAINER1_NAME}
}

function teardown_file() {
  docker rm -f "${CONTAINER1_NAME}" "${CONTAINER2_NAME}" "${CONTAINER3_NAME}" "${CONTAINER4_NAME}" "${CONTAINER5_NAME}"
  docker network rm "${DMS_TEST_NETWORK}"
}

# Could optionally call `_default_teardown` in test-cases that have specific containers.
# This will otherwise handle it implicitly which is helpful when the test-case hits a failure,
# As failure will bail early missing teardown, which then prevents network cleanup. This way is safer:
function teardown() {
  if [[ -n ${ORIGINAL_PASSWORD_LDIF:-} ]]; then
    docker exec -i "${CONTAINER2_NAME}" ldapmodify -x -H ldap://localhost:389 -D 'cn=admin,dc=example,dc=test' -w secret <<EOF
dn: uid=some.user.id,ou=users,dc=example,dc=test
changetype: modify
replace: userPassword
${ORIGINAL_PASSWORD_LDIF}
EOF
    docker exec "${CONTAINER1_NAME}" doveadm auth cache flush
  fi

  if [[ ${CONTAINER_NAME} != "${CONTAINER1_NAME}" ]] \
  && [[ ${CONTAINER_NAME} != "${CONTAINER2_NAME}" ]] \
  && [[ ${CONTAINER_NAME} != "${CONTAINER3_NAME}" ]] \
  && [[ ${CONTAINER_NAME} != "${CONTAINER4_NAME}" ]]
  then
    _default_teardown
  fi
}

# postfix
# NOTE: Each of the 3 user accounts tested below are defined in separate LDIF config files,
# Those are bundled into the locally built OpenLDAP Dockerfile.
@test "postfix: ldap lookup works correctly" {
  _should_exist_in_ldap_tables "some.user@${FQDN_LOCALHOST_A}"

  # Test email receiving from a other domain then the primary domain of the mailserver
  _should_exist_in_ldap_tables "some.other.user@${FQDN_LOCALHOST_B}"

  # Should not require `userID` / `uid` to match the local part of `mail` (`.ldif` defined settings):
  # REF: https://github.com/docker-mailserver/docker-mailserver/pull/642#issuecomment-313916384
  # NOTE: This account has no `mailAlias` or `mailGroupMember` defined in it's `.ldif`.
  local MAIL_ACCOUNT="some.user.email@${FQDN_LOCALHOST_A}"
  _run_in_container postmap -q "${MAIL_ACCOUNT}" ldap:/etc/postfix/ldap/users.cf
  assert_success
  assert_output "${MAIL_ACCOUNT}"
}

@test "configs with the LDAP password are not readable by all users" {
  _run_in_container_bash 'stat -c "%a %U:%G %n" /etc/dms-settings /etc/saslauthd.conf /etc/postfix/ldap/users.cf'
  assert_success
  assert_line '600 root:root /etc/dms-settings'
  assert_line '600 root:root /etc/saslauthd.conf'
  assert_line '640 root:postfix /etc/postfix/ldap/users.cf'
}

# The other tests with this container cover a certificate that is valid. Here, the host name does not match the certificate:
@test "ldap: an invalid certificate of the LDAP server is rejected" {
  local WRONG_HOST="s|ldaps://${FQDN_LDAP}|ldaps://${CONTAINER2_NAME}|"

  _run_in_container_bash "sed '${WRONG_HOST}' /etc/postfix/ldap/users.cf >/tmp/users.cf"
  assert_success
  _run_in_container postmap -q "some.user@${FQDN_LOCALHOST_A}" ldap:/tmp/users.cf
  assert_failure
  # The certificate is the only reason for the failure:
  _run_in_container sed -i 's|^tls_require_cert = yes|tls_require_cert = no|' /tmp/users.cf
  _run_in_container postmap -q "some.user@${FQDN_LOCALHOST_A}" ldap:/tmp/users.cf
  assert_success

  _run_in_container_bash "mkdir /tmp/saslauthd && sed '${WRONG_HOST}' /etc/saslauthd.conf >/tmp/saslauthd.conf && saslauthd -a ldap -O /tmp/saslauthd.conf -m /tmp/saslauthd"
  assert_success
  _run_in_container testsaslauthd -u some.user -p secret -f /tmp/saslauthd/mux
  assert_failure
  _run_in_container_bash "kill \$(cat /tmp/saslauthd/saslauthd.pid) && sed -i 's|^ldap_tls_check_peer: yes|ldap_tls_check_peer: no|' /tmp/saslauthd.conf"
  assert_success
  _run_in_container_bash "mkdir /tmp/saslauthd-insecure && saslauthd -a ldap -O /tmp/saslauthd.conf -m /tmp/saslauthd-insecure"
  assert_success
  _run_in_container testsaslauthd -u some.user -p secret -f /tmp/saslauthd-insecure/mux
  assert_success
  _run_in_container_bash "kill \$(cat /tmp/saslauthd-insecure/saslauthd.pid)"
  assert_success
}

# Custom LDAP config files support:
@test "postfix: ldap custom config files copied" {
  # Use the test-case specific container from `setup()` (change only applies to test-case):
  export CONTAINER_NAME=${CONTAINER3_NAME}

  local LDAP_CONFIGS_POSTFIX=(
    /etc/postfix/ldap/users.cf
    /etc/postfix/ldap/groups.cf
    /etc/postfix/ldap/aliases.cf
  )

  # The custom config takes precedence over `DMS_LDAP_*` ENV, `DMS_POSTFIX_<KIND>_*` ENV takes precedence over the custom config:
  for LDAP_CONFIG in "${LDAP_CONFIGS_POSTFIX[@]}"; do
    _run_in_container grep -x 'server_host = mail.example.test' "${LDAP_CONFIG}"
    assert_success
  done
  _run_in_container grep '^query_filter = .*(objectClass=PostfixBookMailAccount)' /etc/postfix/ldap/users.cf
  assert_success

  # A config without `query_filter` is not generated, nor is its lookup table configured:
  _run_in_container_bash '[[ ! -e /etc/postfix/ldap/domains.cf ]]'
  assert_success
  _run_in_container postconf -h virtual_mailbox_domains
  assert_success
  assert_output '/etc/postfix/vhost'

  _run_in_container grep '^passdb_ldap_bind = yes$' /etc/dovecot/features.d/auth-ldap.conf
  assert_success
  _run_in_container grep '^    user = %{ldap:userID}$' /etc/dovecot/features.d/auth-ldap.conf
  assert_success
  _run_in_container grep '^    uid = 5000$' /etc/dovecot/features.d/auth-ldap.conf
  assert_success
  _run_in_container grep '^    gid = 5000$' /etc/dovecot/features.d/auth-ldap.conf
  assert_success
  _run_in_container grep '^    home = /var/mail/%{user | domain | lower}/%{user | username | lower}$' /etc/dovecot/features.d/auth-ldap.conf
  assert_success
  _run_in_container grep '^    mail_path = ~/Maildir$' /etc/dovecot/features.d/auth-ldap.conf
  assert_success
  _run_in_container grep '^    password = ' /etc/dovecot/features.d/auth-ldap.conf
  assert_failure
  _run_in_container grep '^    mail = ' /etc/dovecot/features.d/auth-ldap.conf
  assert_failure

  # The file contains the LDAP bind password, so it must not be world-readable:
  _run_in_container stat -c '%a %G' /etc/dovecot/features.d/auth-ldap.conf
  assert_success
  assert_output '640 dovecot'
}

@test "dovecot: ldap authentication bind works" {
  export CONTAINER_NAME=${CONTAINER3_NAME}

  _run_in_container doveconf -n
  assert_success
  assert_output --partial 'bind = yes'

  _run_in_container_bash "doveadm auth test 'some.user@${FQDN_LOCALHOST_A}' secret | grep 'auth succeeded'"
  assert_success

  _run_in_container_bash "doveadm auth test 'some.user@${FQDN_LOCALHOST_A}' wrongpassword | grep 'auth failed'"
  assert_success
}

@test "ldap: bind password with special characters works" {
  export CONTAINER_NAME=${CONTAINER3_NAME}

  # Dovecot looks up the account with the bind credentials:
  _run_in_container doveadm user "some.user@${FQDN_LOCALHOST_A}"
  assert_success

  # `senders.cf` has no custom config in this container, hence it uses `DMS_LDAP_BIND_PW`:
  _run_in_container postmap -q "some.user@${FQDN_LOCALHOST_A}" ldap:/etc/postfix/ldap/senders.cf
  assert_success
  assert_output --partial 'some.user'

  _run_in_container testsaslauthd -u some.user -p secret
  assert_success

  # Scripts source this file:
  # shellcheck disable=SC2016
  _run_in_container_bash 'source /etc/dms-settings && [[ ${DMS_LDAP_BIND_PW} == "$(printenv DMS_LDAP_BIND_PW)" ]]'
  assert_success
}

@test "dovecot: ldap authentication with master account works" {
  export CONTAINER_NAME=${CONTAINER3_NAME}

  _run_in_container doveadm auth test "some.user@${FQDN_LOCALHOST_A}*masterusername" masterpassword
  assert_output --partial 'auth succeeded'

  _run_in_container doveadm auth test "some.user@${FQDN_LOCALHOST_A}*masterusername" wrongpassword
  assert_output --partial 'auth failed'

  # The login user must exist in LDAP:
  _run_in_container doveadm auth test "unknown.user@${FQDN_LOCALHOST_A}*masterusername" masterpassword
  assert_output --partial 'auth failed'
}

@test "dovecot: ldap master account changes are applied by change detection" {
  export CONTAINER_NAME=${CONTAINER3_NAME}

  _run_in_container setup dovecot-master add newmaster newpassword
  assert_success

  _repeat_until_success_or_timeout 20 _exec_in_container_bash \
    "doveadm auth test 'some.user@${FQDN_LOCALHOST_A}*newmaster' newpassword | grep 'auth succeeded'"

  _run_in_container setup dovecot-master del newmaster
  assert_success

  _repeat_until_success_or_timeout 20 _exec_in_container_bash \
    "doveadm auth test 'some.user@${FQDN_LOCALHOST_A}*newmaster' newpassword | grep 'auth failed'"
}

@test "postfix: ldap config overwrites success" {
  local LDAP_SETTINGS_POSTFIX=(
    "server_host = ldaps://${FQDN_LDAP}"
    'start_tls = no'
    'search_base = ou=users,dc=example,dc=test'
    'bind_dn = cn=admin,dc=example,dc=test'
  )

  for LDAP_SETTING in "${LDAP_SETTINGS_POSTFIX[@]}"; do
    _should_have_matching_setting "${LDAP_SETTING}" /etc/postfix/ldap/users.cf
    _should_have_matching_setting "${LDAP_SETTING}" /etc/postfix/ldap/groups.cf
    _should_have_matching_setting "${LDAP_SETTING}" /etc/postfix/ldap/aliases.cf
  done
}

# dovecot
@test "dovecot: ldap imap connection and authentication works" {
  _send_raw_transaction 'transactions/imap/imap-ldap-auth.txt' '-w 1 0.0.0.0 143'
  assert_success
}

@test "dovecot: ldap imap connection and authentication with master account works" {
  export CONTAINER_NAME=${CONTAINER3_NAME}

  _send_raw_transaction 'transactions/imap/imap-ldap-master-account-auth.txt' '-w 1 0.0.0.0 143'
  assert_success
  assert_output --partial 'a1 OK'
}

@test "dovecot: ldap mail delivery works" {
  _should_successfully_deliver_mail_to "some.user@${FQDN_LOCALHOST_A}" "/var/mail/${FQDN_LOCALHOST_A}/some.user/new/"

  # Should support delivering to a local recipient with a different domain (and disjoint mail location):
  # NOTE: Mail is delivered to location defined in `.ldif` (an account config setting, either `mailHomeDirectory` or `mailStorageDirectory`).
  # `some.other.user` has been configured to use a mailbox domain different from it's address domain part, hence the difference here:
  _should_successfully_deliver_mail_to "some.other.user@${FQDN_LOCALHOST_B}" "/var/mail/${FQDN_LOCALHOST_A}/some.other.user/new/"
}

# The account only exists in LDAP, and did not log in before:
@test "oauth2: ldap account receives mail before the first login" {
  export CONTAINER_NAME=${CONTAINER4_NAME}

  _should_successfully_deliver_mail_to "some.user.email@${FQDN_LOCALHOST_A}" "/var/mail/${FQDN_LOCALHOST_A}/some.user.email/new/"

  _run_in_container postmap -q "unknown@${FQDN_LOCALHOST_A}" ldap:/etc/postfix/ldap/users.cf
  assert_failure
}

@test "oauth2: ldap account can log in with a token (IMAP and SMTP)" {
  export CONTAINER_NAME=${CONTAINER4_NAME}
  # `ACCESS_TOKEN` is the token that the Caddy `/userinfo` endpoint accepts:
  local LOGIN="some.user.email@${FQDN_LOCALHOST_A}" ACCESS_TOKEN='DMS_YWNjZXNzX3Rva2Vu'

  local AUTH_METHOD
  for AUTH_METHOD in 'XOAUTH2' 'OAUTHBEARER'; do
    # Opens the mailbox, which requires the lookup of the account in LDAP:
    _run_in_container curl --silent --show-error \
      --login-options "AUTH=${AUTH_METHOD}" --oauth2-bearer "${ACCESS_TOKEN}" --user "${LOGIN}" \
      --url 'imap://localhost:143' -X 'EXAMINE INBOX'
    assert_success
    assert_output --partial 'EXISTS'

    # Spoof protection permits the address of the account as sender:
    _run_in_container curl --silent --show-error \
      --login-options "AUTH=${AUTH_METHOD}" --oauth2-bearer "${ACCESS_TOKEN}" --user "${LOGIN}" \
      --url 'smtp://localhost:587' --mail-from "${LOGIN}" --mail-rcpt "${LOGIN}" --upload-file - <<< 'RFC 5322 content - not important'
    assert_success
    _run_in_container grep "sasl_method=${AUTH_METHOD}, sasl_username=${LOGIN}" /var/log/mail.log
    assert_success
  done

  # The token belongs to another account:
  _run_in_container curl --silent \
    --login-options 'AUTH=XOAUTH2' --oauth2-bearer "${ACCESS_TOKEN}" --user "some.user@${FQDN_LOCALHOST_A}" \
    --url 'imap://localhost:143' -X 'EXAMINE INBOX'
  assert_failure
}

# For mail clients without support for the OAuth2 provider:
@test "oauth2: ldap account can still log in with a password" {
  export CONTAINER_NAME=${CONTAINER4_NAME}
  local LOGIN="some.user.email@${FQDN_LOCALHOST_A}"

  _run_in_container doveadm auth test "${LOGIN}" secret
  assert_output --partial 'auth succeeded'
  _run_in_container doveadm auth test "${LOGIN}" wrongpassword
  assert_output --partial 'auth failed'
}

@test "dovecot: ldap accounts access their mailbox with the vmail UID and GID" {
  # The LDAP entry of this account has the IDs 6000:6000, `/var/mail` is owned by 5000:5000:
  local LOGIN="some.user.id@${FQDN_LOCALHOST_A}"

  _run_in_container doveadm mailbox create -u "${LOGIN}" vmail-test
  assert_success
  _run_in_container doveadm mailbox status -u "${LOGIN}" messages vmail-test
  assert_success

  _run_in_container stat -c '%u:%g' "/var/mail/${FQDN_LOCALHOST_A}/some.user.id"
  assert_output '5000:5000'
}

@test "dovecot: ldap config overwrites success" {
  local LDAP_SETTINGS_DOVECOT=(
    "ldap_uris = ldaps://${FQDN_LDAP}" # ldaps://ldap.example.test
    'ldap_base = ou=users,dc=example,dc=test'
    'ldap_auth_dn = "cn=admin,dc=example,dc=test"'
    'ldap_starttls = no'
    'ldap_version = 3'
    'passdb_ldap_bind = no'
    'passdb_default_password_scheme = SSHA'
  )

  for LDAP_SETTING in "${LDAP_SETTINGS_DOVECOT[@]}"; do
    _should_have_matching_setting "${LDAP_SETTING}" /etc/dovecot/features.d/auth-ldap.conf
  done
}

@test "dovecot: ldap auth cache is enabled" {
  _run_in_container doveconf auth_cache_size auth_cache_ttl auth_cache_negative_ttl
  assert_success
  assert_line 'auth_cache_size = 10M'
  assert_line 'auth_cache_ttl = 5 min'
  assert_line 'auth_cache_negative_ttl = 1 min'
}

# `teardown()` restores the password of `some.user.id`, even when an assertion fails:
@test "dovecot: ldap auth cache honours a changed password and does not hide wrong passwords" {
  local LOGIN="some.user.id@${FQDN_LOCALHOST_A}"
  ORIGINAL_PASSWORD_LDIF=$(docker exec "${CONTAINER2_NAME}" ldapsearch -x -LLL -o ldif_wrap=no -H ldap://localhost:389 \
    -D 'cn=admin,dc=example,dc=test' -w secret -b 'uid=some.user.id,ou=users,dc=example,dc=test' -s base userPassword \
    | grep '^userPassword:')

  function _set_ldap_password() {
    _run_in_container doveadm pw -s SSHA -p "${1}"
    assert_success
    docker exec -i "${CONTAINER2_NAME}" ldapmodify -x -H ldap://localhost:389 -D 'cn=admin,dc=example,dc=test' -w secret <<EOF
dn: uid=some.user.id,ou=users,dc=example,dc=test
changetype: modify
replace: userPassword
userPassword: ${output}
EOF
  }

  _set_ldap_password 'oldpassword'
  _run_in_container doveadm auth cache flush
  assert_success

  # Wrong passwords fail on every attempt, and each one is logged (Fail2Ban reads these lines):
  _run_in_container_bash "grep -c 'Password mismatch' /var/log/mail/mail.log || true"
  local MISMATCHES_BEFORE=${output}
  for _ in 1 2 3; do
    _run_in_container doveadm auth test "${LOGIN}" wrongpassword
    assert_output --partial 'auth failed'
  done
  _repeat_until_success_or_timeout 20 _exec_in_container_bash \
    "[[ \$(grep -c 'Password mismatch' /var/log/mail/mail.log) -eq $((MISMATCHES_BEFORE + 3)) ]]"
  _run_in_container doveadm auth cache flush
  assert_success
  _run_in_container doveadm auth test "${LOGIN}" oldpassword
  assert_output --partial 'auth succeeded'

  # A cached entry does not accept the new password, Dovecot looks it up again. The new password works at once:
  _set_ldap_password 'newpassword'
  _run_in_container doveadm auth test "${LOGIN}" newpassword
  assert_output --partial 'auth succeeded'
  _run_in_container doveadm auth test "${LOGIN}" oldpassword
  assert_output --partial 'auth failed'

  # A cached entry is used until the TTL expires, unless the cache is flushed:
  _set_ldap_password 'oldpassword'
  _run_in_container doveadm auth test "${LOGIN}" newpassword
  assert_output --partial 'auth succeeded'
  _run_in_container doveadm auth cache flush
  assert_success
  _run_in_container doveadm auth test "${LOGIN}" newpassword
  assert_output --partial 'auth failed'
  _run_in_container doveadm auth test "${LOGIN}" oldpassword
  assert_output --partial 'auth succeeded'
}

# Requires ENV `DMS_POSTMASTER_ADDRESS`
# NOTE: Not important to LDAP feature tests?
@test "dovecot: postmaster address" {
  _run_in_container grep "postmaster_address = postmaster@${FQDN_LOCALHOST_A}" /etc/dovecot/dovecot.conf
  assert_success
}

# Quotas are opt-in with LDAP (`DMS_ENABLE_QUOTAS=1`), and only enforce a limit when one is configured (default: unlimited).
@test "dovecot: quota feature is enabled" {
  _file_exists_in_container /etc/dovecot/features.d/quota.conf

  _run_in_container postconf smtpd_recipient_restrictions
  assert_output --partial 'check_policy_service inet:localhost:65265'

  # `setup quota` only applies to the FILE provisioner, there is no quota database for LDAP:
  _run_in_container setup quota set some.user@localhost.localdomain 10M
  assert_failure
  assert_output --partial "only compatible with 'DMS_ACCOUNT_PROVISIONER=FILE'"
  _file_does_not_exist_in_container /tmp/docker-mailserver/dovecot-quotas.cf
}

@test "dovecot: quota limit is read from LDAP" {
  _run_in_container doveadm quota get -u some.user@localhost.localdomain
  assert_success
  # `mailQuota: 10240` (KiB):
  assert_output --regexp 'STORAGE +[0-9]+ +10240'
}

@test "dovecot: account without a quota attribute in LDAP is unlimited" {
  # Without `default`, a missing LDAP attribute would fail the lookup (login and delivery):
  _run_in_container doveadm user "some.user.id@${FQDN_LOCALHOST_A}"
  assert_success
  assert_output --regexp 'quota_storage_size[[:space:]]+0k'

  _run_in_container doveadm quota get -u "some.user.id@${FQDN_LOCALHOST_A}"
  assert_success
  assert_output --regexp 'STORAGE +[0-9]+ +-'
}

@test "dovecot: quota is disabled by default" {
  export CONTAINER_NAME=${CONTAINER3_NAME}

  _file_does_not_exist_in_container /etc/dovecot/features.d/quota.conf
  _run_in_container grep '^DMS_ENABLE_QUOTAS=' /etc/dms-settings
  assert_success
  assert_output --partial "DMS_ENABLE_QUOTAS='0'"

  # Only the explicit ENV enables it (the container with `DMS_ENABLE_QUOTAS=1` has the quota setup):
  export CONTAINER_NAME=${CONTAINER1_NAME}
  _file_exists_in_container /etc/dovecot/features.d/quota.conf
  _run_in_container grep '^DMS_ENABLE_QUOTAS=' /etc/dms-settings
  assert_output --partial "DMS_ENABLE_QUOTAS='1'"
}

@test "postfix: quota policy service rejects mail exceeding the LDAP quota" {
  local USER='some.other.user@localhost.otherdomain'
  local POLICY_REQUEST="printf '%s\n' 'request=smtpd_access_policy' 'protocol_state=RCPT' 'protocol_name=SMTP' 'recipient=${USER}' 'size=3000000' '' | nc -q 1 127.0.0.1 65265"

  _run_in_container_bash "${POLICY_REQUEST}"
  assert_success
  assert_output --partial 'action=DUNNO'

  # Fill the mailbox (limit is 10 MiB) so another 3 MB message no longer fits:
  _run_in_container_bash "{ printf 'From: a@example.test\nTo: ${USER}\nSubject: big\n\n'; head -c 9000000 /dev/zero | tr '\0' 'a' | fold -w 78; } | doveadm save -u ${USER}"
  assert_success

  _run_in_container_bash "${POLICY_REQUEST}"
  assert_success
  assert_output --partial 'action=552 5.2.2 Mailbox is full'

  _run_in_container doveadm expunge -u "${USER}" mailbox INBOX all
  assert_success
}

@test "postfix: quota policy service defers aliases and unknown recipients" {
  # Not a Dovecot user (alias, or unknown), Postfix resolves these later:
  local RECIPIENT
  for RECIPIENT in 'postmaster@localhost.localdomain' 'unknown@localhost.localdomain'; do
    _run_in_container_bash "printf '%s\n' 'request=smtpd_access_policy' 'protocol_state=RCPT' 'protocol_name=SMTP' 'recipient=${RECIPIENT}' 'size=30000000' '' | nc -q 1 127.0.0.1 65265"
    assert_success
    assert_output --partial 'action=DUNNO'
  done
}

@test "saslauthd: sasl ldap authentication works" {
  _run_in_container testsaslauthd -u some.user -p secret
  assert_success
}

# Requires ENV `DMS_PFLOGSUMM_TRIGGER=logrotate`
@test "pflogsumm delivery" {
  # Verify default sender is `mailserver-report` when ENV `DMS_REPORT_SENDER` is unset:
  # NOTE: Mail is sent from Postfix (`DMS_FQDN` used as domain part)
  _run_in_container grep "mailserver-report@${FQDN_MAIL}" /etc/logrotate.d/maillog
  assert_success

  # When `DMS_LOGROTATE_INTERVAL` is unset, the default should be configured as `weekly`:
  _run_in_container grep 'weekly' /etc/logrotate.d/maillog
  assert_success
}

# ATTENTION: Remaining tests must come after "dovecot: ldap mail delivery works" since the below tests would affect the expected count (by delivering extra mail),
# Thus not friendly for running testcases in this file in parallel

# Requires ENV `DMS_SPOOF_PROTECTION=1` for the expected assert_output
@test "spoofing (with LDAP): rejects sender forging" {
  _wait_for_smtp_port_in_container_to_respond dms-test_ldap

  _send_email --expect-rejection \
    --port 465 -tlsc --auth PLAIN \
    --auth-user some.user@localhost.localdomain \
    --auth-password secret \
    --ehlo mail \
    --from ldap@localhost.localdomain \
    --data 'auth/ldap-smtp-auth-spoofed.txt'
  assert_failure
  assert_output --partial 'Sender address rejected: not owned by user'
}

@test "spoofing (with LDAP): accepts sending as alias" {
  _send_email \
    --port 465 -tlsc --auth PLAIN \
    --auth-user some.user@localhost.localdomain \
    --auth-password secret \
    --ehlo mail \
    --from postmaster@localhost.localdomain \
    --to some.user@localhost.localdomain \
    --data 'auth/ldap-smtp-auth-spoofed-alias.txt'
  assert_output --partial 'End data with'
}

@test "saslauthd: ldap smtp authentication" {
  _send_email --expect-rejection \
    --auth PLAIN \
    --auth-user some.user@localhost.localdomain \
    --auth-password wrongpassword \
    --quit-after AUTH
  assert_failure
  assert_output --partial 'Host did not advertise authentication'

  _send_email \
    --port 465 -tlsc \
    --auth LOGIN \
    --auth-user some.user@localhost.localdomain \
    --auth-password secret \
    --quit-after AUTH
  assert_output --partial 'Authentication successful'

  _send_email \
    --port 587 -tls \
    --auth PLAIN \
    --auth-user some.user@localhost.localdomain \
    --auth-password secret \
    --quit-after AUTH
  assert_success
  assert_output --partial 'Authentication successful'
}

#
# Test helper methods:
#

function _should_exist_in_ldap_tables() {
  local MAIL_ACCOUNT=${1:?Mail account is required}
  local DOMAIN_PART="${MAIL_ACCOUNT#*@}"

  # Each LDAP config file sets `query_filter` to lookup a key in LDAP (values defined in `.ldif` test files)
  # `mail` (ldap/users.cf), `mailAlias` (ldap/aliases.cf), `mailGroupMember` (ldap/groups.cf)
  # `postmap` is queried with the mail account address, and the LDAP service should respond with
  # `result_attribute` which is the LDAP `mail` value (should match what we'r'e querying `postmap` with)

  _run_in_container postmap -q "${MAIL_ACCOUNT}" ldap:/etc/postfix/ldap/users.cf
  assert_success
  assert_output "${MAIL_ACCOUNT}"

  # Check which account has the `postmaster` virtual alias:
  _run_in_container postmap -q "postmaster@${DOMAIN_PART}" ldap:/etc/postfix/ldap/aliases.cf
  assert_success
  assert_output "${MAIL_ACCOUNT}"

  _run_in_container postmap -q "employees@${DOMAIN_PART}" ldap:/etc/postfix/ldap/groups.cf
  assert_success
  assert_output "${MAIL_ACCOUNT}"
}

# NOTE: `test-email.txt` is only used for these two LDAP tests with `sendmail` command.
# The file excludes sender/recipient addresses, thus not usable with `_send_email()` helper (`nc` command)?
# TODO: Could probably adapt?
function _should_successfully_deliver_mail_to() {
  local SENDER_ADDRESS='user@external.tld'
  local RECIPIENT_ADDRESS=${1:?Recipient address is required}
  local MAIL_STORAGE_RECIPIENT=${2:?Recipient storage location is required}
  local MAIL_TEMPLATE='/tmp/docker-mailserver-test/emails/test-email.txt'

  _run_in_container_bash "sendmail -f ${SENDER_ADDRESS} ${RECIPIENT_ADDRESS} < ${MAIL_TEMPLATE}"
  _wait_for_empty_mail_queue_in_container

  _run_in_container grep -R 'This is a test mail.' "${MAIL_STORAGE_RECIPIENT}"
  assert_success
  _should_output_number_of_lines 1

  # NOTE: Prevents compatibility for running testcases in parallel (for same container) when the count could become racey:
  _count_files_in_directory_in_container "${MAIL_STORAGE_RECIPIENT}" 1
}

# Config files retain their original white-space between key and value,
# it is reduced to ` = ` for comparison with the expected `key = value` setting.
function _should_have_matching_setting() {
  local KEY_VALUE=${1:?Expected setting is required}
  local CONFIG_FILE=${2:?Config file is required}
  local KEY=${KEY_VALUE%% =*}

  _run_in_container_bash "grep -E '^${KEY}[[:space:]]*=' '${CONFIG_FILE}' | sed -E 's/[[:space:]]*=[[:space:]]*/ = /'"
  assert_success
  assert_output "${KEY_VALUE}"
}

@test "dovecot: shared mailboxes with LDAP" {
  export CONTAINER_NAME=${CONTAINER1_NAME}
  # With LDAP, the `setup share` commands query Dovecot, which can fail while the change detection reloads it:
  _wait_until_change_detection_event_completes
  _run_in_container supervisorctl stop changedetector
  assert_success

  # LDAP logins need not contain the domain, the owner's home is its mail location:
  _run_in_container grep -E '^\s*mail_path\s*=\s*%\{owner_home\}$' /etc/dovecot/features.d/shared-mailboxes.conf
  assert_success

  _run_in_container setup share add nobody.here INBOX some.user
  assert_failure
  assert_output --partial "'nobody.here' does not exist"
  _run_in_container setup share add some.user INBOX some.other.user
  assert_success
  # Addresses are stored as the Dovecot username:
  _run_in_container setup share add "some.user@${FQDN_LOCALHOST_A}" Sent "some.other.user@${FQDN_LOCALHOST_B}" lookup
  assert_success
  _run_in_container setup share list some.user
  assert_success
  assert_output --partial '* some.user INBOX -> some.other.user: lookup read write-seen'
  assert_output --partial '* some.user Sent -> some.other.user: lookup'
  # The address also works for listing and deleting:
  _run_in_container setup share list "some.user@${FQDN_LOCALHOST_A}"
  assert_success
  assert_output --partial '* some.user Sent -> some.other.user: lookup'
  _run_in_container setup share del "some.user@${FQDN_LOCALHOST_A}" Sent "some.other.user@${FQDN_LOCALHOST_B}"
  assert_success
  _run_in_container setup share list some.user
  assert_success
  refute_output --partial 'Sent'
  # An account that is unknown to LDAP (e.g. already deleted) can still be removed:
  _run_in_container_bash "echo 'gone.user@${FQDN_LOCALHOST_A}|INBOX|some.user|lookup' >>/tmp/docker-mailserver/dovecot-shares.cf"
  assert_success
  _run_in_container setup share del "gone.user@${FQDN_LOCALHOST_A}" INBOX some.user
  assert_success
  # Field separators must not end up in the config:
  _run_in_container setup share add 'some.user|x' INBOX some.other.user
  assert_failure
  assert_output --partial "Invalid account name 'some.user|x'"
  _run_in_container_bash "doveadm save -u some.user -m INBOX < /tmp/docker-mailserver-test/emails/test-email.txt"
  assert_success

  _run_in_container supervisorctl start changedetector
  assert_success
  _wait_until_change_detection_event_completes
  _repeat_until_success_or_timeout 20 _exec_in_container_bash \
    "doveadm acl get -u some.user INBOX | grep -F 'user=some.other.user'"
  _run_until_success_or_timeout 20 _exec_in_container doveadm mailbox list -u some.other.user
  assert_line 'shared/some.user'
  _run_until_success_or_timeout 20 _exec_in_container doveadm -f flow mailbox status -u some.other.user messages shared/some.user/INBOX
  assert_output --regexp '^shared/some.user/INBOX messages=[1-9][0-9]*$'

  _run_in_container setup share del some.user INBOX some.other.user
  assert_success
  _wait_until_change_detection_event_completes
  _run_until_success_or_timeout 20 _exec_in_container doveadm mailbox list -u some.other.user
  refute_output --partial 'shared/'

  _run_in_container supervisorctl stop changedetector
  assert_success

  # The username can also be the address (the passdb field `user`), then the local part is stored as the address:
  _run_in_container_bash "sed -i 's|user = %{ldap:uid}|user = %{ldap:mail}|' /etc/dovecot/features.d/auth-ldap.conf && doveadm reload"
  assert_success
  _repeat_until_success_or_timeout 20 _exec_in_container_bash "doveadm auth lookup some.user | grep -F 'some.user@'"
  _run_in_container setup share add some.user INBOX some.other.user
  assert_success
  _run_in_container setup share list some.user
  assert_success
  assert_output --partial "* some.user@${FQDN_LOCALHOST_A} INBOX -> some.other.user@${FQDN_LOCALHOST_B}: lookup read write-seen"
  _run_in_container setup share del some.user INBOX some.other.user
  assert_success
  _run_in_container supervisorctl start changedetector
  assert_success
}
