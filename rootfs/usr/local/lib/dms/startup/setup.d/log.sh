#!/bin/bash

function _setup_logrotate() {
  _log 'debug' 'Setting up logrotate'

  if [[ ${DMS_LOGROTATE_INTERVAL} =~ ^(daily|weekly|monthly)$ ]]; then
    _log 'trace' "Logrotate interval set to ${DMS_LOGROTATE_INTERVAL}"
  else
    _dms_panic__invalid_value 'DMS_LOGROTATE_INTERVAL' 'Setup -> Logrotate'
  fi

  if [[ ${DMS_LOGROTATE_COUNT} =~ ^[0-9]+$ ]]; then
    _log 'trace' "Logrotate count set to ${DMS_LOGROTATE_COUNT}"
  else
    _dms_panic__invalid_value 'DMS_LOGROTATE_COUNT' 'Setup -> Logrotate'
  fi

  cat >/etc/logrotate.d/maillog << EOF
/var/log/mail/mail.log
{
  compress
  copytruncate
  delaycompress
  rotate ${DMS_LOGROTATE_COUNT}
  ${DMS_LOGROTATE_INTERVAL}
}
EOF
}

function _setup_mail_summary() {
  local ENABLED_MESSAGE
  ENABLED_MESSAGE="Enabling Postfix log summary reports with recipient '${DMS_PFLOGSUMM_RECIPIENT}'"

  case "${DMS_PFLOGSUMM_TRIGGER}" in
    ( 'daily_cron' )
      _log 'debug' "${ENABLED_MESSAGE}"
      _log 'trace' 'Creating daily cron job for pflogsumm report'

      cat >/etc/cron.daily/postfix-summary << EOF
#!/bin/bash

/usr/local/bin/report-pflogsumm-yesterday ${HOSTNAME} ${DMS_PFLOGSUMM_RECIPIENT} ${DMS_PFLOGSUMM_SENDER}
EOF

      chmod +x /etc/cron.daily/postfix-summary
      ;;

    ( 'logrotate' )
      _log 'debug' "${ENABLED_MESSAGE}"
      _log 'trace' 'Add postrotate action for pflogsumm report'
      sed -i \
        "s|}|  postrotate\n    /usr/local/bin/postfix-summary ${HOSTNAME} ${DMS_PFLOGSUMM_RECIPIENT} ${DMS_PFLOGSUMM_SENDER}\n  endscript\n}\n|" \
        /etc/logrotate.d/maillog
      ;;

    ( 'none' )
      _log 'debug' 'Postfix log summary reports disabled'
      ;;

    ( * )
      _log 'warn' "Invalid value for DMS_PFLOGSUMM_TRIGGER: '${DMS_PFLOGSUMM_TRIGGER}'"
      ;;

  esac
}

function _setup_logwatch() {
  echo 'LogFile = /var/log/mail/freshclam.log' >>/etc/logwatch/conf/logfiles/clam-update.conf
  echo "MailFrom = ${DMS_LOGWATCH_SENDER}" >>/etc/logwatch/conf/logwatch.conf
  echo "Mailer = \"sendmail -t -f ${DMS_LOGWATCH_SENDER}\"" >>/etc/logwatch/conf/logwatch.conf

  case "${DMS_LOGWATCH_INTERVAL}" in
    ( 'daily' | 'weekly' )
      _log 'debug' "Enabling logwatch reports with recipient '${DMS_LOGWATCH_RECIPIENT}'"
      _log 'trace' "Creating ${DMS_LOGWATCH_INTERVAL} cron job for logwatch reports"

      local LOGWATCH_FILE INTERVAL

      LOGWATCH_FILE="/etc/cron.${DMS_LOGWATCH_INTERVAL}/logwatch"
      INTERVAL='--range Yesterday'

      if [[ ${DMS_LOGWATCH_INTERVAL} == 'weekly' ]]; then
        INTERVAL="--range 'between -7 days and -1 days'"
      fi

      cat >"${LOGWATCH_FILE}" << EOF
#!/bin/bash

/usr/sbin/logwatch ${INTERVAL} --hostname ${HOSTNAME} --mailto ${DMS_LOGWATCH_RECIPIENT}
EOF
      chmod 744 "${LOGWATCH_FILE}"
      ;;

    ( 'none' )
      _log 'debug' 'Logwatch reports disabled.'
      ;;

    ( * )
      _log 'warn' "Invalid value for DMS_LOGWATCH_INTERVAL: '${DMS_LOGWATCH_INTERVAL}'"
      ;;

  esac
}
