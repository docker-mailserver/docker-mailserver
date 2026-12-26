#!/bin/bash

# Prints the normalized CIDR ranges of `DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS`, one per line. Fails the startup for anything else.
function __proxy_protocol__trusted_networks() {
  local ENTRY NETWORK
  local -a ENTRIES NETWORKS=()
  IFS=', ' read -r -a ENTRIES <<< "${DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS}"
  for ENTRY in "${ENTRIES[@]}"; do
    [[ -z ${ENTRY} ]] && continue
    NETWORK=$(__trusted_networks__normalize "${ENTRY}") || _dms_panic__invalid_value "DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS ('${ENTRY}' is not a CIDR range)" 'PROXY protocol setup'
    NETWORKS+=("${NETWORK}")
  done

  [[ ${#NETWORKS[@]} -eq 0 ]] && _dms_panic__invalid_value "DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS ('${DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS}' contains no CIDR range)" 'PROXY protocol setup'
  printf '%s\n' "${NETWORKS[@]}"
}

# Adds a PROXY protocol variant of the Postfix services for port 25 (postscreen), 587 and 465 (as `postconf -Mf` prints them).
function __proxy_protocol__setup_postfix() {
  {
    postconf -Mf smtp/inet        | sed -E 's/^[^[:space:]]+/12525/'
    postconf -Mf submission/inet  | sed -E 's/^[^[:space:]]+/10587/'
    postconf -Mf submissions/inet | sed -E 's/^[^[:space:]]+/10465/'
  } >>/etc/postfix/master.cf

  postconf -P \
    12525/inet/postscreen_upstream_proxy_protocol=haproxy \
    10587/inet/smtpd_upstream_proxy_protocol=haproxy \
    10465/inet/smtpd_upstream_proxy_protocol=haproxy

  # Multiple postscreen services need to share the cache through `proxymap`:
  # https://www.postfix.org/POSTSCREEN_README.html#temp_white_list
  _adjust_mtime_for_postfix_maincf
  # shellcheck disable=SC2016
  postconf 'postscreen_cache_map = proxy:btree:$data_directory/postscreen_cache'
}

# Extra listeners that expect PROXY protocol, for clients that connect through a proxy or load balancer.
# Postfix: SMTP 12525, Submission 10587, Submissions 10465
# Dovecot: IMAP 10143, IMAPS 10993, POP3 10110, POP3S 10995, ManageSieve 14190
function _setup_proxy_protocol() {
  _log 'debug' "Setting up PROXY protocol (DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS='${DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS}')"

  local NETWORKS
  NETWORKS=$(__proxy_protocol__trusted_networks | tr '\n' ' ')

  __proxy_protocol__setup_postfix

  if [[ ${DMS_SMTP_ONLY} -ne 1 ]]; then
    cp /etc/dovecot/features/proxy-protocol.conf /etc/dovecot/features.d/proxy-protocol.conf
    sedfile -i "s|^\(haproxy_trusted_networks =\).*|\1 ${NETWORKS% }|" /etc/dovecot/features.d/proxy-protocol.conf
  fi
}

# Dovecot drops PROXY connections from other sources, Postfix has no such setting (any client of these ports can forge
# its address). The container drops them instead with `nftables` (needs `NET_ADMIN`), unless `DMS_PROXY_PROTOCOL_FIREWALL=0`.
# Fails closed: the startup stops when the rules cannot be installed. They do not survive a container restart, so this
# runs on every start (before Postfix).
function _start_proxy_protocol_firewall() {
  _env_var_expect_zero_or_one 'DMS_PROXY_PROTOCOL_FIREWALL' || _dms_panic__invalid_value "DMS_PROXY_PROTOCOL_FIREWALL ('${DMS_PROXY_PROTOCOL_FIREWALL}' is not 0 or 1)" 'PROXY protocol setup'
  if [[ ${DMS_PROXY_PROTOCOL_FIREWALL} -eq 0 ]]; then
    _log 'warn' "DMS_PROXY_PROTOCOL_FIREWALL=0: The Postfix PROXY protocol ports (12525, 10587, 10465) accept any client (an open relay on 12525), restrict access to them elsewhere"
    return 0
  fi

  local NETWORK ERROR
  local -a NETWORKS_V4=() NETWORKS_V6=()
  while read -r NETWORK; do
    if [[ ${NETWORK} == *:* ]]; then NETWORKS_V6+=("${NETWORK}"); else NETWORKS_V4+=("${NETWORK}"); fi
  done < <(__proxy_protocol__trusted_networks)

  local PORTS='{ 12525, 10587, 10465 }' RULES='' DROP_V4='meta nfproto ipv4' DROP_V6='meta nfproto ipv6'
  [[ ${#NETWORKS_V4[@]} -gt 0 ]] && DROP_V4="ip saddr != { $(IFS=','; echo "${NETWORKS_V4[*]}") }"
  [[ ${#NETWORKS_V6[@]} -gt 0 ]] && DROP_V6="ip6 saddr != { $(IFS=','; echo "${NETWORKS_V6[*]}") }"
  RULES="table inet dms-proxy-protocol
flush table inet dms-proxy-protocol
table inet dms-proxy-protocol {
  chain input {
    type filter hook input priority filter; policy accept
    ${DROP_V4} tcp dport ${PORTS} drop
    ${DROP_V6} tcp dport ${PORTS} drop
  }
}"

  if ERROR=$(nft -f - <<< "${RULES}" 2>&1); then
    _log 'debug' 'The Postfix PROXY protocol ports only accept connections from DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS'
  elif [[ ${ERROR} == *'Operation not permitted'* ]]; then
    _dms_panic__general "Cannot restrict the Postfix PROXY protocol ports to DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS: the container needs the NET_ADMIN capability. Add it, or set DMS_PROXY_PROTOCOL_FIREWALL=0 when the ports are restricted elsewhere (eg: NetworkPolicy, host firewall)" 'PROXY protocol setup'
  else
    _dms_panic__general "Cannot restrict the Postfix PROXY protocol ports to DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS (nft: ${ERROR//$'\n'/ }). Set DMS_PROXY_PROTOCOL_FIREWALL=0 when the ports are restricted elsewhere" 'PROXY protocol setup'
  fi
}
