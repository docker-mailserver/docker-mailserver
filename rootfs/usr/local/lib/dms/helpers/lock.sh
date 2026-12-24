#!/bin/bash

# One lock for everything that changes the config volume, or applies it (`setup` commands, changedetector).
# It is in the config volume, as other containers can share that volume. The name is kept from when only
# `check-for-changes.sh` used it, so that containers with an older version of DMS still respect the lock.
LOCK_FILE='/tmp/docker-mailserver/check-for-changes.sh.lock'
# Used inside of lock files to identify them and
# prevent removal by other instances of docker-mailserver
LOCK_ID=$(uuid)

# Waits for the lock. It is released by `_remove_lock`, at the latest when the script exits.
# Do not wait for user input while holding the lock.
function _create_lock() {
  # E.g. `delmailuser` holds the lock while it changes several databases:
  __lock_is_ours && return 0

  local FAILED_ATTEMPTS=0 IS_WAITING=0 STALE_LOCK
  # `noclobber` creates the file only if it does not exist, as one atomic operation:
  until ( set -o noclobber ; : >"${LOCK_FILE}" ) 2>/dev/null; do
    # Handle stale lock files left behind on crashes
    # or premature/non-graceful exits of containers while they're making changes.
    # - Also stale: a modification time in the future (the clock was set back, or differs between hosts).
    # - `find` checks the file right before it deletes it, to not delete the new lock of another process.
    STALE_LOCK=$(find "${LOCK_FILE}" \( -mmin +1 -o -newermt '1 minute' \) \
      \( -delete -printf 'removed' -o -printf 'not removable' \) 2>/dev/null)

    if [[ ${STALE_LOCK} == 'removed' ]]; then
      _log 'warn' 'Lock file older than 1 minute - removing stale lock file'
    elif [[ -n ${STALE_LOCK} ]] || [[ ! -e ${LOCK_FILE} ]]; then
      # Either the lock was released just now, or it cannot be created or removed (e.g. read-only config volume):
      (( ++FAILED_ATTEMPTS < 3 )) && continue
      _log 'debug' "Lock file '${LOCK_FILE}' cannot be created or removed - continuing without a lock"
      return 0
    else
      [[ ${IS_WAITING} -eq 1 ]] \
        || _log 'warn' "Lock file '${LOCK_FILE}' exists - another process changes or applies the configuration - trying again shortly"
      FAILED_ATTEMPTS=0 IS_WAITING=1
      sleep 1
    fi
  done
  trap _remove_lock EXIT

  _log 'trace' "Creating lock '${LOCK_FILE}'"
  # Without the ID (e.g. disk full), this script would wait for its own lock. Continue without a lock instead:
  echo "${LOCK_ID}" >"${LOCK_FILE}" || rm -f "${LOCK_FILE}"
}

function _remove_lock() {
  if __lock_is_ours; then # Ensure we don't delete a lock that's not ours
    rm -f "${LOCK_FILE}"
    _log 'trace' "Removed lock '${LOCK_FILE}'"
  fi
}

function __lock_is_ours() {
  grep --quiet --no-messages --fixed-strings "${LOCK_ID:?}" "${LOCK_FILE}"
}
