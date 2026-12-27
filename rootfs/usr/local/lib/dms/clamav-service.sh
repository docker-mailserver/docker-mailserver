#!/bin/bash

# Runs clamd. The image does not contain the signature database, without which clamd cannot start, so download it first.
# Until then, mail that has to be scanned is deferred.

# `daily` and `main` are `.cvd` files, or `.cld` files once freshclam updated them incrementally
function _database_exists() {
  compgen -G '/var/lib/clamav/daily.c[lv]d' >/dev/null && compgen -G '/var/lib/clamav/main.c[lv]d' >/dev/null
}

if ! _database_exists; then
  logger --priority mail.warning --tag clamav 'Downloading the signature database, mail that has to be scanned is deferred until this is done'

  # The exit status of freshclam is not checked, because it is also 0 when the server limits the rate of downloads.
  # freshclam then waits by itself (it stores the time in `freshclam.dat`), so a retry does not contact the server too early.
  until freshclam --quiet; _database_exists; do
    logger --priority mail.err --tag clamav 'The download of the signature database failed, see /var/log/mail/freshclam.log - next attempt in 5 minutes'
    sleep 5m
  done

  logger --priority mail.info --tag clamav 'Downloaded the signature database'
fi

exec /usr/sbin/clamd -c /etc/clamav/clamd.conf
