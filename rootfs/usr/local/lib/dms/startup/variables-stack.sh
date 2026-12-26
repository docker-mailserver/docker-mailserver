#!/bin/bash

# shellcheck disable=SC2034
declare -A VARS

function _early_variables_setup() {
  __ensure_valid_log_level
  __environment_variables_reject_old_names
  __environment_variables_from_files
  _obtain_hostname_and_domainname
  __environment_variables_general_setup

  [[ ${DMS_ACCOUNT_PROVISIONER} == 'LDAP' ]] && __environment_variables_ldap
  [[ ${DMS_ENABLE_OAUTH2} -eq 1 ]]           && __environment_variables_oauth2
  [[ ${DMS_ENABLE_SASLAUTHD} -eq 1 ]]        && __environment_variables_saslauthd

  __environment_variables_export
}

# Fails the startup when an ENV is set that DMS renamed or removed, otherwise it would be ignored silently.
# This includes ENV with an empty value, and ENV with a `__FILE` suffix.
function __environment_variables_reject_old_names() {
  # Renamed in DMS v19 by adding the prefix `DMS_`:
  local PREFIXED_NAMES=(
    ACCOUNT_PROVISIONER AMAVIS_LOGLEVEL CLAMAV_MESSAGE_SIZE_LIMIT DEFAULT_RELAY_HOST DOVECOT_BASE
    DOVECOT_AUTH_CACHE_NEGATIVE_TTL DOVECOT_AUTH_CACHE_SIZE DOVECOT_AUTH_CACHE_TTL
    DOVECOT_DEFAULT_PASS_SCHEME DOVECOT_DN DOVECOT_DNPASS DOVECOT_INET_PROTOCOLS DOVECOT_LDAP_VERSION
    DOVECOT_MAILBOX_FORMAT DOVECOT_PASSDB_LDAP_BIND DOVECOT_PASSDB_LDAP_FILTER DOVECOT_PASS_ATTRS DOVECOT_TLS
    DOVECOT_URIS DOVECOT_USERDB_LDAP_FILTER DOVECOT_USER_ATTRS ENABLE_AMAVIS ENABLE_CLAMAV ENABLE_DNSBL
    ENABLE_FAIL2BAN ENABLE_FETCHMAIL ENABLE_GETMAIL ENABLE_IMAP ENABLE_MANAGESIEVE ENABLE_MTA_STS ENABLE_OAUTH2
    ENABLE_OPENDKIM ENABLE_OPENDMARC ENABLE_POLICYD_SPF ENABLE_POP3 ENABLE_POSTGREY ENABLE_QUOTAS ENABLE_RSPAMD
    ENABLE_RSPAMD_VALKEY ENABLE_SASLAUTHD ENABLE_SHARED_MAILBOXES ENABLE_SPAMASSASSIN ENABLE_SPAMASSASSIN_KAM
    ENABLE_SRS ENABLE_UPDATE_CHECK FAIL2BAN_BLOCKTYPE FETCHMAIL_PARALLEL FETCHMAIL_POLL GETMAIL_IDLE
    GETMAIL_PARALLEL GETMAIL_POLL LOGROTATE_COUNT LOGROTATE_INTERVAL LOGWATCH_INTERVAL LOGWATCH_RECIPIENT
    LOGWATCH_SENDER LOG_LEVEL MARK_SPAM_AS_READ MOVE_SPAM_TO_JUNK OAUTH2_INTROSPECTION_URL PFLOGSUMM_RECIPIENT
    PFLOGSUMM_SENDER PFLOGSUMM_TRIGGER POSTFIX_DAGENT POSTFIX_INET_PROTOCOLS POSTFIX_MAILBOX_SIZE_LIMIT
    POSTFIX_MESSAGE_SIZE_LIMIT POSTFIX_REJECT_UNKNOWN_CLIENT_HOSTNAME POSTGREY_AUTO_WHITELIST_CLIENTS
    POSTGREY_DELAY POSTGREY_MAX_AGE POSTGREY_TEXT POSTMASTER_ADDRESS POSTSCREEN_ACTION PROXY_PROTOCOL_FIREWALL
    PROXY_PROTOCOL_TRUSTED_NETWORKS RELAY_HOST RELAY_PASSWORD RELAY_PORT RELAY_USER REPORT_RECIPIENT
    REPORT_SENDER RSPAMD_CHECK_AUTHENTICATED RSPAMD_DMARC_REPORTS RSPAMD_GREYLISTING RSPAMD_HFILTER
    RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE RSPAMD_LEARN RSPAMD_NEURAL SASLAUTHD_LDAP_AUTH_METHOD
    SASLAUTHD_LDAP_BIND_DN SASLAUTHD_LDAP_FILTER SASLAUTHD_LDAP_MECH SASLAUTHD_LDAP_PASSWORD
    SASLAUTHD_LDAP_PASSWORD_ATTR SASLAUTHD_LDAP_SEARCH_BASE SASLAUTHD_LDAP_SERVER SASLAUTHD_LDAP_START_TLS
    SASLAUTHD_LDAP_TLS_CACERT_DIR SASLAUTHD_LDAP_TLS_CACERT_FILE SASLAUTHD_LDAP_TLS_CHECK_PEER
    SASLAUTHD_MECHANISMS SASLAUTHD_MECH_OPTIONS SA_KILL SA_SHORTCIRCUIT_BAYES_HAM SA_SHORTCIRCUIT_BAYES_SPAM
    SA_TAG SA_TAG2 SMTP_ONLY SPAMASSASSIN_SPAM_TO_INBOX SPAM_SUBJECT SPOOF_PROTECTION SRS_DOMAINNAME
    SRS_EXCLUDE_DOMAINS SRS_SECRET SRS_SENDER_CLASSES SSL_ALT_CERT_PATH SSL_ALT_KEY_PATH SSL_CERT_PATH
    SSL_DOMAIN SSL_KEY_PATH SSL_TYPE SUPERVISOR_LOGLEVEL UPDATE_CHECK_INTERVAL VIRUSMAILS_DELETE_DELAY
  )
  # Settings of the Postfix LDAP tables (see `setup.d/ldap.sh:_postfix_ldap_settings_from_env()`), also renamed by adding the prefix:
  local REGEX_POSTFIX_LDAP='^(LDAP|POSTFIX_(USERS|GROUPS|ALIASES|DOMAINS|SENDERS))_(SERVER_HOST|SERVER_PORT|TIMEOUT|SEARCH_BASE'
  REGEX_POSTFIX_LDAP+='|QUERY_FILTER|RESULT_FORMAT|DOMAIN|((SPECIAL|TERMINAL|LEAF)_)?RESULT_ATTRIBUTE|SCOPE|BIND|BIND_DN|BIND_PW'
  REGEX_POSTFIX_LDAP+='|(RECURSION|EXPANSION|SIZE)_LIMIT|DEREFERENCE|CHASE_REFERRALS|VERSION|DEBUGLEVEL|SASL_(MECHS|REALM|AUTHZ_ID|MINSSF)'
  REGEX_POSTFIX_LDAP+='|START_TLS|TLS_(CA_CERT_DIR|CA_CERT_FILE|CERT|KEY|REQUIRE_CERT|RANDOM_FILE|CIPHER_SUITE))$'

  # Renamed in another way, or removed (empty):
  local -A REPLACEMENTS=(
    # DMS v19
    [DOVECOT_AUTH_BIND]='DMS_DOVECOT_PASSDB_LDAP_BIND'
    [DOVECOT_PASS_FILTER]='DMS_DOVECOT_PASSDB_LDAP_FILTER'
    [DOVECOT_USER_FILTER]='DMS_DOVECOT_USERDB_LDAP_FILTER'
    [OVERRIDE_HOSTNAME]='DMS_FQDN'
    # DMS v18
    [NETWORK_INTERFACE]=''
    [PERMIT_DOCKER]='DMS_TRUSTED_NETWORKS'
    [TLS_LEVEL]='DMS_TLS_LEVEL'
    # DMS v17
    [ENABLE_RSPAMD_REDIS]='DMS_ENABLE_RSPAMD_VALKEY'
    [LDAP_QUERY_FILTER_ALIAS]='DMS_POSTFIX_ALIASES_QUERY_FILTER'
    [LDAP_QUERY_FILTER_DOMAIN]='DMS_POSTFIX_DOMAINS_QUERY_FILTER'
    [LDAP_QUERY_FILTER_GROUP]='DMS_POSTFIX_GROUPS_QUERY_FILTER'
    [LDAP_QUERY_FILTER_SENDERS]='DMS_POSTFIX_SENDERS_QUERY_FILTER'
    [LDAP_QUERY_FILTER_USER]='DMS_POSTFIX_USERS_QUERY_FILTER'
    # DMS v16
    [SA_SPAM_SUBJECT]='DMS_SPAM_SUBJECT'
    # DMS v13
    [ENABLE_LDAP]='DMS_ACCOUNT_PROVISIONER=LDAP'
  )

  local NAME
  for NAME in "${PREFIXED_NAMES[@]}"; do
    REPLACEMENTS[${NAME}]="DMS_${NAME}"
  done

  local ENV_NAME SUFFIX FOUND_OLD_NAME=0
  while read -r ENV_NAME; do
    NAME=${ENV_NAME%__FILE}
    SUFFIX=${ENV_NAME#"${NAME}"}
    [[ ${NAME} =~ ${REGEX_POSTFIX_LDAP} ]] && REPLACEMENTS[${NAME}]="DMS_${NAME}"
    [[ -v REPLACEMENTS[${NAME}] ]] || continue

    FOUND_OLD_NAME=1
    if [[ -n ${REPLACEMENTS[${NAME}]} ]]; then
      _log 'error' "The ENV '${ENV_NAME}' is not supported anymore, use '${REPLACEMENTS[${NAME}]}${SUFFIX}' instead"
    else
      _log 'error' "The ENV '${ENV_NAME}' has been removed, unset it"
    fi
  done < <(compgen -e)

  if [[ ${FOUND_OLD_NAME} -eq 1 ]]; then
    _dms_panic__general 'ENV with old names are set (see the errors above, and the changelog for changes to their values)'
  fi
}

# This function sets almost all environment variables. This involves setting
# a default if no value was provided and writing the variable and its value
# to the VARS map.
function __environment_variables_general_setup() {
  _log 'debug' 'Handling general environment variable setup'

  # these variables must be defined first
  # they are used as default values for other variables

  VARS[DMS_POSTMASTER_ADDRESS]="${DMS_POSTMASTER_ADDRESS:=postmaster@${DOMAINNAME}}"
  VARS[DMS_REPORT_RECIPIENT]="${DMS_REPORT_RECIPIENT:=${DMS_POSTMASTER_ADDRESS}}"
  VARS[DMS_REPORT_SENDER]="${DMS_REPORT_SENDER:=mailserver-report@${HOSTNAME}}"
  VARS[DMS_VMAIL_UID]="${DMS_VMAIL_UID:=5000}"
  VARS[DMS_VMAIL_GID]="${DMS_VMAIL_GID:=5000}"

  # user-customizable are next

  _log 'trace' 'Setting anti-spam & anti-virus environment variables'

  VARS[DMS_AMAVIS_LOGLEVEL]="${DMS_AMAVIS_LOGLEVEL:=0}"
  VARS[DMS_CLAMAV_MESSAGE_SIZE_LIMIT]="${DMS_CLAMAV_MESSAGE_SIZE_LIMIT:=25M}"
  VARS[DMS_FAIL2BAN_BLOCKTYPE]="${DMS_FAIL2BAN_BLOCKTYPE:=drop}"
  VARS[DMS_MOVE_SPAM_TO_JUNK]="${DMS_MOVE_SPAM_TO_JUNK:=1}"
  VARS[DMS_MARK_SPAM_AS_READ]="${DMS_MARK_SPAM_AS_READ:=0}"
  VARS[DMS_POSTGREY_AUTO_WHITELIST_CLIENTS]="${DMS_POSTGREY_AUTO_WHITELIST_CLIENTS:=5}"
  VARS[DMS_POSTGREY_DELAY]="${DMS_POSTGREY_DELAY:=300}"
  VARS[DMS_POSTGREY_MAX_AGE]="${DMS_POSTGREY_MAX_AGE:=35}"
  VARS[DMS_POSTGREY_TEXT]="${DMS_POSTGREY_TEXT:=Delayed by Postgrey}"
  VARS[DMS_POSTSCREEN_ACTION]="${DMS_POSTSCREEN_ACTION:=enforce}"
  VARS[DMS_RSPAMD_CHECK_AUTHENTICATED]="${DMS_RSPAMD_CHECK_AUTHENTICATED:=0}"
  VARS[DMS_RSPAMD_DMARC_REPORTS]="${DMS_RSPAMD_DMARC_REPORTS:=0}"
  VARS[DMS_RSPAMD_GREYLISTING]="${DMS_RSPAMD_GREYLISTING:=0}"
  VARS[DMS_RSPAMD_HFILTER]="${DMS_RSPAMD_HFILTER:=1}"
  VARS[DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE]="${DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE:=6}"
  VARS[DMS_RSPAMD_NEURAL]="${DMS_RSPAMD_NEURAL:=0}"
  VARS[DMS_RSPAMD_LEARN]="${DMS_RSPAMD_LEARN:=0}"
  VARS[DMS_SA_KILL]=${DMS_SA_KILL:="10.0"}
  VARS[DMS_SPAM_SUBJECT]=${DMS_SPAM_SUBJECT:=}
  VARS[DMS_SA_TAG]=${DMS_SA_TAG:="2.0"}
  VARS[DMS_SA_TAG2]=${DMS_SA_TAG2:="6.31"}
  VARS[DMS_SPAMASSASSIN_SPAM_TO_INBOX]="${DMS_SPAMASSASSIN_SPAM_TO_INBOX:=1}"
  VARS[DMS_SPOOF_PROTECTION]="${DMS_SPOOF_PROTECTION:=0}"
  VARS[DMS_VIRUSMAILS_DELETE_DELAY]="${DMS_VIRUSMAILS_DELETE_DELAY:=7}"

  _log 'trace' 'Setting service-enabling environment variables'

  VARS[DMS_ENABLE_AMAVIS]="${DMS_ENABLE_AMAVIS:=0}"
  VARS[DMS_ENABLE_CLAMAV]="${DMS_ENABLE_CLAMAV:=0}"
  VARS[DMS_ENABLE_DNSBL]="${DMS_ENABLE_DNSBL:=0}"
  VARS[DMS_ENABLE_FAIL2BAN]="${DMS_ENABLE_FAIL2BAN:=0}"
  VARS[DMS_ENABLE_FETCHMAIL]="${DMS_ENABLE_FETCHMAIL:=0}"
  VARS[DMS_ENABLE_GETMAIL]="${DMS_ENABLE_GETMAIL:=0}"
  VARS[DMS_ENABLE_MANAGESIEVE]="${DMS_ENABLE_MANAGESIEVE:=0}"
  VARS[DMS_ENABLE_MTA_STS]="${DMS_ENABLE_MTA_STS:=0}"
  VARS[DMS_ENABLE_OAUTH2]="${DMS_ENABLE_OAUTH2:=0}"
  VARS[DMS_ENABLE_OPENDKIM]="${DMS_ENABLE_OPENDKIM:=0}"
  VARS[DMS_ENABLE_OPENDMARC]="${DMS_ENABLE_OPENDMARC:=0}"
  VARS[DMS_ENABLE_POLICYD_SPF]="${DMS_ENABLE_POLICYD_SPF:=0}"
  VARS[DMS_ENABLE_POP3]="${DMS_ENABLE_POP3:=0}"
  VARS[DMS_ENABLE_IMAP]="${DMS_ENABLE_IMAP:=1}"
  VARS[DMS_ENABLE_POSTGREY]="${DMS_ENABLE_POSTGREY:=0}"
  VARS[DMS_ENABLE_RSPAMD]="${DMS_ENABLE_RSPAMD:=1}"
  VARS[DMS_ENABLE_RSPAMD_VALKEY]="${DMS_ENABLE_RSPAMD_VALKEY:=${DMS_ENABLE_RSPAMD}}"
  VARS[DMS_ENABLE_SASLAUTHD]="${DMS_ENABLE_SASLAUTHD:=0}"
  VARS[DMS_ENABLE_SHARED_MAILBOXES]="${DMS_ENABLE_SHARED_MAILBOXES:=0}"
  VARS[DMS_ENABLE_SPAMASSASSIN]="${DMS_ENABLE_SPAMASSASSIN:=0}"
  VARS[DMS_ENABLE_SPAMASSASSIN_KAM]="${DMS_ENABLE_SPAMASSASSIN_KAM:=0}"
  VARS[DMS_ENABLE_SRS]="${DMS_ENABLE_SRS:=0}"
  VARS[DMS_ENABLE_UPDATE_CHECK]="${DMS_ENABLE_UPDATE_CHECK:=1}"

  _log 'trace' 'Setting IP, DNS and SSL environment variables'

  VARS[DMS_DEFAULT_RELAY_HOST]="${DMS_DEFAULT_RELAY_HOST:=}"
  VARS[DMS_FQDN]="${DMS_FQDN:-}"
  VARS[DMS_RELAY_HOST]="${DMS_RELAY_HOST:=}"
  VARS[DMS_SSL_TYPE]="${DMS_SSL_TYPE:=}"
  VARS[DMS_TLS_LEVEL]="${DMS_TLS_LEVEL:=modern}"

  _log 'trace' 'Setting Dovecot- and Postfix-specific environment variables'

  VARS[DMS_DOVECOT_INET_PROTOCOLS]="${DMS_DOVECOT_INET_PROTOCOLS:=all}"
  VARS[DMS_DOVECOT_MAILBOX_FORMAT]="${DMS_DOVECOT_MAILBOX_FORMAT:=maildir}"
  VARS[DMS_DOVECOT_TLS]="${DMS_DOVECOT_TLS:=no}"

  VARS[DMS_POSTFIX_DAGENT]="${DMS_POSTFIX_DAGENT:=}"
  VARS[DMS_POSTFIX_INET_PROTOCOLS]="${DMS_POSTFIX_INET_PROTOCOLS:=all}"
  VARS[DMS_POSTFIX_MAILBOX_SIZE_LIMIT]="${DMS_POSTFIX_MAILBOX_SIZE_LIMIT:=0}"
  VARS[DMS_POSTFIX_MESSAGE_SIZE_LIMIT]="${DMS_POSTFIX_MESSAGE_SIZE_LIMIT:=25000000}" # 25 MB, not above `max_size` in Rspamd's `antivirus.conf`
  VARS[DMS_POSTFIX_REJECT_UNKNOWN_CLIENT_HOSTNAME]="${DMS_POSTFIX_REJECT_UNKNOWN_CLIENT_HOSTNAME:=0}"

  _log 'trace' 'Setting SRS specific environment variables'

  VARS[DMS_SRS_DOMAINNAME]="${DMS_SRS_DOMAINNAME:=${DOMAINNAME}}"
  VARS[DMS_SRS_EXCLUDE_DOMAINS]="${DMS_SRS_EXCLUDE_DOMAINS:=}"
  VARS[DMS_SRS_SECRET]="${DMS_SRS_SECRET:=}"
  VARS[DMS_SRS_SENDER_CLASSES]="${DMS_SRS_SENDER_CLASSES:=envelope_sender}"

  _log 'trace' 'Setting miscellaneous environment variables'

  VARS[DMS_ACCOUNT_PROVISIONER]="${DMS_ACCOUNT_PROVISIONER:=FILE}"
  VARS[DMS_CONFIG_POLL]="${DMS_CONFIG_POLL:=2}"
  VARS[DMS_TRUSTED_NETWORKS]="${DMS_TRUSTED_NETWORKS:=none}"
  VARS[DMS_FETCHMAIL_PARALLEL]="${DMS_FETCHMAIL_PARALLEL:=0}"
  VARS[DMS_FETCHMAIL_POLL]="${DMS_FETCHMAIL_POLL:=300}"
  VARS[DMS_GETMAIL_POLL]="${DMS_GETMAIL_POLL:=5}"
  VARS[DMS_GETMAIL_PARALLEL]="${DMS_GETMAIL_PARALLEL:=0}"
  VARS[DMS_GETMAIL_IDLE]="${DMS_GETMAIL_IDLE:=}"
  VARS[DMS_LOG_LEVEL]="${DMS_LOG_LEVEL:=info}"
  VARS[DMS_LOGROTATE_INTERVAL]="${DMS_LOGROTATE_INTERVAL:=weekly}"
  VARS[DMS_LOGROTATE_COUNT]="${DMS_LOGROTATE_COUNT:=4}"
  VARS[DMS_LOGWATCH_INTERVAL]="${DMS_LOGWATCH_INTERVAL:=none}"
  VARS[DMS_LOGWATCH_RECIPIENT]="${DMS_LOGWATCH_RECIPIENT:=${DMS_REPORT_RECIPIENT}}"
  VARS[DMS_LOGWATCH_SENDER]="${DMS_LOGWATCH_SENDER:=${DMS_REPORT_SENDER}}"
  VARS[DMS_PFLOGSUMM_RECIPIENT]="${DMS_PFLOGSUMM_RECIPIENT:=${DMS_REPORT_RECIPIENT}}"
  VARS[DMS_PFLOGSUMM_SENDER]="${DMS_PFLOGSUMM_SENDER:=${DMS_REPORT_SENDER}}"
  VARS[DMS_PFLOGSUMM_TRIGGER]="${DMS_PFLOGSUMM_TRIGGER:=none}"
  VARS[DMS_PROXY_PROTOCOL_FIREWALL]="${DMS_PROXY_PROTOCOL_FIREWALL:=1}"
  VARS[DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS]="${DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS:=}"
  VARS[DMS_SMTP_ONLY]="${DMS_SMTP_ONLY:=0}"
  VARS[DMS_SUPERVISOR_LOGLEVEL]="${DMS_SUPERVISOR_LOGLEVEL:=warn}"
  VARS[TZ]="${TZ:=}"
  VARS[DMS_UPDATE_CHECK_INTERVAL]="${DMS_UPDATE_CHECK_INTERVAL:=1d}"

  _log 'trace' 'Setting environment variables that require other variables to be set first'

  # The Dovecot Quotas feature requires an IMAP service, and is opt-in with the LDAP provisioner. Disable it
  # for DMS_SMTP_ONLY and LDAP by default, unless it's been explicitly set via ENV (to avoid mismatch between
  # explicit ENV and sourcing from /etc/dms-settings)
  if [[ ${DMS_ACCOUNT_PROVISIONER} != 'FILE' || ${DMS_SMTP_ONLY} -eq 1 ]] && [[ -z ${DMS_ENABLE_QUOTAS:-} ]]; then
    _log 'debug' "'DMS_ENABLE_QUOTAS' is not set and disabled by default with your config"
    VARS[DMS_ENABLE_QUOTAS]="${DMS_ENABLE_QUOTAS:=0}"
  else
    VARS[DMS_ENABLE_QUOTAS]="${DMS_ENABLE_QUOTAS:=1}"
  fi
}

# `DMS_LOG_LEVEL` must be set early to correctly filter calls to `rootfs/usr/local/lib/dms/helpers/log.sh:_log()`
function __ensure_valid_log_level() {
  if [[ ! ${DMS_LOG_LEVEL:-info} =~ ^(trace|debug|info|warn|error)$ ]]; then
    _log 'warn' "Log level '${DMS_LOG_LEVEL}' is invalid (falling back to default: 'info')"
    DMS_LOG_LEVEL='info'
  fi
}

# This function handles environment variables related to LDAP.
# NOTE: SASLAuthd and Dovecot LDAP support inherit these common ENV.
function __environment_variables_ldap() {
  _log 'debug' 'Setting LDAP-related environment variables now'

  VARS[DMS_LDAP_BIND_DN]="${DMS_LDAP_BIND_DN:=}"
  VARS[DMS_LDAP_BIND_PW]="${DMS_LDAP_BIND_PW:=}"
  VARS[DMS_LDAP_SEARCH_BASE]="${DMS_LDAP_SEARCH_BASE:=}"
  VARS[DMS_LDAP_SERVER_HOST]="${DMS_LDAP_SERVER_HOST:=}"
  VARS[DMS_LDAP_START_TLS]="${DMS_LDAP_START_TLS:=no}"

  if [[ ${DMS_LDAP_SERVER_HOST:-'://'}      != *'://'* ]] \
  || [[ ${DMS_DOVECOT_URIS:-'://'}          != *'://'* ]] \
  || [[ ${DMS_SASLAUTHD_LDAP_SERVER:-'://'} != *'://'* ]]; then
    _log 'error' "The ENV for which LDAP host to connect to must include the URI scheme ('ldap://', 'ldaps://', 'ldapi://')"
  fi
}

function __environment_variables_oauth2() {
  _log 'debug' 'Setting OAUTH2-related environment variables now'

  VARS[DMS_OAUTH2_INTROSPECTION_URL]="${DMS_OAUTH2_INTROSPECTION_URL:=}"
}

# This function handles environment variables related to SASLAUTHD
# LDAP specific ENV handled in: `startup/setup.d/saslauthd.sh:_setup_saslauthd()`
function __environment_variables_saslauthd() {
  _log 'debug' 'Setting SASLAUTHD-related environment variables now'

  # This ENV is only used by the supervisor service config `saslauth.conf`:
  # NOTE: `pam` is set as the upstream default in `/etc/default/saslauthd`
  VARS[DMS_SASLAUTHD_MECHANISMS]="${DMS_SASLAUTHD_MECHANISMS:=ldap}"
}

# This function Writes the contents of the `VARS` map (associative array)
# to locations where they can be sourced from (e.g. `/etc/dms-settings`)
# or where they can be used by Bash directly (e.g. `/root/.bashrc`).
function __environment_variables_export() {
  _log 'debug' "Exporting environment variables now (creating '/etc/dms-settings')"

  : >/root/.bashrc     # make DMS variables available in login shells and their subprocesses
  install -m 600 /dev/null /etc/dms-settings # this file can be sourced by other scripts (contains secrets)

  local VAR
  for VAR in "${!VARS[@]}"; do
    # `@Q` quotes for the shell, a value may contain `'`:
    echo "export ${VAR}=${VARS[${VAR}]@Q}" >>/root/.bashrc
    echo "${VAR}=${VARS[${VAR}]@Q}"        >>/etc/dms-settings
  done

  sort -o /root/.bashrc     /root/.bashrc
  sort -o /etc/dms-settings /etc/dms-settings
}

# This function sets any environment variable with a value from a referenced file
# when an equivalent ENV with a `__FILE` suffix exists with a valid file path as the value.
function __environment_variables_from_files() {
  # Iterate through all ENV found with a `__FILE` suffix:
  while read -r ENV_WITH_FILE_REF; do
    # Store the value of the `__FILE` ENV:
    local FILE_PATH="${!ENV_WITH_FILE_REF}"
    # Store the ENV name without the `__FILE` suffix:
    local TARGET_ENV_NAME="${ENV_WITH_FILE_REF/__FILE/}"
    # Assign a value representing a variable name,
    # `-n` will alias `TARGET_ENV` so that it is treated as if it were the referenced variable:
    local -n TARGET_ENV="${TARGET_ENV_NAME}"

    # Skip if the target ENV is already set:
    if [[ -v TARGET_ENV ]]; then
      _log 'warn' "ENV value will not be sourced from '${ENV_WITH_FILE_REF}' since '${TARGET_ENV_NAME}' is already set"
      continue
    fi

    # Skip if the file path provided is invalid:
    if [[ ! -f ${FILE_PATH} ]]; then
      _log 'warn' "File defined for secret '${TARGET_ENV_NAME}' with path '${FILE_PATH}' does not exist"
      continue
    fi

    # Read the value from a file and assign it to the intended ENV:
    _log 'info' "Getting secret '${TARGET_ENV_NAME}' from '${FILE_PATH}'"
    TARGET_ENV="$(< "${FILE_PATH}")"
  done < <(env | grep -Po '^.+?__FILE')
}
