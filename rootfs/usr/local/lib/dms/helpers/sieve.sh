#!/bin/bash

# Installs the Sieve scripts of the config volume. Used during setup and by the change detection service.
# A script which does not compile does not replace an installed one.

function _compile_global_sieve_scripts() {
  local POSITION SOURCE TARGET

  for POSITION in before after; do
    SOURCE="/tmp/docker-mailserver/${POSITION}.dovecot.sieve"
    TARGET="/usr/lib/dovecot/sieve-global/${POSITION}/50-${POSITION}.dovecot.sieve"
    [[ -f ${SOURCE} ]] || continue
    __may_install_sieve_script "${SOURCE}" "${TARGET}" || continue

    # Prepared next to the target, so that `mv` replaces the script in one step.
    # Dovecot only reads `*.sieve` files and requires the `.svbin` file to have a newer mtime than its source.
    cp "${SOURCE}" "${TARGET}.new"
    [[ -f ${TARGET} ]] && chmod --reference="${TARGET}" "${TARGET}.new"
    chown dovecot:root "${TARGET}.new"
    touch -d '2 seconds ago' "${TARGET}.new"
    mv "${TARGET}.new" "${TARGET}"

    # Compiled in place, as Dovecot considers a binary which was moved here to be outdated:
    sievec "${TARGET}" && chown dovecot:root "${TARGET%.sieve}.svbin"
  done
}

# Dovecot compiles the script of an account itself (on delivery).
function _install_account_sieve_script() {
  local LOGIN=${1} MAILBOX_HOME=${2}
  local SOURCE="/tmp/docker-mailserver/${LOGIN}.dovecot.sieve"
  local TARGET="${MAILBOX_HOME}/.dovecot.sieve"

  # `HOME` and `USER` let `sievec` find the scripts of the account which the script may `include`:
  __may_install_sieve_script "${SOURCE}" "${TARGET}" "HOME=${MAILBOX_HOME}" "USER=${LOGIN}" || return 0
  cp "${SOURCE}" "${TARGET}"
}

# Fails when the script does not compile and there is an installed script to keep instead.
# Arguments after the target are environment variables for `sievec`.
function __may_install_sieve_script() {
  local SOURCE=${1} TARGET=${2} CHECK_DIR RESULT=0
  shift 2

  CHECK_DIR=$(mktemp -d)
  env "${@}" sievec "${SOURCE}" "${CHECK_DIR}/check.svbin" || RESULT=1
  rm -rf "${CHECK_DIR}"
  [[ ${RESULT} -eq 0 ]] && return 0

  if [[ -f ${TARGET} ]] && ! cmp --silent -- "${SOURCE}" "${TARGET}"; then
    _log 'error' "Sieve script '${SOURCE}' does not compile (see the errors above) - the previously installed script stays active"
    return 1
  fi

  # Nothing to keep: installed anyway, Dovecot tries to compile it again on delivery.
  _log 'error' "Sieve script '${SOURCE}' does not compile (see the errors above)"
}

# Removes the installed copy of each Sieve script that was deleted from the config volume.
# The checksum file of the change detection service still lists the deleted files at this point.
function _remove_deleted_sieve_scripts() {
  local CHECKSUM SOURCE NAME TARGET

  while read -r CHECKSUM SOURCE; do
    [[ ${SOURCE} == /tmp/docker-mailserver/*.dovecot.sieve && ! -e ${SOURCE} ]] || continue
    NAME=$(basename "${SOURCE}" '.dovecot.sieve')

    if [[ ${NAME} == 'before' || ${NAME} == 'after' ]]; then
      TARGET="/usr/lib/dovecot/sieve-global/${NAME}/50-${NAME}.dovecot.sieve"
    else
      TARGET="/var/mail/${NAME#*@}/${NAME%@*}/home/.dovecot.sieve"
      # A script of an account is only removed when it is still the deleted one, not one set through ManageSieve:
      [[ -f ${TARGET} && $(sha512sum <"${TARGET}") == "${CHECKSUM} "* ]] || continue
    fi

    _log 'debug' "Sieve script '${SOURCE}' was deleted - removing '${TARGET}'"
    rm -f "${TARGET}" "${TARGET%.sieve}.svbin"
  done <"${CHKSUM_FILE}"
}
