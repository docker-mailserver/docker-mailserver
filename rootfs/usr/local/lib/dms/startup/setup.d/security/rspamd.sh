#!/bin/bash

# This file is executed during startup of DMS. Hence, the `index.sh` helper has already
# been sourced, and thus, all helper functions from `rspamd.sh` are available.

# Function called during global setup to handle the complete setup of Rspamd. Functions
# with a single `_` prefix are sourced from the `rspamd.sh` helper.
function _setup_rspamd() {
  if _env_var_expect_zero_or_one 'DMS_ENABLE_RSPAMD' && [[ ${DMS_ENABLE_RSPAMD} -eq 1 ]]; then
    _log 'debug' 'Enabling and configuring Rspamd'
    __rspamd__log 'trace' '----------  Setup started  ----------'

    _rspamd_get_envs                          # must run first
    __rspamd__run_early_setup_and_checks      # must run second
    __rspamd__setup_logfile
    __rspamd__setup_valkey
    __rspamd__setup_postfix
    __rspamd__setup_clamav
    __rspamd__setup_milter_headers
    __rspamd__setup_default_modules
    __rspamd__setup_learning
    __rspamd__setup_greylisting
    __rspamd__setup_hfilter_group
    __rspamd__setup_neural
    __rspamd__setup_check_authenticated
    __rspamd__setup_dmarc_reporting
    _rspamd_handle_user_modules_adjustments   # must run last

    # only performing checks, no further setup handled from here onwards
    __rspamd__check_dkim_permissions
    __rspamd__check_dmarc_reporting

    __rspamd__log 'trace' '----------  Setup finished  ----------'
  else
    _log 'debug' 'Rspamd is disabled'
    if [[ ${DMS_RSPAMD_DMARC_REPORTS:-0} -eq 1 ]]; then
      _log 'warn' "'DMS_RSPAMD_DMARC_REPORTS=1' has no effect, because Rspamd is disabled"
    fi
  fi
}

# Run miscellaneous early setup tasks and checks, such as creating files needed at runtime
# or checking for other anti-spam/anti-virus software.
function __rspamd__run_early_setup_and_checks() {
  mkdir -p /var/lib/rspamd/
  : >/var/lib/rspamd/stats.ucl

  # Copy if directory exists and is not empty
  if [[ -d ${RSPAMD_DMS_OVERRIDE_D} ]] && [[ -z $(find "${RSPAMD_DMS_OVERRIDE_D}" -maxdepth 0 -empty) ]]; then
    cp "${RSPAMD_DMS_OVERRIDE_D}/"* "${RSPAMD_OVERRIDE_D}"
  fi

  if [[ ${DMS_ENABLE_AMAVIS} -eq 1 ]] || [[ ${DMS_ENABLE_SPAMASSASSIN} -eq 1 ]]; then
    __rspamd__log 'warn' 'Running Amavis/SA & Rspamd at the same time is discouraged'
  fi

  if [[ ${DMS_ENABLE_OPENDKIM} -eq 1 ]]; then
    __rspamd__log 'warn' 'Running OpenDKIM & Rspamd at the same time is discouraged - we recommend Rspamd for DKIM checks (enabled with Rspamd by default) & signing'
  fi

  if [[ ${DMS_ENABLE_OPENDMARC} -eq 1 ]]; then
    __rspamd__log 'warn' 'Running OpenDMARC & Rspamd at the same time is discouraged - we recommend Rspamd for DMARC checks (enabled with Rspamd by default)'
  fi

  if [[ ${DMS_ENABLE_POLICYD_SPF} -eq 1 ]]; then
    __rspamd__log 'warn' 'Running policyd-spf & Rspamd at the same time is discouraged - we recommend Rspamd for SPF checks (enabled with Rspamd by default)'
  fi

  if [[ ${DMS_ENABLE_POSTGREY} -eq 1 ]] && [[ ${DMS_RSPAMD_GREYLISTING} -eq 1 ]]; then
    __rspamd__log 'warn' 'Running Postgrey & Rspamd at the same time is discouraged - we recommend Rspamd for greylisting'
  fi
}

# Keep in sync with `rootfs/usr/local/lib/dms/startup/setup.d/log.sh:_setup_logrotate()`
function __rspamd__setup_logfile() {
  cat >/etc/logrotate.d/rspamd << EOF
/var/log/mail/rspamd.log
{
  compress
  copytruncate
  delaycompress
  rotate ${DMS_LOGROTATE_COUNT}
  ${DMS_LOGROTATE_INTERVAL}
}
EOF
}

# Sets up Valkey. In case the user does not use a dedicated Valkey instance, we
# supply a configuration for our local Valkey instance which is started later.
function __rspamd__setup_valkey() {
  if _env_var_expect_zero_or_one 'DMS_ENABLE_RSPAMD_VALKEY' && [[ ${DMS_ENABLE_RSPAMD_VALKEY} -eq 1 ]]; then
    __rspamd__log 'debug' 'Internal Valkey is enabled, adding configuration'
    cat >"${RSPAMD_LOCAL_D}/redis.conf" << "EOF"
# documentation: https://rspamd.com/doc/configuration/redis.html

servers = "127.0.0.1:6379";

EOF

    # We do not use `{{HOSTNAME}}` but only `{{COMPRESS}}` to better support
    # Kubernetes, see https://github.com/orgs/docker-mailserver/discussions/3922
    cat >"${RSPAMD_LOCAL_D}/history_redis.conf" << "EOF"
# documentation: https://rspamd.com/doc/modules/history_redis.html

key_prefix = "rs_history{{COMPRESS}}";

EOF

    # Here we adjust the Valkey default configuration that we supply to Valkey when starting it.
    # NOTE: `/var/lib/valkey/` is symlinked to `/var/mail-state/lib-valkey/` when DMS is started
    # with a volume mounted to `/var/mail-state/` for data persistence.
    # NOTE: Valkey runs as user `valkey`, which cannot write a PID file to `/run/`; supervisord does not need one.
    sedfile -i -E                              \
      -e 's|^(bind).*|\1 127.0.0.1|g'          \
      -e 's|^(daemonize).*|\1 no|g'            \
      -e 's|^(port).*|\1 6379|g'               \
      -e 's|^(loglevel).*|\1 warning|g'        \
      -e 's|^(logfile).*|\1 ""|g'              \
      -e 's|^(dir).*|\1 /var/lib/valkey|g'     \
      -e 's|^(dbfilename).*|\1 dms-dump.rdb|g' \
      -e 's|^(pidfile).*|\1 ""|g'              \
      /etc/valkey/valkey.conf
  else
    __rspamd__log 'debug' 'Rspamd will not use internal Valkey (which has been disabled)'
  fi
}

# Adjust Postfix's configuration files. We only need to append Rspamd at the end of
# `smtpd_milters` and `non_smtpd_milters` in `/etc/postfix/main.cf`. The latter covers mail
# that does not enter via `smtpd` (e.g. `sendmail`, or a Sieve vacation reply).
function __rspamd__setup_postfix() {
  __rspamd__log 'debug' "Adjusting Postfix's configuration"

  # Defer mail while Rspamd is unavailable, instead of accepting it unchecked (`milter_default_action`). `tempfail` keeps
  # the session open, so a client can cause `too many errors`, for which Fail2ban bans it. `shutdown` closes the session.
  postconf 'rspamd_milter = { inet:localhost:11332, default_action=shutdown }'
  # shellcheck disable=SC2016
  _add_to_or_update_postfix_main 'smtpd_milters' '$rspamd_milter'
  # shellcheck disable=SC2016
  _add_to_or_update_postfix_main 'non_smtpd_milters' '$rspamd_milter'
}

# If ClamAV is enabled, we will integrate it into Rspamd.
function __rspamd__setup_clamav() {
  if _env_var_expect_zero_or_one 'DMS_ENABLE_CLAMAV' && [[ ${DMS_ENABLE_CLAMAV} -eq 1 ]]; then
    __rspamd__log 'debug' 'Enabling ClamAV integration'
    sedfile -i -E 's|^(enabled).*|\1 = true;|g' "${RSPAMD_LOCAL_D}/antivirus.conf"
    # Rspamd uses ClamAV's UNIX socket, and to be able to read it, it must be in the same group
    usermod -a -G clamav _rspamd

    if [[ ${DMS_CLAMAV_MESSAGE_SIZE_LIMIT} != '25M' ]]; then
      local SIZE_IN_BYTES
      SIZE_IN_BYTES=$(numfmt --from=si "${DMS_CLAMAV_MESSAGE_SIZE_LIMIT}")
      __rspamd__log 'trace' "Adjusting maximum size for ClamAV to ${SIZE_IN_BYTES} bytes (${DMS_CLAMAV_MESSAGE_SIZE_LIMIT})"
      sedfile -i -E "s|(.*max_size =).*|\1 ${SIZE_IN_BYTES};|" "${RSPAMD_LOCAL_D}/antivirus.conf"
    fi
  else
    __rspamd__log 'debug' 'Rspamd will not use ClamAV (which has not been enabled)'
  fi
}

# Uses `DMS_FQDN` in the header `X-Rspamd-Server`, instead of the hostname of the container.
function __rspamd__setup_milter_headers() {
  __rspamd__log 'debug' "Setting the hostname for 'X-Rspamd-Server'"
  sedfile -i -E "s|^( +hostname =).*|\1 \"${DMS_FQDN}\";|" "${RSPAMD_LOCAL_D}/milter_headers.conf"
}

# Disables certain modules by default. This can be overwritten by the user later.
# We disable the modules listed in `DISABLE_MODULES` as we believe these modules
# are not commonly used and the average user does not need them. As a consequence,
# disabling them saves resources.
function __rspamd__setup_default_modules() {
  __rspamd__log 'debug' 'Disabling default modules'

  # This array contains all the modules we disable by default. They
  # can be re-enabled later (in `__rspamd__handle_user_modules_adjustments`)
  # with `rspamd-modules.conf`.
  local DISABLE_MODULES=(
    clickhouse
    elastic
    reputation
    spamassassin
    url_redirector
    metric_exporter
  )

  readonly -a DISABLE_MODULES
  local MODULE
  for MODULE in "${DISABLE_MODULES[@]}"; do
    __rspamd__helper__enable_disable_module "${MODULE}" 'false'
  done
}

# This function sets up intelligent learning of Junk, by
#
# 1. enabling auto-learn for the classifier-bayes module
# 2. setting up sieve scripts that detect when a user is moving e-mail
#    from or to the "Junk" folder, and learning them as ham or spam.
function __rspamd__setup_learning() {
  if _env_var_expect_zero_or_one 'DMS_RSPAMD_LEARN' && [[ ${DMS_RSPAMD_LEARN} -eq 1 ]]; then
    __rspamd__log 'debug' 'Setting up intelligent learning of spam and ham'

    local SIEVE_PIPE_BIN_DIR='/usr/lib/dovecot/sieve-pipe'
    readonly SIEVE_PIPE_BIN_DIR
    ln -s "$(type -f -P rspamc)" "${SIEVE_PIPE_BIN_DIR}/rspamc"

    cp /etc/dovecot/features/rspamd-learn.conf /etc/dovecot/features.d/rspamd-learn.conf

    cat >"${SIEVE_PIPE_BIN_DIR}/learn-spam.sieve" << EOF
require ["vnd.dovecot.pipe", "copy", "imapsieve"];
pipe :copy "rspamc" ["-h", "127.0.0.1:11334", "learn_spam"];
EOF

    # The `imapsieve_from Junk` trigger fires for every copy out of `Junk`, wherever it goes. We
    # do not learn messages as ham that are deleted (moved to Trash) or copied within `Junk` itself.
    # The quoted heredoc keeps Bash from expanding the Sieve variables and the backslash.
    # ref: https://doc.dovecot.org/2.4.5/core/config/spam_reporting.html
    cat >"${SIEVE_PIPE_BIN_DIR}/learn-ham.sieve" << "EOF"
require ["vnd.dovecot.pipe", "copy", "imapsieve", "environment", "variables", "special-use"];

if environment :matches "imap.mailbox" "*" {
  set "mailbox" "${1}";
}

if anyof (string "${mailbox}" "Junk", specialuse_exists "${mailbox}" "\\Trash") {
  stop;
}

pipe :copy "rspamc" ["-h", "127.0.0.1:11334", "learn_ham"];
EOF

    sievec "${SIEVE_PIPE_BIN_DIR}/learn-spam.sieve"
    sievec "${SIEVE_PIPE_BIN_DIR}/learn-ham.sieve"
  else
    __rspamd__log 'debug' 'Intelligent learning of spam and ham is disabled'
  fi
}

# Sets up greylisting with the greylisting module (see
# https://rspamd.com/doc/modules/greylisting.html).
function __rspamd__setup_greylisting() {
  if _env_var_expect_zero_or_one 'DMS_RSPAMD_GREYLISTING' && [[ ${DMS_RSPAMD_GREYLISTING} -eq 1 ]]; then
    __rspamd__log 'debug' 'Enabling greylisting'
    sedfile -i -E "s|(enabled =).*|\1 true;|g" "${RSPAMD_LOCAL_D}/greylist.conf"
  else
    __rspamd__log 'debug' 'Greylisting is disabled'
  fi
}

# This function handles setup of the Hfilter module (see
# https://www.rspamd.com/doc/modules/hfilter.html). This module is mainly
# used for hostname checks, and whether or not a reverse-DNS check
# succeeds.
function __rspamd__setup_hfilter_group() {
  local MODULE_FILE="${RSPAMD_LOCAL_D}/hfilter_group.conf"
  readonly MODULE_FILE
  if _env_var_expect_zero_or_one 'DMS_RSPAMD_HFILTER' && [[ ${DMS_RSPAMD_HFILTER} -eq 1 ]]; then
    __rspamd__log 'debug' 'Hfilter (group) module is enabled'
    # Check if we received a number first
    if _env_var_expect_integer 'DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE' \
    && [[ ${DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE} -ne 6 ]]; then
      __rspamd__log 'trace' "Adjusting score for 'HFILTER_HOSTNAME_UNKNOWN' in Hfilter group module to ${DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE}"
      sedfile -i -E \
        "s|(.*score =).*(# __TAG__HFILTER_HOSTNAME_UNKNOWN)|\1 ${DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE}; \2|g" \
        "${MODULE_FILE}"
    else
      __rspamd__log 'trace' "Not adjusting score for 'HFILTER_HOSTNAME_UNKNOWN' in Hfilter group module"
    fi
  else
    __rspamd__log 'debug' 'Disabling Hfilter (group) module'
    rm -f "${MODULE_FILE}"
  fi
}


# This function handles setup of the neural module (see
# https://www.rspamd.com/doc/modules/neural.html). This module is experimental
# but can enhance anti-spam scoring possibly.
function __rspamd__setup_neural() {
  if _env_var_expect_zero_or_one 'DMS_RSPAMD_NEURAL' && [[ ${DMS_RSPAMD_NEURAL} -eq 1 ]]; then
    __rspamd__log 'debug' 'Enabling Neural module'
    __rspamd__log 'warn' 'The Neural module is still experimental (in Rspamd) and hence not tested in DMS'
  else
    __rspamd__log 'debug' 'Neural module is disabled'
    rm -f "${RSPAMD_LOCAL_D}/neural.conf"
    rm -f "${RSPAMD_LOCAL_D}/neural_group.conf"
    __rspamd__helper__enable_disable_module 'neural' 'false'
  fi
}


# If 'DMS_RSPAMD_CHECK_AUTHENTICATED' is enabled, then content checks for all users, i.e.
# also for authenticated users, are performed.
#
# The default that DMS ships does not check authenticated users. In case the checks are
# enabled, this function will remove the part of the Rspamd configuration that disables
# checks for authenticated users.
function __rspamd__setup_check_authenticated() {
  local MODULE_FILE="${RSPAMD_LOCAL_D}/settings.conf"
  readonly MODULE_FILE
  if _env_var_expect_zero_or_one 'DMS_RSPAMD_CHECK_AUTHENTICATED' \
  && [[ ${DMS_RSPAMD_CHECK_AUTHENTICATED} -eq 0 ]]; then
    __rspamd__log 'debug' 'Content checks for authenticated users are disabled'
  else
    __rspamd__log 'debug' 'Enabling content checks for authenticated users'
    sedfile -i -E '/DMS::SED_TAG::1::START/,/DMS::SED_TAG::1::END/d' "${MODULE_FILE}"
  fi
}

# If 'DMS_RSPAMD_DMARC_REPORTS' is enabled, Rspamd stores the data for DMARC aggregate reports and a daily
# cron job sends them through a Postfix service on loopback. Values from the user's own config win.
function __rspamd__setup_dmarc_reporting() {
  if _env_var_expect_zero_or_one 'DMS_RSPAMD_DMARC_REPORTS' && [[ ${DMS_RSPAMD_DMARC_REPORTS} -eq 1 ]]; then
    __rspamd__log 'debug' 'Enabling DMARC aggregate reports'
    # The address is written to the Postfix service and to Rspamd's config, so it must not need quoting
    if [[ ! ${DMS_POSTMASTER_ADDRESS} =~ ^[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+$ ]]; then
      __rspamd__log 'warn' "'DMS_RSPAMD_DMARC_REPORTS=1' requires 'DMS_POSTMASTER_ADDRESS' to be a plain address (letters, digits and '._+-'); no DMARC reports will be sent"
      return 0
    fi

    # A file that was not written by DMS (e.g. a bind mount) is kept as is
    local DMARC_CONF="${RSPAMD_LOCAL_D}/dmarc.conf"
    if [[ -f ${DMARC_CONF} ]] && ! grep -q '^# DMS::managed' "${DMARC_CONF}"; then
      __rspamd__log 'warn' "'${DMARC_CONF}' already exists and is kept, set 'reporting' (with 'smtp_port = 10026') there yourself"
    else
      cat >"${DMARC_CONF}" << EOF
# DMS::managed (documentation: https://rspamd.com/doc/modules/dmarc.html#reporting)

reporting {
  enabled = true;
  email = "${DMS_POSTMASTER_ADDRESS}";
  domain = "${DOMAINNAME}";
  org_name = "${DOMAINNAME}";
  smtp = "127.0.0.1";
  smtp_port = 10026;
}
EOF
    fi

    # Port 25 does not relay for loopback clients (`mynetworks` is empty by default), this service on
    # loopback only does, and only for the sender of the reports. The recipients are other domains.
    if ! grep -q '^127.0.0.1:10026 ' /etc/postfix/master.cf; then
      cat >>/etc/postfix/master.cf << EOF

127.0.0.1:10026 inet n       -       n       -       -       smtpd
  -o syslog_name=postfix/dmarc-reports
  -o milter_macro_daemon_name=DMARC_REPORT
  -o mynetworks=127.0.0.0/8
  -o smtpd_client_restrictions=permit_mynetworks,reject
  -o smtpd_helo_restrictions=
  -o { smtpd_sender_restrictions = check_sender_access inline:{ ${DMS_POSTMASTER_ADDRESS}=OK }, reject }
  -o smtpd_relay_restrictions=permit_mynetworks,reject
  -o smtpd_recipient_restrictions=
  -o smtpd_data_restrictions=
EOF
    fi

    # Errors (stderr) and the summary (stdout, e.g. "No reports for ..." also when Valkey is unreachable) both go to the mail log
    echo '30 0 * * * _rspamd { /usr/bin/rspamadm dmarc_report 2>&1 >&3 | /usr/bin/logger -t rspamd-dmarc-report -p mail.err; } 3>&1 | /usr/bin/logger -t rspamd-dmarc-report -p mail.info' >/etc/cron.d/rspamd-dmarc-report
    chmod 644 /etc/cron.d/rspamd-dmarc-report
  else
    __rspamd__log 'debug' 'DMARC aggregate reports are disabled'
  fi
}

# The collected report data is stored in Valkey (or Redis), without it no reports can be sent.
function __rspamd__check_dmarc_reporting() {
  [[ ${DMS_RSPAMD_DMARC_REPORTS} -eq 1 ]] || return 0

  if ! rspamadm configdump redis | grep -q 'servers ='; then
    __rspamd__log 'warn' "'DMS_RSPAMD_DMARC_REPORTS=1' requires Valkey (or Redis), but no server is configured (see 'DMS_ENABLE_RSPAMD_VALKEY'); no DMARC reports will be sent"
  fi
}

# This function performs a simple check on the queried rspamd DKIM configuration:
# - Acquire all private key file locations and check whether they exist and can be accessed by Rspamd.
# - We are not checking paths that contain the '$' symbol.
function __rspamd__check_dkim_permissions() {
  local KEY_FILE
  while read -r KEY_FILE; do
    if [[ -f ${KEY_FILE} ]]; then
      __rspamd__log 'trace' "Checking DKIM file '${KEY_FILE}'"
      # See https://serverfault.com/a/829314 for an explanation on `-exec false {} +`
      # We additionally resolve symbolic links to check the permissions of the actual files
      if find "$(realpath -L "${KEY_FILE}")" \( -user _rspamd -or -group _rspamd -or -perm -o=r \) \
        -exec false {} +; then
        __rspamd__log 'warn' "Rspamd DKIM private key file '${KEY_FILE}' does not appear to have correct permissions/ownership for Rspamd to use it"
      else
        __rspamd__log 'trace' "DKIM file '${KEY_FILE}' permissions and ownership appear correct"
      fi
    else
      __rspamd__log 'warn' "Rspamd DKIM private key file '${KEY_FILE}' is configured for usage, but does not appear to exist"
    fi
  done < <(rspamadm configdump dkim_signing | grep 'path =' | grep -v -F '$' | awk '{print $3}' | tr -d ';"')
}
