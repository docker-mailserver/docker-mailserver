load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

# Tests originally contributed in PR: https://github.com/docker-mailserver/docker-mailserver/pull/1485
# That introduced both ENV: DMS_SPAMASSASSIN_SPAM_TO_INBOX and DMS_MOVE_SPAM_TO_JUNK

BATS_TEST_NAME_PREFIX='[Spam - Amavis] ENV DMS_SPAMASSASSIN_SPAM_TO_INBOX '
CONTAINER1_NAME='dms-test_spam-amavis_bounced'
CONTAINER2_NAME='dms-test_spam-amavis_env-move-spam-to-junk-0'
CONTAINER3_NAME='dms-test_spam-amavis_env-move-spam-to-junk-1'
CONTAINER4_NAME='dms-test_spam-amavis_env-mark-spam-as-read-1'

function teardown() { _default_teardown ; }

@test "(disabled) spam and mail with an invalid header should be bounced (rejected)" {
  export CONTAINER_NAME=${CONTAINER1_NAME}

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_SPAMASSASSIN=1
    --env DMS_SPAMASSASSIN_SPAM_TO_INBOX=0
    --env DMS_TRUSTED_NETWORKS=host
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  _should_send_spam_message
  _should_be_received_by_amavis 'Blocked SPAM {NoBounceInbound,Quarantined}'

  # Send directly to Amavis, because Postfix adds a missing `Date` header to mail from local clients:
  _send_email --port 10024 --data 'From: %FROM_ADDRESS%\nTo: %TO_ADDRESS%\nSubject: no date\n\ntest\n'
  run _repeat_in_container_until_success_or_timeout 20 "${CONTAINER_NAME}" grep 'Blocked BAD-HEADER.*{BouncedInbound,Quarantined}' /var/log/mail/mail.log
  assert_success
}

@test "(enabled + DMS_MOVE_SPAM_TO_JUNK=0) should deliver spam message into INBOX" {
  export CONTAINER_NAME=${CONTAINER2_NAME}

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_SPAMASSASSIN=1
    --env DMS_SPAM_SUBJECT="SPAM: "
    --env DMS_SPAMASSASSIN_SPAM_TO_INBOX=1
    --env DMS_MOVE_SPAM_TO_JUNK=0
    --env DMS_TRUSTED_NETWORKS=host
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  _should_send_spam_message
  _should_be_received_by_amavis 'Passed SPAM {RelayedTaggedInbound,Quarantined}'

  # Should move delivered spam to INBOX
  _should_receive_spam_at '/var/mail/localhost.localdomain/user1/new/'
}

@test "(enabled + DMS_MOVE_SPAM_TO_JUNK=1) should deliver spam message into Junk mailbox" {
  export CONTAINER_NAME=${CONTAINER3_NAME}

  _init_with_defaults

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_SPAMASSASSIN=1
    --env DMS_SPAM_SUBJECT="SPAM: "
    --env DMS_SPAMASSASSIN_SPAM_TO_INBOX=1
    --env DMS_MOVE_SPAM_TO_JUNK=1
    --env DMS_TRUSTED_NETWORKS=host
  )

  # Adjust 'Junk' mailbox name to verify delivery to Junk mailbox based on special-use flag instead of mailbox's name
  mv "${TEST_TMP_CONFIG}/junk-mailbox/user-patches.sh" "${TEST_TMP_CONFIG}/"

  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  _should_send_spam_message
  _should_be_received_by_amavis 'Passed SPAM {RelayedTaggedInbound,Quarantined}'

  # Should move delivered spam to the Junk mailbox (adjusted to be located at '.Spam/')
  _should_receive_spam_at '/var/mail/localhost.localdomain/user1/.Spam/new/'
}

# NOTE: Same as test for `CONTAINER3_NAME`, only differing by ENV `DMS_MARK_SPAM_AS_READ=1` + `_should_receive_spam_at` location
@test "(enabled + DMS_MARK_SPAM_AS_READ=1) should mark spam message as read" {
  export CONTAINER_NAME=${CONTAINER4_NAME}

  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_ENABLE_AMAVIS=1
    --env DMS_ENABLE_SPAMASSASSIN=1
    --env DMS_SPAM_SUBJECT="SPAM: "
    --env DMS_SPAMASSASSIN_SPAM_TO_INBOX=1
    --env DMS_MARK_SPAM_AS_READ=1
    --env DMS_TRUSTED_NETWORKS=host
  )
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'

  _should_send_spam_message
  _should_be_received_by_amavis 'Passed SPAM {RelayedTaggedInbound,Quarantined}'

  # Should move delivered spam to Junk folder as read (`cur` instead of `new`)
  _should_receive_spam_at '/var/mail/localhost.localdomain/user1/.Junk/cur/'
}

function _should_send_spam_message() {
  _wait_for_smtp_port_in_container
  _wait_for_tcp_port_in_container 10024 # port 10024 is for Amavis
  _send_spam
}

function _should_be_received_by_amavis() {
  local MATCH_CONTENT=${1}

  # message will be added to a queue with varying delay until amavis receives it
  _run_in_container_bash "timeout 60 tail -F /var/log/mail/mail.log | grep --max-count 1 '${MATCH_CONTENT}'"
  assert_success
}

function _should_receive_spam_at() {
  local MAIL_DIR=${1}

  # spam moved into MAIL_DIR
  _repeat_in_container_until_success_or_timeout 20 "${CONTAINER_NAME}" grep -R 'Subject: SPAM: ' "${MAIL_DIR}"
  assert_success
}
