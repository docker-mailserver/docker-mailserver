#!/bin/bash

# Copies the global Sieve scripts of the config volume into place and compiles them.
# Used during setup and by the change detection service.
function _compile_global_sieve_scripts() {
  local POSITION SOURCE TARGET

  for POSITION in before after; do
    SOURCE="/tmp/docker-mailserver/${POSITION}.dovecot.sieve"
    TARGET="/usr/lib/dovecot/sieve-global/${POSITION}/50-${POSITION}.dovecot.sieve"
    [[ -f ${SOURCE} ]] || continue

    cp "${SOURCE}" "${TARGET}"
    # Dovecot requires the `.svbin` file to have a newer mtime than its source:
    touch -d '2 seconds ago' "${TARGET}"
    sievec "${TARGET}"
    chown dovecot:root "${TARGET%.sieve}".*
  done
}
