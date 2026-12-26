#!/bin/bash

# Outputs the DNS label count (delimited by `.`) for the given input string.
# Useful for determining an FQDN like `mail.example.com` (3), vs `example.com` (2).
function _get_label_count() {
  awk -F '.' '{ print NF }' <<< "${1}"
}

# Sets the global DOMAINNAME used throughout the scripts: `DMS_FQDN` without its first label (eg: `example.com` for
# `mail.example.com`), or all of it for a bare domain (eg: `example.com`).
function _obtain_domainname() {
  DOMAINNAME=${DMS_FQDN:-}

  if [[ $(_get_label_count "${DOMAINNAME}") -gt 2 ]]; then
    DOMAINNAME=${DOMAINNAME#*.}
  fi
}

# Makes `DMS_FQDN` the canonical name of the container (`hostname -f`). Software without a setting for its hostname
# (eg: Fetchmail) asks libc for it, which takes the first name of the line with the container's hostname in `/etc/hosts`.
#
# The file is only written to, never replaced, because the container runtime bind mounts it.
function _add_fqdn_to_etc_hosts() {
  local HOSTS
  # The line does not exist with e.g. `--network=host`, then use the address that Debian reserves for this purpose:
  # shellcheck disable=SC2016
  HOSTS=$(awk -v hostname="$(hostname)" -v fqdn="${DMS_FQDN}" '
    ! /^[[:space:]]*#/ {
      for (i = 2; i <= NF; i++) {
        if ($i == hostname) {
          found = 1
          if ($2 != fqdn) $1 = $1 " " fqdn
          break
        }
      }
    }
    { print }
    END { if (! found) print "127.0.1.1 " fqdn " " hostname }
  ' /etc/hosts)

  if [[ -z ${HOSTS} ]] || ! echo "${HOSTS}" 2>/dev/null >/etc/hosts; then
    _log 'warn' "Could not add '${DMS_FQDN}' to '/etc/hosts', software like Fetchmail will use the container's hostname instead"
  fi
}
