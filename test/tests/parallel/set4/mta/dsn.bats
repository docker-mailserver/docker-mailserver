load "${REPOSITORY_ROOT}/test/helper/setup"
load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[DSN] '
CONTAINER1_NAME='dms-test_dsn_send_always'
CONTAINER2_NAME='dms-test_dsn_send_auth'
CONTAINER3_NAME='dms-test_dsn_send_none'

# A similar line is added to the log when a DSN (Delivery Status Notification) is sent:
# `postfix/bounce[1023]: C943BA6B46: sender delivery status notification: DBF86A6B4CO`
LOG_DSN='delivery status notification'

# Replies to a raw SMTP transaction:
REPLY_ACCEPTED='250 2.0.0 Ok: queued as '
REPLY_DSN_DISABLED='501 5.7.1 DSN support is disabled'

function setup_file() {
  local CUSTOM_SETUP_ARGUMENTS=(
    # Required only for delivery without authentication (port 25)
    --env DMS_TRUSTED_NETWORKS=host
  )

  export CONTAINER_NAME=${CONTAINER1_NAME}
  _init_with_defaults
  # Unset `smtpd_discard_ehlo_keywords` to allow DSNs by default on any `smtpd` service:
  cp "${TEST_TMP_CONFIG}/dsn/postfix-main.cf" "${TEST_TMP_CONFIG}/postfix-main.cf"
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_service postfix
  _wait_for_smtp_port_in_container

  export CONTAINER_NAME=${CONTAINER2_NAME}
  _init_with_defaults
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_service postfix
  _wait_for_smtp_port_in_container

  export CONTAINER_NAME=${CONTAINER3_NAME}
  _init_with_defaults
  # Mirror default main.cf (disable DSN on ports 465 + 587 too):
  cp "${TEST_TMP_CONFIG}/dsn/postfix-master.cf" "${TEST_TMP_CONFIG}/postfix-master.cf"
  _common_container_setup 'CUSTOM_SETUP_ARGUMENTS'
  _wait_for_service postfix
  _wait_for_smtp_port_in_container
}

function teardown_file() {
  docker rm -f "${CONTAINER1_NAME}" "${CONTAINER2_NAME}" "${CONTAINER3_NAME}"
}

@test "should always send a DSN when requested" {
  export CONTAINER_NAME=${CONTAINER1_NAME}

  # TODO replace with _send_email as soon as it supports DSN
  # TODO ref: https://github.com/jetmore/swaks/issues/41
  _send_raw_transaction_smtp 'transactions/smtp/dsn/unauthenticated.txt'
  assert_output --partial "${REPLY_ACCEPTED}"
  _send_raw_transaction_smtp 'transactions/smtp/dsn/authenticated.txt' '0.0.0.0 465'
  assert_output --partial "${REPLY_ACCEPTED}"
  _send_raw_transaction_smtp 'transactions/smtp/dsn/authenticated.txt' '0.0.0.0 587'
  assert_output --partial "${REPLY_ACCEPTED}"
  _wait_for_empty_mail_queue_in_container

  _filter_service_log 'mail' "${LOG_DSN}"
  _should_output_number_of_lines 3
}

# Defaults test case
@test "should only send a DSN when requested from ports 465/587" {
  export CONTAINER_NAME=${CONTAINER2_NAME}

  _send_raw_transaction_smtp 'transactions/smtp/dsn/unauthenticated.txt'
  assert_output --partial "${REPLY_DSN_DISABLED}"
  _wait_for_empty_mail_queue_in_container

  # DSN requests can now only be made on ports 465 and 587,
  # so grep should not find anything.
  #
  # Although external requests are discarded, anyone who has requested a DSN
  # will still receive it, but it will come from the sending mail server, not this one.
  _service_log_should_not_contain_string 'mail' "${LOG_DSN}"

  # These ports are excluded via master.cf.
  _send_raw_transaction_smtp 'transactions/smtp/dsn/authenticated.txt' '0.0.0.0 465'
  assert_output --partial "${REPLY_ACCEPTED}"
  _send_raw_transaction_smtp 'transactions/smtp/dsn/authenticated.txt' '0.0.0.0 587'
  assert_output --partial "${REPLY_ACCEPTED}"
  _wait_for_empty_mail_queue_in_container

  _service_log_should_contain_string 'mail' "${LOG_DSN}"
  _should_output_number_of_lines 2
}

@test "should never send a DSN" {
  export CONTAINER_NAME=${CONTAINER3_NAME}

  _send_raw_transaction_smtp 'transactions/smtp/dsn/unauthenticated.txt'
  assert_output --partial "${REPLY_DSN_DISABLED}"
  _send_raw_transaction_smtp 'transactions/smtp/dsn/authenticated.txt' '0.0.0.0 465'
  assert_output --partial "${REPLY_DSN_DISABLED}"
  _send_raw_transaction_smtp 'transactions/smtp/dsn/authenticated.txt' '0.0.0.0 587'
  assert_output --partial "${REPLY_DSN_DISABLED}"
  _wait_for_empty_mail_queue_in_container

  # DSN requests are rejected regardless of origin.
  # This is usually a bad idea, as you won't get them either.
  _service_log_should_not_contain_string 'mail' "${LOG_DSN}"
}
