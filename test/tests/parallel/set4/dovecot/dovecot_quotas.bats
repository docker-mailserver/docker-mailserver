load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/change-detection"
load "${REPOSITORY_ROOT}/test/helper/setup"

# upstream default: 10 240 000
# https://www.postfix.org/postconf.5.html#message_size_limit
# > The maximal size in bytes of a message, including envelope information.
# > The value cannot exceed LONG_MAX (typically, a 32-bit or 64-bit signed integer).
# > Note: Be careful when making changes. Excessively small values will result in the loss of non-delivery notifications, when a bounce message size exceeds the local or remote MTA's message size limit.

# upstream default: 51 200 000
# https://www.postfix.org/postconf.5.html#mailbox_size_limit
# > The maximal size of any local(8) individual mailbox or maildir file, or zero (no limit).
# > In fact, this limits the size of any file that is written to upon local delivery, including files written by external commands that are executed by the local(8) delivery agent.
# > The value cannot exceed LONG_MAX (typically, a 32-bit or 64-bit signed integer).
# > This limit must not be smaller than the message size limit.

# upstream default: 51 200 000
# https://www.postfix.org/postconf.5.html#virtual_mailbox_limit
# > The maximal size in bytes of an individual virtual(8) mailbox or maildir file, or zero (no limit).
# > This parameter is specific to the virtual(8) delivery agent.
# > It does not apply when mail is delivered with a different mail delivery program.

BATS_TEST_NAME_PREFIX='[Dovecot Quotas] '
CONTAINER_NAME='dms-test_dovecot-quotas'

function setup_file() {
  _init_with_defaults

  local CONTAINER_ARGS_ENV_CUSTOM=(
    --env DMS_ENABLE_QUOTAS=1
    --env DMS_POSTFIX_MAILBOX_SIZE_LIMIT=4096000
    --env DMS_POSTFIX_MESSAGE_SIZE_LIMIT=2048000
    --env DMS_TRUSTED_NETWORKS=host
  )
  _common_container_setup 'CONTAINER_ARGS_ENV_CUSTOM'
}

function teardown_file() { _default_teardown ; }

@test 'should only support setting quota for a valid account' {
  # Prepare
  _add_mail_account_then_wait_until_ready 'quota_user@domain.tld'

  # Actual tests
  _run_in_container setup quota set quota_user 50M
  assert_failure

  _run_in_container setup quota set username@fulldomain 50M
  assert_failure

  _run_in_container setup quota set quota_user@domain.tld 50M
  assert_success

  # Cleanup
  _run_in_container setup email del -y quota_user@domain.tld
  assert_success
}

@test 'should only allow valid units as quota size' {
  # Prepare
  _add_mail_account_then_wait_until_ready 'quota_user@domain.tld'

  # Actual tests
  _run_in_container setup quota set quota_user@domain.tld 26GIGOTS
  assert_failure
  _run_in_container setup quota set quota_user@domain.tld 123
  assert_failure
  _run_in_container setup quota set quota_user@domain.tld M
  assert_failure
  _run_in_container setup quota set quota_user@domain.tld -60M
  assert_failure


  _run_in_container setup quota set quota_user@domain.tld 10B
  assert_success
  _run_in_container setup quota set quota_user@domain.tld 10k
  assert_success
  _run_in_container setup quota set quota_user@domain.tld 10M
  assert_success
  _run_in_container setup quota set quota_user@domain.tld 10G
  assert_success
  _run_in_container setup quota set quota_user@domain.tld 10T
  assert_success

  # Cleanup
  _run_in_container setup email del -y quota_user@domain.tld
  assert_success
}

@test 'should only support removing quota from a valid account' {
  # Prepare
  _add_mail_account_then_wait_until_ready 'quota_user@domain.tld'

  # Actual tests
  _run_in_container setup quota del uota_user@domain.tld
  assert_failure
  _run_in_container setup quota del quota_user
  assert_failure
  _run_in_container setup quota del dontknowyou@domain.tld
  assert_failure

  _run_in_container setup quota set quota_user@domain.tld 10T
  assert_success
  _run_in_container setup quota del quota_user@domain.tld
  assert_success
  _run_in_container grep -i 'quota_user@domain.tld' /tmp/docker-mailserver/dovecot-quotas.cf
  assert_failure

  # Cleanup
  _run_in_container setup email del -y quota_user@domain.tld
  assert_success
}

@test 'should not error when there is no quota to remove for an account' {
  # Prepare
  _add_mail_account_then_wait_until_ready 'quota_user@domain.tld'

  # Actual tests
  _run_in_container grep -i 'quota_user@domain.tld' /tmp/docker-mailserver/dovecot-quotas.cf
  assert_failure

  _run_in_container setup quota del quota_user@domain.tld
  assert_success
  _run_in_container setup quota del quota_user@domain.tld
  assert_success

  # Cleanup
  _run_in_container setup email del -y quota_user@domain.tld
  assert_success
}

@test 'should have configured Postfix to use the Dovecot quota-status service' {
  _run_in_container postconf
  assert_success
  assert_output --partial 'check_policy_service inet:localhost:65265'
}

@test 'should defer quota checks for aliases to external addresses' {
  _run_in_container doveconf -h quota_status_success
  assert_output 'DUNNO'

  _run_in_container doveconf -h quota_status_nouser
  assert_output 'DUNNO'

  _run_in_container doveconf -h quota_status_overquota
  assert_output '552 5.2.2 Mailbox is full'

  _run_in_container_bash "printf '%s\n' 'request=smtpd_access_policy' 'protocol_state=RCPT' 'protocol_name=SMTP' 'recipient=alias2@localhost.localdomain' '' | nc -q 1 127.0.0.1 65265"
  assert_success
  assert_output --partial 'action=DUNNO'
}

# The mail is smaller than `quota_mail_size` (2M), but larger than the quota (1M) plus its grace (10%).
# Without a response from Dovecot, Postfix would accept the mail and send a bounce later:
@test 'should reject a message that is larger than the quota of an account' {
  _add_mail_account_then_wait_until_ready 'quota_user@domain.tld'
  _run_in_container setup quota set quota_user@domain.tld 1M
  assert_success
  run _repeat_until_success_or_timeout 20 _exec_in_container_bash "doveadm -f flow quota get -u 'quota_user@domain.tld' | grep -o 'Type=STORAGE Value=0 Limit=1024'"
  assert_success

  _run_in_container_bash "printf '%s\n' 'request=smtpd_access_policy' 'protocol_state=RCPT' 'protocol_name=SMTP' 'recipient=quota_user@domain.tld' 'size=1500000' '' | nc -q 1 127.0.0.1 65265"
  assert_success
  assert_output --partial 'action=552 5.2.2 Mailbox is full'

  # Cleanup
  _run_in_container setup email del -y quota_user@domain.tld
  assert_success
}

# The enabled feature is read from `features.d/` before `conf.d/`, so the file name of a user supplied file does not matter:
@test 'should let a user supplied config in conf.d override the quota feature' {
  _run_in_container doveconf -h quota_storage_grace
  assert_output '10M'

  _run_in_container_bash "echo 'quota_storage_grace = 1M' >/etc/dovecot/conf.d/90-override.conf"
  assert_success

  _run_in_container doveconf -h quota_storage_grace
  assert_output '1M'

  # Cleanup
  _run_in_container rm /etc/dovecot/conf.d/90-override.conf
  assert_success
}

@test '(ENV DMS_POSTFIX_MAILBOX_SIZE_LIMIT) should be configured for both Postfix and Dovecot' {
  _run_in_container postconf -h mailbox_size_limit
  assert_output 4096000

  # Dovecot mailbox is sized by `virtual_mailbox_size` from Postfix:
  _run_in_container postconf -h virtual_mailbox_limit
  assert_output 4096000

  # Quota support:
  _run_in_container doveconf -h quota_storage_size
  # Global default storage limit quota for each mailbox 4 MiB:
  assert_output '4M'

  # Sizes are equivalent - Bytes to MiB (rounded):
  run numfmt --to=iec --format '%.0f' 4096000
  assert_output '4M'
}

@test '(ENV DMS_POSTFIX_MESSAGE_SIZE_LIMIT) should be configured for both Postfix and Dovecot' {
  _run_in_container postconf -h message_size_limit
  assert_output 2048000

  _run_in_container doveconf -h quota_mail_size
  assert_output '2M'

  # Sizes are equivalent - Bytes to MiB (rounded):
  run numfmt --to=iec --format '%.0f' 2048000
  assert_output '2M'
}

@test 'Deleting an mailbox account should also remove that account from dovecot-quotas.cf' {
  _add_mail_account_then_wait_until_ready 'quserremoved@domain.tld'

  _run_in_container setup quota set quserremoved@domain.tld 12M
  assert_success

  _run_in_container cat '/tmp/docker-mailserver/dovecot-quotas.cf'
  assert_success
  assert_output 'quserremoved@domain.tld:12M'

  _run_in_container setup email del -y quserremoved@domain.tld
  assert_success

  _run_in_container cat /tmp/docker-mailserver/dovecot-quotas.cf
  assert_success
  refute_output --partial 'quserremoved@domain.tld:12M'
}

@test 'Dovecot should acknowledge quota configured for accounts' {
  # sed -nE 's/.*STORAGE.*Limit=([0-9]+).*/\1/p' | numfmt --from-unit=1024 --to=iec --format '%.0f'
  local CMD_GET_QUOTA="doveadm -f flow quota get -u 'user1@localhost.localdomain'"

  # 4M == 4096 kiB (numfmt --to-unit=1024 --from=iec 4M)
  _run_in_container_bash "${CMD_GET_QUOTA}"
  assert_line --partial 'Type=STORAGE Value=0 Limit=4096'

  # Setting a new limit for the user:
  _run_in_container setup quota set 'user1@localhost.localdomain' 5G
  assert_success
  # 5G == 5242880 kiB (numfmt --to-unit=1024 --from=iec 5G)
  run _repeat_until_success_or_timeout 20 _exec_in_container_bash "${CMD_GET_QUOTA} | grep -o 'Type=STORAGE Value=0 Limit=5242880'"
  assert_success
  # A single delivery may exceed the limit by 10%:
  _run_in_container grep '^user1@localhost.localdomain:' /etc/dovecot/userdb
  assert_output --partial 'userdb_quota_storage_size=5G userdb_quota_storage_grace=536870912B'

  # Deleting quota resets it to default global quota limit (`quota_storage_size`):
  _run_in_container setup quota del 'user1@localhost.localdomain'
  assert_success
  run _repeat_until_success_or_timeout 20 _exec_in_container_bash "${CMD_GET_QUOTA} | grep -o 'Type=STORAGE Value=0 Limit=4096'"
  assert_success
}

@test 'quota should not apply to an account with an address that is only part of the configured address' {
  _add_mail_account_then_wait_until_ready 'jimbob@otherdomain.tld'
  _add_mail_account_then_wait_until_ready 'bob@otherdomain.tld'

  _run_in_container setup quota set jimbob@otherdomain.tld 50M
  assert_success
  run _repeat_until_success_or_timeout 20 _exec_in_container_bash "doveadm -f flow quota get -u 'jimbob@otherdomain.tld' | grep -o 'Type=STORAGE Value=0 Limit=51200'"
  assert_success

  # Still the default limit:
  run _repeat_until_success_or_timeout 20 _exec_in_container_bash "doveadm -f flow quota get -u 'bob@otherdomain.tld' | grep -o 'Type=STORAGE Value=0 Limit=4096'"
  assert_success

  # Cleanup
  _run_in_container setup email del -y jimbob@otherdomain.tld
  assert_success
  _run_in_container setup email del -y bob@otherdomain.tld
  assert_success
}

@test 'should receive a warning mail from Dovecot when quota is exceeded' {
  # Prepare
  _add_mail_account_then_wait_until_ready 'quotauser@otherdomain.tld'

  # Actual tests
  _run_in_container setup quota set quotauser@otherdomain.tld 10k
  assert_success

  # wait until quota has been updated
  run _repeat_until_success_or_timeout 20 _exec_in_container_bash "doveadm -f flow quota get -u 'quotauser@otherdomain.tld' | grep -o 'Type=STORAGE Value=0 Limit=10'"
  assert_success

  # Postfix and Dovecot have been reloaded
  _wait_until_change_detection_event_completes

  # send a big email
  _send_email --to 'quotauser@otherdomain.tld' --data 'quota-exceeded.txt'
  # check for quota warn message existence
  run _repeat_until_success_or_timeout 20 _exec_in_container grep -R 'Subject: quota warning' /var/mail/otherdomain.tld/quotauser/new/
  assert_success

  # Send more only after the first one was delivered: Dovecot does not count mails against each other that it delivers at the same time
  _send_email --to 'quotauser@otherdomain.tld' --data 'quota-exceeded.txt'
  _send_email --to 'quotauser@otherdomain.tld' --data 'quota-exceeded.txt'

  run _repeat_until_success_or_timeout 20 sh -c "docker logs ${CONTAINER_NAME} | grep 'Quota exceeded (mailbox for user is full)'"
  assert_success

  # ensure only the first big message and the warn message are present (other messages are rejected: mailbox is full)
  _run_in_container sh -c 'ls /var/mail/otherdomain.tld/quotauser/new/ | wc -l'
  assert_success
  assert_output "2"

  # Cleanup
  _run_in_container setup email del -y quotauser@otherdomain.tld
  assert_success
}

@test 'quota-warning should deliver a clear message for percentage and "below" thresholds' {
  _add_mail_account_then_wait_until_ready 'warnuser@otherdomain.tld'
  local MAILDIR='/var/mail/otherdomain.tld/warnuser/new'

  _run_in_container /usr/local/bin/quota-warning 80 warnuser@otherdomain.tld
  assert_success
  _run_in_container_bash "grep -rh 'Your mailbox is now 80% full.' '${MAILDIR}'"
  assert_success

  _run_in_container /usr/local/bin/quota-warning below warnuser@otherdomain.tld
  assert_success
  _run_in_container_bash "grep -rh 'Your mailbox is below its quota again' '${MAILDIR}'"
  assert_success
  _run_in_container_bash "grep -rh 'below% full' '${MAILDIR}'"
  assert_failure

  _run_in_container /usr/local/bin/quota-warning bogus warnuser@otherdomain.tld
  assert_failure
  assert_output --partial "Unsupported threshold 'bogus'"
  _run_in_container_bash "ls '${MAILDIR}' | wc -l"
  assert_success
  assert_output '2'

  _run_in_container setup email del -y warnuser@otherdomain.tld
  assert_success
}

# The dummy account for an alias must use the password of the recipient account,
# not of another account with an address that only contains the address of the recipient:
@test 'alias dummy account should use the password of exactly the aliased account' {
  _add_mail_account_then_wait_until_ready 'jimbob@otherdomain.tld' 'jimbob_password'
  _add_mail_account_then_wait_until_ready 'bob@otherdomain.tld' 'bob_password'
  _run_in_container setup alias add sales@otherdomain.tld bob@otherdomain.tld
  assert_success
  _repeat_until_success_or_timeout 30 _exec_in_container grep '^sales@otherdomain.tld:' /etc/dovecot/userdb

  # Retried, as `doveadm` can fail during the Dovecot reload:
  _repeat_until_success_or_timeout 20 _exec_in_container_bash \
    "doveadm auth test sales@otherdomain.tld jimbob_password | grep 'auth failed'"
  _repeat_until_success_or_timeout 20 _exec_in_container_bash \
    "doveadm auth test sales@otherdomain.tld bob_password | grep 'auth succeeded'"

  _run_in_container setup email del -y jimbob@otherdomain.tld
  assert_success
  _run_in_container setup email del -y bob@otherdomain.tld
  assert_success
}

@test 'quota of an account should also apply to mail for its aliases' {
  _add_mail_account_then_wait_until_ready 'aliasquota@otherdomain.tld'
  _run_in_container setup quota set aliasquota@otherdomain.tld 10k
  assert_success
  _run_in_container setup alias add orders@otherdomain.tld aliasquota@otherdomain.tld
  assert_success
  # Postfix ignores the case of an alias and its recipients, Dovecot looks up accounts in lower case:
  _run_in_container setup alias add Office@otherdomain.tld AliasQuota@otherdomain.tld
  assert_success
  # An account that forwards its mail and keeps a copy is also an alias, but needs only one entry:
  _run_in_container_bash "echo 'aliasquota@otherdomain.tld aliasquota@otherdomain.tld,user1@localhost.localdomain' >>/tmp/docker-mailserver/postfix-virtual.cf"
  assert_success
  # Several recipients, also when Postfix reads them from more than one line:
  _run_in_container setup alias add team@otherdomain.tld aliasquota@otherdomain.tld
  assert_success
  _run_in_container setup alias add team@otherdomain.tld user1@localhost.localdomain
  assert_success
  _run_in_container_bash "printf 'group@otherdomain.tld aliasquota@otherdomain.tld,\n  user1@localhost.localdomain\n' >>/tmp/docker-mailserver/postfix-virtual.cf"
  assert_success

  _repeat_until_success_or_timeout 30 _exec_in_container grep '^group@otherdomain.tld:' /etc/dovecot/userdb
  _wait_until_change_detection_event_completes
  _run_in_container grep -c '^aliasquota@otherdomain.tld:' /etc/dovecot/userdb
  assert_output '1'

  # Fill the mailbox of the account:
  _run_in_container_bash "{ printf 'Subject: fill\n\n' ; head -c 9000 /dev/zero | tr '\0' 'x' | fold -w 70 ; } | doveadm save -u aliasquota@otherdomain.tld"
  assert_success

  local ALIAS
  for ALIAS in 'orders' 'office'; do
    _run_in_container_bash "printf '%s\n' 'request=smtpd_access_policy' 'protocol_state=RCPT' 'protocol_name=SMTP' 'recipient=${ALIAS}@otherdomain.tld' 'size=5000' '' | nc -q 1 127.0.0.1 65265"
    assert_success
    assert_output --partial 'action=552 5.2.2 Mailbox is full'
  done

  # The quota of one account must not block the mail for the other recipients, even if the mail is larger than that quota:
  for ALIAS in 'team' 'group'; do
    _run_in_container_bash "printf '%s\n' 'request=smtpd_access_policy' 'protocol_state=RCPT' 'protocol_name=SMTP' 'recipient=${ALIAS}@otherdomain.tld' 'size=50000' '' | nc -q 1 127.0.0.1 65265"
    assert_success
    assert_output --partial 'action=DUNNO'
  done

  # Cleanup
  _run_in_container_bash "sed -i -e '/aliasquota@otherdomain.tld/d' -e '/^  user1@/d' /tmp/docker-mailserver/postfix-virtual.cf"
  assert_success
  _run_in_container setup email del -y aliasquota@otherdomain.tld
  assert_success
}
