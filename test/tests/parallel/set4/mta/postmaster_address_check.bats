load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

# https://github.com/docker-mailserver/docker-mailserver/issues/3769
BATS_TEST_NAME_PREFIX='[SMTP] (postmaster address check) '
CONTAINER_NAME='dms-test_postmaster-address-check'

function setup_file() {
  _init_with_defaults

  # Its `/^postmaster@/` rule is an alias for every postmaster address:
  rm "${TEST_TMP_CONFIG}/postfix-regexp.cf"
  # DMS manages the domain of the default `DMS_POSTMASTER_ADDRESS` (`postmaster@example.test`), but not the address itself:
  echo 'admin@example.test user1@localhost.localdomain' >>"${TEST_TMP_CONFIG}/postfix-virtual.cf"

  _common_container_setup
}

function teardown_file() { _default_teardown ; }

# Runs the check again in the running container
#
# @param ${1} = value for `DMS_POSTMASTER_ADDRESS`
# @param ${2} = commands to run before the check [OPTIONAL]
function _run_check() {
  _run_in_container_bash "
    source /usr/local/lib/dms/helpers/index.sh
    source /usr/local/lib/dms/startup/setup.d/postfix.sh
    source /etc/dms-settings
    DMS_POSTMASTER_ADDRESS='${1}'
    ${2:-}
    _check_postmaster_address
  "
  assert_success
}

@test "warns at startup when the default address does not exist" {
  run docker logs "${CONTAINER_NAME}"
  assert_success
  assert_output --partial "There is no account or alias for DMS_POSTMASTER_ADDRESS ('postmaster@example.test')"
}

@test "warns for a missing address on any managed domain" {
  _run_check 'Missing@LocalHost.localdomain'
  assert_output --partial "There is no account or alias for DMS_POSTMASTER_ADDRESS ('Missing@LocalHost.localdomain')"
}

@test "does not warn when the address exists" {
  # Account, account with different case and a tag, alias, catch-all alias:
  local ADDRESS
  for ADDRESS in 'user1@localhost.localdomain' 'User1+dms@localhost.localdomain' 'admin@example.test' 'any@localdomain2.com'; do
    _run_check "${ADDRESS}"
    refute_output --partial 'There is no account or alias'
  done
}

@test "only accepts an alias without a domain for 'myorigin'" {
  _run_check 'postmaster@example.test' "echo 'postmaster user1@localhost.localdomain' >>/etc/postfix/virtual"
  assert_output --partial 'There is no account or alias'

  _run_check 'postmaster@example.test' "postconf 'myorigin = example.test'"
  refute_output --partial 'There is no account or alias'

  _run_in_container_bash "postconf -X myorigin && sed -i '/^postmaster /d' /etc/postfix/virtual"
  assert_success
}

@test "does not warn when the address cannot be checked" {
  # Domain of another server, domain for local delivery:
  local ADDRESS
  for ADDRESS in 'postmaster@external.tld' 'postmaster@mail.example.test'; do
    _run_check "${ADDRESS}" 'echo mail.example.test >>/etc/postfix/vhost'
    refute_output --partial 'There is no account or alias'
  done

  local SETTING
  for SETTING in 'DMS_ACCOUNT_PROVISIONER=LDAP' 'DMS_SMTP_ONLY=1' 'DMS_POSTFIX_DAGENT=lmtp:inet:dovecot:24'; do
    _run_check 'postmaster@example.test' "${SETTING}"
    refute_output --partial 'There is no account or alias'
  done

  # Lookup table with an error, lookup table that needs a service:
  local TABLE
  for TABLE in 'texthash:/missing' 'proxy:texthash:/etc/postfix/virtual'; do
    _run_check 'postmaster@example.test' "postconf 'virtual_alias_maps = ${TABLE}'"
    refute_output --partial 'There is no account or alias'
  done
}
