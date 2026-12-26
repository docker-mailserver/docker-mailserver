#!/bin/bash

# When 'pipefail' is enabled, the exit status of the pipeline reflects the exit status of the last command that fails.
# Without 'pipefail', the exit status of a pipeline is determined by the exit status of the last command in the pipeline.
set -o pipefail

# Allows the usage of '**' in patterns, e.g. ls **/*
shopt -s globstar

# ------------------------------------------------------------
# ? >> Sourcing helpers & stacks
# ------------------------------------------------------------

# shellcheck source=./helpers/index.sh
source /usr/local/lib/dms/helpers/index.sh

# shellcheck source=./startup/variables-stack.sh
source /usr/local/lib/dms/startup/variables-stack.sh

# shellcheck source=./startup/check-stack.sh
source /usr/local/lib/dms/startup/check-stack.sh

# shellcheck source=./startup/setup-stack.sh
source /usr/local/lib/dms/startup/setup-stack.sh

# shellcheck source=./startup/daemons-stack.sh
source /usr/local/lib/dms/startup/daemons-stack.sh

# ------------------------------------------------------------
# ? << Sourcing helpers & stacks
# --
# ? >> Registering functions
# ------------------------------------------------------------

function _register_functions() {
  _log 'debug' 'Registering functions'

  # ? >> Checks

  _register_check_function '_check_fqdn'
  _register_check_function '_check_ssl_type'
  _register_check_function '_check_spam_prefix'
  _register_check_function '_check_pop3_spam_to_junk'

  # ? >> Setup

  _register_setup_function '_setup_vmail_id'
  _register_setup_function '_setup_timezone'

  if [[ ${DMS_SMTP_ONLY} -ne 1 ]]; then
    _register_setup_function '_setup_dovecot'
    _register_setup_function '_setup_dovecot_sieve'
    _register_setup_function '_setup_dovecot_quota'
    _register_setup_function '_setup_spam_subject'
    _register_setup_function '_setup_spam_mark_as_read'
    _register_setup_function '_setup_spam_to_junk'
  fi

  case "${DMS_ACCOUNT_PROVISIONER}" in
    ( 'FILE'  )
      _register_setup_function '_setup_dovecot_local_user'
      ;;

    ( 'LDAP' )
      _register_setup_function '_setup_ldap'
      ;;

    ( 'OIDC' )
      _dms_panic__fail_init 'OIDC user account provisioning - it is not yet implemented'
      ;;

    ( * )
      _dms_panic__invalid_value "'${DMS_ACCOUNT_PROVISIONER}' is not a valid value for DMS_ACCOUNT_PROVISIONER"
      ;;
  esac

  [[ ${DMS_ENABLE_OAUTH2} -eq 1 ]] && _register_setup_function '_setup_oauth2'
  [[ ${DMS_ENABLE_SASLAUTHD} -eq 1 ]] && _register_setup_function '_setup_saslauthd'

  _register_setup_function '_setup_dovecot_inet_protocols'

  _register_setup_function '_setup_opendkim'
  _register_setup_function '_setup_opendmarc' # must come after `_setup_opendkim`
  _register_setup_function '_setup_policyd_spf'

  _register_setup_function '_setup_security_stack'
  _register_setup_function '_setup_rspamd'

  _register_setup_function '_setup_tls_level'
  _register_setup_function '_setup_ssl'
  _register_setup_function '_setup_trusted_networks' # must come after `_setup_opendkim` and `_setup_opendmarc`
  _register_setup_function '_setup_mailname'

  _register_setup_function '_setup_postfix_early'

  # Dependent upon _setup_postfix_early first calling _create_aliases
  # which creates the lookup tables in /etc/postfix/
  _register_setup_function '_setup_spoof_protection'

  [[ -n ${DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS} ]] && _register_setup_function '_setup_proxy_protocol' # must come before `_setup_postfix_late` (user overrides)
  _register_setup_function '_setup_postfix_late'

  if [[ ${DMS_ENABLE_SRS} -eq 1  ]]; then
    _register_setup_function '_setup_SRS'
    _register_start_daemon '_start_daemon_postsrsd'
  fi

  _register_setup_function '_setup_fetchmail'
  _register_setup_function '_setup_fetchmail_parallel'
  _register_setup_function '_setup_getmail'

  _register_setup_function '_setup_logrotate'
  _register_setup_function '_setup_mail_summary'
  _register_setup_function '_setup_logwatch'

  _register_setup_function '_setup_save_states'
  _register_setup_function '_setup_adjust_state_permissions'
  # The state directory of the sharing map must exist after `_setup_save_states`
  [[ ${DMS_ENABLE_SHARED_MAILBOXES} -eq 1 && ${DMS_SMTP_ONLY} -ne 1 ]] && _register_setup_function '_setup_dovecot_shared_mailboxes'

  if [[ ${DMS_ENABLE_MTA_STS} -eq 1 ]]; then
    _register_setup_function '_setup_mta_sts'
    _register_start_daemon '_start_daemon_mta_sts_daemon'
  fi

  # ! The following functions must be executed after all other setup functions
  _register_setup_function '_setup_directory_and_file_permissions'
  _register_setup_function '_setup_run_user_patches'
  # Only reads the final configuration, which `user-patches.sh` may have changed
  _register_setup_function '_check_postmaster_address'

  # ? >> Daemons

  _register_start_daemon '_start_daemon_cron'
  _register_start_daemon '_start_daemon_rsyslog'

  [[ ${DMS_SMTP_ONLY} -ne 1 ]] && _register_start_daemon '_start_daemon_dovecot'

  if [[ ${DMS_ENABLE_UPDATE_CHECK} -eq 1 ]]; then
    if [[ ${DMS_RELEASE} != 'edge' ]]; then
      _register_start_daemon '_start_daemon_update_check'
    else
      _log 'warn' "DMS_ENABLE_UPDATE_CHECK=1 is configured, but image is not a stable release. Update-Check is disabled."
    fi
  fi

  # Daemons registered between two `_wait_for_daemons` (a barrier) start concurrently (each takes at least 1 second to start).
  # A daemon must therefore be registered after a barrier if it depends on a daemon that was registered before that barrier.

  # The order here matters: Since Rspamd is using Valkey, Valkey should be started before Rspamd.
  [[ ${DMS_ENABLE_RSPAMD_VALKEY}    -eq 1 ]] && _register_start_daemon '_start_daemon_rspamd_valkey'
  _register_start_daemon '_wait_for_daemons'

  [[ ${DMS_ENABLE_RSPAMD}           -eq 1 ]] && _register_start_daemon '_start_daemon_rspamd'

  # needs to be started before SASLauthd
  [[ ${DMS_ENABLE_OPENDKIM}         -eq 1 ]] && _register_start_daemon '_start_daemon_opendkim'
  [[ ${DMS_ENABLE_OPENDMARC}        -eq 1 ]] && _register_start_daemon '_start_daemon_opendmarc'

  # needs to be started before postfix
  [[ ${DMS_ENABLE_POSTGREY}         -eq 1 ]] &&	_register_start_daemon '_start_daemon_postgrey'
  _register_start_daemon '_wait_for_daemons'

  [[ -n ${DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS} ]] && _register_start_daemon '_start_proxy_protocol_firewall'
  _register_start_daemon '_start_daemon_postfix'
  _register_start_daemon '_wait_for_daemons'

  # needs to be started after postfix
  [[ ${DMS_ENABLE_SASLAUTHD}        -eq 1 ]] && _register_start_daemon '_start_daemon_saslauthd'
  [[ ${DMS_ENABLE_FAIL2BAN}         -eq 1 ]] &&	_register_start_daemon '_start_daemon_fail2ban'
  [[ ${DMS_ENABLE_FETCHMAIL}        -eq 1 ]] && _register_start_daemon '_start_daemon_fetchmail'
  [[ ${DMS_ENABLE_CLAMAV}           -eq 1 ]] &&	_register_start_daemon '_start_daemon_clamav'
  [[ ${DMS_ENABLE_AMAVIS}           -eq 1 ]] && _register_start_daemon '_start_daemon_amavis'
  [[ ${DMS_ENABLE_GETMAIL}          -eq 1 ]] && _register_start_daemon '_start_daemon_getmail'
  _register_start_daemon '_start_daemon_changedetector'
}

# ------------------------------------------------------------
# ? << Registering functions
# --
# ? >> Executing all stacks / actual start of DMS
# ------------------------------------------------------------

_early_supervisor_setup
_early_variables_setup

_log 'info' "Welcome to docker-mailserver ${DMS_RELEASE}"

_register_functions
_check
_add_fqdn_to_etc_hosts # also needed after a restart, as the container runtime may have written `/etc/hosts` anew

# Ensure DMS only adjusts config files for a new container.
# Container restarts should skip as they retain the modified config.
if [[ -f /CONTAINER_START ]]; then
  _log 'info' 'Container was restarted. Skipping most setup routines.'
  # We cannot skip all setup routines because some need to run _after_
  # the initial setup (and hence, they cannot be moved to the check stack).
  _setup_directory_and_file_permissions

  # shellcheck source=./startup/setup.d/mail_state.sh
  source /usr/local/lib/dms/startup/setup.d/mail_state.sh
  _setup_adjust_state_permissions

  # The PROXY protocol firewall rules do not survive a restart, `_start_proxy_protocol_firewall` re-applies them:
  # shellcheck source=./startup/setup.d/networking.sh
  source /usr/local/lib/dms/startup/setup.d/networking.sh
  # shellcheck source=./startup/setup.d/proxy-protocol.sh
  source /usr/local/lib/dms/startup/setup.d/proxy-protocol.sh
else
  _setup
fi

# marker to check if container was restarted
date >/CONTAINER_START

# Container logs will receive updates from this log file:
MAIN_LOGFILE=/var/log/mail/mail.log
# NOTE: rsyslogd would usually create this later during `_start_daemons`, however it would already exist if the container was restarted.
touch "${MAIN_LOGFILE}"
# Ensure `tail` follows the correct position of the log file for this container start (new logs begin once `_start_daemons` is called)
TAIL_START=$(( $(wc -l < "${MAIN_LOGFILE}") + 1 ))

[[ ${DMS_LOG_LEVEL} =~ (debug|trace) ]] && print-environment
_start_daemons

# Container start-up scripts completed. `tail` will now pipe the log updates to stdout:
_log 'info' "${DMS_FQDN} is up and running"
exec tail -Fn "+${TAIL_START}" "${MAIN_LOGFILE}"
