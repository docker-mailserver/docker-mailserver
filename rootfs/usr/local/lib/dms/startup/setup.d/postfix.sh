#!/bin/bash

# Just a helper to prepend the log messages with `(Postfix setup)` so
# users know exactly where the message originated from.
#
# @param ${1} = log level
# @param ${2} = message
function __postfix__log { _log "${1:-}" "(Postfix setup) ${2:-}" ; }

function _setup_postfix_early() {
  _log 'debug' 'Configuring Postfix (early setup)'

  __postfix__log 'trace' 'Applying hostname and domainname'
  postconf "myhostname = ${HOSTNAME}"
  postconf "mydomain = ${DOMAINNAME}"

  if [[ ${DMS_POSTFIX_INET_PROTOCOLS} != 'all' ]]; then
    __postfix__log 'trace' 'Setting up DMS_POSTFIX_INET_PROTOCOLS option'
    postconf "inet_protocols = ${DMS_POSTFIX_INET_PROTOCOLS}"
  fi

  __postfix__log 'trace' "Configuring SASLauthd"
  if [[ ${DMS_ENABLE_SASLAUTHD} -eq 1 ]] && [[ ! -f /etc/sasl2/smtpd.conf ]]; then
    mkdir -p /etc/sasl2
    cat >/etc/sasl2/smtpd.conf << EOF
pwcheck_method: saslauthd
mech_list: plain login
EOF
  fi

  # User has explicitly requested to disable SASL auth:
  # TODO: Additive config by feature would be better. Should only enable SASL auth
  # on submission(s) services in master.cf when SASLAuthd or Dovecot is enabled.
  if [[ ${DMS_ENABLE_SASLAUTHD} -eq 0 ]] && [[ ${DMS_SMTP_ONLY} -eq 1 ]]; then
    # Default for services (eg: Port 25); NOTE: This has since become the default:
    sed -i -E \
      's|^smtpd_sasl_auth_enable =.*|smtpd_sasl_auth_enable = no|g' \
      /etc/postfix/main.cf
    # Submission services that are explicitly enabled by default:
    sedfile -i -E \
      's|^  -o smtpd_sasl_auth_enable=.*|  -o smtpd_sasl_auth_enable=no|g' \
      /etc/postfix/master.cf
  fi

  # rootfs/usr/local/lib/dms/helpers/aliases.sh:_create_aliases()
  __postfix__log 'trace' 'Setting up aliases'
  _create_aliases

  # rootfs/usr/local/lib/dms/helpers/postfix.sh:_create_postfix_vhost()
  __postfix__log 'trace' 'Setting up Postfix vhost'
  _create_postfix_vhost

  __postfix__log 'trace' "Configuring message size limit to '${DMS_POSTFIX_MESSAGE_SIZE_LIMIT}'"
  postconf "message_size_limit = ${DMS_POSTFIX_MESSAGE_SIZE_LIMIT}"

  __postfix__log 'trace' "Configuring mailbox size limit to '${DMS_POSTFIX_MAILBOX_SIZE_LIMIT}'"
  postconf "mailbox_size_limit = ${DMS_POSTFIX_MAILBOX_SIZE_LIMIT}"

  __postfix__log 'trace' "Configuring virtual mailbox size limit to '${DMS_POSTFIX_MAILBOX_SIZE_LIMIT}'"
  postconf "virtual_mailbox_limit = ${DMS_POSTFIX_MAILBOX_SIZE_LIMIT}"

  if [[ ${DMS_POSTFIX_REJECT_UNKNOWN_CLIENT_HOSTNAME} -eq 1 ]]; then
    __postfix__log 'trace' 'Enabling reject_unknown_client_hostname to dms_smtpd_sender_restrictions'
    sedfile -i -E \
      's|^(dms_smtpd_sender_restrictions = .*)|\1, reject_unknown_client_hostname|' \
      /etc/postfix/main.cf
  fi

  # Dovecot feature integration
  # TODO: Alias DMS_SMTP_ONLY=0 to DOVECOT_ENABLED=1?
  if [[ ${DMS_SMTP_ONLY} -ne 1 ]]; then
    __postfix__log 'trace' 'Configuring Postfix with Dovecot integration'

    # /etc/postfix/vmailbox is created by: rootfs/usr/local/lib/dms/helpers/accounts.sh:_create_accounts()
    # This file config is for Postfix to verify a mail account exists before accepting
    # mail arriving and delivering it to Dovecot over LMTP.
    if [[ ${DMS_ACCOUNT_PROVISIONER} == 'FILE' ]]; then
      postconf 'virtual_mailbox_maps = texthash:/etc/postfix/vmailbox'
    fi
    # Historical context regarding decision to use LMTP instead of LDA (do not change this):
    # https://github.com/docker-mailserver/docker-mailserver/issues/4178#issuecomment-2375489302
    postconf 'virtual_transport = lmtp:unix:/var/run/dovecot/lmtp'
  fi

  if [[ -n ${DMS_POSTFIX_DAGENT} ]]; then
    __postfix__log 'trace' "Changing virtual transport to '${DMS_POSTFIX_DAGENT}'"
    postconf "virtual_transport = ${DMS_POSTFIX_DAGENT}"
  elif [[ ${DMS_SMTP_ONLY} -eq 1 ]]; then
    __postfix__log 'trace' 'Configuring managed domains as virtual alias domains'

    # Preserve the LDAP domain lookup, if it was added by _setup_ldap.
    local MAILBOX_DOMAINS
    _adjust_mtime_for_postfix_maincf
    MAILBOX_DOMAINS=$(postconf -h virtual_mailbox_domains) || _dms_panic__fail_init 'Postfix virtual domain lookup'

    # An interrupted initial setup may already have moved the domains.
    if [[ -n ${MAILBOX_DOMAINS} ]]; then
      postconf "virtual_alias_domains = ${MAILBOX_DOMAINS}" 'virtual_mailbox_domains =' \
        || _dms_panic__fail_init 'Postfix virtual alias domain setup'
    fi
  fi
}

function _setup_postfix_late() {
  _log 'debug' 'Configuring Postfix (late setup)'

  # These two config files are `access` database tables managed via `setup email restrict`:
  # NOTE: Prepends to existing restrictions, thus has priority over other permit/reject policies that follow.
  # https://www.postfix.org/postconf.5.html#smtpd_sender_restrictions
  # https://www.postfix.org/access.5.html
  __postfix__log 'trace' 'Configuring user access'
  if [[ -f /tmp/docker-mailserver/postfix-send-access.cf ]]; then
    # Prefer to prepend to our specialized variant instead:
    # https://github.com/docker-mailserver/docker-mailserver/pull/4379
    sedfile -i -E 's|^(dms_smtpd_sender_restrictions =)|\1 check_sender_access texthash:/tmp/docker-mailserver/postfix-send-access.cf,|' /etc/postfix/main.cf
  fi

  if [[ -f /tmp/docker-mailserver/postfix-receive-access.cf ]]; then
    sedfile -i -E 's|^(smtpd_recipient_restrictions =)|\1 check_recipient_access texthash:/tmp/docker-mailserver/postfix-receive-access.cf,|' /etc/postfix/main.cf
  fi

  __postfix__log 'trace' 'Configuring relay host'
  _process_relayhost_configs

  __postfix__setup_override_configuration
}

function __postfix__setup_override_configuration() {
  __postfix__log 'debug' 'Overriding / adjusting configuration with user-supplied values'

  local OVERRIDE_CONFIG_POSTFIX_MASTER='/tmp/docker-mailserver/postfix-master.cf'
  if [[ -f ${OVERRIDE_CONFIG_POSTFIX_MASTER} ]]; then
    while read -r LINE; do
      [[ ${LINE} =~ ^[0-9a-z] ]] && postconf -P "${LINE}"
    done < <(_get_valid_lines_from_file "${OVERRIDE_CONFIG_POSTFIX_MASTER}")
    __postfix__log 'trace' "Adjusted '/etc/postfix/master.cf' according to '${OVERRIDE_CONFIG_POSTFIX_MASTER}'"
  else
    __postfix__log 'trace' "No extra Postfix master settings loaded because optional '${OVERRIDE_CONFIG_POSTFIX_MASTER}' was not provided"
  fi

  # NOTE: `postfix-main.cf` should be handled after `postfix-master.cf` as custom parameters require an existing reference
  # in either `main.cf` or `master.cf` prior to `postconf` reading `main.cf`, otherwise it is discarded from output.
  local OVERRIDE_CONFIG_POSTFIX_MAIN='/tmp/docker-mailserver/postfix-main.cf'
  if [[ -f ${OVERRIDE_CONFIG_POSTFIX_MAIN} ]]; then
    cat "${OVERRIDE_CONFIG_POSTFIX_MAIN}" >>/etc/postfix/main.cf
    _adjust_mtime_for_postfix_maincf

    # Do not directly output to 'main.cf' as this causes a read-write-conflict.
    # `postconf` output is filtered to skip expected warnings regarding overrides:
    # https://github.com/docker-mailserver/docker-mailserver/pull/3880#discussion_r1510414576
    postconf -n >/tmp/postfix-main-new.cf 2> >(grep -v 'overriding earlier entry' >&2)

    mv /tmp/postfix-main-new.cf /etc/postfix/main.cf
    _adjust_mtime_for_postfix_maincf
    __postfix__log 'trace' "Adjusted '/etc/postfix/main.cf' according to '${OVERRIDE_CONFIG_POSTFIX_MAIN}'"
  else
    __postfix__log 'trace' "No extra Postfix main settings loaded because optional '${OVERRIDE_CONFIG_POSTFIX_MAIN}' was not provided"
  fi
}

# DMS does not create `DMS_POSTMASTER_ADDRESS`. If DMS manages its domain, but the address does not exist, system mail bounces:
# https://github.com/docker-mailserver/docker-mailserver/issues/3769
#
# Silent whenever DMS cannot tell: accounts are not managed by DMS (LDAP, `DMS_SMTP_ONLY=1`, `DMS_POSTFIX_DAGENT`), the domain
# belongs to another server or to local delivery (`mydestination`), or a lookup table is not a local file or
# reports an error.
function _check_postmaster_address() {
  [[ ${DMS_ACCOUNT_PROVISIONER} == 'FILE' && ${DMS_SMTP_ONLY} -ne 1 && -z ${DMS_POSTFIX_DAGENT} ]] || return 0
  __postfix__log 'debug' 'Checking that DMS_POSTMASTER_ADDRESS can receive mail'

  local ADDRESS=${DMS_POSTMASTER_ADDRESS,,}
  local DOMAIN=${ADDRESS##*@}
  grep -qixF -- "${DOMAIN}" /etc/postfix/vhost || return 0

  _adjust_mtime_for_postfix_maincf
  local LOCAL_DOMAINS
  LOCAL_DOMAINS=$(postconf -xh mydestination | tr ',' ' ')
  [[ " ${LOCAL_DOMAINS,,} " == *" ${DOMAIN} "* ]] && return 0

  # Postfix also looks up the address without its extension (`user+tag@example.com`), and the catch-all of the domain:
  local LOOKUP_KEYS=("${ADDRESS}" "@${DOMAIN}")
  local DELIMITER
  DELIMITER=$(postconf -xh recipient_delimiter)
  [[ -n ${DELIMITER} ]] && LOOKUP_KEYS+=("${ADDRESS%%["${DELIMITER}"]*}@${DOMAIN}")
  # An alias without a domain only applies to `myorigin` (and to local domains):
  [[ $(postconf -xh myorigin) == "${DOMAIN}" ]] && LOOKUP_KEYS+=("${ADDRESS%@*}")

  local MAPS MAP KEY
  read -r -a MAPS < <(postconf -xh virtual_alias_maps virtual_mailbox_maps | tr ',\n' ' ')
  for MAP in "${MAPS[@]}"; do
    # Other tables need a service: `proxy:` blocks for minutes, as Postfix is not running yet, a database may be unreachable.
    [[ ${MAP} =~ ^(texthash|hash|lmdb|pcre|regexp): ]] || return 0

    for KEY in "${LOOKUP_KEYS[@]}"; do
      # No output => no match. An error is output too, the address cannot be checked then.
      # Warnings are no result (e.g. for each call when the container has no IPv6 support).
      grep -qvF 'postmap: warning: ' < <(postmap -q "${KEY}" "${MAP}" 2>&1) && return 0
    done
  done

  __postfix__log 'warn' "There is no account or alias for DMS_POSTMASTER_ADDRESS ('${DMS_POSTMASTER_ADDRESS}'), mail to it (e.g. reports and update notifications) will bounce - add one (e.g. 'setup alias add ${DMS_POSTMASTER_ADDRESS} <RECIPIENT>') or set DMS_POSTMASTER_ADDRESS to an address that exists"
}

function _setup_SRS() {
  _log 'debug' 'Setting up SRS'

  postconf 'sender_canonical_maps = tcp:localhost:10001'
  postconf "sender_canonical_classes = ${DMS_SRS_SENDER_CLASSES}"
  postconf 'recipient_canonical_maps = tcp:localhost:10002'
  postconf 'recipient_canonical_classes = envelope_recipient,header_recipient'

  # Postfix rewrites the sender before it knows the destination. SRS is only needed for mail that leaves DMS,
  # thus the LMTP client (local delivery) restores the original sender. Maps configured by the user are kept.
  postconf "lmtp_generic_maps = $(postconf -h lmtp_generic_maps) tcp:localhost:10002"

  function __generate_secret() {
    (
      umask 0077
      dd if=/dev/urandom bs=24 count=1 2>/dev/null | base64 -w0 >"${1}"
    )
  }

  local POSTSRSD_SECRET_FILE

  sedfile -i "s/localdomain/${DMS_SRS_DOMAINNAME}/g" /etc/default/postsrsd

  POSTSRSD_SECRET_FILE='/etc/postsrsd.secret'

  if [[ -n ${DMS_SRS_SECRET} ]]; then
    (
      umask 0077
      echo "${DMS_SRS_SECRET}" | tr ',' '\n' >"${POSTSRSD_SECRET_FILE}"
    )
  else
    if [[ ! -f ${POSTSRSD_SECRET_FILE} ]]; then
      __generate_secret "${POSTSRSD_SECRET_FILE}"
    fi
  fi

  if [[ -n ${DMS_SRS_EXCLUDE_DOMAINS} ]]; then
    sedfile -i -E \
      "s|^#?(SRS_EXCLUDE_DOMAINS=).*|\1${DMS_SRS_EXCLUDE_DOMAINS}|" \
      /etc/default/postsrsd
  fi
}
