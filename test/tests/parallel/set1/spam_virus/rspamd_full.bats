load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

# This file tests Rspamd when all of its features are enabled, and
# all other interfering features are disabled.
BATS_TEST_NAME_PREFIX='[Rspamd] (full) '
CONTAINER_NAME='dms-test_rspamd-full'

function setup_file() {
  _init_with_defaults
  _copy_clamav_database

  # Comment for maintainers about `DMS_TRUSTED_NETWORKS=subnet`:
  # https://github.com/docker-mailserver/docker-mailserver/pull/2815/files#r991087509
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_AMAVIS=0
    --env DMS_ENABLE_SPAMASSASSIN=0
    --env DMS_ENABLE_CLAMAV=1
    --env DMS_ENABLE_RSPAMD=1
    --env DMS_ENABLE_OPENDKIM=0
    --env DMS_ENABLE_OPENDMARC=0
    --env DMS_ENABLE_POLICYD_SPF=0
    --env DMS_ENABLE_POSTGREY=0
    --env DMS_CLAMAV_MESSAGE_SIZE_LIMIT=42M
    --env DMS_TRUSTED_NETWORKS=subnet
    --env DMS_LOG_LEVEL=trace
    --env DMS_MOVE_SPAM_TO_JUNK=1
    --env DMS_RSPAMD_LEARN=1
    --env DMS_RSPAMD_CHECK_AUTHENTICATED=0
    --env DMS_RSPAMD_GREYLISTING=1
    --env DMS_RSPAMD_HFILTER=1
    --env DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE=7
    --env DMS_SPAM_SUBJECT='[POTENTIAL SPAM] '
    --volume "${TEST_TMP_CONFIG}/clamav:/var/lib/clamav:ro"
  )

  cp -R "${TEST_TMP_CONFIG}"/rspamd_full/* "${TEST_TMP_CONFIG}/"
  # Both files have no final newline, `custom-commands.conf` adds an option / a line to them:
  printf '# some comment' >"${TEST_TMP_CONFIG}/rspamd/override.d/testmodule_no_newline.conf"
  printf '# some comment' >"${TEST_TMP_CONFIG}/rspamd/override.d/testmodule_no_newline.something"
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  # wait for ClamAV to be fully setup or we will get errors on the log
  _repeat_in_container_until_success_or_timeout 60 "${CONTAINER_NAME}" test -e /var/run/clamav/clamd.ctl

  _wait_for_service rspamd-valkey
  _wait_for_service rspamd
  _wait_for_rspamd_port_in_container
  _wait_for_service clamav
  _wait_for_service postfix
  _wait_for_smtp_port_in_container

  # We will send 5 emails:
  #   1. The first one should pass just fine
  _send_email_with_msgid 'rspamd-test-email-pass'
  #   2. The second ones should pass as well
  _send_email_with_msgid 'rspamd-test-email-pass-gtube' \
    --body 'AJS*C4JDBQADN1.NSBN3*2IDNEN*GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X'
  #   3. The third one should be rejected (Rspamd-specific GTUBE pattern for rejection)
  _send_spam --expect-rejection
  #   4. The fourth one should be rejected due to a virus (ClamAV EICAR pattern)
  # shellcheck disable=SC2016
  _send_email_with_msgid 'rspamd-test-email-virus' --expect-rejection \
    --body 'X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'
  #   5. The fifth one will receive an added header (Rspamd-specific GTUBE pattern for adding a spam header)
  #      ref: https://rspamd.com/doc/other/gtube_patterns.html
  _send_email_with_msgid 'rspamd-test-email-header' \
    --body "YJS*C4JDBQADN1.NSBN3*2IDNEN*GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X"
  #   6. The sixth one will have its subject rewritten, but no spam header is applied.
  _send_email_with_msgid 'rspamd-test-email-rewrite_subject' \
    --body "ZJS*C4JDBQADN1.NSBN3*2IDNEN*GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X"

  _run_in_container cat /var/log/mail.log
  assert_success
  refute_output --partial 'inet:localhost:11332: Connection refused'
}

function teardown_file() { _default_teardown ; }

@test "Postfix's main.cf was adjusted" {
  # shellcheck disable=SC2016
  _run_in_container grep -F 'smtpd_milters = $rspamd_milter' /etc/postfix/main.cf
  assert_success
  _run_in_container postconf -h non_smtpd_milters
  assert_success
  # shellcheck disable=SC2016
  assert_output '$rspamd_milter'
  _run_in_container postconf rspamd_milter
  assert_success
  assert_output 'rspamd_milter = { inet:localhost:11332, default_action=shutdown }'
}

@test 'Rspamd base configuration is correct' {
  _run_in_container rspamadm configdump actions
  assert_success
  assert_line 'greylist = 4;'
  assert_line 'reject = 11;'
  assert_line 'add_header = 6;'
  refute_line --regexp 'rewrite_subject = [0-9]+;'
}

@test 'Rspamd Valkey configuration is correct' {
  _run_in_container valkey-cli ping
  assert_success
  assert_output 'PONG'

  _run_in_container ps -o user= -C valkey-server
  assert_success
  assert_output 'valkey'

  _run_in_container rspamadm configdump redis
  assert_success
  assert_line 'servers = "127.0.0.1:6379";'

  _run_in_container rspamadm configdump history_redis
  assert_success
  assert_line 'compress = true;'
  assert_line 'key_prefix = "rs_history{{COMPRESS}}";'
}

@test "contents of '/etc/rspamd/override.d/' are copied" {
  local OVERRIDE_D='/etc/rspamd/override.d'
  _file_exists_in_container "${OVERRIDE_D}/testmodule_complicated.conf"
}

@test 'startup log shows all features as properly enabled' {
  run docker logs "${CONTAINER_NAME}"
  assert_success
  assert_line --partial 'Enabling ClamAV integration'
  assert_line --partial 'Adjusting maximum size for ClamAV to 42000000 bytes (42M)'
  assert_line --partial 'Setting up intelligent learning of spam and ham'
  assert_line --partial 'Enabling greylisting'
  assert_line --partial 'Hfilter (group) module is enabled'
  assert_line --partial "Adjusting score for 'HFILTER_HOSTNAME_UNKNOWN' in Hfilter group module to"
  assert_line --partial "Spam subject is set - the prefix '[POTENTIAL SPAM] ' will be added to spam e-mails"
  assert_line --partial "Found file '/tmp/docker-mailserver/rspamd/custom-commands.conf' - parsing and applying it"
}

@test 'service log exist and contains proper content' {
  _service_log_should_contain_string_regexp 'rspamd' 'rspamd .* is loading configuration'
  _service_log_should_contain_string 'rspamd' 'lua module clickhouse is disabled in the configuration'
  _service_log_should_contain_string 'rspamd' 'lua module elastic is disabled in the configuration'
  _service_log_should_contain_string 'rspamd' 'lua module neural is disabled in the configuration'
  _service_log_should_contain_string 'rspamd' 'lua module reputation is disabled in the configuration'
  _service_log_should_contain_string 'rspamd' 'lua module spamassassin is disabled in the configuration'
  _service_log_should_contain_string 'rspamd' 'lua module url_redirector is disabled in the configuration'
  _service_log_should_contain_string 'rspamd' 'lua module metric_exporter is disabled in the configuration'
}

@test 'antivirus maximum size was adjusted' {
  _run_in_container grep 'max_size = 42000000' /etc/rspamd/local.d/antivirus.conf
  assert_success
}

@test 'normal mail passes fine' {
  _service_log_should_contain_string 'rspamd' 'F (no action)'
  _service_log_should_contain_string 'rspamd' 'S (no action)'

  _print_mail_log_for_msgid 'rspamd-test-email-pass'
  assert_output --partial "stored mail into mailbox 'INBOX'"

  # The e-mail that received the additional header must be moved by Sieve,
  # and hence, we count three e-mails instead of four
  _count_files_in_directory_in_container /var/mail/localhost.localdomain/user1/new/ 3
}

# Rspamd does not add this header to mail from local clients (like in these tests), hence only its configuration is checked:
@test "header 'X-Rspamd-Server' contains DMS_FQDN" {
  _run_in_container rspamadm configdump milter_headers
  assert_success
  assert_output --regexp 'x-rspamd-server \{[[:space:]]+hostname = "mail\.example\.test";'
}

@test 'detects and rejects spam' {
  _service_log_should_contain_string 'rspamd' 'S (reject)'
  _service_log_should_contain_string 'rspamd' 'reject "Gtube pattern"'

  _print_mail_log_of_queue_id_from_msgid 'dms-test-email-spam'
  assert_output --partial 'milter-reject'
  assert_output --partial '5.7.1 Gtube pattern'

  _print_mail_log_for_msgid 'dms-test-email-spam'
  refute_output --partial 'saved mail to INBOX'
  assert_failure
}

@test 'detects and rejects virus' {
  _service_log_should_contain_string 'rspamd' 'T (reject)'
  _service_log_should_contain_string 'rspamd' 'reject "ClamAV FOUND VIRUS "Eicar-Signature"'

  _print_mail_log_of_queue_id_from_msgid 'rspamd-test-email-virus'
  assert_output --partial 'milter-reject'
  assert_output --partial '5.7.1 ClamAV FOUND VIRUS "Eicar-Signature"'

  _print_mail_log_for_msgid 'dms-test-email-spam'
  refute_output --partial 'saved mail to INBOX'
  assert_failure
}

@test 'custom commands work correctly' {
  # check `testmodule1` which should be disabled
  local MODULE_PATH='/etc/rspamd/override.d/testmodule1.conf'
  _file_exists_in_container "${MODULE_PATH}"
  _run_in_container grep -F '# documentation: https://rspamd.com/doc/modules/testmodule1.html' "${MODULE_PATH}"
  assert_success
  _run_in_container grep -F 'enabled = false;' "${MODULE_PATH}"
  assert_success
  _run_in_container grep -F 'someoption = somevalue;' "${MODULE_PATH}"
  assert_failure

  # check `testmodule2` which should be enabled and it should have extra options set
  MODULE_PATH='/etc/rspamd/override.d/testmodule2.conf'
  _file_exists_in_container "${MODULE_PATH}"
  _run_in_container grep -F '# documentation: https://rspamd.com/doc/modules/testmodule2.html' "${MODULE_PATH}"
  assert_success
  _run_in_container grep -F 'enabled = true;' "${MODULE_PATH}"
  assert_success
  _run_in_container grep -F 'someoption = somevalue;' "${MODULE_PATH}"
  assert_success
  _run_in_container grep -F 'anotheroption = whatAvaLue;' "${MODULE_PATH}"
  assert_success

  # check whether writing the same option twice overwrites the first value in `testmodule3`
  MODULE_PATH='/etc/rspamd/override.d/testmodule3.conf'
  _run_in_container grep -F 'someoption = somevalue;' "${MODULE_PATH}"
  assert_failure
  _run_in_container grep -F 'someoption = somevalue2;' "${MODULE_PATH}"
  assert_success

  # check whether adding a single line writes the line properly in `testmodule4.something`
  MODULE_PATH='/etc/rspamd/override.d/testmodule4.something'
  _file_exists_in_container "${MODULE_PATH}"
  # shellcheck disable=SC2016
  _run_in_container grep -F 'some very long line with "weird $charact"ers' "${MODULE_PATH}"
  assert_success
  _run_in_container grep -F 'and! ano. ther &line' "${MODULE_PATH}"
  assert_success
  _run_in_container grep -F '# some comment' "${MODULE_PATH}"
  assert_success

  # check whether spaces in front of options are handles properly in `testmodule_complicated`
  MODULE_PATH='/etc/rspamd/override.d/testmodule_complicated.conf'
  _file_exists_in_container "${MODULE_PATH}"
  _run_in_container grep -F '    anOption = anotherValue;' "${MODULE_PATH}"
  assert_success
  # check whether an option is not mistaken for another one with a longer name
  _run_in_container grep '^Option =' "${MODULE_PATH}"
  assert_output 'Option = /d|e&f/;'

  # check whether an option or a line is not merged with the last line of a file without a final newline
  _run_in_container cat '/etc/rspamd/override.d/testmodule_no_newline.conf'
  assert_success
  assert_line '# some comment'
  assert_line 'someoption = somevalue;'
  _run_in_container cat '/etc/rspamd/override.d/testmodule_no_newline.something'
  assert_success
  assert_line '# some comment'
  assert_line 'some line'

  # check whether controller option was written properly
  MODULE_PATH='/etc/rspamd/override.d/worker-controller.inc'
  _file_exists_in_container "${MODULE_PATH}"
  _run_in_container grep -F 'someOption = someValue42;' "${MODULE_PATH}"
  assert_success

  # check whether controller option was written properly
  MODULE_PATH='/etc/rspamd/override.d/worker-proxy.inc'
  _file_exists_in_container "${MODULE_PATH}"
  _run_in_container grep -F 'abcdefg71 = RAAAANdooM;' "${MODULE_PATH}"
  assert_success

  # check whether basic options are written properly
  MODULE_PATH='/etc/rspamd/override.d/options.inc'
  _file_exists_in_container "${MODULE_PATH}"
  _run_in_container grep -F 'OhMy = "PraiseBeLinters !";' "${MODULE_PATH}"
  assert_success
}

@test 'DMS_MOVE_SPAM_TO_JUNK works for Rspamd' {
  _file_exists_in_container /usr/lib/dovecot/sieve-global/after/70-spam_to_junk.sieve
  _file_exists_in_container /usr/lib/dovecot/sieve-global/after/70-spam_to_junk.svbin

  _service_log_should_contain_string 'rspamd' 'S (add header)'
  _service_log_should_contain_string 'rspamd' 'add header "Gtube pattern"'

  _print_mail_log_for_msgid 'rspamd-test-email-header'
  assert_output --partial "fileinto action: stored mail into mailbox [SPECIAL-USE \\Junk]"

  _count_files_in_directory_in_container /var/mail/localhost.localdomain/user1/new/ 3
  _count_files_in_directory_in_container /var/mail/localhost.localdomain/user1/.Junk/new/ 1
}

@test 'Rewriting subject works when enforcing it via GTUBE' {
  _service_log_should_contain_string 'rspamd' 'S (rewrite subject)'
  _service_log_should_contain_string 'rspamd' 'rewrite subject "Gtube pattern"'

  _print_mail_log_for_msgid 'rspamd-test-email-rewrite_subject'
  assert_output --partial "stored mail into mailbox 'INBOX'"

  # check that the inbox contains the subject-rewritten e-mail
  _run_in_container_bash "grep --fixed-strings 'Subject: *** SPAM ***' /var/mail/localhost.localdomain/user1/new/*"
  assert_success

  # check that the inbox contains the normal e-mail (that passes just fine)
  _run_in_container_bash "grep --fixed-strings 'Subject: test' /var/mail/localhost.localdomain/user1/new/*"
  assert_success
}

@test 'DMS_SPAM_SUBJECT works' {
  _file_exists_in_container /usr/lib/dovecot/sieve-global/before/spam_subject.sieve
  _file_exists_in_container /usr/lib/dovecot/sieve-global/before/spam_subject.svbin

  # we only have one e-mail in the junk folder, hence using '*' is fine
  _run_in_container_bash "grep --fixed-strings 'Subject: [POTENTIAL SPAM]' /var/mail/localhost.localdomain/user1/.Junk/new/*"
  assert_success
}

@test 'DMS_RSPAMD_LEARN works' {
  for FILE in learn-{ham,spam}.{sieve,svbin}; do
    _file_exists_in_container "/usr/lib/dovecot/sieve-pipe/${FILE}"
  done

  _run_in_container grep -F 'imap_sieve = yes' /etc/dovecot/features.d/rspamd-learn.conf
  assert_success
  local SIEVE_CONFIG_FILE='/etc/dovecot/dovecot.conf'
  _run_in_container grep 'sieve_imapsieve = yes' "${SIEVE_CONFIG_FILE}"
  assert_success
  _run_in_container grep -F 'sieve_pipe_bin_dir = /usr/lib/dovecot/sieve-pipe' "${SIEVE_CONFIG_FILE}"
  assert_success

  local LEARN_SPAM_LINES=(
    'Mailbox Junk: imapsieve: MOVE event'
    "Mailbox Junk: imapsieve: storage learn_spam: file: Using Sieve script path: /usr/lib/dovecot/sieve-pipe/learn-spam.sieve"
    "Executing script from '/usr/lib/dovecot/sieve-pipe/learn-spam.svbin'"
    "Finished running script '/usr/lib/dovecot/sieve-pipe/learn-spam.svbin' (status=ok"
    'sieve: action pipe: running program: rspamc'
    "pipe action: piped message to program 'rspamc'"
    "left message in mailbox 'Junk'"
  )

  local LEARN_HAM_LINES=(
    "Mailbox INBOX: imapsieve: storage learn_ham: file: script 'learn-ham': Opened from 'learn_ham'"
    "sieve: Executing script from '/usr/lib/dovecot/sieve-pipe/learn-ham.svbin"
    "Finished running script '/usr/lib/dovecot/sieve-pipe/learn-ham.svbin' (status=ok"
    "left message in mailbox 'INBOX'"
  )

  # Move an email to the "Junk" folder from "INBOX"; the first email we
  # sent should pass fine, hence we can now move it.
  _send_raw_transaction 'transactions/imap/rspamd_imap_move_to_junk.txt' '127.0.0.1 143'
  # Wait for the last line that the script logs:
  _repeat_in_container_until_success_or_timeout 20 "${CONTAINER_NAME}" \
    grep -F --quiet "left message in mailbox 'Junk'" /var/log/mail/mail.log

  _service_log_should_contain_string 'mail' 'imapsieve: storage learn_spam: file: Using Sieve script path: /usr/lib/dovecot/sieve-pipe/learn-spam.sieve'
  _service_log_should_not_contain_string 'mail' 'imapsieve: storage learn_ham'

  _show_complete_mail_log
  for LINE in "${LEARN_SPAM_LINES[@]}"; do
    assert_output --partial "${LINE}"
  done

  # Move an email to the "INBOX" folder from "Junk"; there should be two mails
  # in the "Junk" folder, since the second email we sent during setup should
  # have landed in the Junk folder already.
  _send_raw_transaction 'transactions/imap/rspamd_imap_move_to_inbox.txt' '127.0.0.1 143'
  # Wait for the last line that the script logs:
  _repeat_in_container_until_success_or_timeout 20 "${CONTAINER_NAME}" \
    grep -F --quiet "left message in mailbox 'INBOX'" /var/log/mail/mail.log

  _service_log_should_contain_string 'mail' 'imapsieve: storage learn_ham: file: Using Sieve script path: /usr/lib/dovecot/sieve-pipe/learn-ham.sieve'

  _show_complete_mail_log
  for LINE in "${LEARN_HAM_LINES[@]}"; do
    assert_output --partial "${LINE}"
  done

  # Move the remaining email from "Junk" to "Trash" (i.e., delete it). The learn-ham script
  # runs again, but must not learn this email as ham: no third email is piped to `rspamc`.
  _send_raw_transaction 'transactions/imap/rspamd_imap_move_to_trash.txt' '127.0.0.1 143'
  _repeat_in_container_until_success_or_timeout 20 "${CONTAINER_NAME}" \
    grep -F --quiet 'Mailbox Trash: imapsieve: storage learn_ham' /var/log/mail/mail.log

  # one email learned as spam (INBOX -> Junk), one as ham (Junk -> INBOX)
  _filter_service_log 'mail' "pipe action: piped message to program 'rspamc'" --fixed-strings
  assert_success
  _should_output_number_of_lines 2
}

@test 'greylisting is enabled' {
  _run_in_container grep 'enabled = true;' /etc/rspamd/local.d/greylist.conf
  assert_success
  _run_in_container rspamadm configdump greylist
  assert_success
  assert_output --partial 'enabled = true;'
}

@test 'hfilter group module is configured correctly' {
  local MODULE_FILE='/etc/rspamd/local.d/hfilter_group.conf'
  _file_exists_in_container "${MODULE_FILE}"

  _run_in_container grep '__TAG__HFILTER_HOSTNAME_UNKNOWN' "${MODULE_FILE}"
  assert_success
  assert_output --partial 'score = 7;'
}

@test 'checks on authenticated users are disabled' {
  local MODULE_FILE='/etc/rspamd/local.d/settings.conf'
  _file_exists_in_container "${MODULE_FILE}"

  _run_in_container grep -E -A 6 'authenticated \{' "${MODULE_FILE}"
  assert_success
  assert_output --partial 'authenticated = yes;'
  assert_output --partial 'groups_enabled = [dkim];'
}

@test 'defers mail while ClamAV is unavailable' {
  _run_in_container supervisorctl stop clamav
  assert_success

  # shellcheck disable=SC2016
  run _send_email_with_msgid 'rspamd-test-email-clamav-unavailable' --expect-rejection \
    --body 'X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'
  assert_output --partial '451 4.7.1 Virus scan failed, try again later'

  # Mail that is rejected for another reason is not deferred:
  run _send_spam --expect-rejection
  assert_output --partial '554 5.7.1 Gtube pattern'
}

@test "a change in 'override.d/' does not drop the settings from 'custom-commands.conf'" {
  local MODULE_PATH='/etc/rspamd/override.d/testmodule_complicated.conf'
  _run_in_container grep -F '    anOption = anotherValue;' "${MODULE_PATH}"
  assert_success

  # The change detection service replaces '/etc/rspamd/override.d/' with the directory from the config volume:
  echo '# changed' >>"${TEST_TMP_CONFIG}/rspamd/override.d/testmodule_complicated.conf"
  _repeat_in_container_until_success_or_timeout 30 "${CONTAINER_NAME}" grep -F '# changed' "${MODULE_PATH}"

  # The commands from 'custom-commands.conf' have to be applied to the new files again:
  _repeat_in_container_until_success_or_timeout 30 "${CONTAINER_NAME}" grep -F '    anOption = anotherValue;' "${MODULE_PATH}"

  # 'disable-module' needs the helper functions in the change detection service, only it creates this file:
  _repeat_in_container_until_success_or_timeout 30 "${CONTAINER_NAME}" grep -F 'enabled = false;' '/etc/rspamd/override.d/testmodule1.conf'
}

@test "a change in 'custom-commands.conf' rebuilds '/etc/rspamd/override.d/' instead of applying the commands twice" {
  # Applied at startup, and again by the previous test, but still only once:
  local ADD_LINE_PATH='/etc/rspamd/override.d/testmodule4.something'
  _run_in_container grep -c -F 'and! ano. ther &line' "${ADD_LINE_PATH}"
  assert_output 1

  echo 'add-line testmodule5.something dms-test-marker' >>"${TEST_TMP_CONFIG}/rspamd/custom-commands.conf"
  _repeat_in_container_until_success_or_timeout 30 "${CONTAINER_NAME}" grep -F 'dms-test-marker' '/etc/rspamd/override.d/testmodule5.something'

  # The marker is written last, so the `add-line` commands before it have been applied again by now:
  _run_in_container grep -c -F 'and! ano. ther &line' "${ADD_LINE_PATH}"
  assert_output 1
}

# This must be the last test, because Rspamd stays stopped:
@test 'defers mail while Rspamd is unavailable' {
  _run_in_container supervisorctl stop rspamd
  assert_success

  run _send_email_with_msgid 'rspamd-test-email-rspamd-unavailable' --expect-rejection
  assert_output --partial '421 mail.example.test Service unavailable - try again later'
}
