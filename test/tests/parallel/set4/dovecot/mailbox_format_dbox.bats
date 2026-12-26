load "${REPOSITORY_ROOT}/test/helper/common"
load "${REPOSITORY_ROOT}/test/helper/setup"

# Feature (ENV DMS_DOVECOT_MAILBOX_FORMAT) - Logic in `setup-stack:_setup_dovecot()`
# - Configures mail_location in dovecot.conf to a supported dbox type
# - Then adds a cron task to purge dbox for freeing disk space (see upstream docs)

# PR: https://github.com/docker-mailserver/docker-mailserver/pull/1314
# Docs (upstream): https://doc.dovecot.org/2.4.1/core/config/mailbox_formats/dbox.html#dbox-configuration

BATS_TEST_NAME_PREFIX='[Dovecot] '

CONTAINER1_NAME='dms-test_dovecot-dbox_sdbox'
CONTAINER2_NAME='dms-test_dovecot-dbox_mdbox'

function teardown() { _default_teardown ; }

@test "(ENV DMS_DOVECOT_MAILBOX_FORMAT=sdbox) should store received mail at expected location" {
  export CONTAINER_NAME=${CONTAINER1_NAME}
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_DOVECOT_MAILBOX_FORMAT=sdbox
    --env DMS_TRUSTED_NETWORKS=host
  )

  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  _send_email
  _should_have_delivered_mail_to 'user1@localhost.localdomain'

  # Mail received should be stored as `u.1` (one file per message)
  _count_files_in_directory_in_container '/var/mail/localhost.localdomain/user1/mailboxes/INBOX/dbox-Mails' 3
  assert_line 'dovecot.index.log'
  assert_line 'u.1'
  assert_line 'dovecot.index.cache'

  # Dovecot 2.4 filter syntax uses `|`, which must not collide with the sed delimiter:
  _run_in_container doveconf -h mail_home
  assert_success
  assert_output '/var/mail/%{user | domain}/%{user | username}'
}

@test "(ENV DMS_DOVECOT_MAILBOX_FORMAT=mdbox) should store received mail at expected location" {
  export CONTAINER_NAME=${CONTAINER2_NAME}
  local CUSTOM_SETUP_ARGUMENTS=(
    --env DMS_DOVECOT_MAILBOX_FORMAT=mdbox
    --env DMS_TRUSTED_NETWORKS=host
  )

  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_smtp_port_in_container

  _send_email
  _should_have_delivered_mail_to 'user1@localhost.localdomain'

  # Mail received should be stored in `m.1` (1 or more messages)
  _count_files_in_directory_in_container '/var/mail/localhost.localdomain/user1/storage' 2
  assert_line 'dovecot.map.index.log'
  assert_line 'm.1'

  # Dovecot 2.4 filter syntax uses `|`, which must not collide with the sed delimiter:
  _run_in_container doveconf -h mail_home
  assert_success
  assert_output '/var/mail/%{user | domain}/%{user | username}'
}
