#!/bin/bash

# Runs clamd. The image does not contain the signature database, without which clamd cannot start, so download it first.
# Until then, mail that has to be scanned is deferred.

DATABASE_DIR='/var/lib/clamav'
# Amavis falls back to `clamscan`, which would report mail as clean with an incomplete database in `DATABASE_DIR`.
# The cron job of freshclam (see `__setup__security__clamav`) does not run while this directory exists.
DOWNLOAD_DIR="${DATABASE_DIR}/first-download"

# `daily` and `main` are `.cvd` files, or `.cld` files once freshclam updated them incrementally
function _database_exists_in() {
  compgen -G "${1:?}/daily.c[lv]d" >/dev/null && compgen -G "${1}/main.c[lv]d" >/dev/null
}

function _download_database() {
  logger --priority mail.warning --tag clamav 'Downloading the signature database, mail that has to be scanned is deferred until this is done'
  [[ -d /var/mail-state ]] || logger --priority mail.warning --tag clamav \
    "There is no volume for '/var/mail-state', so every new container downloads the signature database again, which can get you rate limited"

  # Finished files and `freshclam.dat` are kept from an interrupted download, but freshclam leaves its temporary files behind
  install --directory --owner=clamav --group=clamav "${DOWNLOAD_DIR}"
  rm -rf "${DOWNLOAD_DIR}"/tmp.*
  # An incomplete database (e.g. one file was deleted) must not stay in use, freshclam only downloads what is missing
  # (the trailing slash is required, because `DATABASE_DIR` is a symlink when there is a volume for `/var/mail-state`)
  find "${DATABASE_DIR}/" -maxdepth 1 -type f \( -name 'daily.*' -o -name 'main.*' \) -exec mv --force --target-directory="${DOWNLOAD_DIR}" {} +

  # The exit status of freshclam is not checked, because it is also 0 when the server limits the rate of downloads.
  # freshclam then waits by itself (it stores the time in `freshclam.dat`), so a retry does not contact the server too early.
  # The last check also succeeds when the user provided the database in the meantime, and fails when `mv` failed.
  until
    freshclam --quiet --datadir="${DOWNLOAD_DIR}"
    _database_exists_in "${DOWNLOAD_DIR}" && mv --force "${DOWNLOAD_DIR}"/* "${DATABASE_DIR}/"
    _database_exists_in "${DATABASE_DIR}"
  do
    logger --priority mail.err --tag clamav 'The download of the signature database failed, see /var/log/mail/freshclam.log - next attempt in 5 minutes'
    sleep 5m
  done

  logger --priority mail.info --tag clamav 'The signature database is complete'
}

_database_exists_in "${DATABASE_DIR}" || _download_database
rm -rf "${DOWNLOAD_DIR}"

exec /usr/sbin/clamd -c /etc/clamav/clamd.conf
