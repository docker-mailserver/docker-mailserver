#!/bin/bash

declare -a DAEMONS_START
declare -a DAEMONS_STARTING # service names, indexed by the PID of their pending `supervisorctl start`

function _register_start_daemon() {
  DAEMONS_START+=("${1}")
  _log 'trace' "${1}() registered"
}

function _start_daemons() {
  _log 'info' 'Starting daemons'

  for FUNCTION in "${DAEMONS_START[@]}"; do
    ${FUNCTION}
  done

  _wait_for_daemons
}

# Docs: https://github.com/docker-mailserver/docker-mailserver/issues/4708
# A service has to stay up for `startsecs` (1 second) for `supervisorctl start` to succeed, which is why the calls run in
# the background. Services registered between two `_wait_for_daemons` (a barrier) therefore start concurrently, and
# may only depend on services that were registered before the previous barrier.
function _default_start_daemon() {
  _log 'debug' "Starting ${1:?}"

  (
    local RESULT
    RESULT=$(supervisorctl start "${1}" 2>&1) || { _log 'error' "${RESULT}" ; exit 1 ; }
  ) &

  DAEMONS_STARTING["${!}"]="${1}"
}

function _wait_for_daemons() {
  local PID

  for PID in "${!DAEMONS_STARTING[@]}"; do
    wait "${PID}" || _dms_panic__fail_init "${DAEMONS_STARTING[${PID}]}"
  done

  DAEMONS_STARTING=()
}

# Defines the service `<SERVICE>-<INSTANCE>` as a copy of `<SERVICE>`, with additional arguments for its command.
# The services are only known to supervisord after `supervisorctl update`.
#
# @param ${1} = name of a service in `dms-services.conf`
# @param ${2} = number of the instance
# @param ${3} = arguments to append to the command (must not contain `|`, `&`, `\` and `%`)
function _create_service_instance() {
  local SERVICE=${1:?} INSTANCE=${2:?} ARGUMENTS=${3:?}

  _log 'debug' "Defining service '${SERVICE}-${INSTANCE}'"
  sed -n "/^\[program:${SERVICE}\]$/,/^$/ {
    s|^\[program:.*|[program:${SERVICE}-${INSTANCE}]|
    s|^command=.*|& ${ARGUMENTS}|
    p
  }" /etc/supervisor/conf.d/dms-services.conf >"/etc/supervisor/conf.d/${SERVICE}-${INSTANCE}.conf"
}

function _start_service_instances() {
  local SERVICE_CONF
  for SERVICE_CONF in "/etc/supervisor/conf.d/${1:?}"-*.conf; do
    _default_start_daemon "$(basename "${SERVICE_CONF}" .conf)"
  done
}

function _start_daemon_amavis         { _default_start_daemon 'amavis'         ; }
function _start_daemon_changedetector { _default_start_daemon 'changedetector' ; }
function _start_daemon_clamav         { _default_start_daemon 'clamav'         ; }
function _start_daemon_cron           { _default_start_daemon 'cron'           ; }
function _start_daemon_dovecot        { _default_start_daemon 'dovecot'        ; }
function _start_daemon_fail2ban       { _default_start_daemon 'fail2ban'       ; }
function _start_daemon_opendkim       { _default_start_daemon 'opendkim'       ; }
function _start_daemon_opendmarc      { _default_start_daemon 'opendmarc'      ; }
function _start_daemon_postgrey       { _default_start_daemon 'postgrey'       ; }
function _start_daemon_postsrsd       { _default_start_daemon 'postsrsd'       ; }
function _start_daemon_mta_sts_daemon { _default_start_daemon 'mta-sts-daemon' ; }
function _start_daemon_rspamd         { _default_start_daemon 'rspamd'         ; }
function _start_daemon_rspamd_valkey  { _default_start_daemon 'rspamd-valkey'  ; }
function _start_daemon_rsyslog        { _default_start_daemon 'rsyslog'        ; }
function _start_daemon_update_check   { _default_start_daemon 'update-check'   ; }

function _start_daemon_saslauthd() {
  _default_start_daemon "saslauthd_${DMS_SASLAUTHD_MECHANISMS}"
}

function _start_daemon_postfix() {
  _adjust_mtime_for_postfix_maincf
  _default_start_daemon 'postfix'
}

# The UIDL cache stores which mail was already fetched (only used for POP3 with the `uidl` option).
# An instance (`DMS_FETCHMAIL_PARALLEL=1`) only updates the entries of its own accounts, but its number changes when `poll`
# entries are added, removed or moved. Hence, every instance starts with the entries of all of them.
#
# Runs as the user `fetchmail`, because root must not follow symlinks in a directory that this user controls.
# shortcut: entries of deleted mail are never removed, revisit if the size of the cache becomes a problem.
function _merge_fetchmail_uidl_caches() {
  # shellcheck disable=SC2016
  su -s /bin/bash fetchmail -c '
    umask 077
    CACHE=/var/lib/fetchmail/.fetchmail-UIDL-cache

    # `cat` fails for files that do not exist (e.g. before the first mail was fetched)
    cat "${CACHE}" "${CACHE}"-* 2>/dev/null | awk "!SEEN[\$0]++" >"${CACHE}.merged" || exit 1
    mv "${CACHE}.merged" "${CACHE}" || exit 1
    rm -f "${CACHE}"-*

    for RC in /etc/fetchmailrc.d/fetchmail-*.rc; do
      [[ -f ${RC} ]] || continue # `DMS_FETCHMAIL_PARALLEL=0`
      cp "${CACHE}" "${CACHE}-${RC//[!0-9]/}" || exit 1
    done
  '
}

function _start_daemon_fetchmail() {
  _merge_fetchmail_uidl_caches || _log 'warn' 'Could not merge the UIDL caches of Fetchmail'

  if [[ ${DMS_FETCHMAIL_PARALLEL} -eq 1 ]]; then
    if ! compgen -G '/etc/fetchmailrc.d/*' >/dev/null; then
      _dms_panic__general "DMS_FETCHMAIL_PARALLEL=1, but there is no poll entry in '/tmp/docker-mailserver/fetchmail.cf'"
    fi

    _start_service_instances 'fetchmail'
  else
    _default_start_daemon 'fetchmail'
  fi
}

function _start_daemon_getmail() {
  # `_setup_getmail` generates one file per valid configuration, and skips the invalid ones (with `DMS_GETMAIL_PARALLEL=1`).
  # Without any, there is nothing to run: the sequential service stops itself, and the parallel mode has no services at all.
  if ! compgen -G '/etc/getmailrc.d/*' >/dev/null; then
    _dms_panic__general "DMS_ENABLE_GETMAIL=1, but there is no valid Getmail configuration in '/tmp/docker-mailserver/getmail/'"
  fi

  if [[ ${DMS_GETMAIL_PARALLEL} -eq 1 ]]; then
    _start_service_instances 'getmail'
  else
    _default_start_daemon 'getmail'
  fi
}
