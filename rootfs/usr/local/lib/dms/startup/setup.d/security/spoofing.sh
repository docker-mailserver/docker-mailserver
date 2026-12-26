#!/bin/bash

function _setup_spoof_protection() {
  if [[ ${DMS_SPOOF_PROTECTION} -eq 1 ]]; then
    _log 'trace' 'Enabling and configuring spoof protection'

    if [[ ${DMS_ACCOUNT_PROVISIONER} == 'LDAP' ]]; then
      # Only LDAP configs with a `query_filter` exist (`setup.d/ldap.sh:_create_config_postfix()`):
      local QUERY_KIND SENDER_LOGIN_MAPS=()
      if [[ -f /etc/postfix/ldap/senders.cf ]]; then
        SENDER_LOGIN_MAPS=('ldap:/etc/postfix/ldap/senders.cf')
      else
        for QUERY_KIND in 'users' 'aliases' 'groups'; do
          [[ -f /etc/postfix/ldap/${QUERY_KIND}.cf ]] && SENDER_LOGIN_MAPS+=("ldap:/etc/postfix/ldap/${QUERY_KIND}.cf")
        done
      fi
      postconf "smtpd_sender_login_maps = ${SENDER_LOGIN_MAPS[*]}"
    else
      # The files in `/etc/postfix/` are always created at startup (`helpers/aliases.sh:_create_aliases()`).
      # `unionmap` merges the owners from all tables. `sender_login_maps.pcre` matches every address, thus Postfix never
      # gets to its own fallback lookup of `@example.com`. The `pipemap` does that lookup for `/etc/postfix/senders`.
      local SENDER_LOGIN_MAPS=(
        'texthash:/etc/postfix/virtual'
        'hash:/etc/aliases'
        'pcre:/etc/postfix/maps/sender_login_maps.pcre'
        'pcre:/etc/postfix/regexp'
        'texthash:/etc/postfix/senders'
        'pipemap:{ pcre:/etc/postfix/maps/sender_domain.pcre, texthash:/etc/postfix/senders }'
      )
      postconf "smtpd_sender_login_maps = unionmap:{ ${SENDER_LOGIN_MAPS[*]} }"
    fi
  else
    _log 'debug' 'Spoof protection is disabled'
    # shellcheck disable=SC2016
    postconf 'mua_sender_restrictions = $dms_smtpd_sender_restrictions'
  fi
}
