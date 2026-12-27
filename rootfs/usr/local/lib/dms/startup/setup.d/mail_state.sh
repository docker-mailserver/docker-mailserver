#!/bin/bash

DMS_STATE_DIR='/var/mail-state'

# Consolidate all states into a single directory
# (/var/mail-state) to allow persistence using docker volumes
function _setup_save_states() {
  if [[ ! -d ${DMS_STATE_DIR} ]]; then
    _log 'debug' "'${DMS_STATE_DIR}' is not present - not consolidating state"
    return 0
  fi

  _log 'debug' "Consolidating all state onto ${DMS_STATE_DIR}"

  local DEST RDB_HEADER='' SERVICEDIR SERVICEDIRS SERVICEFILE SERVICEFILES

  # Always enabled features:
  SERVICEDIRS=(
    'lib/logrotate'
    'lib/postfix'
    'spool/postfix'
  )

  # Only consolidate state for services that are enabled
  # Notably avoids an empty directory for each disabled service
  [[ ${DMS_ENABLE_AMAVIS}       -eq 1 ]] && SERVICEDIRS+=('lib/amavis')
  [[ ${DMS_ENABLE_CLAMAV}       -eq 1 ]] && SERVICEDIRS+=('lib/clamav')
  [[ ${DMS_ENABLE_FAIL2BAN}     -eq 1 ]] && SERVICEDIRS+=('lib/fail2ban')
  [[ ${DMS_ENABLE_FETCHMAIL}    -eq 1 ]] && SERVICEDIRS+=('lib/fetchmail')
  [[ ${DMS_ENABLE_GETMAIL}      -eq 1 ]] && SERVICEDIRS+=('lib/getmail')
  [[ ${DMS_ENABLE_MTA_STS}      -eq 1 ]] && SERVICEDIRS+=('lib/mta-sts')
  [[ ${DMS_ENABLE_POSTGREY}     -eq 1 ]] && SERVICEDIRS+=('lib/postgrey')
  [[ ${DMS_ENABLE_RSPAMD}       -eq 1 ]] && SERVICEDIRS+=('lib/rspamd')
  [[ ${DMS_ENABLE_RSPAMD_VALKEY} -eq 1 ]] && SERVICEDIRS+=('lib/valkey')
  [[ ${DMS_ENABLE_SPAMASSASSIN} -eq 1 ]] && SERVICEDIRS+=('lib/spamassassin')
  [[ ${DMS_ENABLE_SRS}          -eq 1 ]] && SERVICEDIRS+=('lib/postsrsd')
  [[ ${DMS_SMTP_ONLY}           -ne 1 ]] && SERVICEDIRS+=('lib/dovecot')

  # Single service files
  [[ ${DMS_ENABLE_SRS}          -eq 1 ]] && SERVICEFILES+=('/etc/postsrsd.secret')

  for SERVICEFILE in "${SERVICEFILES[@]}"; do
    DEST="${DMS_STATE_DIR}/${SERVICEFILE}"

    # Append service parent dir(s) path to the state dir and ensure it exists:
    mkdir -p "${DEST%/*}"
    if [[ -f ${DEST} ]]; then
      _log 'trace' "Destination ${DEST} exists, linking ${SERVICEFILE} to it"
      # Original content from image no longer relevant, remove it:
      rm -f "${SERVICEFILE}"
    elif [[ -f "${SERVICEFILE}" ]]; then
      _log 'trace' "Moving ${SERVICEFILE} to ${DEST}"
      # Empty volume was mounted, or new content from enabling a feature ENV:
      mv "${SERVICEFILE}" "${DEST}"
      # Apply SELinux security context to match the state directory, so access
      # is not restricted to the current running container:
      chcon -R --reference="${DMS_STATE_DIR}" "${DEST}" 2>/dev/null || true
    fi

    # Symlink the original file in the container ($SERVICEFILE) to be
    # sourced from associated path in /var/mail-state/ ($DEST):
    ln -s "${DEST}" "${SERVICEFILE}"
  done

  if [[ -d ${DMS_STATE_DIR}/lib-redis ]] && [[ ! -e ${DMS_STATE_DIR}/lib-valkey ]]; then
    [[ -f ${DMS_STATE_DIR}/lib-redis/dms-dump.rdb ]] && RDB_HEADER=$(head -c 9 "${DMS_STATE_DIR}/lib-redis/dms-dump.rdb")
    # Valkey 8.1 cannot load RDB format 12+ (Redis 7.4+), not even with `rdb-version-check relaxed`
    if [[ -z ${RDB_HEADER} ]] || [[ ${RDB_HEADER} =~ ^REDIS00(0[1-9]|1[01])$ ]]; then
      _log 'info' "Migrating Redis state '${DMS_STATE_DIR}/lib-redis' to Valkey state '${DMS_STATE_DIR}/lib-valkey'"
      mv "${DMS_STATE_DIR}/lib-redis" "${DMS_STATE_DIR}/lib-valkey"
    else
      _log 'warn' "Redis state '${DMS_STATE_DIR}/lib-redis' uses RDB format '${RDB_HEADER}' which Valkey cannot load - starting with empty Valkey state (Rspamd data like Bayes and history must be relearned); '${DMS_STATE_DIR}/lib-redis' can be removed"
    fi
  fi

  for SERVICEDIR in "${SERVICEDIRS[@]}"; do
    DEST="${DMS_STATE_DIR}/${SERVICEDIR//\//-}"
    SERVICEDIR="/var/${SERVICEDIR}"

    # If relevant content is found in /var/mail-state (presumably a volume mount),
    # use it instead. Otherwise copy over any missing directories checked.
    if [[ -d ${DEST} ]]; then
      _log 'trace' "Destination ${DEST} exists, linking ${SERVICEDIR} to it"
      # Original content from image no longer relevant, remove it:
      rm -rf "${SERVICEDIR}"
    elif [[ -d ${SERVICEDIR} ]]; then
      _log 'trace' "Moving contents of ${SERVICEDIR} to ${DEST}"
      # An empty volume was mounted, or new content dir now exists from enabling a feature ENV:
      mv "${SERVICEDIR}" "${DEST}"
      # Apply SELinux security context to match the state directory, so access
      # is not restricted to the current running container:
      # https://github.com/docker-mailserver/docker-mailserver/pull/3890
      chcon -R --reference="${DMS_STATE_DIR}" "${DEST}" 2>/dev/null || true
    else
      _log 'error' "${SERVICEDIR} should exist but is missing"
    fi

    # Symlink the original path in the container ($SERVICEDIR) to be
    # sourced from associated path in /var/mail-state/ ($DEST):
    ln -s "${DEST}" "${SERVICEDIR}"
  done
}

# These corrections are to fix changes to UID/GID values between upgrades,
# or when ownership/permissions were altered externally on the host (eg: migration or system scripts)
function _setup_adjust_state_permissions() {
  [[ ! -d ${DMS_STATE_DIR} ]] && return 0

  # Parent directories must have executable bit set to descend the file tree for access,
  # as each service running as a non-root user requires this to access their state directory,
  # `/var/mail-state` must allow all users `+x`:
  chmod +x "${DMS_STATE_DIR}"

  # This ensures the user and group of the files from the external mount have their
  # numeric ID values in sync. New releases where the installed packages order changes
  # can change the values in the Docker image, causing an ownership mismatch.
  # NOTE: More details about users and groups added during image builds are documented here:
  # https://github.com/docker-mailserver/docker-mailserver/pull/3011#issuecomment-1399120252
  _log 'trace' "Ensuring correct ownership + permissions for DMS state dir: '${DMS_STATE_DIR}'"
  [[ ${DMS_ENABLE_AMAVIS}        -eq 1 ]] && chown -R amavis:amavis             "${DMS_STATE_DIR}/lib-amavis"
  [[ ${DMS_ENABLE_CLAMAV}        -eq 1 ]] && chown -R clamav:clamav             "${DMS_STATE_DIR}/lib-clamav"
  [[ ${DMS_ENABLE_FETCHMAIL}     -eq 1 ]] && chown -R fetchmail:nogroup         "${DMS_STATE_DIR}/lib-fetchmail"
  [[ ${DMS_ENABLE_MTA_STS}       -eq 1 ]] && chown -R _mta-sts:_mta-sts         "${DMS_STATE_DIR}/lib-mta-sts"
  [[ ${DMS_ENABLE_POSTGREY}      -eq 1 ]] && chown -R postgrey:postgrey         "${DMS_STATE_DIR}/lib-postgrey"
  [[ ${DMS_ENABLE_RSPAMD}        -eq 1 ]] && chown -R _rspamd:_rspamd           "${DMS_STATE_DIR}/lib-rspamd"
  [[ ${DMS_ENABLE_RSPAMD_VALKEY} -eq 1 ]] && chown -R valkey:valkey               "${DMS_STATE_DIR}/lib-valkey"
  [[ ${DMS_ENABLE_SPAMASSASSIN}  -eq 1 ]] && chown -R debian-spamd:debian-spamd "${DMS_STATE_DIR}/lib-spamassassin"

  if [[ ${DMS_ENABLE_SHARED_MAILBOXES} -eq 1 && ${DMS_SMTP_ONLY} -ne 1 && ${DMS_ACCOUNT_PROVISIONER} =~ ^(FILE|LDAP)$ && -d ${DMS_STATE_DIR}/lib-dovecot/shared-mailboxes ]]; then
    chown -R vmail:vmail "${DMS_STATE_DIR}/lib-dovecot/shared-mailboxes"
  fi

  chown -R root:root "${DMS_STATE_DIR}/lib-logrotate"
  chown -R postfix:postfix "${DMS_STATE_DIR}/lib-postfix"

  # NOTE: The Postfix spool location has mixed owner/groups to take into account:
  # UID = postfix(101): active, bounce, corrupt, defer, deferred, flush, hold, incoming, maildrop, private, public, saved, trace
  # UID = root(0): dev, etc, lib, pid, usr
  # GID = postdrop(103): maildrop, public
  # GID for all other directories is root(0)
  # NOTE: `spool-postfix/private/` will be set to `postfix:postfix` when Postfix starts / restarts
  # Set most common ownership:
  chown -R postfix:root "${DMS_STATE_DIR}/spool-postfix"
  chown root:root "${DMS_STATE_DIR}/spool-postfix"

  # These two require the postdrop(103) group:
  chgrp -R postdrop "${DMS_STATE_DIR}"/spool-postfix/{maildrop,public}

  # These permissions rely on the `postdrop` binary having the SGID bit set.
  # Ref: https://github.com/docker-mailserver/docker-mailserver/pull/3625
  chmod 730 "${DMS_STATE_DIR}/spool-postfix/maildrop"
  chmod 710 "${DMS_STATE_DIR}/spool-postfix/public"
}
