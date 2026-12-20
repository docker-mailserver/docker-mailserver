#!/bin/bash

function _setup_vmail_id() {
  if [[ "${DMS_VMAIL_UID}" != "5000" ]]; then
    _log 'debug' "Setting 'vmail' UID to ${DMS_VMAIL_UID}"
    usermod --uid "${DMS_VMAIL_UID}" vmail
  fi
  if [[ "${DMS_VMAIL_GID}" != "5000" ]]; then
    _log 'debug' "Setting 'vmail' GID to ${DMS_VMAIL_GID}"
    groupmod --gid "${DMS_VMAIL_GID}" vmail
  fi
}
