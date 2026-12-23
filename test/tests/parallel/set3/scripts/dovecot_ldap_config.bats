load "${REPOSITORY_ROOT}/test/helper/common"

source "${REPOSITORY_ROOT}/rootfs/usr/local/lib/dms/helpers/log.sh"
source "${REPOSITORY_ROOT}/rootfs/usr/local/lib/dms/helpers/utils.sh"
source "${REPOSITORY_ROOT}/rootfs/usr/local/lib/dms/startup/setup.d/ldap.sh"

BATS_TEST_NAME_PREFIX='[Dovecot LDAP config] '

function setup() {
  TMP_CONFIG_FILE=$(mktemp)
  cp "${REPOSITORY_ROOT}/rootfs/etc/dovecot/features/auth-ldap.conf" "${TMP_CONFIG_FILE}"
}

function teardown() {
  rm -f "${TMP_CONFIG_FILE}"
}

@test "converts LDAP attribute mappings to Dovecot fields" {
  run _dovecot_ldap_attrs_to_fields \
    'userPrincipalName=user,=uid=5000,=gid=5000,=home=/var/mail/%{user | domain | lower}/%{user | username | lower},=mail=maildir:~/Maildir'
  assert_success
  assert_output --partial 'user = %{ldap:userPrincipalName}'
  assert_output --partial 'uid = 5000'
  assert_output --partial 'gid = 5000'
  assert_output --partial 'home = /var/mail/%{user | domain | lower}/%{user | username | lower}'
  assert_output --partial 'mail_path = ~/Maildir'
}

@test "replaces the passdb fields block" {
  run _dovecot_ldap_replace_fields \
    '    # DOVECOT_PASSDB_FIELDS' \
    'userPrincipalName=user,userPassword=password' \
    "${TMP_CONFIG_FILE}"
  assert_success

  run grep -E '^    user = %\{ldap:userPrincipalName\}$' "${TMP_CONFIG_FILE}"
  assert_success
  run grep -E '^    password = %\{ldap:userPassword\}$' "${TMP_CONFIG_FILE}"
  assert_success
  run grep -E '^    user = %\{ldap:uniqueIdentifier\}$' "${TMP_CONFIG_FILE}"
  assert_failure
}

@test "supports authentication binds without a password field" {
  run _dovecot_ldap_replace_fields \
    '    # DOVECOT_PASSDB_FIELDS' \
    'userPrincipalName=user,userPassword=password' \
    "${TMP_CONFIG_FILE}" \
    yes
  assert_success

  run grep -E '^    password = ' "${TMP_CONFIG_FILE}"
  assert_failure
}

@test "configures authentication binds without custom passdb attributes" {
  export DOVECOT_AUTH_BIND=yes
  unset DOVECOT_PASSDB_LDAP_BIND DOVECOT_PASS_ATTRS
  export DOVECOT_PASSDB_LDAP_BIND="${DOVECOT_PASSDB_LDAP_BIND:=${DOVECOT_AUTH_BIND:=no}}"

  run _replace_by_env_in_file 'DOVECOT_' "${TMP_CONFIG_FILE}"
  assert_success

  run sed -i '/^    password = /d' "${TMP_CONFIG_FILE}"
  assert_success

  run grep -E '^passdb_ldap_bind = yes$' "${TMP_CONFIG_FILE}"
  assert_success
  run grep -E '^    user = %\{ldap:uniqueIdentifier\}$' "${TMP_CONFIG_FILE}"
  assert_success
  run grep -E '^    password = ' "${TMP_CONFIG_FILE}"
  assert_failure
}

@test "quotes literal values" {
  export DOVECOT_LDAP_AUTH_DN_PASSWORD
  DOVECOT_LDAP_AUTH_DN_PASSWORD=$(_quote_for_dovecot ' a#b "c" \d %{e} %f & ')

  run _replace_by_env_in_file 'DOVECOT_' "${TMP_CONFIG_FILE}"
  assert_success

  run grep '^ldap_auth_dn_password ' "${TMP_CONFIG_FILE}"
  assert_output 'ldap_auth_dn_password = " a#b \"c\" \\d %%{e} %f & "'

  run _quote_for_dovecot ''
  assert_success
  refute_output
}

@test "warns when the mailbox UID or GID differs from DMS_VMAIL_UID / DMS_VMAIL_GID" {
  DMS_VMAIL_UID=5000
  DMS_VMAIL_GID=5000

  run _dovecot_ldap_check_userdb_ids "${TMP_CONFIG_FILE}"
  assert_success
  refute_output

  run _dovecot_ldap_replace_fields '    # DOVECOT_USERDB_FIELDS' '=uid=5000,=gid=5000,homeDirectory=home' "${TMP_CONFIG_FILE}"
  assert_success
  run _dovecot_ldap_check_userdb_ids "${TMP_CONFIG_FILE}"
  refute_output

  # A fixed value is not safe either when it differs:
  DMS_VMAIL_GID=9042
  run _dovecot_ldap_check_userdb_ids "${TMP_CONFIG_FILE}"
  assert_success
  assert_output --partial "'DOVECOT_USER_ATTRS' sets 'uid' or 'gid' to other values than 'DMS_VMAIL_UID' and 'DMS_VMAIL_GID' (5000:9042)"
  DMS_VMAIL_GID=5000

  cp "${REPOSITORY_ROOT}/rootfs/etc/dovecot/features/auth-ldap.conf" "${TMP_CONFIG_FILE}"
  run _dovecot_ldap_replace_fields '    # DOVECOT_USERDB_FIELDS' 'uidNumber=uid,homeDirectory=home' "${TMP_CONFIG_FILE}"
  assert_success
  run _dovecot_ldap_check_userdb_ids "${TMP_CONFIG_FILE}"
  assert_success
  assert_output --partial "'DOVECOT_USER_ATTRS' sets 'uid' or 'gid'"
}
