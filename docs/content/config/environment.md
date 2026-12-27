---
title: Environment Variables
---

/// info

In lists, the default value is in **bold** and marked with "(default)". If an option doesn't work as documented here, check if you are running the latest image. The current `master` branch corresponds to the image `ghcr.io/docker-mailserver/docker-mailserver:edge`.
///

/// tip

If an environment variable `<VAR>__FILE` is set with a valid file path as the value, the content of that file will become the value for `<VAR>` (_provided `<VAR>` has not already been set_).
///

/// info | Names without the prefix `DMS_`

Since DMS v19, the name of every environment variable starts with `DMS_`, except for [`TZ`](#tz). DMS refuses to start when a variable with an old name is set (_even to an empty value_), and logs the new name of each.
///

/// details | Overview of all variables and their defaults
    type: abstract

| Variable | Default |
| :- | :- |
| [`DMS_FQDN`](#dms_fqdn) | _none, mandatory_ |
| [`DMS_LOG_LEVEL`](#dms_log_level) | `info` |
| [`DMS_SUPERVISOR_LOGLEVEL`](#dms_supervisor_loglevel) | `warn` |
| [`DMS_VMAIL_UID`](#dms_vmail_uid) | `5000` |
| [`DMS_VMAIL_GID`](#dms_vmail_gid) | `5000` |
| [`DMS_ACCOUNT_PROVISIONER`](#dms_account_provisioner) | `FILE` |
| [`DMS_TRUSTED_NETWORKS`](#dms_trusted_networks) | `none` |
| [`DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS`](#dms_proxy_protocol_trusted_networks) | _empty_ |
| [`DMS_PROXY_PROTOCOL_FIREWALL`](#dms_proxy_protocol_firewall) | `1` |
| [`TZ`](#tz) | _empty_ |
| [`DMS_ENABLE_AMAVIS`](#dms_enable_amavis) | `0` |
| [`DMS_AMAVIS_LOGLEVEL`](#dms_amavis_loglevel) | `0` |
| [`DMS_ENABLE_DNSBL`](#dms_enable_dnsbl) | `0` |
| [`DMS_ENABLE_MTA_STS`](#dms_enable_mta_sts) | `0` |
| [`DMS_ENABLE_OPENDKIM`](#dms_enable_opendkim) | `0` |
| [`DMS_ENABLE_OPENDMARC`](#dms_enable_opendmarc) | `0` |
| [`DMS_ENABLE_POLICYD_SPF`](#dms_enable_policyd_spf) | `0` |
| [`DMS_ENABLE_POP3`](#dms_enable_pop3) | `0` |
| [`DMS_ENABLE_IMAP`](#dms_enable_imap) | `1` |
| [`DMS_ENABLE_CLAMAV`](#dms_enable_clamav) | `0` |
| [`DMS_ENABLE_FAIL2BAN`](#dms_enable_fail2ban) | `0` |
| [`DMS_FAIL2BAN_BLOCKTYPE`](#dms_fail2ban_blocktype) | `drop` |
| [`DMS_SMTP_ONLY`](#dms_smtp_only) | `0` |
| [`DMS_SSL_TYPE`](#dms_ssl_type) | _none, mandatory_ |
| [`DMS_SSL_CERT_PATH`](#dms_ssl_type) | _empty_ |
| [`DMS_SSL_KEY_PATH`](#dms_ssl_type) | _empty_ |
| [`DMS_SSL_ALT_CERT_PATH`](#dms_ssl_type) | _empty_ |
| [`DMS_SSL_ALT_KEY_PATH`](#dms_ssl_type) | _empty_ |
| [`DMS_TLS_LEVEL`](#dms_tls_level) | `modern` |
| [`DMS_SPOOF_PROTECTION`](#dms_spoof_protection) | `1` |
| [`DMS_ENABLE_SRS`](#dms_enable_srs) | `0` |
| [`DMS_VIRUSMAILS_DELETE_DELAY`](#dms_virusmails_delete_delay) | `7` |
| [`DMS_POSTFIX_DAGENT`](#dms_postfix_dagent) | _empty_ |
| [`DMS_POSTFIX_MAILBOX_SIZE_LIMIT`](#dms_postfix_mailbox_size_limit) | `0` |
| [`DMS_ENABLE_QUOTAS`](#dms_enable_quotas) | `1` (_`0` with `DMS_ACCOUNT_PROVISIONER=LDAP` or `DMS_SMTP_ONLY=1`_) |
| [`DMS_ENABLE_SHARED_MAILBOXES`](#dms_enable_shared_mailboxes) | `0` |
| [`DMS_POSTFIX_MESSAGE_SIZE_LIMIT`](#dms_postfix_message_size_limit) | `25000000` |
| [`DMS_CLAMAV_MESSAGE_SIZE_LIMIT`](#dms_clamav_message_size_limit) | `25M` |
| [`DMS_ENABLE_MANAGESIEVE`](#dms_enable_managesieve) | `0` |
| [`DMS_POSTMASTER_ADDRESS`](#dms_postmaster_address) | `postmaster@<domain name of DMS>` |
| [`DMS_ENABLE_UPDATE_CHECK`](#dms_enable_update_check) | `1` |
| [`DMS_UPDATE_CHECK_INTERVAL`](#dms_update_check_interval) | `1d` |
| [`DMS_POSTSCREEN_ACTION`](#dms_postscreen_action) | `enforce` |
| [`DMS_DOVECOT_MAILBOX_FORMAT`](#dms_dovecot_mailbox_format) | `maildir` |
| [`DMS_POSTFIX_REJECT_UNKNOWN_CLIENT_HOSTNAME`](#dms_postfix_reject_unknown_client_hostname) | `0` |
| [`DMS_POSTFIX_INET_PROTOCOLS`](#dms_postfix_inet_protocols) | `all` |
| [`DMS_DOVECOT_INET_PROTOCOLS`](#dms_dovecot_inet_protocols) | `all` |
| [`DMS_MOVE_SPAM_TO_JUNK`](#dms_move_spam_to_junk) | `1` |
| [`DMS_MARK_SPAM_AS_READ`](#dms_mark_spam_as_read) | `0` |
| [`DMS_SPAM_SUBJECT`](#dms_spam_subject) | _empty_ |
| [`DMS_CONFIG_POLL`](#dms_config_poll) | `2` |
| [`DMS_ENABLE_RSPAMD`](#dms_enable_rspamd) | `1` |
| [`DMS_ENABLE_RSPAMD_VALKEY`](#dms_enable_rspamd_valkey) | same as `DMS_ENABLE_RSPAMD` |
| [`DMS_RSPAMD_CHECK_AUTHENTICATED`](#dms_rspamd_check_authenticated) | `0` |
| [`DMS_RSPAMD_DMARC_REPORTS`](#dms_rspamd_dmarc_reports) | `0` |
| [`DMS_RSPAMD_GREYLISTING`](#dms_rspamd_greylisting) | `0` |
| [`DMS_RSPAMD_LEARN`](#dms_rspamd_learn) | `0` |
| [`DMS_RSPAMD_HFILTER`](#dms_rspamd_hfilter) | `1` |
| [`DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE`](#dms_rspamd_hfilter_hostname_unknown_score) | `6` |
| [`DMS_RSPAMD_NEURAL`](#dms_rspamd_neural) | `0` |
| [`DMS_PFLOGSUMM_TRIGGER`](#dms_pflogsumm_trigger) | `none` |
| [`DMS_LOGWATCH_INTERVAL`](#dms_logwatch_interval) | `none` |
| [`DMS_REPORT_RECIPIENT`](#dms_report_recipient) | same as `DMS_POSTMASTER_ADDRESS` |
| [`DMS_REPORT_SENDER`](#dms_report_sender) | `mailserver-report@<DMS_FQDN>` |
| [`DMS_LOGROTATE_INTERVAL`](#dms_logrotate_interval) | `weekly` |
| [`DMS_LOGROTATE_COUNT`](#dms_logrotate_count) | `4` |
| [`DMS_ENABLE_SPAMASSASSIN`](#dms_enable_spamassassin) | `0` |
| [`DMS_ENABLE_SPAMASSASSIN_KAM`](#dms_enable_spamassassin_kam) | `0` |
| [`DMS_SPAMASSASSIN_SPAM_TO_INBOX`](#dms_spamassassin_spam_to_inbox) | `1` |
| [`DMS_SA_TAG`](#dms_sa_tag) | `2.0` |
| [`DMS_SA_TAG2`](#dms_sa_tag2) | `6.31` |
| [`DMS_SA_KILL`](#dms_sa_kill) | `10.0` |
| [`DMS_SA_SHORTCIRCUIT_BAYES_SPAM`](#dms_sa_shortcircuit_bayes_spam) | `0` |
| [`DMS_SA_SHORTCIRCUIT_BAYES_HAM`](#dms_sa_shortcircuit_bayes_ham) | `0` |
| [`DMS_ENABLE_FETCHMAIL`](#dms_enable_fetchmail) | `0` |
| [`DMS_FETCHMAIL_POLL`](#dms_fetchmail_poll) | `300` |
| [`DMS_FETCHMAIL_PARALLEL`](#dms_fetchmail_parallel) | `0` |
| [`DMS_ENABLE_GETMAIL`](#dms_enable_getmail) | `0` |
| [`DMS_GETMAIL_POLL`](#dms_getmail_poll) | `5` |
| [`DMS_GETMAIL_PARALLEL`](#dms_getmail_parallel) | `0` |
| [`DMS_GETMAIL_IDLE`](#dms_getmail_idle) | _empty_ |
| [`DMS_ENABLE_OAUTH2`](#dms_enable_oauth2) | `0` |
| [`DMS_OAUTH2_INTROSPECTION_URL`](#dms_oauth2_introspection_url) | _empty_ |
| [`DMS_LDAP_START_TLS`](#dms_ldap_start_tls) | `no` |
| [`DMS_LDAP_TLS_REQUIRE_CERT`](#dms_ldap_tls_require_cert) | `yes` |
| [`DMS_LDAP_SERVER_HOST`](#dms_ldap_server_host) | _empty_ |
| [`DMS_LDAP_SEARCH_BASE`](#dms_ldap_search_base) | _empty_ |
| [`DMS_LDAP_BIND_DN`](#dms_ldap_bind_dn) | _empty_ |
| [`DMS_LDAP_BIND_PW`](#dms_ldap_bind_pw) | _empty_ |
| [`DMS_POSTFIX_USERS_QUERY_FILTER`](#dms_postfix_users_query_filter) | _empty_ |
| [`DMS_POSTFIX_GROUPS_QUERY_FILTER`](#dms_postfix_groups_query_filter) | _empty_ |
| [`DMS_POSTFIX_ALIASES_QUERY_FILTER`](#dms_postfix_aliases_query_filter) | _empty_ |
| [`DMS_POSTFIX_DOMAINS_QUERY_FILTER`](#dms_postfix_domains_query_filter) | _empty_ |
| [`DMS_POSTFIX_SENDERS_QUERY_FILTER`](#dms_postfix_senders_query_filter) | _empty_ |
| [`DMS_DOVECOT_TLS`](#dms_dovecot_tls) | `no` |
| [`DMS_DOVECOT_BASE`](#dms_dovecot_base) | same as `DMS_LDAP_SEARCH_BASE` |
| [`DMS_DOVECOT_DEFAULT_PASS_SCHEME`](#dms_dovecot_default_pass_scheme) | `SSHA` |
| [`DMS_DOVECOT_DN`](#dms_dovecot_dn) | same as `DMS_LDAP_BIND_DN` |
| [`DMS_DOVECOT_DNPASS`](#dms_dovecot_dnpass) | same as `DMS_LDAP_BIND_PW` |
| [`DMS_DOVECOT_URIS`](#dms_dovecot_uris) | same as `DMS_LDAP_SERVER_HOST` |
| [`DMS_DOVECOT_LDAP_VERSION`](#dms_dovecot_ldap_version) | `3` |
| [`DMS_DOVECOT_PASSDB_LDAP_BIND`](#dms_dovecot_passdb_ldap_bind) | `no` |
| [`DMS_DOVECOT_USERDB_LDAP_FILTER`](#dms_dovecot_userdb_ldap_filter) | `(&(objectClass=PostfixBookMailAccount)(uid=%{user | username}))` |
| [`DMS_DOVECOT_USER_ATTRS`](#dms_dovecot_user_attrs) | `mailHomeDirectory=home,mailStorageDirectory=mail` |
| [`DMS_DOVECOT_PASSDB_LDAP_FILTER`](#dms_dovecot_passdb_ldap_filter) | same as `DMS_DOVECOT_USERDB_LDAP_FILTER` |
| [`DMS_DOVECOT_PASS_ATTRS`](#dms_dovecot_pass_attrs) | `uid=user,userPassword=password` |
| [`DMS_ENABLE_POSTGREY`](#dms_enable_postgrey) | `0` |
| [`DMS_POSTGREY_DELAY`](#dms_postgrey_delay) | `300` |
| [`DMS_POSTGREY_MAX_AGE`](#dms_postgrey_max_age) | `35` |
| [`DMS_POSTGREY_AUTO_WHITELIST_CLIENTS`](#dms_postgrey_auto_whitelist_clients) | `5` |
| [`DMS_POSTGREY_TEXT`](#dms_postgrey_text) | `Delayed by Postgrey` |
| [`DMS_ENABLE_SASLAUTHD`](#dms_enable_saslauthd) | `0` |
| [`DMS_SASLAUTHD_MECHANISMS`](#dms_saslauthd_mechanisms) | `ldap` |
| [`DMS_SASLAUTHD_MECH_OPTIONS`](#dms_saslauthd_mech_options) | _empty_ |
| [`DMS_SASLAUTHD_LDAP_SERVER`](#dms_saslauthd_ldap_server) | same as `DMS_LDAP_SERVER_HOST` |
| [`DMS_SASLAUTHD_LDAP_START_TLS`](#dms_saslauthd_ldap_start_tls) | `no` |
| [`DMS_SASLAUTHD_LDAP_TLS_CHECK_PEER`](#dms_saslauthd_ldap_tls_check_peer) | `yes` |
| [`DMS_SASLAUTHD_LDAP_TLS_CACERT_DIR`](#dms_saslauthd_ldap_tls_cacert_dir) | _empty_ |
| [`DMS_SASLAUTHD_LDAP_TLS_CACERT_FILE`](#dms_saslauthd_ldap_tls_cacert_file) | _empty_ |
| [`DMS_SASLAUTHD_LDAP_BIND_DN`](#dms_saslauthd_ldap_bind_dn) | same as `DMS_LDAP_BIND_DN` |
| [`DMS_SASLAUTHD_LDAP_PASSWORD`](#dms_saslauthd_ldap_password) | same as `DMS_LDAP_BIND_PW` |
| [`DMS_SASLAUTHD_LDAP_SEARCH_BASE`](#dms_saslauthd_ldap_search_base) | same as `DMS_LDAP_SEARCH_BASE` |
| [`DMS_SASLAUTHD_LDAP_FILTER`](#dms_saslauthd_ldap_filter) | `(&(uid=%U)(mailEnabled=TRUE))` |
| [`DMS_SASLAUTHD_LDAP_PASSWORD_ATTR`](#dms_saslauthd_ldap_password_attr) | _empty_ |
| [`DMS_SASLAUTHD_LDAP_AUTH_METHOD`](#dms_saslauthd_ldap_auth_method) | `bind` |
| [`DMS_SASLAUTHD_LDAP_MECH`](#dms_saslauthd_ldap_mech) | _empty_ |
| [`DMS_SRS_SENDER_CLASSES`](#dms_srs_sender_classes) | `envelope_sender` |
| [`DMS_SRS_EXCLUDE_DOMAINS`](#dms_srs_exclude_domains) | _empty_ |
| [`DMS_SRS_SECRET`](#dms_srs_secret) | _generated on the first start_ |
| [`DMS_SRS_DOMAINNAME`](#dms_srs_domainname) | _domain name of DMS_ |
| [`DMS_DEFAULT_RELAY_HOST`](#dms_default_relay_host) | _empty_ |
| [`DMS_RELAY_USER`](#dms_relay_user) | _empty_ |
| [`DMS_RELAY_PASSWORD`](#dms_relay_password) | _empty_ |

Each Postfix LDAP lookup table has [more settings](#ldap) than listed here.
///

#### General

##### DMS_FQDN

**Mandatory**. The FQDN (_fully-qualified domain name_) of your mail server, e.g. `mail.example.com`. The MX record of your mail domains should point to it. DMS refuses to start without a valid value.

- DMS derives its domain name from it by removing the first label (_`example.com` for `mail.example.com`_). A [bare domain](../faq.md#can-i-use-a-nakedbare-domain-ie-no-hostname) such as `example.com` is used as is.
- DMS does not use the hostname of the container (_e.g. `hostname` in `compose.yaml` or `docker run --hostname`_), you do not need to set it.

/// info | Entry in `/etc/hosts`

Some software in the container (_e.g. Fetchmail_) has no setting for its hostname, and asks the system for it. DMS adds `DMS_FQDN` to the entry of the container in `/etc/hosts`, so that this software uses it too. Hence, `DMS_FQDN` resolves to the container itself within the container.

If `/etc/hosts` is not writable, DMS logs a warning. If you set the hostname of the container anyway, use the same value as for `DMS_FQDN`: some software uses a hostname that contains a dot without looking at `/etc/hosts`.
///

##### DMS_LOG_LEVEL

Set the log level for DMS. This is mostly relevant for container startup scripts and change detection event feedback.

Valid values (in order of increasing verbosity) are: `error`, `warn`, `info`, `debug` and `trace`. The default log level is `info`.

##### DMS_SUPERVISOR_LOGLEVEL

Here you can adjust the [log-level for Supervisor](https://supervisord.org/logging.html#activity-log-levels). Possible values are

- critical => Only show critical messages
- error    => Only show erroneous output
- **warn** (default) => Show warnings
- info     => Normal informational output
- debug    => Also show debug messages

The log-level will show everything in its class and above.

##### DMS_VMAIL_UID

Default: 5000

The User ID assigned to the static vmail user for `/var/mail` (_Mail storage managed by Dovecot_).

/// warning | Incompatible UID values

- A value of [`0` (root) is not compatible][gh-issue::vmail-uid-cannot-be-root].
- This feature will attempt to adjust the `uid` for the `vmail` user (`/etc/passwd`), hence the error emitted to logs if the UID is already assigned to another user.
- The feature appears to work with other UID values that are already assigned in `/etc/passwd`, even though Dovecot by default has a setting for the minimum UID as `500`.
///

##### DMS_VMAIL_GID

Default: 5000

The Group ID assigned to the static vmail group for `/var/mail` (_Mail storage managed by Dovecot_).

##### DMS_ACCOUNT_PROVISIONER

Configures the [provisioning source of user accounts][docs::account-management::overview] (including aliases) for user queries and authentication by services managed by DMS (_Postfix and Dovecot_).

- **FILE** (default) => use local files
- LDAP => use LDAP authentication

LDAP requires an external service (_e.g. [OpenLDAP](https://www.openldap.org/)_).

##### DMS_TRUSTED_NETWORKS

Configures which clients may relay mail without authenticating. This sets the Postfix [`mynetworks`][postfix-docs::mynetworks] option (which can be overridden in `postfix-main.cf`), and the same clients are trusted by OpenDKIM and OpenDMARC when they are enabled. Both IPv4 and IPv6 are supported.

Rspamd treats these clients as [local][docs-rspamd-local-networks], along with loopback (even when `none` is set). Some checks, including SPF and DMARC, skip local clients by default. Overriding `mynetworks` in `postfix-main.cf` does not change Rspamd's list.

/// warning | Beware of creating an open relay

Trusting a network that contains untrusted clients creates an [**open relay**](https://en.wikipedia.org/wiki/Open_mail_relay). For example, the gateway of a container network may appear as the source of connections that were forwarded from the internet (e.g. when IPv6 is enabled on the host machine but not for the container network). This can happen with `subnet`, and with [rootless Podman][docs::podman::client-ip] also with `host`. Only trust what you must, and keep this set to `none` when in doubt.
///

- **none** (default) => No client may relay without authenticating, not even `localhost`.
- host => Trust the loopback addresses and the addresses of this container's network interfaces.
- subnet => Trust the loopback addresses and every network that this container is directly connected to.
- A list of CIDR ranges, separated by spaces and / or commas (e.g. `172.16.0.0/12, fd00::/8`) => Trust these networks in addition to `localhost`.

`host` and `subnet` follow the [`mynetworks_style`][postfix-docs::mynetworks_style] of Postfix and are limited to the protocols enabled with [`DMS_POSTFIX_INET_PROTOCOLS`](#dms_postfix_inet_protocols).

/// info | Replaces `PERMIT_DOCKER`

| Before (`PERMIT_DOCKER`)         | Now (`DMS_TRUSTED_NETWORKS`) |
| -------------------------------- | ---------------------------- |
| `none`                           | `none`                       |
| `container`                      | `host`                       |
| `host`, `connected-networks`     | `subnet`                     |
| `network`                        | `172.16.0.0/12`              |

The ENV `NETWORK_INTERFACE` is not needed anymore and has been removed.
///

##### DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS

Enables additional ports for Postfix and Dovecot that require the [PROXY protocol][docs::proxy] (to preserve the client IP when connecting through a reverse proxy or load balancer). The standard ports are not changed and keep working without it.

- **empty** (default) => Disabled
- A list of CIDR ranges, separated by spaces and / or commas (e.g. `172.16.42.2, fd00::/8`) => The proxies that may send a PROXY protocol header. There is no default trust, an invalid value stops the startup.

| Service         | Port          | Service         | Port          |
| --------------- | ------------- | --------------- | ------------- |
| SMTP            | 12525         | POP3 / POP3S    | 10110 / 10995 |
| Submission      | 10587         | ManageSieve     | 14190         |
| Submissions     | 10465         | IMAP / IMAPS    | 10143 / 10993 |

Dovecot rejects connections from other sources. Postfix cannot, DMS drops them with `nftables` (needs `NET_ADMIN`). Only trust the proxy, any other client of these ports can forge its IP. Overrides in `postfix-master.cf` for `smtp`, `submission` or `submissions` do not apply to the PROXY services (use their names, e.g. `10587/inet/...`).

##### DMS_PROXY_PROTOCOL_FIREWALL

Only used with `DMS_PROXY_PROTOCOL_TRUSTED_NETWORKS`.

- **1** (default) => DMS restricts the Postfix PROXY ports with `nftables` and **stops the startup** when it cannot (e.g. the container lacks `NET_ADMIN`)
- 0 => No firewall rules: restrict the Postfix ports 12525, 10587 and 10465 elsewhere, e.g. with a Kubernetes `NetworkPolicy` or a host firewall (`NET_ADMIN` is unusual in Kubernetes). Unrestricted access to port 12525 makes DMS an open relay, as a client can claim a trusted address (`127.0.0.1`) in the PROXY header

/// note
With `network_mode: host` the rules apply to the host network and remain after the container stops.
///

##### TZ

Set the timezone. If this variable is unset, the container runtime will try to detect the time using `/etc/localtime`, which you can alternatively mount into the container. The value of this variable must follow the pattern `AREA/ZONE`, i.e. of you want to use Germany's time zone, use `Europe/Berlin`. You can lookup all available timezones [here](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones#List).

##### DMS_ENABLE_AMAVIS

Amavis content filter (used for ClamAV & SpamAssassin). [Rspamd][docs-rspamd] (`DMS_ENABLE_RSPAMD=1`) provides these features instead.

- **0** (default) => Amavis is disabled
- 1     => Amavis is enabled

##### DMS_AMAVIS_LOGLEVEL

[This page](https://web.archive.org/web/20251207000552/https://lists.amavis.org/pipermail/amavis-users/2011-March/000158.html) provides information on Amavis' logging statistics.

- -1/-2/-3 => Only show errors
- **0** (default) => Show warnings
- 1/2 => Show informational output
- 3/4/5 => log debug information (very verbose)

##### DMS_ENABLE_DNSBL

This enables DNS block lists in _Postscreen_. If you want to know which lists we are using, have a look at [the default `main.cf` for Postfix we provide](https://github.com/docker-mailserver/docker-mailserver/blob/master/rootfs/etc/postfix/main.cf) and search for `postscreen_dnsbl_sites`.

/// danger | A Warning On DNS Block Lists

Make sure your DNS queries are properly resolved, i.e. you will most likely not want to use a public DNS resolver as these queries do not return meaningful results. We try our best to only evaluate proper return codes - this is not a guarantee that all codes are handled fine though.

**Note that emails will be rejected if they don't pass the block list checks!**
///

- **0** (default) => DNS block lists are disabled
- 1     => DNS block lists are enabled

##### DMS_ENABLE_MTA_STS

Enables MTA-STS support for outbound mail.

- **0** (default) => Disabled
- 1 => Enabled

See [MTA-STS](best-practices/mta-sts.md) for further explanation.

##### DMS_ENABLE_OPENDKIM

Enables the OpenDKIM service. [Rspamd](#dms_enable_rspamd) provides DKIM verification and signing instead.

- **0** (default) => Disabled
- 1 => Enabled

##### DMS_ENABLE_OPENDMARC

Enables the OpenDMARC service. [Rspamd](#dms_enable_rspamd) provides DMARC verification instead.

- **0** (default) => Disabled
- 1 => Enabled

##### DMS_ENABLE_POLICYD_SPF

Enables `policyd-spf` in Postfix's configuration. [Rspamd](#dms_enable_rspamd) provides SPF verification instead.

- **0** (default) => Disabled
- 1 => Enabled

##### DMS_ENABLE_POP3

- **0** (default) => POP3 service disabled
- 1 => Enables POP3 service

POP3 clients [do not receive mail that was moved to the Junk folder][docs::pop3-spam].

##### DMS_ENABLE_IMAP

- 0 => Disabled
- **1** (default) => Enabled

##### DMS_ENABLE_CLAMAV

- **0** (default) => ClamAV is disabled
- 1 => ClamAV is enabled

////// note | The signature database is downloaded on the first start

The image does not contain the signature database of ClamAV (_about 110 MB_). DMS downloads it in the background on the first start, and updates it every 6 hours. Until the download is done and ClamAV has loaded the database, DMS defers mail that has to be scanned:

- Rspamd answers with a temporary error, and the sending server tries again later.
- Amavis scans mail after DMS accepted it, so the mail waits in the queue of DMS. It can take more than an hour until Postfix tries again, run `docker exec <CONTAINER NAME> postqueue -f` to deliver it right away. If the download does not succeed within 5 days, the mail is returned to the sender.

The health check does not report a missing database, so check the log after the first start.

- Mount a volume to [`/var/mail-state/`][docs::dms-volumes-state] to keep the database. Otherwise every new container downloads it again, and the ClamAV servers [block clients that download too often][clamav-docs::rate-limit].
- When the download fails, DMS logs an error and tries again every 5 minutes. `/var/log/mail/freshclam.log` contains the reason.

///// details | Without access to the internet

Either copy `main.cvd`, `daily.cvd` and `bytecode.cvd` to `docker-data/dms/mail-state/lib-clamav/` before the first start, or run a [private mirror][clamav-docs::private-mirror] and configure it in [`user-patches.sh`][docs::user-patches]:

```bash title="docker-data/dms/config/user-patches.sh"
#!/bin/bash

echo 'PrivateMirror http://clamav-mirror.example.com' >>/etc/clamav/freshclam.conf
```

The database files are also part of the official ClamAV image: `docker run --rm --entrypoint tar docker.io/clamav/clamav-debian:latest -C /var/lib/clamav -c main.cvd daily.cvd bytecode.cvd >clamav-database.tar`
/////
//////

##### DMS_ENABLE_FAIL2BAN

- **0** (default) => fail2ban service disabled
- 1 => Enables fail2ban service

If you enable Fail2Ban, don't forget to add the following lines to your `compose.yaml`:

``` BASH
cap_add:
  - NET_ADMIN
```

Otherwise, `nftables` won't be able to ban IPs.

##### DMS_FAIL2BAN_BLOCKTYPE

- **drop** (default) => drop packet (send NO reply)
- reject => reject packet (send ICMP unreachable)

##### DMS_SMTP_ONLY

- **empty** (default) => Start Dovecot.
- 1 => Disable Dovecot. Without `DMS_POSTFIX_DAGENT`, Postfix treats managed virtual domains as alias-only.

To only send mail for your applications through a relay service, see [this FAQ entry][docs-faq-send-only].

##### DMS_SSL_TYPE

In the majority of cases, you want `letsencrypt` or `manual`.

`self-signed` can be used for testing SSL until you provide a valid certificate, note that third-parties cannot trust `self-signed` certificates, do not use this type in production. `custom` is a temporary workaround that is not officially supported.

This setting is required, DMS does not start without a value.

- letsencrypt => Support for using certificates with _Let's Encrypt_ provisioners. (Docs: [_Let's Encrypt_ Setup][docs-tls-letsencrypt])
- manual => Provide your own certificate via separate key and cert files. (Docs: [Bring Your Own Certificates][docs-tls-manual])
    - Requires: `DMS_SSL_CERT_PATH` and `DMS_SSL_KEY_PATH` ENV vars to be set to the location of the files within the container.
    - Optional: `DMS_SSL_ALT_CERT_PATH` and `DMS_SSL_ALT_KEY_PATH` allow providing a 2nd certificate as a fallback for dual (aka hybrid) certificate support. Useful for ECDSA with an RSA fallback. _Presently only `manual` mode supports this feature_.
- custom => Provide your own certificate as a single file containing both the private key and full certificate chain. (Docs: `None`)
- self-signed => Provide your own self-signed certificate files. Expects a self-signed CA cert for verification. **Use only for local testing of your setup**. (Docs: [Self-Signed Certificates][docs-tls-selfsigned])
- none => Disables TLS for all inbound connections and allows passwords over unencrypted connections. **This is insecure**, use it only for local testing or in a trusted network. Outbound mail still uses TLS when the receiving server supports it.

Please read [the SSL page in the documentation][docs-tls] for more information.

##### DMS_TLS_LEVEL

- **empty** (default) => modern
- `modern` => Limits the cipher suite to secure ciphers only.
- `intermediate` => Relaxes security by adding additional ciphers for broader compatibility.
- `hyper-modern` => Like `modern`, but only allows TLS v1.3 with the cipher suites `TLS_AES_256_GCM_SHA384` and `TLS_CHACHA20_POLY1305_SHA256`. The hybrid post-quantum key exchange `X25519MLKEM768` is preferred, as with every level.

/// info

With `modern` and `intermediate`, TLS v1.2 is the minimum protocol version supported. `hyper-modern` requires TLS v1.3.

If the value is unrecognized, DMS logs an error and applies the `modern` profile.
///

/// warning

`DMS_TLS_LEVEL=hyper-modern` also applies to outgoing mail. A destination cannot negotiate TLS if it does not support TLS 1.3 or only offers `TLS_AES_128_GCM_SHA256` (the mandatory-to-implement TLS 1.3 cipher suite). In either case, Postfix may retry in plaintext with opportunistic TLS (`smtp_tls_security_level = may`) or defer delivery when TLS is mandatory (e.g. a relay host with `encrypt`).

The same protocol and cipher requirements apply to clients and mail servers connecting to DMS.
///

/// tip | Legacy SMTP compatibility

`DMS_TLS_LEVEL` applies to all inbound ports, including port 25. Use `intermediate` if a TLS 1.2 peer needs ECDHE with AES-CBC. It does not restore DHE, ARIA, or AES-CCM suites (including AES-CCM_8).

To allow other legacy TLS 1.2 cipher suites on port 25, set `smtpd_tls_ciphers = medium` in [`postfix-main.cf`][docs-override-postfix]. This selects Postfix's broader TLS 1.2 cipher list for opportunistic inbound SMTP without changing submission on ports 465 and 587. It does not re-enable TLS 1.2 with `hyper-modern`. Use this override only when needed: it can re-enable weak suites such as AES-CCM_8.
///

/// note

Prior to DMS v12.0, the `intermediate` profile also supported TLS versions 1.0 and 1.1. If you still need these versions on a private deployment, see the [legacy TLS workaround][docs-tls-legacy].
///

##### DMS_SPOOF_PROTECTION

Configures the handling of creating mails with forged sender addresses.

- 0 => (not recommended) Mail address spoofing allowed. Any logged in user may create email messages with a [forged sender address](https://en.wikipedia.org/wiki/Email_spoofing).
- **1** (default) => Mail spoofing denied. Each user may only send with their own or their alias addresses. Addresses with [extension delimiters](http://www.postfix.org/postconf.5.html#recipient_delimiter) are not able to send messages. More sender addresses can be allowed per account with [`postfix-senders.cf`][docs::additional-senders] (_or with [`DMS_POSTFIX_SENDERS_QUERY_FILTER`](#dms_postfix_senders_query_filter) for `DMS_ACCOUNT_PROVISIONER=LDAP`_).

##### DMS_ENABLE_SRS

Enables the Sender Rewriting Scheme. SRS is needed if DMS acts as forwarder. See [postsrsd](https://github.com/roehling/postsrsd/blob/main/README.rst) for further explanation.

- **0** (default) => Disabled
- 1 => Enabled

Only mail that leaves DMS keeps the rewritten sender. For mail delivered to a local mailbox (via LMTP), the original sender is restored, so that the `Return-Path` header and Sieve filters are not affected by SRS.

/// note | PostSRSd does not listen with a very high `nofile` limit (DMS v17 and earlier)

PostSRSd closes every file descriptor up to the container's limit of open files (`nofile`) before it binds its ports. Recent Docker and containerd releases default to a limit of around 1 billion or more, so PostSRSd never finishes starting. Postfix then logs `connect to TCP map localhost:10001: Connection refused` and `sender_canonical_maps map lookup problem`, and defers all mail.

DMS v18 and later lower the limit for PostSRSd itself. With an earlier version, set a lower limit for the container ([issue #4864][gh-issue::postsrsd-nofile]):

```yaml
services:
  mailserver:
    ulimits:
      nofile:
        soft: 65536
        hard: 65536
```
///

##### DMS_VIRUSMAILS_DELETE_DELAY

Set how many days a virusmail will stay on the server before being deleted

- **empty** (default) => 7 days

##### DMS_POSTFIX_DAGENT

Configure Postfix `virtual_transport` to deliver mail to a different LMTP client (_default is a unix socket to dovecot_).

Provide any valid URI. Examples:

- **empty** (default) => `lmtp:unix:/var/run/dovecot/lmtp` (_configured in Postfix `main.cf`_)
- `lmtp:unix:private/dovecot-lmtp` (use socket)
- `lmtp:inet:<host>:<port>` (use TCP)
- `lmtp:<kopano-host>:2003` (use kopano as mailstore)

##### DMS_POSTFIX_MAILBOX_SIZE_LIMIT

Set the mailbox size limit for all users. If set to zero, the size will be unlimited. Size is in bytes.

- **empty** (default) => 0 (no limit)

The limit is enforced by Dovecot [quotas](#dms_enable_quotas), with `DMS_ENABLE_QUOTAS=0` the mailboxes of DMS accounts are not limited. Dovecot gets the value as whole megabytes (_value / 1000000, rounded down, read as MiB_), so a value below `1000000` sets no limit.

##### DMS_ENABLE_QUOTAS

- **1** (default) => Dovecot quota is enabled
- 0 => Dovecot quota is disabled

See [mailbox quota][docs-accounts-quota].

/// info | Compatibility

With `DMS_ACCOUNT_PROVISIONER=LDAP` (or `DMS_SMTP_ONLY=1`) this ENV defaults to `0`. For LDAP, set `DMS_ENABLE_QUOTAS=1` explicitly to enable it, see [quotas with LDAP][docs-ldap-quotas].
///

##### DMS_ENABLE_SHARED_MAILBOXES

- **0** (default) => Shared mailboxes are disabled
- 1 => Users can share mailboxes with other users (IMAP ACL)

See [shared mailboxes][docs-shared-mailboxes].

/// warning | Compatibility

This feature is only compatible with `DMS_ACCOUNT_PROVISIONER=FILE` and `LDAP`. Before enabling it on an existing installation, update nested folder references in mail clients, Sieve scripts, and Dovecot overrides: the folder hierarchy separator changes from `.` to `/`.
///

##### DMS_POSTFIX_MESSAGE_SIZE_LIMIT

Set the message size limit for all users. If set to zero, the size will be unlimited (not recommended!). Size is in bytes.

- **empty** (default) => 25000000 (25 MB)

If you set [`DMS_POSTFIX_MAILBOX_SIZE_LIMIT`](#dms_postfix_mailbox_size_limit) to a non-zero value, the message size limit must not be larger or `0` (unlimited). Otherwise Postfix cannot deliver mail for local aliases such as `root` and `postmaster`, and it stays in the queue.

Despite its name, the limit is not only relevant for mail received or sent by Postfix:

- With [`DMS_ENABLE_QUOTAS=1`](#dms_enable_quotas), Dovecot refuses to store a larger message too (_converted like [`DMS_POSTFIX_MAILBOX_SIZE_LIMIT`](#dms_postfix_mailbox_size_limit), each line break counts as two bytes_). This applies to mail clients uploading a message over IMAP (_e.g. the copy in the `Sent` folder_) and to [Getmail][docs-getmail] with `/usr/lib/dovecot/deliver`, which keeps the message on the remote server and tries again on every poll.
- [Fetchmail][docs-fetchmail] delivers through Postfix, which rejects the message. It stays on the remote server, and Fetchmail sends a bounce to the sender on every poll.

##### DMS_CLAMAV_MESSAGE_SIZE_LIMIT

Mails larger than this limit won't be scanned, but are still delivered. Mail larger than [`DMS_POSTFIX_MESSAGE_SIZE_LIMIT`](#dms_postfix_message_size_limit) is rejected before.
ClamAV must be enabled (DMS_ENABLE_CLAMAV=1) for this.

- **empty** (default) => 25M (25 MB)

##### DMS_ENABLE_MANAGESIEVE

- **empty** (default) => Managesieve service disabled
- 1 => Enables Managesieve on port 4190

##### DMS_POSTMASTER_ADDRESS

- **empty** (default) => `postmaster@` followed by the domain name of DMS (_`postmaster@example.com` for `DMS_FQDN=mail.example.com`_)
- => Specify the postmaster address

DMS does not create this address. It should be able to receive mail: either an account or alias in DMS (_e.g. `setup alias add postmaster@example.com user@example.com`_), or an address on another server. With `DMS_ACCOUNT_PROVISIONER=FILE`, DMS logs a warning at startup if it manages the domain of this address, but has no account or alias for it.

It receives update notifications, reports (_unless [`DMS_REPORT_RECIPIENT`](#dms_report_recipient) is set_) and mail for the local aliases `root`, `postmaster`, `amavis` and `clamav` (_e.g. `postmaster@mail.example.com`_). It is also used by Dovecot as the sender of rejection notices and by Rspamd as the sender of DMARC reports. It does not add a `postmaster@` address for your other mail domains.

If it is `postmaster@` on a domain that is local to DMS (_e.g. with a [bare domain](../faq.md#can-i-use-a-nakedbare-domain-ie-no-hostname) as `DMS_FQDN`, before you changed `mydestination`_), DMS does not add the alias `postmaster`, as it would point back to itself: mail for `root` and `postmaster` is then discarded.

##### DMS_ENABLE_UPDATE_CHECK

Check for updates on container start and then once a day. If an update is available, a mail is send to DMS_POSTMASTER_ADDRESS.

- 0 => Update check disabled
- **1** (default) => Update check enabled

##### DMS_UPDATE_CHECK_INTERVAL

Customize the update check interval. Number + Suffix. Suffix must be 's' for seconds, 'm' for minutes, 'h' for hours or 'd' for days.

- **1d** (default) => Check for updates once a day

##### DMS_POSTSCREEN_ACTION

- **enforce** (default) => Allow other tests to complete. Reject attempts to deliver mail with a 550 SMTP reply, and log the helo/sender/recipient information. Repeat this test the next time the client connects.
- drop => Drop the connection immediately with a 521 SMTP reply. Repeat this test the next time the client connects.
- ignore => Ignore the failure of this test. Allow other tests to complete. Repeat this test the next time the client connects. This option is useful for testing and collecting statistics without blocking mail.

##### DMS_DOVECOT_MAILBOX_FORMAT

- **maildir** (default) => uses very common Maildir format, one file contains one message
- sdbox => (experimental) uses Dovecot high-performance mailbox format, one file contains one message
- mdbox ==> (experimental) uses Dovecot high-performance mailbox format, multiple messages per file and multiple files per box

This option has been added in November 2019. Using other format than Maildir is considered as experimental in docker-mailserver and should only be used for testing purpose. For more details, please refer to [Dovecot Documentation](https://doc.dovecot.org/2.4.1/core/config/mailbox_formats/overview.html).

##### DMS_POSTFIX_REJECT_UNKNOWN_CLIENT_HOSTNAME

If enabled, employs `reject_unknown_client_hostname` to sender restrictions in Postfix's configuration.

- **0** (default) => Disabled
- 1 => Enabled

##### DMS_POSTFIX_INET_PROTOCOLS

- **all** (default) => Listen on all interfaces.
- ipv4 => Listen only on IPv4 interfaces. Most likely you want this behind Docker.
- ipv6 => Listen only on IPv6 interfaces.

Note: More details at <http://www.postfix.org/postconf.5.html#inet_protocols>

##### DMS_DOVECOT_INET_PROTOCOLS

- **all** (default) => Listen on all interfaces
- ipv4 => Listen only on IPv4 interfaces. Most likely you want this behind Docker.
- ipv6 => Listen only on IPv6 interfaces.

Note: More information at <https://doc.dovecot.org/2.4.1/core/summaries/settings.html#listen>

##### DMS_MOVE_SPAM_TO_JUNK

- 0 => Spam messages will be delivered to the inbox.
- **1** (default) => Spam messages will be delivered to the Junk mailbox.

Routes mail identified as spam into the recipient(s) Junk mailbox (_a specialized folder for junk associated to the [special-use flag `\Junk`][docs::dovecot::special-use-flag], handled via a Dovecot sieve script internally_).

[docs::dovecot::special-use-flag]: ../examples/use-cases/imap-folders.md

/// info

Mail is received as spam when it has been marked with either header:

- `X-Spam: Yes` (_added by Rspamd_)
- `X-Spam-Flag: YES` (_added by SpamAssassin - requires [`DMS_SPAMASSASSIN_SPAM_TO_INBOX=1`](#dms_spamassassin_spam_to_inbox)_)
///

##### DMS_MARK_SPAM_AS_READ

- **0** (default) => disabled
- 1 => Spam messages will be marked as read

Enable to treat received spam as "read" (_avoids notification to MUA client of new mail_).

/// info

Mail is received as spam when it has been marked with either header:

- `X-Spam: Yes` (_added by Rspamd_)
- `X-Spam-Flag: YES` (_added by SpamAssassin - requires [`DMS_SPAMASSASSIN_SPAM_TO_INBOX=1`](#dms_spamassassin_spam_to_inbox)_)
///

##### DMS_SPAM_SUBJECT

This variable defines a prefix for e-mails tagged with the `X-Spam: Yes` (Rspamd) or `X-Spam-Flag: YES` (SpamAssassin/Amavis) header.

Default: empty (no prefix will be added to e-mails)

The prefix is mostly useful when spam is not moved to the Junk folder (_[`DMS_MOVE_SPAM_TO_JUNK=0`](#dms_move_spam_to_junk), or mailboxes that are only read with POP3_).

/// details | Including trailing white-space
    type: example

Quote the whole entry in `compose.yaml` to keep trailing white-space:

```yaml
environment:
  - 'DMS_SPAM_SUBJECT=[SPAM] '
```
///

##### DMS_CONFIG_POLL

Defines how often DMS polls [monitored config files][gh::monitored-configs] for changes in the DMS Config Volume. This also includes TLS certificates and is often relied on for applying changes managed via `setup` CLI commands.

- **`2`** (default) => How often (in seconds) [change detection][gh::check-for-changes] is performed.

/// note | Decreasing the frequency of polling for changes

Raising the value will delay how soon a change is detected which may impact UX expectations for responsiveness, but reduces resource usage when changes are rare.
///

/// info

When using `DMS_ACCOUNT_PROVISIONER=LDAP`, only changes to TLS certificates and the Rspamd config are handled. The [change detection page][docs::change-detection] lists the monitored files and what is applied for each of them.
///

[docs::change-detection]: ./advanced/change-detection.md
[gh::check-for-changes]: https://github.com/docker-mailserver/docker-mailserver/blob/v18.0.0/rootfs/usr/local/lib/dms/check-for-changes.sh#L239
[gh::monitored-configs]: https://github.com/docker-mailserver/docker-mailserver/blob/v18.0.0/rootfs/usr/local/lib/dms/helpers/change-detection.sh#L30-L44

#### Rspamd

##### DMS_ENABLE_RSPAMD

Enable or disable [Rspamd][docs-rspamd]. Rspamd replaces the legacy services Amavis, SpamAssassin, OpenDKIM, OpenDMARC and policyd-spf.

- 0 => disabled
- **1** (default) => enabled

/// tip | Using the legacy services

Set `DMS_ENABLE_RSPAMD=0` and enable the services you want explicitly: [`DMS_ENABLE_AMAVIS=1`](#dms_enable_amavis), [`DMS_ENABLE_OPENDKIM=1`](#dms_enable_opendkim), [`DMS_ENABLE_OPENDMARC=1`](#dms_enable_opendmarc), [`DMS_ENABLE_POLICYD_SPF=1`](#dms_enable_policyd_spf) and, if wanted, [`DMS_ENABLE_SPAMASSASSIN=1`](#dms_enable_spamassassin).
///

##### DMS_ENABLE_RSPAMD_VALKEY

Explicit control over running a Valkey instance within the container. By default, this value will match what is set for [`DMS_ENABLE_RSPAMD`](#dms_enable_rspamd).

The purpose of this setting is to opt-out of starting an internal Valkey instance when enabling Rspamd, replacing it with your own external instance.

/// details | Configuring Rspamd for an external Valkey (or Redis) instance
    type: note

You will need to [provide configuration][rspamd-valkey-config] at `/etc/rspamd/local.d/redis.conf` similar to:

```
servers = "valkey.example.test:6379";
```
///

[rspamd-valkey-config]: https://docs.rspamd.com/configuration/redis/

- 0 => Disabled
- 1 => Enabled

##### DMS_RSPAMD_CHECK_AUTHENTICATED

This settings controls whether checks should be performed on emails coming from authenticated users (i.e. most likely outgoing emails). The default value is `0` in order to align better with SpamAssassin. **We recommend** reading through [the Rspamd documentation on scanning outbound emails][rspamd-scanning-outbound] though to decide for yourself whether you need and want this feature.

/// note | Not all checks and actions are disabled

DKIM signing of e-mails will still happen.
///

- **0** (default) => No checks will be performed for authenticated users
- 1 => All default checks will be performed for authenticated users

[rspamd-scanning-outbound]: https://docs.rspamd.com/tutorials/scanning_outbound/
[docs::rspamd::dmarc-reports]: security/rspamd.md#dmarc-aggregate-reports

##### DMS_RSPAMD_DMARC_REPORTS

When enabled, Rspamd collects data about the mail DMS received from domains that request [DMARC aggregate reports][docs::rspamd::dmarc-reports] and sends the reports once per day. Requires [`DMS_ENABLE_RSPAMD_VALKEY`](#dms_enable_rspamd_valkey) (or an external Valkey/Redis).

- **0** (default) => Disabled
- 1 => Enabled

##### DMS_RSPAMD_GREYLISTING

Controls whether the [Rspamd Greylisting module][rspamd-greylisting-module] is enabled. This module can further assist in avoiding spam emails by [greylisting] e-mails with a certain spam score.

- **0** (default) => Disabled
- 1 => Enabled

[rspamd-greylisting-module]: https://docs.rspamd.com/modules/greylisting/
[greylisting]: https://en.wikipedia.org/wiki/Greylisting_(email)

##### DMS_RSPAMD_LEARN

When enabled,

1. the "[autolearning][rspamd-autolearn]" feature is turned on;
2. the Bayes classifier will be trained (with the help of Sieve scripts) when moving mails
    1. from anywhere to the `Junk` folder (learning this email as spam);
    2. from the `Junk` folder into any other folder except `Trash` (learning this email as ham). Deleting an email from `Junk` does not train the classifier.

/// warning | Attention

As of now, the spam learning database is global (i.e. available to all users). If one user deliberately trains it with malicious data, then it will ruin your detection rate.

This feature is suitably only for users who can tell ham from spam and users that can be trusted.
///

[rspamd-autolearn]: https://docs.rspamd.com/configuration/statistic/#autolearning

- **0** (default) => Disabled
- 1 => Enabled

##### DMS_RSPAMD_HFILTER

Can be used to enable or disable the [Hfilter group module][rspamd-docs-hfilter-group-module]. This is used by DMS to adjust the `HFILTER_HOSTNAME_UNKNOWN` symbol, increasing its default weight to act similar to Postfix's `reject_unknown_client_hostname`, without the need to outright reject a message.

- 0 => Disabled
- **1** (default) => Enabled

[rspamd-docs-hfilter-group-module]: https://docs.rspamd.com/modules/hfilter/

##### DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE

Can be used to control the score when the [`HFILTER_HOSTNAME_UNKNOWN` symbol](#dms_rspamd_hfilter) applies. A higher score is more punishing. Setting it to 11 (the default score for rejecting an e-mail) is equivalent to rejecting the email when the check fails.

Default: 6 (which corresponds to the `add_header` action)


##### DMS_RSPAMD_NEURAL

Can be used to enable or disable the [Neural network module][rspamd-docs-neural-network]. This is an experimental anti-spam weigh method using three neural networks in the configuration added here. As far as we can tell it trains itself by using other modules to find out what spam is. It will take a while (a week or more) to train its first neural network. The config trains new networks all the time and discards old networks.
Since it is experimental, it is switched off by default.

- **0** (default) => Disabled
- 1 => Enabled

[rspamd-docs-neural-network]: https://docs.rspamd.com/modules/neural/

#### Reports

##### DMS_PFLOGSUMM_TRIGGER

Enables regular Postfix log summary ("pflogsumm") mail reports.

- **not set** (default) => No report
- daily_cron => Daily report for the previous day
- logrotate => Full report based on the mail log when it is rotated

##### DMS_LOGWATCH_INTERVAL

Interval for logwatch report.

- **none** (default) => No report is generated
- daily => Send a daily report
- weekly => Send a report every week

##### DMS_REPORT_RECIPIENT

Defines who receives the pflogsumm and logwatch reports (if they are enabled).

- **empty** (default) => Use DMS_POSTMASTER_ADDRESS
- => Specify the recipient address(es), separated by commas without spaces

##### DMS_REPORT_SENDER

Defines the sender address (`FROM`) of the pflogsumm and logwatch reports (if they are enabled).

- **empty** (default) => `mailserver-report@<DMS FQDN>` (_e.g. `mailserver-report@mail.example.com`_)
- => Specify the sender address

##### DMS_LOGROTATE_INTERVAL

Changes the interval in which log files are rotated.

- **weekly** (default) => Rotate log files weekly
- daily => Rotate log files daily
- monthly => Rotate log files monthly

/// note

`DMS_LOGROTATE_INTERVAL` only manages `logrotate` within the container for services we manage internally.

The entire log output for the container is still available via `docker logs mailserver` (or your respective container name). If you want to configure external log rotation for that container output as well, : [Docker Logging Drivers](https://docs.docker.com/engine/logging/configure/).

By default, the logs are lost when the container is destroyed (eg: re-creating via `docker compose down && docker compose up -d`). To keep the logs, mount a volume (to `/var/log/mail/`).
///

/// note

This variable can also determine the interval for Postfix's log summary reports, see [`DMS_PFLOGSUMM_TRIGGER`](#dms_pflogsumm_trigger).
///

##### DMS_LOGROTATE_COUNT

Defines how many files are kept by logrotate.

- **4** (default) => Number of files

#### SpamAssassin

##### DMS_ENABLE_SPAMASSASSIN

- **0** (default) => SpamAssassin is disabled
- 1 => SpamAssassin is enabled

/// warning | SpamAssassin requires Amavis

DMS runs SpamAssassin through Amavis. As [`DMS_ENABLE_AMAVIS`](#dms_enable_amavis) is disabled by default, SpamAssassin does not work (_DMS logs a warning and disables it_) unless you also set `DMS_ENABLE_AMAVIS=1`. We recommend [Rspamd](#dms_enable_rspamd) instead.
///

/// details | SpamAssassin analyzes incoming mail and assigns a spam score
    type: info

Integration with Amavis involves processing mail based on the assigned spam score via [`DMS_SA_TAG`, `DMS_SA_TAG2` and `DMS_SA_KILL`][amavis-docs::spam-score].

These settings have equivalent ENV supported by DMS for easy adjustments, as documented below.
///

[amavis-docs::spam-score]: https://www.ijs.si/software/amavisd/amavisd-new-docs.html#tagkill

##### DMS_ENABLE_SPAMASSASSIN_KAM

- **0** (default) => KAM disabled
- 1 => KAM enabled

[KAM](https://mcgrail.com/template/projects#KAM1) is a 3rd party SpamAssassin ruleset, provided by the McGrail Foundation. If SpamAssassin is enabled, KAM can be used in addition to the default ruleset.

##### DMS_SPAMASSASSIN_SPAM_TO_INBOX

- 0 => (_Amavis action: `D_BOUNCE`_): Spam messages are not delivered, and the sender may receive a bounce notification (_dangerous_).
- **1** (default) => (_Amavis action: `D_PASS`_): Spam messages will be delivered to the inbox.

/// note

The Amavis action configured by this setting:

- Influences the behavior of the [`DMS_SA_KILL`](#dms_sa_kill) setting.
- Applies to the Amavis config parameters `$final_spam_destiny` and `$final_bad_header_destiny`.
- Is only configured when [`DMS_ENABLE_SPAMASSASSIN=1`](#dms_enable_spamassassin). Without SpamAssassin, mail is not checked for spam, and mail with an invalid header is delivered, whatever value this ENV has.
///

//// details | What Amavis does with a detected mail
    type: info

These actions apply when [`DMS_ENABLE_AMAVIS=1`](#dms_enable_amavis):

| Detected                                     | `DMS_ENABLE_SPAMASSASSIN=0` | SpamAssassin, `..._TO_INBOX=1` | SpamAssassin, `..._TO_INBOX=0` |
| :------------------------------------------- | :---------------------- | :----------------------------- | :----------------------------- |
| Spam (_score reaches `DMS_SA_KILL`_)             | not checked, delivered  | delivered                      | not delivered (_bounce if the score is below `10`_) |
| Invalid header (_e.g. no `Date` header_)     | delivered               | delivered                      | **bounced**                    |
| Banned attachment (_e.g. `.exe`_)            | discarded               | discarded                      | discarded                      |
| Virus (_[`DMS_ENABLE_CLAMAV=1`](#dms_enable_clamav)_) | discarded               | discarded                      | discarded                      |

Each of these detections also stores a copy in [quarantine](#dms_sa_kill). A bounce is a new mail to the envelope sender, which is often forged: your server then sends [backscatter][postfix-docs::backscatter] to someone who never wrote to you.

To deliver mail with an invalid header while still bouncing spam (_`DMS_SPAMASSASSIN_SPAM_TO_INBOX=0`_), add this to `docker-data/dms/config/amavis.cf`:

```perl
$final_bad_header_destiny = D_PASS;
```

When testing this, send the mail from another host: Postfix adds a missing `Date` header to mail submitted from inside the DMS container.
////

/// note | This ENV setting is related to

- [`DMS_MOVE_SPAM_TO_JUNK=1`](#dms_move_spam_to_junk)
- [`DMS_MARK_SPAM_AS_READ=1`](#dms_mark_spam_as_read)
- [`DMS_SPAM_SUBJECT`](#dms_spam_subject)
///

##### DMS_SA_TAG

- **2.0** (default) => add 'spam info' headers at, or above this spam score

Mail is not yet considered spam at this spam score, but for purposes like diagnostics it can be useful to identify mail with a spam score at a lower bound than `DMS_SA_TAG2`.

While troubleshooting, a very low value such as `DMS_SA_TAG=-100000` adds these headers to all incoming mail, including mail with a negative spam score.

//// details | `X-Spam` headers appended to mail
    type: example

Send a simple mail to a local DMS account `hello@example.com`:

```bash
docker exec dms swaks --server 0.0.0.0 --to hello@example.com --body 'spam'
```

Inspecting the raw mail you will notice several `X-Spam` headers were added to the mail like this:

```
X-Spam-Flag: NO
X-Spam-Score: 4.162
X-Spam-Level: ****
X-Spam-Status: No, score=4.162 tagged_above=2 required=6.31
        tests=[BODY_SINGLE_WORD=1, DKIM_ADSP_NXDOMAIN=0.8,
        NO_DNS_FOR_FROM=0.379, NO_RECEIVED=-0.001, NO_RELAYS=-0.001]
        autolearn=no autolearn_force=no
```

/// info | The `X-Spam-Score` is `4.162`

High enough for `DMS_SA_TAG` to trigger adding these headers, but not high enough for `DMS_SA_TAG2` (_which would set `X-Spam-Flag: YES` instead_).
///
////

##### DMS_SA_TAG2

- **6.31** (default) => add 'spam detected' headers at, or above this level

When a spam score is high enough, mark mail as spam (_Appends the mail header: `X-Spam-Flag: YES`_).

/// info | Interaction with other ENV

- [`DMS_SPAM_SUBJECT`](#dms_spam_subject) modifies the mail subject to better communicate spam mail to the user.
- [`DMS_MOVE_SPAM_TO_JUNK=1`](#dms_move_spam_to_junk): The mail is still delivered, but to the recipient(s) junk folder instead. This feature reduces the usefulness of `DMS_SPAM_SUBJECT`.
///

##### DMS_SA_KILL

- **10.0** (default) => quarantine + triggers action to handle spam

Controls the spam score threshold for triggering an action on mail that has a high spam score.

/// details | Choosing an appropriate `DMS_SA_KILL` value
    type: tip

The value should be high enough to be represent confidence in mail as spam:

- Too low: The action taken may prevent legitimate mail (ham) that was incorrectly detected as spam from being delivered successfully.
- Too high: Allows more spam to bypass the `DMS_SA_KILL` trigger (_how to treat mail with high confidence that it is actually spam_).

Experiences from DMS users with these settings has been [collected here][gh-issue::sa-tunables-insights], along with [some direct configuration guides][gh-issue::sa-tunables-guides] (_under "Resources for references"_).
///

[gh-issue::sa-tunables-insights]: https://github.com/docker-mailserver/docker-mailserver/pull/3058#issuecomment-1420268148
[gh-issue::sa-tunables-guides]: https://github.com/docker-mailserver/docker-mailserver/pull/3058#issuecomment-1416547911

/// details | Trigger action
    type: info

DMS will configure Amavis with either of these actions based on the DMS [`DMS_SPAMASSASSIN_SPAM_TO_INBOX`](#dms_spamassassin_spam_to_inbox) ENV setting:

- **`D_PASS`** (default):
    - Accept mail and deliver it to the recipient(s), despite the high spam score. A copy is still stored in quarantine.
    - This is a good default to start with until you are more confident in an `DMS_SA_KILL` threshold that won't accidentally discard / bounce legitimate mail users are expecting to arrive but is detected as spam.
- `D_BOUNCE`:
    - Does not deliver the mail and sends a bounce notification (DSN) to the envelope sender instead.
    - The [DSN is suppressed][amavis-docs::actions] (_no bounce sent_) when the spam score exceeds the Amavis `$sa_dsn_cutoff_level` config setting (default: `10`). With the DMS `DMS_SA_KILL` default also being `10`, no DSN will ever be sent.
- `D_REJECT` / `D_DISCARD`:
    - These two aren't configured by DMS, but are valid alternative action values if configuring Amavis directly.
///

//// details | Quarantined mail
    type: note

When mail has a spam score that reaches the `DMS_SA_KILL` threshold:

- [It will be quarantined][amavis-docs::quarantine] regardless of the `DMS_SA_KILL` action to perform.
- With `D_PASS` the delivered mail also appends an `X-Quarantine-ID` mail header. The ID value of this header is part of the quarantined file name.

If emails are quarantined, they are compressed and stored at a location:

- Default: `/var/lib/amavis/virusmails/`
- When the [`/var/mail-state/` volume][docs::dms-volumes-state] is present: `/var/mail-state/lib-amavis/virusmails/`

/// tip

Easily list mail stored in quarantine with `find` and the quarantine path:

```bash
find /var/lib/amavis/virusmails -type f
```
///
////

[amavis-docs::actions]: https://www.ijs.si/software/amavisd/amavisd-new-docs.html#actions
[amavis-docs::quarantine]: https://www.ijs.si/software/amavisd/amavisd-new-docs.html#quarantine
[postfix-docs::backscatter]: https://www.postfix.org/BACKSCATTER_README.html

##### DMS_SA_SHORTCIRCUIT_BAYES_SPAM

- **0** (default) => Disabled
- 1 => will activate SpamAssassin short circuiting for bayes spam detection.

This will uncomment the respective line in `/etc/spamassassin/local.cf`

/// warning

Activate this only if you are confident in your bayes database for identifying spam.
///

##### DMS_SA_SHORTCIRCUIT_BAYES_HAM

- **0** (default) => Disabled
- 1 => will activate SpamAssassin short circuiting for bayes ham detection

This will uncomment the respective line in `/etc/spamassassin/local.cf`

/// warning

Activate this only if you are confident in your bayes database for identifying ham.
///

#### Fetchmail

##### DMS_ENABLE_FETCHMAIL

- **0** (default) => `fetchmail` disabled
- 1 => `fetchmail` enabled

##### DMS_FETCHMAIL_POLL

- **300** (default) => `fetchmail` The number of seconds for the interval

##### DMS_FETCHMAIL_PARALLEL

- **0** (default) => `fetchmail` runs with a single config file `/etc/fetchmailrc`
- 1 => `/etc/fetchmailrc` is split per poll entry. For every poll entry a separate fetchmail instance is started to [allow having multiple imap idle connections per server][fetchmail-imap-workaround] (_when poll entries reference the same IMAP server_).

[fetchmail-imap-workaround]: https://otremba.net/wiki/Fetchmail_(Debian)#Immediate_Download_via_IMAP_IDLE

Note: The defaults of your fetchmailrc file need to be at the top of the file. Otherwise it won't be added correctly to all separate `fetchmail` instances.

#### Getmail

##### DMS_ENABLE_GETMAIL

Enable or disable `getmail`.

- **0** (default) => Disabled
- 1 => Enabled

/// note | A configuration is required

With `DMS_ENABLE_GETMAIL=1`, DMS fails to start when there is no valid [Getmail configuration][docs-getmail]. With [`DMS_GETMAIL_PARALLEL=1`](#dms_getmail_parallel), a configuration whose name contains unsupported characters is skipped and does not count. DMS v17 and earlier started anyway, without a running `getmail` service.
///

##### DMS_GETMAIL_POLL

- **5** (default) => `getmail` The number of minutes for the interval. Min: 1.

##### DMS_GETMAIL_PARALLEL

Create a service for each getmail configuration so they can all run independently. Required for [`DMS_GETMAIL_IDLE`](#dms_getmail_idle).

With parallel mode enabled, config files whose name contains characters other than `A-Z`, `a-z`, `0-9`, `.`, `_` and `-` are skipped.

- **0** (default) => Disabled
- 1 => Enabled

##### DMS_GETMAIL_IDLE

Comma-separated list of getmail configs that are started with the `--idle` flag. A config is selected by its file name without the `.cf` extension (_e.g. `user1` for `user1.cf`_).
By default the folder `INBOX` is watched. This can be changed by appending the folder with a colon (_e.g. `user1:MAILBOX`_).
This only watches that folder for notifications; `getmail` still fetches the folders configured in `mailboxes` (_default: `INBOX`_).
Spaces are not trimmed, so `user1, user2` does not select `user2`.

**DMS_GETMAIL_IDLE** only has an effect when **DMS_GETMAIL_PARALLEL** is enabled.

- **empty** (default) => IMAP IDLE is disabled for all configs
- auto => IMAP IDLE is enabled for every IMAP config
- e.g. `user1,user2:MAILBOX` => IMAP IDLE is enabled for `user1.cf` (_watching `INBOX`_) and `user2.cf` (_watching `MAILBOX`_)

#### OAUTH2

##### DMS_ENABLE_OAUTH2

- **empty** (default) => OAUTH2 authentication is disabled
- 1 => OAUTH2 authentication is enabled

##### DMS_OAUTH2_INTROSPECTION_URL

- => Specify the user info endpoint URL of the oauth2 provider (_eg: `https://oauth2.example.com/userinfo/`_)

#### LDAP

/// info | Postfix LDAP lookup tables

The Postfix LDAP configs `/etc/postfix/ldap/{users,groups,aliases,domains,senders}.cf` are generated at startup. Each [`ldap_table(5)`][postfix-docs::ldap-table] setting can be configured via ENV, where later sources take precedence:

1. Defaults: `version = 3`, `result_attribute = mail` (`senders`: `mail, uid`), `tls_require_cert = yes`.
2. `DMS_LDAP_<SETTING>` for all configs (_e.g. `DMS_LDAP_SERVER_HOST` => `server_host`_).
3. A custom config `ldap-<KIND>.cf` in your DMS config volume (_e.g. `docker-data/dms/config/ldap-groups.cf`_).
4. `DMS_POSTFIX_<KIND>_<SETTING>` for a single config (_e.g. `DMS_POSTFIX_GROUPS_LEAF_RESULT_ATTRIBUTE` => `leaf_result_attribute` in `groups.cf`_).

A config without a `query_filter` is not generated, and its lookup table is not configured in Postfix.
///

[docs::ldap::private-ca]: ./account-management/provisioner/ldap.md#private-ca
[postfix-docs::ldap-table]: https://www.postfix.org/ldap_table.5.html

##### DMS_LDAP_START_TLS

- **empty** (default) => no
- yes => LDAP over TLS enabled for Postfix

##### DMS_LDAP_TLS_REQUIRE_CERT

- **empty** (default) => yes
- no => Postfix accepts any certificate of the LDAP server (_insecure, see [Private CA][docs::ldap::private-ca] for the alternative_)

##### DMS_LDAP_SERVER_HOST

- **empty** (default) => none (required)
- => Specify the `<dns-name>` / `<ip-address>` where the LDAP server is reachable via a URI like: `ldaps://mail.example.com`.
- Note: You must include the desired URI scheme (`ldap://`, `ldaps://`, `ldapi://`).

##### DMS_LDAP_SEARCH_BASE

- **empty** (default) => none (required)
- => e.g. DMS_LDAP_SEARCH_BASE=dc=mydomain,dc=local

##### DMS_LDAP_BIND_DN

- **empty** (default) => none
- => take a look at examples of SASL_LDAP_BIND_DN

##### DMS_LDAP_BIND_PW

- **empty** (default) => none
- => Specify the password to bind against ldap
- Provide the value as is, without extra quotes or escaping. Leading and trailing white-space is not supported.

##### DMS_POSTFIX_USERS_QUERY_FILTER

- **empty** (default) => Postfix does not look up users via LDAP (`virtual_mailbox_maps`)
- e.g. `(&(mail=%s)(mailEnabled=TRUE))`
- => Specify how ldap should be asked for users

##### DMS_POSTFIX_GROUPS_QUERY_FILTER

- **empty** (default) => Postfix does not look up groups via LDAP (`virtual_alias_maps`)
- e.g. `(&(mailGroupMember=%s)(mailEnabled=TRUE))`
- => Specify how ldap should be asked for groups

##### DMS_POSTFIX_ALIASES_QUERY_FILTER

- **empty** (default) => Postfix does not look up aliases via LDAP (`virtual_alias_maps`)
- e.g. `(&(mailAlias=%s)(mailEnabled=TRUE))`
- => Specify how ldap should be asked for aliases

##### DMS_POSTFIX_DOMAINS_QUERY_FILTER

- **empty** (default) => Postfix does not look up domains via LDAP (`virtual_mailbox_domains`)
- e.g. `(&(|(mail=*@%s)(mailalias=*@%s)(mailGroupMember=*@%s))(mailEnabled=TRUE))`
- => Specify how ldap should be asked for domains

##### DMS_POSTFIX_SENDERS_QUERY_FILTER

- **empty** (default) => with `DMS_SPOOF_PROTECTION=1`, the users/aliases/groups lookup tables are used instead
- => Override how ldap should be asked if a sender address is allowed for a user

##### DMS_DOVECOT_TLS

- **empty** (default) => no
- yes => LDAP over TLS enabled for Dovecot

#### Dovecot

The following variables overwrite the default values for ```/etc/dovecot/features.d/auth-ldap.conf```.

##### DMS_DOVECOT_BASE

- **empty** (default) => same as `DMS_LDAP_SEARCH_BASE`
- => Tell Dovecot to search only below this base entry. (e.g. `ou=people,dc=domain,dc=com`)

##### DMS_DOVECOT_DEFAULT_PASS_SCHEME

- **empty** (default) => `SSHA`
- => Sets Dovecot's `passdb_default_password_scheme` for the LDAP passdb.
- => Select one crypt scheme for password hashing from this list of [password schemes](https://doc.dovecot.org/2.4.1/core/config/auth/schemes.html).

##### DMS_DOVECOT_DN

- **empty** (default) => same as `DMS_LDAP_BIND_DN`
- => Bind dn for LDAP connection. (e.g. `cn=admin,dc=domain,dc=com`)

##### DMS_DOVECOT_DNPASS

- **empty** (default) => same as `DMS_LDAP_BIND_PW`
- => Password for LDAP dn specified in `DMS_DOVECOT_DN`. Provide the value as is, without extra quotes or escaping.

##### DMS_DOVECOT_URIS

- **empty** (default) => same as `DMS_LDAP_SERVER_HOST`
- => Specify a space separated list of LDAP URIs.
- Note: You must include the desired URI scheme (`ldap://`, `ldaps://`, `ldapi://`).

##### DMS_DOVECOT_LDAP_VERSION

- **empty** (default) => 3
- 2 => LDAP version 2 is used
- 3 => LDAP version 3 is used

##### DMS_DOVECOT_PASSDB_LDAP_BIND

- **empty** (default) => no
- yes => Enable [LDAP authentication binds](https://doc.dovecot.org/2.4.4/core/config/auth/databases/ldap.html#authentication-binds)

##### DMS_DOVECOT_USERDB_LDAP_FILTER

- **empty** (default) => `(&(objectClass=PostfixBookMailAccount)(uid=%{user | username}))`

##### DMS_DOVECOT_USER_ATTRS

- e.g. `homeDirectory=home,mailMessageStore=mail`
- => Specify the directory to dovecot attribute mapping that fits your directory structure.
- Note: This is necessary for directories that do not use the Postfix Book Schema.
- Note: The left-hand value is the directory attribute, the right hand value is the dovecot variable.
- Note: `mail` is converted to Dovecot 2.4's `mail_path` field and a leading `maildir:` prefix is removed.
- More details in the [Dovecot LDAP userdb documentation](https://doc.dovecot.org/2.4.4/core/config/auth/databases/ldap.html#ldap-userdb).

##### DMS_DOVECOT_PASSDB_LDAP_FILTER

- **empty** (default) => same as `DMS_DOVECOT_USERDB_LDAP_FILTER`

##### DMS_DOVECOT_PASS_ATTRS

- e.g. `uid=user,userPassword=password`
- => Specify the directory to dovecot variable mapping that fits your directory structure.
- Note: This is necessary for directories that do not use the Postfix Book Schema.
- Note: The left-hand value is the directory attribute, the right hand value is the dovecot variable.
- Note: With `DMS_DOVECOT_PASSDB_LDAP_BIND=yes`, the `password` field is omitted because Dovecot verifies the password by binding as the user.
- More details in the [Dovecot LDAP password lookup documentation](https://doc.dovecot.org/2.4.4/core/config/auth/databases/ldap.html#password-lookups).

#### Postgrey

##### DMS_ENABLE_POSTGREY

- **0** (default) => `postgrey` is disabled
- 1 => `postgrey` is enabled

##### DMS_POSTGREY_DELAY

- **300** (default) => greylist for N seconds

Note: This postgrey setting needs `DMS_ENABLE_POSTGREY=1`

##### DMS_POSTGREY_MAX_AGE

- **35** (default) => delete entries older than N days since the last time that they have been seen

Note: This postgrey setting needs `DMS_ENABLE_POSTGREY=1`

##### DMS_POSTGREY_AUTO_WHITELIST_CLIENTS

- **5** (default) => whitelist host after N successful deliveries (N=0 to disable whitelisting)

Note: This postgrey setting needs `DMS_ENABLE_POSTGREY=1`

##### DMS_POSTGREY_TEXT

- **Delayed by Postgrey** (default) => response when a mail is greylisted

Note: This postgrey setting needs `DMS_ENABLE_POSTGREY=1`

#### SASL Auth

##### DMS_ENABLE_SASLAUTHD

- **0** (default) => `saslauthd` is disabled
- 1 => `saslauthd` is enabled

##### DMS_SASLAUTHD_MECHANISMS

DMS only implements support for these mechanisms:

- **`ldap`** (default) => Authenticate against an LDAP server
- `rimap` => Authenticate against an IMAP server

##### DMS_SASLAUTHD_MECH_OPTIONS

- **empty** (default) => None

/// info

With `DMS_SASLAUTHD_MECHANISMS=rimap` you need to specify the ip-address / servername of the IMAP server, such as `DMS_SASLAUTHD_MECH_OPTIONS=127.0.0.1`.
///

##### DMS_SASLAUTHD_LDAP_SERVER

- **empty** (default) => Use the same value as `DMS_LDAP_SERVER_HOST`

/// note

You must include the desired URI scheme (`ldap://`, `ldaps://`, `ldapi://`).
///

##### DMS_SASLAUTHD_LDAP_START_TLS

- **empty** (default) => `no`
- `yes` => Enable `ldap_start_tls` option (_requires `ldap://` in `DMS_SASLAUTHD_LDAP_SERVER`_)

##### DMS_SASLAUTHD_LDAP_TLS_CHECK_PEER

- **empty** (default) => `yes`
- `no` => `saslauthd` accepts any certificate of the LDAP server (_insecure, see [Private CA][docs::ldap::private-ca] for the alternative_)

##### DMS_SASLAUTHD_LDAP_TLS_CACERT_DIR

Path to directory with CA (Certificate Authority) certificates.

- **empty** (default) => Nothing is added to the configuration
- Any value => Fills the `ldap_tls_cacert_dir` option

##### DMS_SASLAUTHD_LDAP_TLS_CACERT_FILE

File containing CA (Certificate Authority) certificate(s).

- **empty** (default) => Nothing is added to the configuration
- Any value => Fills the `ldap_tls_cacert_file` option

##### DMS_SASLAUTHD_LDAP_BIND_DN

- **empty** (default) => same as `DMS_LDAP_BIND_DN`
- specify an object with privileges to search the directory tree
- e.g. active directory: DMS_SASLAUTHD_LDAP_BIND_DN=cn=Administrator,cn=Users,dc=mydomain,dc=net
- e.g. openldap: DMS_SASLAUTHD_LDAP_BIND_DN=cn=admin,dc=mydomain,dc=net

##### DMS_SASLAUTHD_LDAP_PASSWORD

- **empty** (default) => same as `DMS_LDAP_BIND_PW`

##### DMS_SASLAUTHD_LDAP_SEARCH_BASE

- **empty** (default) => same as `DMS_LDAP_SEARCH_BASE`
- specify the search base

##### DMS_SASLAUTHD_LDAP_FILTER

- **empty** (default) => `(&(uid=%U)(mailEnabled=TRUE))`
- e.g. for active directory: `(&(sAMAccountName=%U)(objectClass=person))`
- e.g. for openldap: `(&(uid=%U)(objectClass=person))`

##### DMS_SASLAUTHD_LDAP_PASSWORD_ATTR

Specify what password attribute to use for password verification.

- **empty** (default) => Nothing is added to the configuration but the documentation says it is `userPassword` by default.
- Any value => Fills the `ldap_password_attr` option

##### DMS_SASLAUTHD_LDAP_AUTH_METHOD

- **empty** (default) => `bind` is used
- `fastbind` => The fastbind method is used
- `custom` => The custom method uses userPassword attribute to verify the password

##### DMS_SASLAUTHD_LDAP_MECH

Specify the authentication mechanism for SASL bind.

- **empty** (default) => Nothing is added to the configuration
- Any value => Fills the `ldap_mech` option

#### SRS (Sender Rewriting Scheme)

##### DMS_SRS_SENDER_CLASSES

An email has an "envelope" sender (indicating the sending server) and a
"header" sender (indicating who sent it). More strict SPF policies may require
you to replace both instead of just the envelope sender.

[More info](https://www.mybluelinux.com/what-is-email-envelope-and-email-header/).

- **envelope_sender** (default) => Rewrite only envelope sender address
- header_sender => Rewrite only header sender (not recommended)
- envelope_sender,header_sender => Rewrite both senders

##### DMS_SRS_EXCLUDE_DOMAINS

- **empty** (default) => Envelope sender will be rewritten for all domains
- provide comma separated list of domains to exclude from rewriting

##### DMS_SRS_SECRET

- **empty** (default) => generated when the container is started for the first time
- provide a secret to use in base64
- you may specify multiple keys, comma separated. the first one is used for signing and the remaining will be used for verification. this is how you rotate and expire keys
- if you have a cluster/swarm make sure the same keys are on all nodes
- example command to generate a key: `dd if=/dev/urandom bs=24 count=1 2>/dev/null | base64`

##### DMS_SRS_DOMAINNAME

- **empty** (default) => The domain name of DMS (_`example.com` for [`DMS_FQDN=mail.example.com`](#dms_fqdn)_)
- Set this if auto-detection fails, isn't what you want, or you wish to have a separate container handle DSNs

#### Relay Host

Supported ENV for the [Relay Host][docs::relay-host] feature.

##### DMS_DEFAULT_RELAY_HOST

- **empty** (default) => Mail is delivered directly, unless you add relay hosts for sender domains with `setup relay add-domain`.
- Relays all outbound mail through the configured host, whatever the sender.

The value has the format `<HOST>[:<PORT>]`. Wrap the host in brackets to connect to it directly, otherwise Postfix looks up its MX records: `[mail.example.com]:587` vs `example.com:587`.

/// tip | Exceptions for sender domains

Use `setup relay add-domain` to select another relay host for a sender domain, or `setup relay exclude-domain` to deliver its mail directly.
///

/// abstract | Technical Details

This ENV internally configures the Postfix `main.cf` setting [`default_transport`][postfix-config::default_transport] (_not [`relayhost`][postfix-config::relayhost], which does not support excluding senders_).
///

#### Relay Host Credentials

/// warning | Configuring relay host credentials enforces TLS

When `DMS_RELAY_USER` + `DMS_RELAY_PASSWORD` or `postfix-sasl-password.cf` are configured, mail that goes through a relay host requires TLS. For mail that is delivered directly, TLS remains optional.
///

##### DMS_RELAY_USER

##### DMS_RELAY_PASSWORD

Provide the credentials to use with `DMS_DEFAULT_RELAY_HOST`.

/// tip | Alternative credentials config

You may prefer to use `setup relay add-auth` to avoid risking ENV exposing secrets.

- With the CLI command, you must provide relay credentials for each of your sender domains.
- Alternatively manually edit `postfix-sasl-password.cf` with the correct relayhost entry (_`DMS_DEFAULT_RELAY_HOST` value, or as defined in `postfix-relaymap.cf`_) to provide credentials per relayhost configured.
///

/// abstract | Technical Details

Credentials for relay hosts are configured internally using the:

- Postfix setting with config: [`smtp_sasl_password_maps = texthash:/etc/postfix/sasl_passwd`][postfix-config::sasl_passwd]
- DMS Config volume support via: `postfix-sasl-password.cf` (_generates `/etc/postfix/sasl_passwd`_)

---

When `postfix-sasl-password.cf` is present, DMS will copy it internally to `/etc/postfix/sasl_passwd`.

- DMS provides support for mapping credentials by sender domain:
    - Explicitly via `setup relay add-auth` (_creates / updates `postfix-sasl-password.cf`_).
- Credentials can be explicitly configured for specific relay hosts instead of sender domains:
    - Add the exact relayhost value (`host:port` / `[host]:port`) from `postfix-relaymap.cf` or `DMS_DEFAULT_RELAY_HOST`.
    - `setup relay ...` is missing support, you must instead add these manually to `postfix-sasl-password.cf`.
///

[gh-issue::vmail-uid-cannot-be-root]: https://github.com/docker-mailserver/docker-mailserver/issues/4098#issuecomment-2257201025

[docs-rspamd]: ./security/rspamd.md
[docs::podman::client-ip]: ./advanced/podman.md#client-ip-in-rootless-mode
[docs::proxy]: ../examples/tutorials/mailserver-behind-proxy.md
[docs-rspamd-local-networks]: ./security/rspamd.md#local-networks
[docs-dkim-dmarc-spf]: ./best-practices/dkim_dmarc_spf.md
[docs-getmail]: ./advanced/mail-getmail.md
[docs-tls]: ./security/ssl.md
[docs-override-postfix]: ./advanced/override-defaults/postfix.md
[docs-tls-letsencrypt]: ./security/ssl.md#lets-encrypt-recommended
[docs-tls-legacy]: ./security/ssl.md#legacy-tls-10-and-11
[docs-tls-manual]: ./security/ssl.md#bring-your-own-certificates
[docs-tls-selfsigned]: ./security/ssl.md#self-signed-certificates
[docs-accounts-quota]: ./account-management/overview.md#quotas
[docs-faq-send-only]: ../faq.md#how-can-my-applications-send-mail-through-a-relay-host-without-authentication
[docs-fetchmail]: ./advanced/mail-fetchmail.md
[docs-ldap-quotas]: ./account-management/provisioner/ldap.md#quotas
[docs-shared-mailboxes]: ./account-management/supplementary/shared-mailboxes.md
[docs::account-management::overview]: ./account-management/overview.md
[docs::additional-senders]: ./account-management/provisioner/file.md#additional-sender-addresses
[docs::relay-host]: ./advanced/mail-forwarding/relay-hosts.md
[docs::pop3-spam]: ./pop3.md#spam-and-pop3
[docs::dms-volumes-state]: ./advanced/optional-config.md#volumes-state
[docs::user-patches]: ./advanced/override-defaults/user-patches.md
[clamav-docs::rate-limit]: https://docs.clamav.net/faq/faq-freshclam.html
[clamav-docs::private-mirror]: https://docs.clamav.net/appendix/CvdPrivateMirror.html
[postfix-docs::mynetworks]: https://www.postfix.org/postconf.5.html#mynetworks
[postfix-docs::mynetworks_style]: https://www.postfix.org/postconf.5.html#mynetworks_style
[postfix-config::default_transport]: https://www.postfix.org/postconf.5.html#default_transport
[postfix-config::relayhost]: https://www.postfix.org/postconf.5.html#relayhost
[postfix-config::sasl_passwd]: https://www.postfix.org/postconf.5.html#smtp_sasl_password_maps
[gh-issue::postsrsd-nofile]: https://github.com/docker-mailserver/docker-mailserver/issues/4864
