#!/bin/bash

function _setup_saslauthd() {
  _log 'debug' 'Setting up SASLAUTHD'

  # NOTE: It's unlikely this file would already exist,
  # Unlike Dovecot/Postfix LDAP support, this file has no ENV replacement
  # nor does it copy from the DMS config volume to this internal location.
  if [[ ${DMS_ACCOUNT_PROVISIONER} == 'LDAP' ]] \
  && [[ ! -f /etc/saslauthd.conf ]]; then
    _log 'trace' 'Creating /etc/saslauthd.conf'

    # Create a config based on ENV (contains the LDAP password)
    install -m 600 /dev/null /etc/saslauthd.conf
    sed '/^.*: $/d'> /etc/saslauthd.conf << EOF
ldap_servers: ${DMS_SASLAUTHD_LDAP_SERVER:=${DMS_LDAP_SERVER_HOST}}
ldap_auth_method: ${DMS_SASLAUTHD_LDAP_AUTH_METHOD:=bind}
ldap_bind_dn: ${DMS_SASLAUTHD_LDAP_BIND_DN:=${DMS_LDAP_BIND_DN}}
ldap_bind_pw: ${DMS_SASLAUTHD_LDAP_PASSWORD:=${DMS_LDAP_BIND_PW}}
ldap_search_base: ${DMS_SASLAUTHD_LDAP_SEARCH_BASE:=${DMS_LDAP_SEARCH_BASE}}
ldap_filter: ${DMS_SASLAUTHD_LDAP_FILTER:=(&(uniqueIdentifier=%u)(mailEnabled=TRUE))}
ldap_start_tls: ${DMS_SASLAUTHD_LDAP_START_TLS:=no}
ldap_tls_check_peer: ${DMS_SASLAUTHD_LDAP_TLS_CHECK_PEER:=no}
ldap_tls_cacert_file: ${DMS_SASLAUTHD_LDAP_TLS_CACERT_FILE}
ldap_tls_cacert_dir: ${DMS_SASLAUTHD_LDAP_TLS_CACERT_DIR}
ldap_password_attr: ${DMS_SASLAUTHD_LDAP_PASSWORD_ATTR}
ldap_mech: ${DMS_SASLAUTHD_LDAP_MECH}
ldap_referrals: yes
log_level: 10
EOF
  fi

  sedfile -i \
    -e "/^[^#].*smtpd_sasl_type.*/s/^/#/g" \
    -e "/^[^#].*smtpd_sasl_path.*/s/^/#/g" \
    /etc/postfix/master.cf

  sedfile -i \
    -e "/smtpd_sasl_path =.*/d" \
    -e "/smtpd_sasl_type =.*/d" \
    -e "/dovecot_destination_recipient_limit =.*/d" \
    /etc/postfix/main.cf

  gpasswd -a postfix sasl >/dev/null
}
