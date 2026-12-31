# Changelog

All notable changes to this project will be documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased](https://github.com/docker-mailserver/docker-mailserver/compare/v18.1.3...HEAD)

> **Note**: Changes and additions listed here are contained in the `:edge` image tag. These changes may not be as stable as released changes.

### Breaking

- **Environment Variables**
  - The names of all environment variables now start with `DMS_`, except for `TZ`. For most of them, this only adds the prefix (_e.g. `ENABLE_CLAMAV` is now `DMS_ENABLE_CLAMAV`, and `RELAY_PASSWORD__FILE` is now `DMS_RELAY_PASSWORD__FILE`_). Names that already had the prefix do not change. These variables have a different new name ([#4893](https://github.com/docker-mailserver/docker-mailserver/issues/4893), [#5013](https://github.com/docker-mailserver/docker-mailserver/pull/5013)):
    - `OVERRIDE_HOSTNAME` => `DMS_FQDN` ([#3520](https://github.com/docker-mailserver/docker-mailserver/issues/3520))
    - `DOVECOT_USER_FILTER` => `DMS_DOVECOT_USERDB_LDAP_FILTER` ([#5003](https://github.com/docker-mailserver/docker-mailserver/issues/5003))
    - `DOVECOT_PASS_FILTER` => `DMS_DOVECOT_PASSDB_LDAP_FILTER` ([#5003](https://github.com/docker-mailserver/docker-mailserver/issues/5003))
    - `DOVECOT_AUTH_BIND` => `DMS_DOVECOT_PASSDB_LDAP_BIND` ([#5003](https://github.com/docker-mailserver/docker-mailserver/issues/5003))
  - DMS refuses to start when a variable with an old name is set (_even to an empty value_), and logs the new name of each. This includes names that were replaced before v19 and only logged an error until now. `PERMIT_DOCKER` also needs a [different value](https://docker-mailserver.github.io/docker-mailserver/edge/config/environment/#dms_trusted_networks) in `DMS_TRUSTED_NETWORKS` (_`container` => `host`, `host` and `connected-networks` => `subnet`, `network` => `172.16.0.0/12`_) ([#4893](https://github.com/docker-mailserver/docker-mailserver/issues/4893), [#5013](https://github.com/docker-mailserver/docker-mailserver/pull/5013))
  - The names in `/etc/dms-settings` changed too. Adjust `user-patches.sh` and other custom scripts that read this file or the variables ([#4893](https://github.com/docker-mailserver/docker-mailserver/issues/4893), [#5013](https://github.com/docker-mailserver/docker-mailserver/pull/5013))
  - `DMS_REPORT_RECIPIENT` and `DMS_REPORT_SENDER` now apply to both pflogsumm and logwatch reports. The variables for a single tool are removed, and DMS refuses to start when one of them is set. pflogsumm and logwatch reports can no longer have different recipients or senders ([#4718](https://github.com/docker-mailserver/docker-mailserver/issues/4718), [#5014](https://github.com/docker-mailserver/docker-mailserver/pull/5014)):
    - `PFLOGSUMM_RECIPIENT` and `LOGWATCH_RECIPIENT` => `DMS_REPORT_RECIPIENT`
    - `PFLOGSUMM_SENDER` and `LOGWATCH_SENDER` => `DMS_REPORT_SENDER`
  - The example file `mailserver.env` is removed. Set variables under `environment` in `compose.yaml` instead, and only those whose default you want to change. The documentation has an [overview of all variables and their defaults](https://docker-mailserver.github.io/docker-mailserver/edge/config/environment/). You can keep your own copy of the file: rename the variables in it, and keep `env_file: mailserver.env` in your `compose.yaml`. If you stop using it ([#3791](https://github.com/docker-mailserver/docker-mailserver/issues/3791), [#5026](https://github.com/docker-mailserver/docker-mailserver/pull/5026)):
    - With `DMS_ACCOUNT_PROVISIONER=LDAP`, set `DMS_ENABLE_QUOTAS=1` to keep quotas. The file enabled them, but the default with LDAP is `0`
    - The time zone may change from UTC to the one of `/etc/localtime`, because the file set an empty `TZ`. Set `TZ` to choose one
- **LDAP**
  - Postfix and `saslauthd` now verify the certificate of the LDAP server when they connect with LDAPS or StartTLS, like Dovecot already does. If the certificate is signed by a private CA, [add the CA to the trust store](https://docker-mailserver.github.io/docker-mailserver/edge/config/account-management/provisioner/ldap/#private-ca). The certificate must also match the host name in `DMS_LDAP_SERVER_HOST` and `DMS_SASLAUTHD_LDAP_SERVER`. To accept any certificate as before (_insecure_), set `DMS_LDAP_TLS_REQUIRE_CERT=no` and `DMS_SASLAUTHD_LDAP_TLS_CHECK_PEER=no` ([#5001](https://github.com/docker-mailserver/docker-mailserver/issues/5001), [#5019](https://github.com/docker-mailserver/docker-mailserver/pull/5019))
  - The defaults use the attribute `uid` instead of `uniqueIdentifier` ([#5003](https://github.com/docker-mailserver/docker-mailserver/issues/5003), [#5019](https://github.com/docker-mailserver/docker-mailserver/pull/5019)):
    - `DMS_DOVECOT_PASS_ATTRS`: Dovecot now uses the value of `uid` as the username. To keep the previous behavior, set `DMS_DOVECOT_PASS_ATTRS=uniqueIdentifier=user,userPassword=password`. If the values of both attributes differ, adjust the usernames in `dovecot-shares.cf`
    - `DMS_SASLAUTHD_LDAP_FILTER`: To keep the previous behavior, set it to `(&(uniqueIdentifier=%u)(mailEnabled=TRUE))`
    - `DMS_DOVECOT_USERDB_LDAP_FILTER`: The default is now `(&(objectClass=PostfixBookMailAccount)(uid=%{user | username}))`. The documented default did not apply before: without this variable, all lookups of Dovecot failed
- **Postfix**
  - `DMS_SPOOF_PROTECTION` now defaults to `1` instead of `0`. DMS rejects mail submitted on ports 587 and 465 with `Sender address rejected: not owned by user` when the account does not own the envelope sender (_`MAIL FROM`_). Set `DMS_SPOOF_PROTECTION=0` to restore the previous behavior ([#2819](https://github.com/docker-mailserver/docker-mailserver/issues/2819), [#5015](https://github.com/docker-mailserver/docker-mailserver/pull/5015)):
    - `DMS_ACCOUNT_PROVISIONER=FILE`: accounts may only send from their own address and their aliases. Addresses with a tag (_`user+tag@example.com`_), and addresses that only a wildcard alias (_`@example.com`_) covers, are rejected too. Log in with the address of the account, not with an alias. Allow more sender addresses in [`postfix-senders.cf`](https://docker-mailserver.github.io/docker-mailserver/edge/config/account-management/provisioner/file/#additional-sender-addresses)
    - `DMS_ACCOUNT_PROVISIONER=LDAP`: set [`DMS_POSTFIX_SENDERS_QUERY_FILTER`](https://docker-mailserver.github.io/docker-mailserver/edge/config/account-management/provisioner/ldap/#dms_postfix_kind_query_filter) if the login name of your users is not their `mail` attribute (_by default, it is `uid`_). Otherwise they cannot send any mail. For login names from other attributes than `mail` and `uid` (_e.g. `uniqueIdentifier`_), also set `DMS_POSTFIX_SENDERS_RESULT_ATTRIBUTE`
- **TLS**
  - `DMS_SSL_TYPE` (_formerly `SSL_TYPE`_) is now required, DMS refuses to start when it is empty. If you ran DMS without `SSL_TYPE`, [configure a certificate](https://docker-mailserver.github.io/docker-mailserver/edge/config/security/ssl/). The new value `none` keeps the previous behavior for inbound connections: no TLS, and passwords are allowed over unencrypted connections ([#5002](https://github.com/docker-mailserver/docker-mailserver/issues/5002), [#5016](https://github.com/docker-mailserver/docker-mailserver/pull/5016))
  - Without a certificate (_now `DMS_SSL_TYPE=none`_), outbound mail now also uses TLS when the receiving server supports it ([#5002](https://github.com/docker-mailserver/docker-mailserver/issues/5002), [#5016](https://github.com/docker-mailserver/docker-mailserver/pull/5016))
  - `SSL_DOMAIN` is removed without a replacement, DMS refuses to start when it is set. For wildcard certificates in the `acme.json` of Traefik, unset it: DMS finds them without it. If you used it to select a folder in `/etc/letsencrypt/live/` that is named neither like the FQDN of DMS nor like its domain, use `DMS_SSL_TYPE=manual` with `DMS_SSL_CERT_PATH` and `DMS_SSL_KEY_PATH` instead. If you used it to select a certificate for another name in `acme.json`, let Traefik request one for the FQDN of DMS ([#4977](https://github.com/docker-mailserver/docker-mailserver/issues/4977), [#5016](https://github.com/docker-mailserver/docker-mailserver/pull/5016))
- **Relay hosts**
  - `RELAY_HOST` and `RELAY_PORT` are removed, use `DMS_DEFAULT_RELAY_HOST` instead. Write the host in brackets, followed by the port: `RELAY_HOST=mail.example.com` and `RELAY_PORT=587` become `DMS_DEFAULT_RELAY_HOST=[mail.example.com]:587` (_the default of `RELAY_PORT` was `25`_). All outbound mail is then relayed, not only mail from the domains that DMS manages ([#3607](https://github.com/docker-mailserver/docker-mailserver/issues/3607), [#5017](https://github.com/docker-mailserver/docker-mailserver/pull/5017))
  - `DMS_DEFAULT_RELAY_HOST` - Domains excluded with `setup relay exclude-domain` are now delivered directly. Previously, the exclusion had no effect with this variable. Check the output of `setup relay list` for exclusions that you do not want ([#3607](https://github.com/docker-mailserver/docker-mailserver/issues/3607), [#5017](https://github.com/docker-mailserver/docker-mailserver/pull/5017))
  - `DMS_DEFAULT_RELAY_HOST` now configures `default_transport` instead of `relayhost` in Postfix's `main.cf`. If you set `relay_domains` in `postfix-main.cf`, mail to these domains no longer goes through the default relay host. Unless the sender has its own relay host, it is sent to the MX of the domain. The Postfix service `relay` sends this mail, it uses the relay credentials and requires TLS when credentials are configured. To avoid that, select the service `smtp-direct` (_e.g. `transport_maps = inline:{ example.com=smtp-direct:[mail.example.com]:25 }`_) ([#3607](https://github.com/docker-mailserver/docker-mailserver/issues/3607), [#5017](https://github.com/docker-mailserver/docker-mailserver/pull/5017))
  - If you set `sender_dependent_default_transport_maps` in `postfix-main.cf`, add `texthash:/etc/postfix/sender_transport_map` to its value. DMS now needs this table to select the relay host of a sender, not only for excluded domains. Your own entries without a destination (_e.g. `relay:`_) no longer use the default relay host, add it to them (_e.g. `relay:[mail.example.com]:587`_) ([#3607](https://github.com/docker-mailserver/docker-mailserver/issues/3607), [#5017](https://github.com/docker-mailserver/docker-mailserver/pull/5017))
  - When relay hosts are configured, all mail that does not go through one is now sent by the Postfix service `smtp-direct`, not only mail from excluded domains (_except for mail to `relay_domains`, see above_). TLS is optional for this mail, also when relay credentials are configured. If you override settings of only the `smtp` service, repeat them for `smtp-direct` if they should apply to this mail (_`smtp/unix/...` in `postfix-master.cf`, `smtp_destination_...` in `postfix-main.cf`_) ([#3607](https://github.com/docker-mailserver/docker-mailserver/issues/3607), [#5017](https://github.com/docker-mailserver/docker-mailserver/pull/5017))
- **Hostname**
  - `DMS_FQDN` is mandatory and replaces the hostname of the container. DMS refuses to start without it, and no longer uses `hostname` (_and `domainname`_) from `compose.yaml` or `docker run --hostname`. Replace `hostname: mail.example.com` with `DMS_FQDN=mail.example.com` in `environment` ([#3520](https://github.com/docker-mailserver/docker-mailserver/issues/3520), [#5018](https://github.com/docker-mailserver/docker-mailserver/pull/5018))
  - If you used `domainname`: The domain name of DMS is now always `DMS_FQDN` without its first label (_`example.com` for `mail.example.com`_), or all of it for a bare domain ([#3520](https://github.com/docker-mailserver/docker-mailserver/issues/3520), [#5018](https://github.com/docker-mailserver/docker-mailserver/pull/5018))
  - Within the container, `DMS_FQDN` now resolves to the container itself, because DMS adds it to `/etc/hosts`. If you used `OVERRIDE_HOSTNAME`: DMS can no longer reach another service (_e.g. LDAP_) under the same name, and Postfix treats clients whose reverse DNS is `DMS_FQDN` as unknown ([#3520](https://github.com/docker-mailserver/docker-mailserver/issues/3520), [#5018](https://github.com/docker-mailserver/docker-mailserver/pull/5018))
  - DMS no longer changes the variable `HOSTNAME`, which now contains the hostname of the container. Use `DMS_FQDN` instead in `user-patches.sh` ([#3520](https://github.com/docker-mailserver/docker-mailserver/issues/3520), [#5018](https://github.com/docker-mailserver/docker-mailserver/pull/5018))
- **Container Image**
  - The `Dockerfile` is now named `Containerfile`, and `build.sh` is part of it. If you build the image from this repository, pass `--file Containerfile` to `docker build`, or set `dockerfile: Containerfile` under `build` in `compose.yaml`. The build argument `DMS_LOG_LEVEL` is removed ([#5034](https://github.com/docker-mailserver/docker-mailserver/pull/5034))
- **ClamAV**
  - The image no longer contains the signature database, which makes it about 40 % smaller. With `DMS_ENABLE_CLAMAV=1`, DMS [downloads the database on the first start](https://docker-mailserver.github.io/docker-mailserver/edge/config/environment/#dms_enable_clamav), and defers mail that has to be scanned until this is done. If you use a volume for `/var/mail-state/` and ClamAV was already enabled, the database is already there. Without this volume, every new container downloads the database again, so add the volume. If DMS has no access to the internet, provide the database yourself ([#5052](https://github.com/docker-mailserver/docker-mailserver/pull/5052))
- **Amavis**
  - With `DMS_ENABLE_CLAMAV=1`, Amavis now defers mail that could not be scanned (_e.g. while the signature database is downloaded_), instead of delivering it without a virus scan. The mail stays in the queue of DMS, and is returned to the sender when it cannot be scanned within 5 days. To restore the previous behavior, set `$virus_scanners_failure_is_fatal = 0;` in `amavis.cf` ([#5052](https://github.com/docker-mailserver/docker-mailserver/pull/5052))

### Removed

- **OpenDKIM**
  - DMS no longer refuses to start when OpenDKIM keys exist, but `ENABLE_OPENDKIM` is not set. If you upgrade from v17 or earlier and use OpenDKIM, set `DMS_ENABLE_OPENDKIM=1` or [migrate your keys to Rspamd](https://docker-mailserver.github.io/docker-mailserver/edge/config/best-practices/dkim_dmarc_spf/). Otherwise outbound mail is not signed ([#4893](https://github.com/docker-mailserver/docker-mailserver/issues/4893), [#5013](https://github.com/docker-mailserver/docker-mailserver/pull/5013))
- **Container Image**
  - The image no longer contains the packages `step-cli` (_the `step` command_), `locales`, `libc-l10n`, `perl-doc`, `apt-transport-https` and `apt-utils`, nor the packages that Rspamd only recommends (_`libglib2.0-data`, `shared-mime-info` and `xdg-user-dirs`_). DMS does not use them. If you need one, [add it to the image](https://docker-mailserver.github.io/docker-mailserver/edge/examples/tutorials/docker-build/#extending-the-official-image) ([#5051](https://github.com/docker-mailserver/docker-mailserver/pull/5051))

### Updated

- **Rspamd**
  - Rspamd has been updated from 4.3.0 to 4.3.5. If you have a custom configuration for Rspamd, check the [incompatible changes](https://docs.rspamd.com/changelog/) of 4.3.1 to 4.3.5 (_e.g. some options read a time interval of `500ms` as 500 minutes before, and unknown units are now rejected_) ([#5028](https://github.com/docker-mailserver/docker-mailserver/pull/5028), [#5055](https://github.com/docker-mailserver/docker-mailserver/pull/5055))
  - If you use the web interface or the HTTP API of Rspamd without a password (_`secure_ip`_), Rspamd 4.3.5 may ask for one, _e.g. when a browser opens the web interface by a host name over plain HTTP, when a proxy adds the `Forwarded` header, or when `X-Forwarded-For` contains an address that is not in `secure_ip`_. Commands of the HTTP API that change data (_e.g. `/statreset`_) now need a `POST` request if you do not send a password. Check the [documentation](https://docker-mailserver.github.io/docker-mailserver/edge/config/security/rspamd/#workers) for the options to set ([#5055](https://github.com/docker-mailserver/docker-mailserver/pull/5055))

### Fixed

- **TLS**
  - `DMS_SSL_TYPE=letsencrypt` with an `acme.json` of Traefik - DMS no longer keeps using the outdated certificate of its FQDN when `acme.json` changes to a wildcard certificate. It also prefers a wildcard certificate to a separate certificate for the bare domain, which does not cover the FQDN ([#5016](https://github.com/docker-mailserver/docker-mailserver/pull/5016))
  - `DMS_SSL_TYPE=manual` - A renewed certificate is now also applied when its path contains characters like `*` or `+` (_e.g. `/certs/*.example.com/fullchain.pem`_). DMS detected the change, but kept using the previous certificate until the container was recreated ([#5057](https://github.com/docker-mailserver/docker-mailserver/pull/5057))
- **Dovecot**
  - `DMS_ENABLE_QUOTAS=1` with `DMS_ACCOUNT_PROVISIONER=FILE` - Mail to an alias of an account with a full mailbox is now rejected, like mail to the account itself, if the account is the only recipient of the alias. DMS accepted such mail before, and sent a bounce to the sender afterwards. A login with the name of such an alias now opens the mailbox of the account instead of a separate one. Mail that somebody stored in the separate mailbox stays in `/var/mail/<domain>/<alias>`, but is no longer visible after a login ([#5050](https://github.com/docker-mailserver/docker-mailserver/pull/5050))
  - `DMS_ENABLE_QUOTAS=1` - Mail that is larger than the whole quota of an account is rejected again. Since v16 (_the Dovecot 2.4 migration_), DMS accepted such mail and sent a bounce to the sender afterwards ([#5048](https://github.com/docker-mailserver/docker-mailserver/pull/5048))
- **Aliases** - Entries in `postfix-virtual.cf` that continue on the next line (_Postfix supports this when that line starts with white-space_):
  - The domains of the recipients on these lines are no longer managed by DMS. If a recipient belongs to another server (_e.g. `user@example.org`_), DMS did not send any mail to that domain, but bounced it with `User doesn't exist` ([#5058](https://github.com/docker-mailserver/docker-mailserver/pull/5058))
  - `setup alias del` / `setup email del` - Removing the recipient on the first line no longer adds the recipients on the next lines to the alias above. Recipients on the next lines can now be removed too. The commands that change aliases write such an entry back as a single line ([#5058](https://github.com/docker-mailserver/docker-mailserver/pull/5058))
  - `setup alias list` and `setup email list` now show the recipients on the next lines with their alias ([#5058](https://github.com/docker-mailserver/docker-mailserver/pull/5058))
- **Relay hosts**
  - `DMS_RELAY_USER__FILE` and `DMS_RELAY_PASSWORD__FILE` - The credentials of the default relay host are no longer lost when DMS applies a change to the relay configuration (_e.g. after `setup relay add-auth`_), which stopped DMS from logging in to this relay host until the container was recreated. With `DMS_LOG_LEVEL=debug` or `trace`, DMS now hides the values of passwords and secrets when it logs its settings ([#5047](https://github.com/docker-mailserver/docker-mailserver/pull/5047))
- **Fetchmail**
  - Fetchmail now introduces itself to Postfix with `DMS_FQDN`, so the hostname of the container no longer has to be an FQDN (_it still uses the hostname if that contains a dot_) ([#3520](https://github.com/docker-mailserver/docker-mailserver/issues/3520), [#5018](https://github.com/docker-mailserver/docker-mailserver/pull/5018))
- **Container Image**
  - The image can now be built with Podman versions before 6.0.2 (_5.6 or newer is required_). The build failed with `Error parsing chmod +x`, because they only support numeric modes in `COPY --chmod` ([#5054](https://github.com/docker-mailserver/docker-mailserver/pull/5054))

### Documentation

- **Auto-discovery**
  - Added [Wdes Mail AutoDiscover-AutoConfig](https://github.com/wdes/mail-autodiscover-autoconfig) with a Docker Compose example ([#2885](https://github.com/docker-mailserver/docker-mailserver/issues/2885), [#5066](https://github.com/docker-mailserver/docker-mailserver/pull/5066))
- **Logging**
  - The debugging page now explains how to [forward the logs](https://docker-mailserver.github.io/docker-mailserver/edge/config/debugging/#forward-logs), including the one of Rspamd, to another service with rsyslog ([#4718](https://github.com/docker-mailserver/docker-mailserver/issues/4718), [#5031](https://github.com/docker-mailserver/docker-mailserver/pull/5031))
- **Dovecot**
  - Added a guide for [app-specific passwords](https://docker-mailserver.github.io/docker-mailserver/edge/config/account-management/supplementary/app-passwords/), a separate password for each device that you can revoke ([#3198](https://github.com/docker-mailserver/docker-mailserver/issues/3198), [#5030](https://github.com/docker-mailserver/docker-mailserver/pull/5030))
- **Environment Variables**
  - `DMS_SA_SHORTCIRCUIT_BAYES_SPAM` and `DMS_SA_SHORTCIRCUIT_BAYES_HAM` are disabled by default. The documentation claimed the opposite ([#3791](https://github.com/docker-mailserver/docker-mailserver/issues/3791), [#5026](https://github.com/docker-mailserver/docker-mailserver/pull/5026))
  - Default values are now marked with "(default)" instead of only in bold ([#5041](https://github.com/docker-mailserver/docker-mailserver/issues/5041), [#5042](https://github.com/docker-mailserver/docker-mailserver/pull/5042))
- **OAuth2**
  - Added an example that combines OAuth2 with `DMS_ACCOUNT_PROVISIONER=LDAP`, so that DMS knows the users of an identity provider and accepts mail for them before their first login ([#4090](https://github.com/docker-mailserver/docker-mailserver/issues/4090), [#5033](https://github.com/docker-mailserver/docker-mailserver/pull/5033))
- **Rspamd**
  - Added a section about [using an external ClamAV](https://docker-mailserver.github.io/docker-mailserver/edge/config/security/rspamd/#external-clamav), e.g. the official image in a separate container ([#5036](https://github.com/docker-mailserver/docker-mailserver/pull/5036))

## [v18.1.3](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v18.1.3)

### Fixed

- **DKIM**
  - `setup config dkim` now creates keys for Rspamd (_the default_) when it runs in a container that did not start DMS (_e.g. `docker run --rm <IMAGE> setup config dkim`, or `setup.sh` while DMS is not running_). It created keys for OpenDKIM. DMS then refused to start with the message `OpenDKIM keys exist`, or did not sign outgoing mail if `ENABLE_OPENDKIM=0` was set (_as in `mailserver.env`_). If you have never used OpenDKIM and only have keys from this bug, delete the directory `opendkim/` in your config volume. Provide the domain with the `domain` option, one per call. To create OpenDKIM keys this way, set `ENABLE_RSPAMD=0` and `ENABLE_OPENDKIM=1` ([#5061](https://github.com/docker-mailserver/docker-mailserver/issues/5061), [#5062](https://github.com/docker-mailserver/docker-mailserver/pull/5062))
  - `setup config dkim` with Rspamd now fails when the private key cannot be written. It reported success and showed a DNS record before. It also rejects a list of domains, for which it created a single unusable key ([#5062](https://github.com/docker-mailserver/docker-mailserver/pull/5062))
  - `setup config dkim --force` with Rspamd now keeps the existing key when it cannot create the new one. It deleted the existing key first, and outgoing mail was no longer signed ([#5063](https://github.com/docker-mailserver/docker-mailserver/pull/5063))

## [v18.1.2](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v18.1.2)

> [!important]
>
> With Rspamd, DMS now defers mail while Rspamd is unavailable, or while ClamAV is unavailable and `ENABLE_CLAMAV=1` is set. Previously, it delivered this mail unchecked. If one of them stays down, DMS accepts no mail (_with ClamAV down: no mail that Rspamd has to scan_) until you fix it. The documentation linked under "Fixed" explains how to restore the previous behavior.

### Fixed

- **Rspamd**
  - Mail is no longer delivered without a virus scan while ClamAV is unavailable (_e.g. for a short time after each start_). DMS now defers it with `451 4.7.1 Virus scan failed, try again later`. If you have your own `rules` in `rspamd/override.d/force_actions.conf`, [add the new rule to them](https://docker-mailserver.github.io/docker-mailserver/v18.1/config/security/rspamd/#anti-virus-clamav) ([#5035](https://github.com/docker-mailserver/docker-mailserver/issues/5035), [#5038](https://github.com/docker-mailserver/docker-mailserver/pull/5038))
  - Mail is no longer accepted without any checks while Rspamd is unavailable (_e.g. because it crashed_). Postfix now defers it with `421 <FQDN> Service unavailable - try again later`, including mail from your users. The documentation explains [how to restore the previous behavior](https://docker-mailserver.github.io/docker-mailserver/v18.1/config/security/rspamd/#mode-of-operation) ([#5039](https://github.com/docker-mailserver/docker-mailserver/issues/5039), [#5040](https://github.com/docker-mailserver/docker-mailserver/pull/5040))
- **Getmail**
  - `setup debug getmail` no longer reports `_append_final_newline_if_missing: command not found` when `getmail/getmailrc_general.cf` exists (_regression in v18.1.1_). If this file has no final newline, the command also replaced the configs in `/etc/getmailrc.d/` with invalid ones, which Getmail then used ([#5044](https://github.com/docker-mailserver/docker-mailserver/pull/5044))

## [v18.1.1](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v18.1.1)

> [!note]
>
> This release only contains bug fixes and documentation. It does not repair entries that the fixed bugs left in your config files, so check these cases:
>
> - **`setup email restrict`**: If `postfix-send-access.cf` or `postfix-receive-access.cf` had no final newline (_e.g. after editing it by hand_), `add` merged the new address with the last line. Look for lines with two addresses, or with an address at the end of a comment, in the output of `setup email restrict list send` and `setup email restrict list receive`. Split them in the file, and run `docker exec <CONTAINER NAME> postfix reload`. See "Configuration files without a final newline" under "Fixed".
> - **`setup alias del` / `setup email del`**: A removed recipient could stay in `postfix-virtual.cf` if it was listed several times in a row for an alias, or (_only `setup email del`_) if the recipients were separated only by white-space. After `setup alias del`, it still receives mail for the alias. After `setup email del`, mail to the alias can bounce for the deleted account. Check `postfix-virtual.cf` for recipients that you removed. See "Setup" under "Fixed".

### Fixed

- **TLS**
  - `SSL_TYPE=letsencrypt` with an `acme.json` of Traefik - Postfix and Dovecot are no longer reloaded when `acme.json` changes, but the certificate of DMS is the same as before (_e.g. when Traefik renews the certificate of another service_) ([#5012](https://github.com/docker-mailserver/docker-mailserver/pull/5012))
  - `SSL_TYPE=letsencrypt` with an `acme.json` of Traefik - A change of `acme.json` is no longer applied twice (_with two reloads of Postfix and Dovecot_) when `SSL_DOMAIN` is the hostname or the domain name of DMS, when `SSL_DOMAIN` is a wildcard for another domain (_e.g. `*.example.com` with the hostname `mail.internal.lan`_), or when the hostname of DMS has no subdomain (_e.g. `example.com`_) ([#5012](https://github.com/docker-mailserver/docker-mailserver/pull/5012))
- **Configuration files without a final newline** - The next entry is no longer merged with the last line of the file:
  - `postfix-relaymap.cf` with `RELAY_HOST` - The last sender domain of the file got an invalid relay host, and another domain did not use `RELAY_HOST` ([#5022](https://github.com/docker-mailserver/docker-mailserver/pull/5022))
  - `postfix-send-access.cf` and `postfix-receive-access.cf` - `setup email restrict add` reported success, but did not restrict the address ([#5022](https://github.com/docker-mailserver/docker-mailserver/pull/5022))
  - `opendkim/TrustedHosts` with `DMS_TRUSTED_NETWORKS` - OpenDKIM did not trust the first network ([#5022](https://github.com/docker-mailserver/docker-mailserver/pull/5022))
  - `rspamd/override.d/*` with `rspamd/custom-commands.conf` - The first option or line that was added to the file was lost (_e.g. when the file ended with a comment_) ([#5022](https://github.com/docker-mailserver/docker-mailserver/pull/5022))
  - `getmailrc_general.cf` - Getmail did not fetch mail, because the configuration of each account was invalid ([#5022](https://github.com/docker-mailserver/docker-mailserver/pull/5022))
- **Setup**
  - `setup email del` / `setup alias del` - Recipients in `postfix-virtual.cf` that are separated only by white-space (_e.g. `alias@example.com user1@example.com user2@example.com`_) can now be removed. Previously, the command failed, and `setup email del -y` had already deleted the mailbox by then, but kept the account. If `setup email del` could remove the recipient from another alias, it succeeded, but left the recipient in these lists ([#5021](https://github.com/docker-mailserver/docker-mailserver/pull/5021))
  - `setup email del` / `setup alias del` - A recipient that is listed several times in a row for an alias in `postfix-virtual.cf` is now removed completely, and an alias whose only recipient is followed by a comma is now deleted. Previously, some of the repeated recipients (_or an alias without recipients_) were left, and the command still succeeded ([#5023](https://github.com/docker-mailserver/docker-mailserver/issues/5023), [#5025](https://github.com/docker-mailserver/docker-mailserver/pull/5025))
  - `setup email del -y` now finds the mailbox when the address is given in a different case than in `postfix-accounts.cf` ([#5021](https://github.com/docker-mailserver/docker-mailserver/pull/5021))
  - `setup email list` no longer shows aliases that are commented out in `postfix-virtual.cf`, and also shows aliases with recipients that are separated only by white-space ([#5021](https://github.com/docker-mailserver/docker-mailserver/pull/5021))

### Documentation

- **Debugging**
  - Added a warning about ACLs that make every new file executable (_e.g. on TrueNAS_). They can cause Postfix to move mail to the `corrupt` queue ([#5006](https://github.com/docker-mailserver/docker-mailserver/issues/5006), [#5011](https://github.com/docker-mailserver/docker-mailserver/pull/5011))

## [v18.1.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v18.1.0)

> [!note]
>
> This release has no breaking changes, but you may have to act in these cases:
>
> - **Secrets**: Every system user in the container (_e.g. a compromised service, not mail accounts_) could read `LDAP_BIND_PW`, `SASLAUTHD_LDAP_PASSWORD` and `SRS_SECRET`. With `SSL_TYPE=letsencrypt` and an `acme.json` of Traefik, this also applied to the extracted TLS private key, which users of the host could read too if the directory is mounted. Consider replacing these secrets if you do not trust all of these users. Now only root can read `/etc/dms-settings` and the extracted `key.pem`: run custom scripts that read `/etc/dms-settings` as root, and provide other services without root permissions with their own copy of the key. See "Internal" and "TLS" under "Fixed".
> - **`setup email restrict`**: Restrictions could be missing, because `add` refused some addresses and `del` removed too many. Check the output of `setup email restrict list send` and `setup email restrict list receive`, and add missing addresses again. See "Setup" under "Fixed".
> - **Mail size**: DMS now accepts mail up to 25 MB by default. If you set `POSTFIX_MAILBOX_SIZE_LIMIT` (_to a non-zero value_) or `CLAMAV_MESSAGE_SIZE_LIMIT` to less than that, also lower `POSTFIX_MESSAGE_SIZE_LIMIT`. See "Changed".
> - **Custom configuration**: Adjust Sieve filters that match senders rewritten by SRS (_`SRS0=...`_), and overrides of the Postfix service `smtp` if you exclude domains from a relay host. See "Postfix" under "Fixed".

### Added

- **Postfix**
  - DMS now logs a warning at startup when it manages the domain of `POSTMASTER_ADDRESS`, but has no account or alias for that address (_only with `ACCOUNT_PROVISIONER=FILE`_). Mail to it, such as reports and update notifications, would bounce ([#3769](https://github.com/docker-mailserver/docker-mailserver/issues/3769), [#4972](https://github.com/docker-mailserver/docker-mailserver/pull/4972))
  - `SPOOF_PROTECTION=1` - The new config file `postfix-senders.cf` allows accounts to send from additional addresses, or from all addresses of a domain (_only with `ACCOUNT_PROVISIONER=FILE`_). See the [documentation](https://docker-mailserver.github.io/docker-mailserver/edge/config/account-management/provisioner/file/#additional-sender-addresses) ([#2819](https://github.com/docker-mailserver/docker-mailserver/issues/2819), [#4969](https://github.com/docker-mailserver/docker-mailserver/pull/4969))
- **Setup**
  - `setup relay list` shows the relay hosts, excluded domains and credentials (_without passwords_) from the config files. `setup relay del` removes the relay host (_or the exclusion_) and the credentials of a sender domain ([#3532](https://github.com/docker-mailserver/docker-mailserver/issues/3532), [#4983](https://github.com/docker-mailserver/docker-mailserver/pull/4983))

### Changed

- **Environment Variables**
  - `POSTFIX_MESSAGE_SIZE_LIMIT` now defaults to `25000000` (_25 MB_) instead of `10240000` (_~10 MB_), so DMS accepts larger mail by default. With `ENABLE_QUOTAS=1` this also applies to messages saved via IMAP. If you set `POSTFIX_MAILBOX_SIZE_LIMIT` to a non-zero value below 25 MB, also set `POSTFIX_MESSAGE_SIZE_LIMIT` to at most that value: otherwise mail for local aliases such as `root` and `postmaster` stays in the queue. If you set `CLAMAV_MESSAGE_SIZE_LIMIT` below `25M`, do the same with that value: otherwise larger mail is delivered without a virus scan ([#4975](https://github.com/docker-mailserver/docker-mailserver/issues/4975), [#4982](https://github.com/docker-mailserver/docker-mailserver/pull/4982))

### Fixed

- **Account provisioning**
  - `ENABLE_QUOTAS=1` - An account no longer gets the quota of another account whose address only contains its address (_e.g. `jimbob@example.com` for `bob@example.com`_), or a quota that is commented out in `dovecot-quotas.cf` ([#4987](https://github.com/docker-mailserver/docker-mailserver/pull/4987))
  - `ENABLE_QUOTAS=1` - A single delivery may again exceed the quota of an account by 10 %. The value was rounded down to a whole unit, so it was `0` for a quota of `5G` ([#4999](https://github.com/docker-mailserver/docker-mailserver/issues/4999), [#5005](https://github.com/docker-mailserver/docker-mailserver/pull/5005))
- **Amavis**
  - `ENABLE_AMAVIS=1` with `ENABLE_SPAMASSASSIN=0` - Mail with an invalid header (_e.g. without a `Date` header, like the test message of Outlook 2016_) is now delivered instead of bounced. With SpamAssassin, `SPAMASSASSIN_SPAM_TO_INBOX` still decides this ([#4378](https://github.com/docker-mailserver/docker-mailserver/issues/4378), [#4967](https://github.com/docker-mailserver/docker-mailserver/pull/4967))
- **ClamAV**
  - `CLAMAV_MESSAGE_SIZE_LIMIT` - Values above `25M` now also apply with Rspamd. Previously, mail above 25 MiB was delivered without a virus scan ([#4988](https://github.com/docker-mailserver/docker-mailserver/pull/4988))
- **Fetchmail**
  - `FETCHMAIL_PARALLEL=1` - Mail that was already fetched is no longer delivered again after the container was recreated. This affected `poll` entries that use POP3 with `keep` and `uidl`, because all instances overwrote the same state file ([#4713](https://github.com/docker-mailserver/docker-mailserver/issues/4713), [#4996](https://github.com/docker-mailserver/docker-mailserver/pull/4996))
  - `FETCHMAIL_PARALLEL=1` - A line that only contains the word `poll` (_e.g. in a password_) no longer starts a separate instance. DMS now reports a `fetchmail.cf` without a `poll` entry as the reason when it fails to start, and ignores the setting with `ENABLE_FETCHMAIL=0` ([#4713](https://github.com/docker-mailserver/docker-mailserver/issues/4713), [#4996](https://github.com/docker-mailserver/docker-mailserver/pull/4996))
- **Getmail**
  - `GETMAIL_IDLE` - Configs that separate the option `type` and its value with a colon (_`type: SimpleIMAPSSLRetriever`_) are now recognized as IMAP configs ([#4713](https://github.com/docker-mailserver/docker-mailserver/issues/4713), [#4996](https://github.com/docker-mailserver/docker-mailserver/pull/4996))
- **Internal**
  - Only root can now read `/etc/dms-settings`, and only the services that need the LDAP password can read it from their config files. Previously, every user in the container could read `LDAP_BIND_PW`, `SASLAUTHD_LDAP_PASSWORD` and `SRS_SECRET`. Custom scripts that source `/etc/dms-settings` must run as root ([#5007](https://github.com/docker-mailserver/docker-mailserver/pull/5007))
- **Logwatch**
  - `LOGWATCH_INTERVAL` - Reports no longer count mail in the current log file twice ([#4718](https://github.com/docker-mailserver/docker-mailserver/issues/4718), [#4981](https://github.com/docker-mailserver/docker-mailserver/pull/4981))
  - `LOGWATCH_INTERVAL` - Reports no longer list each mail from an authenticated user under "Unmatched Entries", and count each mail once with `ENABLE_AMAVIS=1` ([#4718](https://github.com/docker-mailserver/docker-mailserver/issues/4718), [#4997](https://github.com/docker-mailserver/docker-mailserver/pull/4997))
- **Pflogsumm**
  - `PFLOGSUMM_TRIGGER` - Reports now include mail received and rejected on port 465, and count each mail once with `ENABLE_AMAVIS=1`. Warnings of the submission services are now listed under `smtpd` ([#4718](https://github.com/docker-mailserver/docker-mailserver/issues/4718), [#4997](https://github.com/docker-mailserver/docker-mailserver/pull/4997))
- **Postfix**
  - Relay hosts - Mail from domains excluded with `setup relay exclude-domain` can be delivered to servers without TLS support when relay credentials are configured. TLS remains mandatory for relay hosts, and relay credentials are never sent for excluded domains. This mail is now sent by the new Postfix service `smtp-direct`. If you override settings of only the `smtp` service, repeat them for `smtp-direct` if they should apply to excluded domains (_`smtp/unix/...` in `postfix-master.cf`, `smtp_destination_...` in `postfix-main.cf`_). If you disable `smtp_sasl_auth_enable` yourself, TLS becomes optional too, unless you set `smtp_tls_security_level` in `postfix-main.cf` ([#3607](https://github.com/docker-mailserver/docker-mailserver/issues/3607), [#4974](https://github.com/docker-mailserver/docker-mailserver/pull/4974))
  - Relay hosts - Changes to accounts, aliases or relay host config files no longer replace `smtp_tls_security_level` from `postfix-main.cf` with `encrypt` when relay credentials are configured ([#4974](https://github.com/docker-mailserver/docker-mailserver/pull/4974))
  - `ENABLE_SRS=1` - Mail delivered to a local mailbox now keeps its original sender (_e.g. in the `Return-Path` header and for Sieve filters_). Only mail that leaves DMS has its sender rewritten. Adjust Sieve filters that match the rewritten sender (_`SRS0=...`_) ([#3349](https://github.com/docker-mailserver/docker-mailserver/issues/3349), [#4970](https://github.com/docker-mailserver/docker-mailserver/pull/4970))
  - Relay hosts - A `postfix-sasl-password.cf` without entries no longer makes TLS mandatory for outbound mail ([#4983](https://github.com/docker-mailserver/docker-mailserver/pull/4983))
  - Postscreen no longer queries `dnsbl.sorbs.net`, which was shut down in June 2024 ([#4999](https://github.com/docker-mailserver/docker-mailserver/issues/4999), [#5005](https://github.com/docker-mailserver/docker-mailserver/pull/5005))
- **Rspamd**
  - `custom-commands.conf` - `set-option-for-module`, `set-option-for-controller` and `set-option-for-proxy` no longer overwrite an option whose name only contains the given name (_e.g. `max_score` for `score`_). Values may now contain `|` and `&` ([#4999](https://github.com/docker-mailserver/docker-mailserver/issues/4999), [#5005](https://github.com/docker-mailserver/docker-mailserver/pull/5005))
- **Setup**
  - `setup email update`, `setup email del`, `setup quota set`, `setup quota del`, `setup dovecot-master update`, `setup dovecot-master del` and `setup relay add-auth` failed for an entry with uppercase letters in the config file (_e.g. `User@example.com`_). Such entries are now found, changed and removed regardless of case. `setup email del -y` still fails when the directory of the mailbox has uppercase letters (_e.g. `/var/mail/example.com/User`_): delete the mailbox data yourself and use `-n` ([#4966](https://github.com/docker-mailserver/docker-mailserver/pull/4966))
  - The `setup` commands that change accounts, aliases, quotas, shares, relay hosts or access restrictions now use the same lock as the change detection. Previously, commands that ran at the same time could lose changes, and the mailbox directory of an account deleted with `setup email del -y` could be created again (empty). A command now waits while a change is applied. A leftover lock file is ignored after one minute ([#1721](https://github.com/docker-mailserver/docker-mailserver/issues/1721), [#4971](https://github.com/docker-mailserver/docker-mailserver/pull/4971))
  - `setup relay add-domain` and `setup relay exclude-domain` added a second entry for an excluded domain without trailing white-space in `postfix-relaymap.cf` (_e.g. added by hand_). The entry is now replaced ([#4983](https://github.com/docker-mailserver/docker-mailserver/pull/4983))
  - `setup email restrict` now compares the whole address. Previously, `add` refused an address that was part of a listed one (_e.g. `bob@example.com` with `jimbob@example.com` in the list_), and `del` also removed longer addresses that start with the given one. `del` now fails when the address is not listed, and every change applies right away ([#4998](https://github.com/docker-mailserver/docker-mailserver/issues/4998), [#5005](https://github.com/docker-mailserver/docker-mailserver/pull/5005))
  - `setup relay add-auth` stored a wrong password when it replaced an entry and the password contained a backslash ([#4999](https://github.com/docker-mailserver/docker-mailserver/issues/4999), [#5005](https://github.com/docker-mailserver/docker-mailserver/pull/5005))
  - `setup debug login <COMMAND>` ignored the arguments of the command ([#4999](https://github.com/docker-mailserver/docker-mailserver/issues/4999), [#5005](https://github.com/docker-mailserver/docker-mailserver/pull/5005))
- **TLS**
  - `SSL_TYPE=manual` - DMS now also fails to start when only one of `SSL_ALT_KEY_PATH` and `SSL_ALT_CERT_PATH` is missing as a file (_this also applies when a certificate changes at runtime_). The error for an invalid `SSL_TYPE` now names the setting ([#4999](https://github.com/docker-mailserver/docker-mailserver/issues/4999), [#5005](https://github.com/docker-mailserver/docker-mailserver/pull/5005))
  - `SSL_TYPE=letsencrypt` with an `acme.json` of Traefik - Only root can now read the private key that DMS extracts to `/etc/letsencrypt/live/<FQDN>/key.pem`. Previously, every user could read it, also on the host if the directory is mounted. Consider a new certificate if you do not trust all users of your host. DMS sets these permissions at every start and renewal: if another service without root permissions uses this file, provide it with its own copy ([#5007](https://github.com/docker-mailserver/docker-mailserver/pull/5007))
- **Update check**
  - The link to the changelog in the notification mail works again ([#4999](https://github.com/docker-mailserver/docker-mailserver/issues/4999), [#5005](https://github.com/docker-mailserver/docker-mailserver/pull/5005))

### Documentation

- **Examples and descriptions**
  - Corrected broken examples (_CrowdSec, Dovecot Lua authentication, IPv6, Kubernetes, OAuth2, SMTP outbound IP and more_) and outdated descriptions of ENV and default settings. The Lua example now uses the syntax of Dovecot 2.4 ([#5004](https://github.com/docker-mailserver/docker-mailserver/issues/5004), [#5008](https://github.com/docker-mailserver/docker-mailserver/pull/5008))
- **Links**
  - Replaced dead links, most of them to the documentation of Dovecot 2.3, and updated links that redirect ([#4367](https://github.com/docker-mailserver/docker-mailserver/issues/4367), [#4979](https://github.com/docker-mailserver/docker-mailserver/issues/4979), [#4968](https://github.com/docker-mailserver/docker-mailserver/pull/4968), [#4991](https://github.com/docker-mailserver/docker-mailserver/pull/4991))
- **Podman**
  - Revised the page for Podman 5 and 6. In rootless mode, use the `pasta` network mode instead of `slirp4netns`, which Podman 6 removed. With Docker Compose this requires `network_mode: pasta`: with the default bridge network DMS does not see the IP address of the client, and `DMS_TRUSTED_NETWORKS=host` or `subnet` result in an open relay ([#4976](https://github.com/docker-mailserver/docker-mailserver/issues/4976), [#4994](https://github.com/docker-mailserver/docker-mailserver/pull/4994))
- **Traefik**
  - The examples for Docker and Kubernetes now enable the PROXY protocol with a `serversTransport`, because Traefik 3.5.2 deprecated the previous option. Existing configurations still work with Traefik v3 ([#4978](https://github.com/docker-mailserver/docker-mailserver/issues/4978), [#4989](https://github.com/docker-mailserver/docker-mailserver/pull/4989))

### CI

- The process kill/restart test now also covers the change detector, cron, rsyslog, Rspamd, Valkey and the update check ([#3119](https://github.com/docker-mailserver/docker-mailserver/issues/3119), [#4973](https://github.com/docker-mailserver/docker-mailserver/pull/4973))
- Tests that change accounts or shared mailboxes now wait until Dovecot has been reloaded, and failed assertions show their output again (_the submodule `bats-support` is back_) ([#4980](https://github.com/docker-mailserver/docker-mailserver/pull/4980), [#4985](https://github.com/docker-mailserver/docker-mailserver/pull/4985))
- The test for shared mailboxes with LDAP no longer fails when Dovecot is reloaded at the same time ([#4984](https://github.com/docker-mailserver/docker-mailserver/pull/4984))
- Ten of the twelve serial test files now run in parallel, and the tests are spread over the new set `parallel/set4`, so that the tests finish sooner ([#4986](https://github.com/docker-mailserver/docker-mailserver/pull/4986))
- Three instead of two test files of a set now run at the same time ([#4990](https://github.com/docker-mailserver/docker-mailserver/pull/4990))
- Tests that wait for the change detection no longer time out when the change was applied before the wait started ([#4986](https://github.com/docker-mailserver/docker-mailserver/pull/4986))
- Tests share helpers which check that a mail was delivered and that the mail log has no errors. A failed check now shows the reason from the mail log or the mail queue ([#3554](https://github.com/docker-mailserver/docker-mailserver/issues/3554), [#4993](https://github.com/docker-mailserver/docker-mailserver/pull/4993))
- The image build retries the downloads of the SpamAssassin KAM key and the Postgrey whitelist, so that a short outage of one of these two servers no longer fails the image build ([#3740](https://github.com/docker-mailserver/docker-mailserver/issues/3740), [#4992](https://github.com/docker-mailserver/docker-mailserver/pull/4992))
- Each test job now has a time limit of 20 minutes, so that a job that hangs no longer runs for up to 6 hours ([#4995](https://github.com/docker-mailserver/docker-mailserver/pull/4995))
- The image build now verifies the checksums of `jaq` and `step`, and retries failed downloads. The documentation is now also deployed after changes to its workflow and scripts ([#5000](https://github.com/docker-mailserver/docker-mailserver/issues/5000), [#5008](https://github.com/docker-mailserver/docker-mailserver/pull/5008))
- Several tests now wait for a condition instead of a fixed time. One skipped test runs again, another one that never worked is removed ([#5000](https://github.com/docker-mailserver/docker-mailserver/issues/5000), [#5008](https://github.com/docker-mailserver/docker-mailserver/pull/5008))

## [v18.0.1](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v18.0.1)

> [!warning]
>
> This release fixes a security vulnerability that affects all releases since v10.3.0. Updating is recommended if you use `ACCOUNT_PROVISIONER=FILE` with `ENABLE_QUOTAS=1` (_both are the default_) and aliases ([GHSA-76rr-9x6c-23x6](https://github.com/docker-mailserver/docker-mailserver/security/advisories/GHSA-76rr-9x6c-23x6)).

### Fixed

- **Account provisioning**
  - `ENABLE_QUOTAS=1` - The Dovecot dummy account for an alias now uses the password and attributes of exactly the aliased account. An account whose address only contains that address (_e.g. `jimbob@example.com` for `bob@example.com`_) could be matched instead ([GHSA-76rr-9x6c-23x6](https://github.com/docker-mailserver/docker-mailserver/security/advisories/GHSA-76rr-9x6c-23x6))

## [v18.0.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v18.0.0)

> [!note]
>
> This release makes Rspamd the default anti-spam service (_instead of Amavis, OpenDKIM, OpenDMARC and policyd-spf_), ships a self-contained Dovecot configuration, and moves the internal scripts of DMS. Review the breaking changes below before upgrading, especially when using the legacy anti-spam services, `PERMIT_DOCKER`, `TLS_LEVEL`, `ACCOUNT_PROVISIONER=LDAP` (_quotas, and quoted bind credentials, see "Fixed"_), the health status of the container, or `user-patches.sh` scripts and bind mounts that change Dovecot files, use internal scripts, or refer to the user `docker`.

### Breaking

- **Postfix**
  - Mail for the local recipient `postmaster` (_e.g. `postmaster@mail.example.com`, or mail addressed to just `postmaster`_) was accepted and then silently discarded. It is now delivered like mail for `root`, to `POSTMASTER_ADDRESS`, and bounces if that address cannot receive mail. A `postmaster` entry in `postfix-aliases.cf` takes precedence ([#3769](https://github.com/docker-mailserver/docker-mailserver/issues/3769), [#4936](https://github.com/docker-mailserver/docker-mailserver/pull/4936))
  - Mail for the local accounts `amavis` and `clamav` (_e.g. output of their cron jobs_) was written to `/var/mail/<name>`, where nobody reads it, and bounced after a restart of the container. Both are now aliases for `root`, so this mail goes to `POSTMASTER_ADDRESS`, and is no longer kept in `/var/mail` if that address cannot receive mail. An entry in `postfix-aliases.cf` takes precedence ([#4948](https://github.com/docker-mailserver/docker-mailserver/pull/4948))
- **Environment Variables**
  - `PERMIT_DOCKER` has been replaced by `DMS_TRUSTED_NETWORKS`. The old name implied that it only concerns Docker, and it was limited to IPv4. A still-set `PERMIT_DOCKER` is ignored and logs an error, so **no client is trusted until you migrate** ([#4634](https://github.com/docker-mailserver/docker-mailserver/issues/4634), [#4848](https://github.com/docker-mailserver/docker-mailserver/pull/4848)):

    | `PERMIT_DOCKER`                 | `DMS_TRUSTED_NETWORKS`                                                |
    | :------------------------------ | :-------------------------------------------------------------------- |
    | `none`                          | `none` (default, unchanged)                                           |
    | `container`                     | `host`                                                                |
    | `host`, `connected-networks`    | `subnet`                                                              |
    | `network`                       | `172.16.0.0/12`, or the exact CIDR range(s) of your container network |

  - `DMS_TRUSTED_NETWORKS` also accepts a list of CIDR ranges (IPv4 and IPv6, separated by spaces or commas). `host` and `subnet` now work for IPv6 too. The trusted networks are exempted from OpenDKIM and OpenDMARC, as with `PERMIT_DOCKER`, and are now also treated as local by Rspamd.
  - `NETWORK_INTERFACE` has been removed and logs an error when set. It was only used to look up the IPv4 address of the container, which is no longer needed (_this includes the `NETWORK_INTERFACE=tap0` workaround for rootless Podman_) ([#4848](https://github.com/docker-mailserver/docker-mailserver/pull/4848))
- **Rspamd**
  - Rspamd is now the default anti-spam service. The legacy services that Rspamd replaces are disabled by default ([#4364](https://github.com/docker-mailserver/docker-mailserver/issues/4364), [#4865](https://github.com/docker-mailserver/docker-mailserver/pull/4865)):

    | ENV                  | Before | Now |
    | :------------------- | :----- | :-- |
    | `ENABLE_RSPAMD`      | `0`    | `1` |
    | `ENABLE_AMAVIS`      | `1`    | `0` |
    | `ENABLE_OPENDKIM`    | `1`    | `0` |
    | `ENABLE_OPENDMARC`   | `1`    | `0` |
    | `ENABLE_POLICYD_SPF` | `1`    | `0` |

    `ENABLE_RSPAMD_VALKEY` follows `ENABLE_RSPAMD`, so an internal Valkey instance is now started by default. `ENABLE_SPAMASSASSIN`, `ENABLE_CLAMAV` and `ENABLE_POSTGREY` remain disabled by default.
  - **To keep the legacy services**, set `ENABLE_RSPAMD=0` and enable each of them explicitly (_`ENABLE_AMAVIS=1`, `ENABLE_OPENDKIM=1`, `ENABLE_OPENDMARC=1`, `ENABLE_POLICYD_SPF=1`, and `ENABLE_SPAMASSASSIN=1` if you use it_). Your `mailserver.env` or `compose.yaml` from an older release already sets some of these explicitly, check that it covers all of them.
  - `ENABLE_SPAMASSASSIN=1` requires `ENABLE_AMAVIS=1`. Without Amavis, DMS logs a warning and disables SpamAssassin.
  - DMS refuses to start when `ENABLE_OPENDKIM` is not set and OpenDKIM keys exist in `docker-data/dms/config/opendkim/`. Otherwise outbound mail would silently stop being signed with these keys. Set `ENABLE_OPENDKIM=1` (_together with `ENABLE_RSPAMD=0`_) to keep OpenDKIM, or set `ENABLE_OPENDKIM=0` and [migrate your DKIM keys to Rspamd](https://docker-mailserver.github.io/docker-mailserver/edge/config/best-practices/dkim_dmarc_spf/#dkim).
  - Rspamd now treats only loopback and clients covered by `DMS_TRUSTED_NETWORKS` as local by default. Private networks no longer skip checks such as SPF, DMARC, and greylisting by default. To set separate exemptions without granting relay permission, [override Rspamd's local networks](https://docker-mailserver.github.io/docker-mailserver/edge/config/security/rspamd/#local-networks). If forwarding hides the original client IP, configure native IPv6 or PROXY protocol instead of trusting the gateway or proxy ([#3815](https://github.com/docker-mailserver/docker-mailserver/issues/3815), [#4896](https://github.com/docker-mailserver/docker-mailserver/pull/4896)).
- **Dovecot**
  - DMS now ships its own, self-contained Dovecot configuration. It no longer depends on the config files of the Debian or the Dovecot Community Edition (CE) packages. Dovecot's built-in defaults apply to everything that DMS does not set ([#4861](https://github.com/docker-mailserver/docker-mailserver/pull/4861)). Most of the Dovecot files in `/etc/dovecot/conf.d/` are gone, so **bind mounts and `user-patches.sh` scripts that replace or edit these files must be migrated**:

    | Before                                                                                                                                                       | Now                                                                                              |
    | :----------------------------------------------------------------------------------------------------------------------------------------------------------- | :----------------------------------------------------------------------------------------------- |
    | `10-auth.conf`, `10-logging.conf`, `10-mail.conf`, `10-master.conf`, `10-ssl.conf`, `15-lda.conf`, `15-mailboxes.conf`, `20-imap.conf`, `20-lmtp.conf`, `90-sieve.conf`, `auth-master.inc`, `chroot.inc`, `lmtp-master.inc` | The settings are part of `/etc/dovecot/dovecot.conf`                                               |
    | `auth-passwdfile.inc`, `auth-ldap.conf.ext`, `auth-oauth2.conf.ext`, `90-quota.conf`                                                                           | `features.d/auth-passwdfile.conf`, `features.d/auth-ldap.conf`, `features.d/auth-oauth2.conf`, `features.d/quota.conf`. They only exist when the feature is enabled (_a copy from `/etc/dovecot/features/`_) |
    | The other files of Debian's package (_`10-metrics.conf`, `20-managesieve.conf`, `20-pop3.conf`, `30-dict-server.conf`, `90-acl.conf`, `90-fts.conf`, `90-sieve-extprograms.conf`, ..._)                          | Removed                                                                                          |

  - To change or add settings, use [`dovecot.cf`](https://docker-mailserver.github.io/docker-mailserver/edge/config/advanced/override-defaults/dovecot/) or add a file with your own settings to `/etc/dovecot/conf.d/`. Dovecot reads `dovecot.conf`, then the enabled features in `/etc/dovecot/features.d/`, then your files in `conf.d/`, and finally `local.conf` (_your `dovecot.cf`_). Settings in your files thus override those of the features, regardless of the file names.
  - The Dovecot master user (_`dovecot-masters.cf`_) passdb and `auth_master_user_separator = *` are now always part of the configuration, not only when `dovecot-masters.cf` exists. Without master users, the passdb is empty.
  - ManageSieve (`ENABLE_MANAGESIEVE=1`) no longer opens the deprecated listener on port `2000` that Debian's config added (_it was not exposed by DMS_). Only port `4190` remains.
  - The `fts_autoindex = yes`, `fts_autoindex_max_recent_msgs = 999` and `fts_search_add_missing = yes` defaults that Debian's `90-fts.conf` set are gone. They had no effect without an FTS plugin. If you configured one (_Flatcurve or Solr_) and relied on them, add the settings to your FTS configuration.
  - With `ACCOUNT_PROVISIONER=LDAP`, the UID and GID of mailboxes are no longer taken from LDAP (_`mailUidNumber`, `mailGidNumber`_). All accounts use `DMS_VMAIL_UID` and `DMS_VMAIL_GID`, which already own all files in `/var/mail` since DMS changes the owner at startup. Accounts with other IDs could log in but not access their mailbox. If `DOVECOT_USER_ATTRS` maps `uid` or `gid` from LDAP, remove these mappings (_DMS logs a warning_) ([#2238](https://github.com/docker-mailserver/docker-mailserver/issues/2238), [#475](https://github.com/docker-mailserver/docker-mailserver/issues/475), [#4921](https://github.com/docker-mailserver/docker-mailserver/pull/4921))
  - The vmail user and group `docker` (UID/GID 5000, or `DMS_VMAIL_UID` and `DMS_VMAIL_GID`) are renamed to `vmail`. The IDs do not change, so existing mailboxes keep their ownership. **`user-patches.sh` scripts and other customizations that refer to the name must be migrated**, e.g. `chown docker:docker` to `chown vmail:vmail` and `su docker` to `su vmail`. The account is also locked and has no shell, see the Dovecot entry under _Fixed_ ([#3557](https://github.com/docker-mailserver/docker-mailserver/issues/3557), [#4929](https://github.com/docker-mailserver/docker-mailserver/pull/4929))
- **Internal scripts**
  - The scripts that DMS uses internally have moved from `/usr/local/bin/` to `/usr/local/lib/dms/`. **`user-patches.sh` scripts and bind mounts that source, replace or call them must be migrated**. The commands (_`setup`, `sedfile`, `dms-healthcheck`, `virus-wiper`, ..._) remain in `/usr/local/bin/`, as does everything that is in your `PATH` ([#4871](https://github.com/docker-mailserver/docker-mailserver/pull/4871)):

    | Before                                                    | Now                                                                   |
    | :-------------------------------------------------------- | :-------------------------------------------------------------------- |
    | `/usr/local/bin/helpers/`                                 | `/usr/local/lib/dms/helpers/`                                         |
    | `/usr/local/bin/setup.d/`                                 | `/usr/local/lib/dms/startup/setup.d/`                                 |
    | `/usr/local/bin/{variables,check,setup,daemons}-stack.sh` | `/usr/local/lib/dms/startup/{variables,check,setup,daemons}-stack.sh` |
    | `/usr/local/bin/start-mailserver.sh`                      | `/usr/local/lib/dms/start-mailserver.sh`                              |
    | `/usr/local/bin/check-for-changes.sh`                     | `/usr/local/lib/dms/check-for-changes.sh`                             |
    | `/usr/local/bin/update-check.sh`                          | `/usr/local/lib/dms/update-check.sh`                                  |
    | `/usr/local/bin/getmail-service.sh`                       | `/usr/local/lib/dms/getmail-service.sh`                               |
- **Supervisor**
  - A service now has to stay up for 1 second (`startsecs=1`, supervisor's default) to count as started. DMS set `startsecs=0` since 2017, so a service that crashed right away was `RUNNING` again after every restart. It was restarted forever without anybody noticing (_and `dms-healthcheck` reported the container as healthy_). Now `supervisorctl start` fails as soon as a service exits within its first second, and **DMS fails to start** right away (_it does not wait for supervisor's retries or the `FATAL` state_). When a running service crashes later and exits within a second after each restart, supervisor gives up after three retries (`startretries`) and marks it `FATAL`, which `dms-healthcheck` reports as unhealthy ([#4708](https://github.com/docker-mailserver/docker-mailserver/issues/4708), [#4867](https://github.com/docker-mailserver/docker-mailserver/pull/4867)).
  - Starting DMS takes about 7 seconds longer by default. Services that do not depend on each other start concurrently. Postfix needs 3 seconds to count as started, as `pidproxy` (which supervises its master) only notices an early exit after its polling interval. This interval has been lowered from 5 seconds to 0.2 seconds.
  - `ENABLE_GETMAIL=1` without a valid Getmail configuration now fails to start. With `GETMAIL_PARALLEL=1`, a configuration whose name contains unsupported characters is skipped and does not count. DMS v17 and earlier started anyway, without a running `getmail` service.
  - If you copied `startsecs=0` into the supervisor configuration of your own service (_e.g. `xapsd` from the iOS push support example_), remove it to get the same behavior.
- **Image**
  - The image no longer ships a `HEALTHCHECK`, and the `Dockerfile` no longer uses `SHELL`. Neither is part of the OCI image specification, so builders like Podman and Buildah warned about them (_and ignored them_). The image now builds without warnings with every OCI compliant builder ([#4873](https://github.com/docker-mailserver/docker-mailserver/pull/4873))
  - **If you rely on the health status of the container** (_for example `depends_on: condition: service_healthy` in Docker Compose_), configure `dms-healthcheck` in your container runtime, as users of Kubernetes or Podman already had to. The `compose.yaml` of this repository does this:

    ```yaml
    healthcheck:
      test: dms-healthcheck
      start_period: 30s
    ```
- **TLS**
  - `TLS_LEVEL` has been renamed to `DMS_TLS_LEVEL`. A non-empty `TLS_LEVEL` logs an error and is ignored. **Set `DMS_TLS_LEVEL` to keep using `intermediate` or `hyper-modern`; otherwise `modern` applies** ([#4882](https://github.com/docker-mailserver/docker-mailserver/pull/4882)).
  - Port 25 now follows `DMS_TLS_LEVEL` for inbound TLS 1.2 instead of offering Postfix's broader default cipher list. `intermediate` restores only the four ECDHE AES-CBC suites; it does not restore DHE, ARIA, or AES-CCM suites (including AES-CCM_8, which the [NCSC-NL TLS guidelines](https://www.ncsc.nl/en/transport-layer-security/tls-security-guidelines) rate insufficient). If needed, set `smtpd_tls_ciphers = medium` in `postfix-main.cf` to use the broader list on port 25 without changing submission or re-enabling TLS 1.2 where disabled. With no shared cipher suite, peers may retry in plaintext or defer delivery ([#4880](https://github.com/docker-mailserver/docker-mailserver/issues/4880), [#4882](https://github.com/docker-mailserver/docker-mailserver/pull/4882)).
  - `DMS_TLS_LEVEL=modern` now prefers AES-256-GCM and ChaCha20-Poly1305 over AES-128-GCM. The cipher suites themselves are unchanged ([#4880](https://github.com/docker-mailserver/docker-mailserver/issues/4880), [#4882](https://github.com/docker-mailserver/docker-mailserver/pull/4882)).
  - Postfix no longer offers the finite field group `ffdhe2048` for TLS 1.3 key exchange, which NCSC-NL rates insufficient ([#4882](https://github.com/docker-mailserver/docker-mailserver/pull/4882))
- **DKIM signing with Rspamd**
  - With `sign_local = true;`, unauthenticated mail that a client delivers by SMTP to loopback (_e.g. Fetchmail, or any client with rootless Podman_) is no longer signed. Mail from `sendmail`, DMARC aggregate reports and mail from authenticated users are still signed ([#4930](https://github.com/docker-mailserver/docker-mailserver/issues/4930), [#4931](https://github.com/docker-mailserver/docker-mailserver/pull/4931)).
- **Quotas with LDAP**
  - `ENABLE_QUOTAS=1` had no effect with `ACCOUNT_PROVISIONER=LDAP` before, now it enables quotas. The example `mailserver.env` sets it, so **LDAP setups that copied that file get quotas without opting in**. Set `ENABLE_QUOTAS=0` to keep the previous behavior. With quotas enabled ([#2957](https://github.com/docker-mailserver/docker-mailserver/issues/2957), [#4927](https://github.com/docker-mailserver/docker-mailserver/pull/4927)):
    - Messages larger than `POSTFIX_MESSAGE_SIZE_LIMIT` (_about 10 MB by default_) can no longer be saved via IMAP (_`APPEND`, e.g. drafts or migrations_), also without any mailbox limit.
    - A non-zero `POSTFIX_MAILBOX_SIZE_LIMIT` becomes a limit for every mailbox.

### Added

- **PROXY protocol**
  - New `PROXY_PROTOCOL_TRUSTED_NETWORKS` (opt-in, no default trust) adds extra ports for Postfix (12525, 10587, 10465) and Dovecot (10143, 10993, 10110, 10995, 14190) that require PROXY protocol, while the standard ports keep working without it. Postfix cannot limit who sends a PROXY header: DMS drops other sources with `nftables` and fails to start without `NET_ADMIN`, unless `PROXY_PROTOCOL_FIREWALL=0` (the ports are restricted elsewhere, e.g. a Kubernetes `NetworkPolicy`). Config overrides are no longer needed for this. See the [guide](https://docker-mailserver.github.io/docker-mailserver/edge/examples/tutorials/mailserver-behind-proxy/) ([#3866](https://github.com/docker-mailserver/docker-mailserver/issues/3866), [#4908](https://github.com/docker-mailserver/docker-mailserver/pull/4908)).
- **Dovecot**
  - Master accounts (`dovecot-masters.cf`, `setup dovecot-master`) are now supported with `ACCOUNT_PROVISIONER=LDAP`. Changes to `dovecot-masters.cf` are applied by the change detection service regardless of the account provisioner ([#4892](https://github.com/docker-mailserver/docker-mailserver/pull/4892))
  - Quotas now also work with `ACCOUNT_PROVISIONER=LDAP`. `ENABLE_QUOTAS` still defaults to `0` with LDAP, set `ENABLE_QUOTAS=1` to enable it (_see "Breaking"_). No limit applies by default (`POSTFIX_MAILBOX_SIZE_LIMIT` is `0`); set a default limit with it, or per account via `DOVECOT_USER_ATTRS` (_for example `=quota_storage_size=%{ldap:mailQuota | default(0)}k`_). `setup quota` still requires `ACCOUNT_PROVISIONER=FILE` ([#2957](https://github.com/docker-mailserver/docker-mailserver/issues/2957), [#4927](https://github.com/docker-mailserver/docker-mailserver/pull/4927))
  - Users can share mailboxes with other users via IMAP ACL (_`doveadm acl`, `SETACL`_). Opt-in with `ENABLE_SHARED_MAILBOXES=1`, see the [guide](https://docker-mailserver.github.io/docker-mailserver/edge/config/account-management/supplementary/shared-mailboxes/) ([#4890](https://github.com/docker-mailserver/docker-mailserver/pull/4890)).
  - Shared mailboxes can be managed declaratively with `setup share add|del|list` and `dovecot-shares.cf`. The change detection service applies the file ([#4900](https://github.com/docker-mailserver/docker-mailserver/pull/4900)).
  - The change detection service applies changes to the Sieve scripts of the config volume (`before.dovecot.sieve`, `after.dovecot.sieve` and `<LOGIN>.dovecot.sieve`), a new container is no longer needed. A script which does not compile does not replace the installed one, and deleting a script removes its filter ([#4951](https://github.com/docker-mailserver/docker-mailserver/pull/4951))
  - Shared mailboxes also work with `ACCOUNT_PROVISIONER=LDAP` ([#4901](https://github.com/docker-mailserver/docker-mailserver/pull/4901)).
- **TLS**
  - Postfix now prefers the hybrid post-quantum key exchange `X25519MLKEM768` when the client supports it, as Dovecot already did. The key exchange groups are configured in `/etc/postfix/openssl.cf` ([#4880](https://github.com/docker-mailserver/docker-mailserver/issues/4880), [#4882](https://github.com/docker-mailserver/docker-mailserver/pull/4882)).
  - New `DMS_TLS_LEVEL=hyper-modern`: only allows TLS 1.3 with the cipher suites `TLS_AES_256_GCM_SHA384` and `TLS_CHACHA20_POLY1305_SHA256`, for Postfix (incoming **and outgoing** mail) and Dovecot. Peers that lack TLS 1.3 or offer only `TLS_AES_128_GCM_SHA256` cannot connect to DMS over TLS. For mail to those peers, Postfix may retry in plaintext or defer delivery, depending on its TLS policy ([#4880](https://github.com/docker-mailserver/docker-mailserver/issues/4880), [#4882](https://github.com/docker-mailserver/docker-mailserver/pull/4882)).
- **Rspamd**
  - Opt-in `RSPAMD_DMARC_REPORTS=1` collects data for DMARC aggregate reports and sends them daily ([#4240](https://github.com/docker-mailserver/docker-mailserver/issues/4240), [#4926](https://github.com/docker-mailserver/docker-mailserver/pull/4926)).
- **POP3**
  - DMS now logs a warning at startup when `ENABLE_POP3=1`, `ENABLE_IMAP=0` and `MOVE_SPAM_TO_JUNK=1`, as spam moved to the Junk folder cannot be retrieved via POP3. The [POP3 page](https://docker-mailserver.github.io/docker-mailserver/edge/config/pop3/) explains how to receive such mail ([#4944](https://github.com/docker-mailserver/docker-mailserver/pull/4944)).

### Updated

- **Internal**
  - `jaq` has been updated from 3.1.1 to 3.1.2, and the `step` CLI from 0.30.6 to 0.31.0 ([`37bcf8b`](https://github.com/docker-mailserver/docker-mailserver/commit/37bcf8bf4dec442cfd6a5ed05b029d9e293d4a54))
- **Rspamd**
  - Rspamd has been updated from 4.1.5 to 4.3.0 ([#4854](https://github.com/docker-mailserver/docker-mailserver/pull/4854))

### Changed

- **Release rebuilds**
  - Conditional rebuilds wait until the published image is at least 5 days old, unless updates from Debian's security repository are pending ([`d673e97`](https://github.com/docker-mailserver/docker-mailserver/commit/d673e9722a43da80348710c0732fc058079eb2f7))
- **MTA-STS**
  - The MTA-STS resolver (`ENABLE_MTA_STS=1`) now sets `tlsrpt: true`, so it returns the attributes Postfix needs for [TLSRPT](https://docker-mailserver.github.io/docker-mailserver/edge/config/best-practices/tlsrpt/). Postfix ignores them unless `smtp_tlsrpt_enable = yes`. ([#4907](https://github.com/docker-mailserver/docker-mailserver/pull/4907))
- **Dovecot**
  - With the build argument `DOVECOT_COMMUNITY_REPO=1`, the build no longer downloads the packages of Debian's Dovecot to extract their config, as DMS provides the complete config itself ([#4861](https://github.com/docker-mailserver/docker-mailserver/pull/4861))
  - With `ACCOUNT_PROVISIONER=LDAP`, Dovecot now caches passdb and userdb lookups (`auth_cache_size = 10M`, `auth_cache_ttl = 5 min`, `auth_cache_negative_ttl = 1 min`). Password changes and disabled accounts in LDAP apply after at most 5 minutes, or when running `doveadm auth cache flush`. Set `auth_cache_size = 0` in `dovecot.cf` to turn it off ([#4915](https://github.com/docker-mailserver/docker-mailserver/issues/4915), [#4920](https://github.com/docker-mailserver/docker-mailserver/pull/4920))
- **OpenDKIM**
  - `setup config dkim` now tells you to recreate the DMS container, as OpenDKIM keys are only copied when a new container starts, not on a restart ([#4949](https://github.com/docker-mailserver/docker-mailserver/pull/4949))
  - Outgoing mail is now signed with `relaxed/relaxed` canonicalization instead of `relaxed/simple`, as Rspamd already does. The signature now survives whitespace changes to the body by forwarding servers (_e.g. stripped trailing spaces_) ([#4751](https://github.com/docker-mailserver/docker-mailserver/issues/4751), [#4858](https://github.com/docker-mailserver/docker-mailserver/pull/4858))
- **Postfix**
  - The privacy filter (`sender_header_filter.pcre`) now only applies to mail submitted via ports 465 and 587. Mail that enters in another way (_e.g. a webmail client or an application that relays via port 25 from trusted networks, or `sendmail` in the container_) keeps headers like `User-Agent`, `X-Mailer` and `X-Originating-IP` now, and no longer gets `X-MS-Reactions: disallow`. Let such clients submit via port 587 instead. Adding `smtp_header_checks = pcre:/etc/postfix/maps/sender_header_filter.pcre` to `postfix-main.cf` restores the previous behavior, but breaks the DKIM signature of forwarded mail again ([#4607](https://github.com/docker-mailserver/docker-mailserver/issues/4607), [#4909](https://github.com/docker-mailserver/docker-mailserver/pull/4909))

### Fixed

- **Rspamd**
  - Mail that does not enter Postfix via `smtpd` (_`sendmail` in the container, Sieve vacation replies_) is now passed to Rspamd (`non_smtpd_milters`), as it already was with OpenDKIM, and is signed with DKIM when it comes from loopback, without `sign_local = true`. Previously such mail left unsigned, and a vacation reply (_empty envelope sender_) then had no aligned DKIM or SPF result for DMARC. Only mail from `sendmail` and DMARC aggregate reports (_their own Postfix services set a milter macro_) and mail from authenticated users is signed. Mail from `sendmail` is not checked for spam. Mail redirected by Sieve and mail that an SMTP client delivers to loopback (_e.g. Fetchmail, or any client with rootless Podman_) is not signed, so a forged sender address of your domain does not get a signature. If your `dkim_signing.conf` sets `sign_networks`, add `127.0.0.1` and `::1` ([#4930](https://github.com/docker-mailserver/docker-mailserver/issues/4930), [#4931](https://github.com/docker-mailserver/docker-mailserver/pull/4931))
  - With `RSPAMD_LEARN=1`, messages deleted from the `Junk` folder (_moved to `Trash`_) are no longer learned as ham. Since v16 (the Dovecot 2.4 migration), every message moved out of `Junk` was learned as ham, whatever its destination. Now, ham is learned when a message is moved from `Junk` to any folder except `Trash` (_before v16, only moves to `INBOX` were learned_) ([#4831](https://github.com/docker-mailserver/docker-mailserver/issues/4831), [#4855](https://github.com/docker-mailserver/docker-mailserver/pull/4855))
  - Changing a file in `rspamd/override.d/` while the container is running no longer drops the settings from `custom-commands.conf`. The change detection service replaced `/etc/rspamd/override.d/` with that directory, but applied the commands only when `custom-commands.conf` itself had changed, so they were lost until the container was recreated. `setup config dkim` triggered this too, as it writes `dkim_signing.conf` into `rspamd/override.d/` ([#4869](https://github.com/docker-mailserver/docker-mailserver/pull/4869))
  - Changing `rspamd/custom-commands.conf` while the container is running now rebuilds `/etc/rspamd/override.d/` from `rspamd/override.d/` before the commands are applied. Before, the commands were applied on top of the existing files, so every `add-line` line was appended again and the files of removed commands stayed ([#4869](https://github.com/docker-mailserver/docker-mailserver/pull/4869))
  - The change detection service no longer fails the `enable-module` and `disable-module` commands of `custom-commands.conf` with `command not found` ([#4869](https://github.com/docker-mailserver/docker-mailserver/pull/4869))
  - The internal Valkey service (`ENABLE_RSPAMD_VALKEY=1`) now runs as the user `valkey` instead of `root`. It no longer writes the PID file `/run/valkey.pid` ([#4894](https://github.com/docker-mailserver/docker-mailserver/pull/4894))
  - Rspamd no longer ends up in a crash loop (`Address already in use`) when Supervisor has to kill its main process, as it now kills the worker processes too ([#4579](https://github.com/docker-mailserver/docker-mailserver/issues/4579), [#4935](https://github.com/docker-mailserver/docker-mailserver/pull/4935)).
- **Relay Hosts**
  - When `postfix-sasl-password.cf` has an entry for the same relay host as `DEFAULT_RELAY_HOST` / `RELAY_HOST`, the file entry is now used instead of adding a duplicate from `RELAY_USER` + `RELAY_PASSWORD`, which made Postfix fail the lookup and defer mail. DMS logs a warning that the ENV credentials are ignored ([#4940](https://github.com/docker-mailserver/docker-mailserver/pull/4940))
- **DKIM**
  - `setup config dkim` (Rspamd) now warns and shows the entry to add when an existing `dkim_signing.conf`, which is never changed, does not use the new key for a domain or selector ([#4225](https://github.com/docker-mailserver/docker-mailserver/issues/4225), [#4934](https://github.com/docker-mailserver/docker-mailserver/pull/4934))
  - `setup config dkim` (OpenDKIM) no longer keeps an existing key silently: it warns, and the new `--force` option replaces it (_only together with the `domain` option_). It also warns when an older `SigningTable` line stays in effect, and no longer appends to a last line without a newline ([#3555](https://github.com/docker-mailserver/docker-mailserver/issues/3555), [#4934](https://github.com/docker-mailserver/docker-mailserver/pull/4934))
- **Account provisioning**
  - `setup email list` no longer prints quota errors and an empty quota (`(  /  ) [%]`) with `SMTP_ONLY=1` when `ENABLE_QUOTAS=1` is set, as in the example `mailserver.env`. Dovecot quota is not set up in that case ([#4148](https://github.com/docker-mailserver/docker-mailserver/issues/4148), [#4945](https://github.com/docker-mailserver/docker-mailserver/pull/4945)).
  - `setup` now creates `postfix-accounts.cf`, `dovecot-masters.cf`, `postfix-sasl-password.cf` and `postfix-virtual.cf` with mode `640`, instead of world-readable. The mode of existing files is not changed ([#4436](https://github.com/docker-mailserver/docker-mailserver/issues/4436), [#4925](https://github.com/docker-mailserver/docker-mailserver/pull/4925)).
  - Mailbox ownership repair during startup and account changes now updates only entries with a mismatched UID or GID, instead of recursively rewriting ownership of every message. This avoids redundant metadata writes on NFS while still repairing nested files, directories and symlinks ([#4878](https://github.com/docker-mailserver/docker-mailserver/pull/4878)).
- **Networking**
  - The container no longer fails to start with `Detecting the container IP address failed` when it has no IPv4 address at its network interface (_e.g. in an IPv6-only network_). The address was looked up even though the default `PERMIT_DOCKER=none` did not need it ([#4634](https://github.com/docker-mailserver/docker-mailserver/issues/4634), [#4848](https://github.com/docker-mailserver/docker-mailserver/pull/4848))
- **Dovecot**
  - The quota warning sent when a mailbox drops below its quota again now reads "Your mailbox is below its quota again" instead of "Your mailbox is now below% full.". `quota-warning` also rejects an unsupported threshold argument ([#4697](https://github.com/docker-mailserver/docker-mailserver/issues/4697), [#4904](https://github.com/docker-mailserver/docker-mailserver/pull/4904))
  - The vmail user `vmail` (UID 5000, formerly named `docker`) is now a system account with a locked password, the shell `/usr/sbin/nologin`, and the home `/nonexistent`. Previously it had the password `docker` and the shell `/bin/bash`, so any unprivileged process in the container could `su docker` and gain access to all mailboxes. Custom scripts that run commands as this user with `su vmail -c '...'` must now pass a shell explicitly, e.g. `su -s /bin/sh -c '...' vmail` ([#4842](https://github.com/docker-mailserver/docker-mailserver/pull/4842))
  - `DOVECOT_MAILBOX_FORMAT=sdbox` and `mdbox` now set `mail_home` to `/var/mail/<domain>/<user>` as intended. The `sed` expression used `|` as its delimiter, which collided with the Dovecot 2.4 filter syntax in the replacement (`%{user | domain}`), so it failed at startup with ``unknown option to `s'`` and left the default `mail_home` (`.../<user>/home`) in place ([#4846](https://github.com/docker-mailserver/docker-mailserver/pull/4846))
  - Every `*.sieve` file in `/usr/lib/dovecot/sieve-global/before/` and `/usr/lib/dovecot/sieve-global/after/` runs again, in file name order, as it did up to v15. Since v16 (the Dovecot 2.4 migration), DMS only registered its own scripts one by one, so any other script placed there (e.g. by `user-patches.sh`) compiled but was silently ignored ([#4847](https://github.com/docker-mailserver/docker-mailserver/issues/4847), [`9bcd3e1`](https://github.com/docker-mailserver/docker-mailserver/commit/9bcd3e1db9379c976d1913a63a043c8a17df130d))
    - If you worked around this with your own `sieve_script` block that points to a file in one of these directories, remove it, otherwise the script runs twice.
    - Scripts that have been sitting unused in these directories since v16 will run again. Scripts you add yourself must be compiled with `sievec`.
  - The Dovecot `auth-master` socket is now owned by `root` (mode `0600`) instead of the vmail user. It is only used by Dovecot processes that start as `root`, such as `imap`, which could only connect to it through `CAP_DAC_OVERRIDE`. Without this capability, logins failed with `auth-master: login: connect(/run/dovecot/auth-master) failed: Permission denied` ([#4646](https://github.com/docker-mailserver/docker-mailserver/issues/4646), [#4928](https://github.com/docker-mailserver/docker-mailserver/pull/4928))
- **Postfix**
  - Mail sent via ports 465 and 587 no longer has headers modified inside MIME parts, which broke signatures that cover them (e.g. the protected headers of PGP/MIME messages from Thunderbird lost `User-Agent` and `X-Mailer`). The `sender-cleanup` service only overrode `header_checks`, and `mime_header_checks` and `nested_header_checks` default to that value, so the filter ran on every header after a MIME boundary. Now it only applies to the top-level headers ([#4830](https://github.com/docker-mailserver/docker-mailserver/issues/4830), [#4857](https://github.com/docker-mailserver/docker-mailserver/pull/4857))
  - Forwarded and received mail no longer loses headers like `X-Mailer` and `User-Agent`, which broke the DKIM signature of the original sender when it covers them. The privacy filter (`sender_header_filter.pcre`) was applied to everything that leaves through the `smtp` transport, including the hop to Amavis. It now only applies to mail submitted via ports 465 and 587, see `Changed` for the impact on other mail ([#4607](https://github.com/docker-mailserver/docker-mailserver/issues/4607), [#4909](https://github.com/docker-mailserver/docker-mailserver/pull/4909)).
    - `smtp_header_checks` uses the new `smtp_header_filter.pcre`, which only removes the trace headers (`Received`) of the local Amavis hop, as before.
  - The `X-MS-Reactions: disallow` header is now also added to messages with a `Message-ID` header (_the spelling Thunderbird and Outlook use_). The rule was matched case-sensitively through a `/i` flag, which turns off the case-insensitive default of Postfix PCRE tables, so it only matched `Message-Id` ([#4857](https://github.com/docker-mailserver/docker-mailserver/pull/4857))
  - The `Mime-Version` rule was removed from `sender_header_filter.pcre`. It rewrote `MIME-Version: 1.0 (<comment>)` to `MIME-Version: 1.0`, but it only ever applied through the inherited `mime_header_checks`, which would modify signed content. A client's version string in a `MIME-Version` comment is no longer removed from the top-level headers ([#4857](https://github.com/docker-mailserver/docker-mailserver/pull/4857))
  - Accounts on a domain with a catch-all alias (`@example.com`) in `postfix-virtual.cf` now receive their own mail. Postfix resolves aliases before mailboxes, so the catch-all silently captured the mail of every account on that domain, and `setup alias add addr addr` (the documented workaround) is rejected by the `setup` CLI. DMS now adds an alias to itself for each account of such a domain to the generated `/etc/postfix/virtual` (_not to `postfix-virtual.cf`_), at startup and on changes to `postfix-accounts.cf`. Entries you added manually are kept. This only applies to `ACCOUNT_PROVISIONER=FILE` ([#4856](https://github.com/docker-mailserver/docker-mailserver/issues/4856), [#4860](https://github.com/docker-mailserver/docker-mailserver/pull/4860))
  - `setup email restrict add send` on a running container now also applies to mail submitted on ports 587 and 465. It changed `smtpd_sender_restrictions`, which only port 25 uses, so the restriction reached the other two ports only after the container was recreated. It now changes `dms_smtpd_sender_restrictions`, the same parameter that DMS extends at startup ([#4868](https://github.com/docker-mailserver/docker-mailserver/pull/4868))
  - With `SMTP_ONLY=1` and no `POSTFIX_DAGENT`, Postfix now treats managed virtual domains as alias-only. It rejects unknown recipients at `RCPT TO` instead of queueing mail for an unavailable mailbox delivery agent ([#4142](https://github.com/docker-mailserver/docker-mailserver/issues/4142), [#4895](https://github.com/docker-mailserver/docker-mailserver/pull/4895)).
- **Setup**
  - `setup alias del` no longer fails with a `sed` error when the alias address or the recipient contains a `/`, such as a path to a command ([#4489](https://github.com/docker-mailserver/docker-mailserver/issues/4489), [#4941](https://github.com/docker-mailserver/docker-mailserver/pull/4941))
  - The check of `setup alias add` and `setup email add` for an address that already exists as an account or alias no longer treats an address as taken when it is only a prefix of another one (_e.g. the alias `user@example.com` was rejected when the account `user@example.com.au` existed_). The check now compares the whole address, case-insensitively ([#4856](https://github.com/docker-mailserver/docker-mailserver/issues/4856), [#4860](https://github.com/docker-mailserver/docker-mailserver/pull/4860))
  - `setup config dkim domain` (_OpenDKIM_) now rejects a `*` or white-space in the domain list. `*` created the `SigningTable` entry `*@*`, which signed all mail with that key ([#3810](https://github.com/docker-mailserver/docker-mailserver/issues/3810), [#4938](https://github.com/docker-mailserver/docker-mailserver/pull/4938))
  - `setup alias add`, `alias del` and `email del` now handle recipient lists with white-space after the comma and addresses written in a different case. Adding or removing several recipients at once works, and a `&` in a recipient is no longer lost. A new entry is no longer joined with a last line that lacks a newline, comment lines are left alone, and `email list` shows the aliases of addresses containing `+` ([#3622](https://github.com/docker-mailserver/docker-mailserver/issues/3622), [#4937](https://github.com/docker-mailserver/docker-mailserver/pull/4937))
  - Settings that DMS applies with `sed` at startup, and `setup email restrict add`, now report an error when the expected line is missing from a config file, instead of being skipped silently. `CLAMAV_MESSAGE_SIZE_LIMIT=100M` no longer logs a false error ([#4950](https://github.com/docker-mailserver/docker-mailserver/pull/4950))
- **SRS**
  - PostSRSd (`ENABLE_SRS=1`) no longer fails to listen on ports `10001` and `10002` when the container has a very high limit of open files (`nofile`), as recent Docker and containerd releases set by default. PostSRSd closes every file descriptor up to this limit before it binds its ports, so it never finished and Postfix deferred all mail with `Connection refused` on `localhost:10001`. DMS now lowers the soft limit to `65536` for PostSRSd only, so the `ulimits` workaround is no longer needed ([#4864](https://github.com/docker-mailserver/docker-mailserver/issues/4864), [#4866](https://github.com/docker-mailserver/docker-mailserver/pull/4866))
- **TLS**
  - With Traefik's `acme.json` (`SSL_TYPE=letsencrypt`), the certificate that expires last is now used when multiple entries match the FQDN, instead of the first one, which could be an expired certificate. An entry that lacks `key`, `certificate` or `domain` is now skipped, instead of ending the search with an empty result ([#2804](https://github.com/docker-mailserver/docker-mailserver/issues/2804), [#4922](https://github.com/docker-mailserver/docker-mailserver/pull/4922))
  - A wildcard certificate that only lists `*.example.com` is now also found in Traefik's `acme.json` without setting `SSL_DOMAIN` ([#4942](https://github.com/docker-mailserver/docker-mailserver/pull/4942))
- **LDAP**
  - A bind password with `#` (_or a leading `"`, `<`, a trailing `\`, `%{`, etc._) now works with Dovecot, which read it as (part of) its config syntax. `LDAP_BIND_DN` / `LDAP_BIND_PW` / `DOVECOT_DN` / `DOVECOT_DNPASS` are quoted for Dovecot now: **if you added quotes or escapes to these values as a workaround, remove them** ([#4674](https://github.com/docker-mailserver/docker-mailserver/issues/4674), [#4939](https://github.com/docker-mailserver/docker-mailserver/pull/4939))
  - ENV values containing `'` no longer break `/etc/dms-settings`, which scripts in the container source ([#4939](https://github.com/docker-mailserver/docker-mailserver/pull/4939))

### Documentation

- **Postgrey**
  - Documented the optional `whitelist_recipients` config file, which replaces the default recipient whitelist ([#4946](https://github.com/docker-mailserver/docker-mailserver/pull/4946)).
- **Documentation Site**
  - The site is now built with [Zensical](https://zensical.org/docs/get-started/) and uses its modern theme. Mermaid diagrams load their script from the documentation site instead of unpkg ([#4899](https://github.com/docker-mailserver/docker-mailserver/pull/4899))
  - Migrated admonitions, collapsible details, and tabs to [PyMdown Blocks](https://facelessuser.github.io/pymdown-extensions/extensions/blocks/). Removed the unused abbreviation extension and replaced emoji shortcodes with Unicode ([`645e4db`](https://github.com/docker-mailserver/docker-mailserver/commit/645e4db05e1cf787f1ba9111b77f4a5dad5a67c8))
- **Amavis and SpamAssassin**
  - Documented what Amavis does with detected mail for each combination of `ENABLE_SPAMASSASSIN` and `SPAMASSASSIN_SPAM_TO_INBOX`, how to stop bounces for invalid headers without SpamAssassin, and how to exempt a sender or recipient from the checks ([#4956](https://github.com/docker-mailserver/docker-mailserver/pull/4956))
- **Troubleshooting**
  - Added notes on volume permissions and network storage, a Fail2Ban that fails to start, Fail2Ban with legacy `iptables`, `idle` and the required hostname with Fetchmail, the Getmail `Return-Path` warning, and a page about testing with `swaks` ([#4955](https://github.com/docker-mailserver/docker-mailserver/pull/4955))
- **Rspamd**
  - Documented how to adjust symbol scores and how to allow or block senders with the `multimap` module ([#4954](https://github.com/docker-mailserver/docker-mailserver/pull/4954))
  - Documented how long lines break DKIM signatures when Postfix sends mail on, and how to check that mail is signed ([#4954](https://github.com/docker-mailserver/docker-mailserver/pull/4954))
  - Documented how to limit outbound mail per authenticated user with the `ratelimit` module ([#4914](https://github.com/docker-mailserver/docker-mailserver/issues/4914), [#4917](https://github.com/docker-mailserver/docker-mailserver/pull/4917))
- **Account Management**
  - The page about master accounts no longer states that `ACCOUNT_PROVISIONER=LDAP` is unsupported, and its login example now uses `doveadm auth test` and covers LDAP accounts. The change detection page lists `dovecot-masters.cf` as handled with `ACCOUNT_PROVISIONER=LDAP` ([#4892](https://github.com/docker-mailserver/docker-mailserver/pull/4892))
  - The LDAP page explains how to allow members of a mail group to send with the group address, for groups stored as an attribute of each member and as group entries with member DNs ([#2547](https://github.com/docker-mailserver/docker-mailserver/issues/2547), [#4918](https://github.com/docker-mailserver/docker-mailserver/pull/4918)).
  - The LDAP page explains how to trust a private CA for LDAPS / StartTLS, and recommends `LDAP_TLS_REQUIRE_CERT=yes` and `SASLAUTHD_LDAP_TLS_CHECK_PEER=yes` because Postfix and `saslauthd` otherwise accept any LDAP server certificate ([#4905](https://github.com/docker-mailserver/docker-mailserver/pull/4905))
  - Removed the links to the discontinued image `bitnami/openldap` ([#4582](https://github.com/docker-mailserver/docker-mailserver/issues/4582), [#4919](https://github.com/docker-mailserver/docker-mailserver/pull/4919)).
  - The account management page explains where mail from cron and other services in DMS goes, and how to receive it ([#4148](https://github.com/docker-mailserver/docker-mailserver/issues/4148), [#4947](https://github.com/docker-mailserver/docker-mailserver/pull/4947), [#4948](https://github.com/docker-mailserver/docker-mailserver/pull/4948)).
- **IPv6**
  - The IPv6 page and debugging section now reflect current Docker defaults (`ip6tables` enabled, automatic ULA subnets, gateway modes); legacy daemon settings are kept as a note for Docker `v26` and older ([#4906](https://github.com/docker-mailserver/docker-mailserver/pull/4906))
- **Auto-discovery**
  - Linked to the maintained `autodiscover-email-settings` fork and clarified which clients discover mail settings automatically and which need a configuration profile ([#4891](https://github.com/docker-mailserver/docker-mailserver/pull/4891)).
- **Dovecot**
  - Added a guide for shared mailboxes (_IMAP ACL_): sharing a mailbox with other users, with a team mailbox as a regular account ([#3091](https://github.com/docker-mailserver/docker-mailserver/issues/3091), [#4889](https://github.com/docker-mailserver/docker-mailserver/pull/4889)).
  - The page about overriding the Dovecot defaults describes how the configuration is read (`dovecot.conf`, `features.d/`, `conf.d/`, `local.conf`) and how to add your own files. The pages about mailbox folders, Lua authentication, the iOS push support, and the LDAP ENV were adjusted to the new layout ([#4861](https://github.com/docker-mailserver/docker-mailserver/pull/4861))
  - The statistics section of the page about overriding the Dovecot defaults has an example for the OpenMetrics `http` listener with metrics for authentication and mail delivery, and a note that the listener has no authentication ([#4913](https://github.com/docker-mailserver/docker-mailserver/issues/4913), [#4916](https://github.com/docker-mailserver/docker-mailserver/pull/4916))
  - Documented how to sort mail by the original recipient address with Sieve, how to troubleshoot Sieve scripts, how to store attachments in a separate directory, and more uses of `doveconf` ([#4957](https://github.com/docker-mailserver/docker-mailserver/pull/4957))
- **OAuth2**
  - Documented how to authenticate against an RFC 7662 `/introspect` endpoint that requires client credentials (_via a `dovecot.cf` override with `introspection_mode = post`_). The page now also explains that `OAUTH2_INTROSPECTION_URL` is the Dovecot `introspection_url` setting, which by default queries a `/userinfo` endpoint ([#4081](https://github.com/docker-mailserver/docker-mailserver/issues/4081), [#4859](https://github.com/docker-mailserver/docker-mailserver/pull/4859))
- **Postfix**
  - Documented `setup email restrict`: the syntax, what the `send` and `receive` lists match, where they are stored, when a change takes effect, and the limitations of the command ([#3632](https://github.com/docker-mailserver/docker-mailserver/issues/3632), [#4868](https://github.com/docker-mailserver/docker-mailserver/pull/4868))
  - Explain how to trace outbound Postfix delivery per recipient ([#4883](https://github.com/docker-mailserver/docker-mailserver/pull/4883)).
  - Documented how `POSTFIX_MESSAGE_SIZE_LIMIT` and `POSTFIX_MAILBOX_SIZE_LIMIT` affect Dovecot, Getmail and Fetchmail, added `-e` to the `deliver` call of the Getmail examples so that rejected mail is fetched again, and warned about foreign domains returned by the LDAP `DOMAINS` filter ([#4148](https://github.com/docker-mailserver/docker-mailserver/issues/4148), [#4953](https://github.com/docker-mailserver/docker-mailserver/pull/4953)).
  - Added a guide for sending TLSRPT reports (_RFC 8460_) with `tlsrpt-reporter`, and a note about receiving them ([#4648](https://github.com/docker-mailserver/docker-mailserver/issues/4648), [#4907](https://github.com/docker-mailserver/docker-mailserver/pull/4907)).
  - Updated the SMTP-only forwarding guide and FAQ to explain alias-only domains, trusted relay, and authenticated submission with `saslauthd` ([#4142](https://github.com/docker-mailserver/docker-mailserver/issues/4142), [#4897](https://github.com/docker-mailserver/docker-mailserver/pull/4897)).
  - Documented the search order of virtual aliases and how a wildcard alias treats subaddresses, how to send a copy of mail to another address with BCC maps, and how to restrict mail submission to certain networks ([#4959](https://github.com/docker-mailserver/docker-mailserver/pull/4959)).
- **TLS**
  - Replaced the outdated TLS 1.0/1.1 workaround link with a tested `user-patches.sh` example for isolated DMS deployments ([#3892](https://github.com/docker-mailserver/docker-mailserver/issues/3892), [#4898](https://github.com/docker-mailserver/docker-mailserver/pull/4898)).
  - Explained that TLS scanner scores are a guide rather than a goal, and that a certificate is only needed for the FQDN of DMS, not for each mail domain ([#4148](https://github.com/docker-mailserver/docker-mailserver/issues/4148), [#4952](https://github.com/docker-mailserver/docker-mailserver/pull/4952)).
- **Examples**
  - The repository directories `config-examples/` and `demo-setups/` were removed. The `compose.yaml` demos for Fetchmail and Relay Hosts are now part of their documentation pages, together with the commands to verify them. The Fail2Ban page describes how to view the defaults inside the container instead of linking to outdated copies, and the page about user patches no longer references a non-existent `user-patches.sh.dist`. All other example files only repeated what the documentation already shows ([#4862](https://github.com/docker-mailserver/docker-mailserver/pull/4862))
- **Change Detection**
  - Added a page about the change detection service: the monitored files, what is applied for each of them, how the logs and `DMS_CONFIG_POLL` fit in, and the limitations. The note at `DMS_CONFIG_POLL` that change detection is disabled with `ACCOUNT_PROVISIONER=LDAP` was outdated, it now describes what is handled ([#4869](https://github.com/docker-mailserver/docker-mailserver/pull/4869))
- **Relay Hosts**
  - The relay host page is shorter, covers port 465 and how ENV and config files combine. New FAQ entries on sending through a relay host without authentication and on a backup MX ([#4960](https://github.com/docker-mailserver/docker-mailserver/pull/4960))
- **Customizing DMS**
  - Added examples for extending the image with `dockerfile_inline`, providing config files with Compose `configs`, adding `master.cf` services and headers with `user-patches.sh`, and logging the client IP of webmail logins. The `user-patches.sh` page explains when the script runs ([#4958](https://github.com/docker-mailserver/docker-mailserver/pull/4958)).

### CI

- Publishing a patch release no longer fails the documentation deployment at the `latest` alias, and a backport release no longer moves the alias to older docs ([#4943](https://github.com/docker-mailserver/docker-mailserver/pull/4943)).
- The scheduled `:edge` build now ignores cached layers, so Debian package updates are included instead of waiting for the next change to the `Dockerfile`. The image is tested before it is published ([#3740](https://github.com/docker-mailserver/docker-mailserver/issues/3740), [#4923](https://github.com/docker-mailserver/docker-mailserver/pull/4923))
- Published images now have a signed build provenance attestation, stored with GitHub and verifiable with `gh attestation verify`. The image index is unchanged (`provenance: false`) ([#4903](https://github.com/docker-mailserver/docker-mailserver/pull/4903))
- The LDAP tests use `ghcr.io/freifunkmuc/openldap-docker` instead of the discontinued `bitnamilegacy/openldap` ([#4582](https://github.com/docker-mailserver/docker-mailserver/issues/4582), [#4919](https://github.com/docker-mailserver/docker-mailserver/pull/4919))

## [v17.0.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v17.0.0)

> [!note]
>
> This release replaces Redis with Valkey for Rspamd, removes the Xapian FTS plugin, and reworks the Postfix LDAP configuration (_renamed ENV, no default query filters_). Review the breaking changes below before upgrading, especially when using `ACCOUNT_PROVISIONER=LDAP`, `ENABLE_RSPAMD_REDIS`, or Rspamd DKIM keys created by `setup config dkim`.

### Breaking

- **Dovecot**
  - The `dovecot-fts-xapian` plugin is no longer included in the image. Existing users must remove their Xapian configuration and migrate to Flatcurve; existing `xapian-indexes` cannot be reused by Flatcurve ([#4786](https://github.com/docker-mailserver/docker-mailserver/pull/4786))
- **LDAP** ([#3524](https://github.com/docker-mailserver/docker-mailserver/pull/3524))
  - The Postfix LDAP configs are now generated at startup to `/etc/postfix/ldap/{users,groups,aliases,domains,senders}.cf` (previously `/etc/postfix/ldap-*.cf`). Custom configs `ldap-*.cf` in the DMS config volume are merged into them instead of replacing them, and `ldap-senders.cf` is now supported too.
  - `LDAP_QUERY_FILTER_{USER,GROUP,ALIAS,DOMAIN,SENDERS}` have been renamed to `POSTFIX_{USERS,GROUPS,ALIASES,DOMAINS,SENDERS}_QUERY_FILTER`. Any other Postfix LDAP table setting can be set per lookup table via `POSTFIX_<KIND>_<SETTING>` (_e.g. `POSTFIX_GROUPS_LEAF_RESULT_ATTRIBUTE`_).
  - There are no default query filters (_or placeholder values for `LDAP_SERVER_HOST` etc._) anymore. A lookup table without a `query_filter` is disabled.
- **Rspamd**
  - Redis has been replaced by Valkey ([#4001](https://github.com/docker-mailserver/docker-mailserver/issues/4001), [#4808](https://github.com/docker-mailserver/docker-mailserver/pull/4808)). `ENABLE_RSPAMD_REDIS` has been renamed to `ENABLE_RSPAMD_VALKEY`, the `rspamd-redis` service to `rspamd-valkey`, and the config file is now `/etc/valkey/valkey.conf`. Existing state in `/var/mail-state/lib-redis` from Redis 7.2 or older (DMS v15 or older) is moved to `/var/mail-state/lib-valkey` automatically. State from DMS v16 (Redis 8, RDB format 12) cannot be loaded by Valkey: it is kept untouched in `lib-redis`, Valkey starts empty, and Rspamd data such as Bayes must be relearned.
  - `setup config dkim` now writes keys as `<domain>-<selector>.private` (previously `<keytype>-<keysize>-<selector>-<domain>.private.txt`). The default `dkim_signing.conf` uses a `$domain-$selector` path template with `try_fallback = true`, so multiple domains share one config. Existing `dkim_signing.conf` files are not overwritten. Rename keys to the new layout if you regenerate them (OpenDKIM: `opendkim/keys/<domain>/<selector>.private` → `rspamd/dkim/<domain>-<selector>.private`). ([#4653](https://github.com/docker-mailserver/docker-mailserver/pull/4653))
  - `setup config dkim` writes a persisted `dkim_selectors.map` for custom selectors. Documentation covers multi-domain setup, OpenDKIM migration, and Ed25519 + RSA fallback (distinct selectors plus a `selectors` array). ([#4653](https://github.com/docker-mailserver/docker-mailserver/pull/4653))

### Added

- **Fail2Ban**
  - `setup fail2ban ignore <IP>` and `setup fail2ban consider <IP>` add an IP address or CIDR range to the ignore list of all jails or remove it again, and `setup fail2ban status` lists the ignored addresses of each jail ([#4828](https://github.com/docker-mailserver/docker-mailserver/pull/4828))
- **Getmail**
  - `GETMAIL_PARALLEL` runs one getmail service per config, and `GETMAIL_IDLE` enables IMAP IDLE for selected (or all) IMAP configs ([#4675](https://github.com/docker-mailserver/docker-mailserver/pull/4675))

### Updated

- **Swaks**
  - Swaks is now installed from the Debian package (same upstream version, `20240103.0`) instead of from a GitHub release download ([#4837](https://github.com/docker-mailserver/docker-mailserver/pull/4837)).
- **Rspamd**
  - Rspamd is pinned to 4.1.5, the version in Debian testing (forky), and installed from a checksum-verified `.deb` instead of the Rspamd apt repo. System package updates and image rebuilds no longer change the Rspamd version. To update it, change `RSPAMD_VERSION` and the checksums in `target/scripts/build/packages.sh` ([#4836](https://github.com/docker-mailserver/docker-mailserver/pull/4836)).

### Fixed

- **ClamAV**
  - `freshclam` now runs every 6 hours at a minute and hour offset chosen randomly at container startup, instead of at minute 0 of 00/06/12/18. The fixed schedule sent every DMS instance to the ClamAV CDN at the same moment, which got them rate limited (HTTP 429) ([#4824](https://github.com/docker-mailserver/docker-mailserver/pull/4824))
- **setup**
  - `setup.sh email list` works again when no DMS container is running, by defaulting to `ACCOUNT_PROVISIONER=FILE` ([#4812](https://github.com/docker-mailserver/docker-mailserver/issues/4812), [#4816](https://github.com/docker-mailserver/docker-mailserver/pull/4816))
- **Dovecot**
  - The `stats` service is no longer disabled: `/etc/dovecot/conf.d/60-stats.conf` was removed and `stats_writer_socket_path` is no longer emptied, so Dovecot's upstream defaults apply and `doveadm stats dump` / metrics work without overrides. `user-patches.sh` workarounds that delete `60-stats.conf` should use `rm -f` ([#4387](https://github.com/docker-mailserver/docker-mailserver/issues/4387), [#4807](https://github.com/docker-mailserver/docker-mailserver/pull/4807))
  - Custom image builds with `DOVECOT_COMMUNITY_REPO=1` work again: the build no longer fails on the missing `90-fts-flatcurve.conf`, the Dovecot CE packages now use the config files from Debian's packages (_the CE layout left LMTP disabled, so mail was not delivered_), and `ssl-cert` is installed explicitly for the default snakeoil cert ([#4834](https://github.com/docker-mailserver/docker-mailserver/pull/4834))
  - `mail_attachment_detection_options` is now explicitly empty, so builds with Dovecot 2.4.2+ (_`DOVECOT_COMMUNITY_REPO=1`_) behave the same as builds with Debian's 2.4.1. Dovecot 2.4.2 changed the default to `add-flags` for maildir, which adds `$HasAttachment` / `$HasNoAttachment` keywords and stores new mail in `cur/` instead of `new/`. To use the feature, set it in `dovecot.cf` ([#4834](https://github.com/docker-mailserver/docker-mailserver/pull/4834))
- **LDAP**
  - ENV overrides for the Postfix and Dovecot LDAP configs now correctly handle values containing `#`, a trailing `=` (_e.g. base64 padded passwords_) or regex tokens. The original white-space between key and value is now retained ([#3526](https://github.com/docker-mailserver/docker-mailserver/pull/3526))
  - Postfix LDAP lookup tables that are not needed are no longer always configured, they are disabled by not setting their query filter ([#3519](https://github.com/docker-mailserver/docker-mailserver/issues/3519), [#3524](https://github.com/docker-mailserver/docker-mailserver/pull/3524))
- **TLS**
  - Certificate changes detected at runtime no longer reset `TLS_LEVEL` ciphers and protocols, which discarded user overrides such as `postfix-main.cf` or `user-patches.sh` ([#4800](https://github.com/docker-mailserver/docker-mailserver/issues/4800), [#4806](https://github.com/docker-mailserver/docker-mailserver/pull/4806))

### Documentation

- Added a community guide for enabling Dovecot 2.4 mailbox compression ([#4578](https://github.com/docker-mailserver/docker-mailserver/pull/4578))
- The Solr FTS example is pinned to `solr:10.0`, explicitly starts Solr in user-managed mode, and no longer includes the attachment text extraction example ([#4787](https://github.com/docker-mailserver/docker-mailserver/pull/4787))

### CI

- A daily workflow rebuilds the newest release of each supported major version when its published image has package updates pending, and republishes its `X.Y.Z`, `X.Y` and `X` tags (and `latest` for the newest release), plus an immutable `X.Y.Z-rN` tag for rollbacks ([#4833](https://github.com/docker-mailserver/docker-mailserver/pull/4833), [#4839](https://github.com/docker-mailserver/docker-mailserver/pull/4839))
- Moved `setup_cli.bats` to the serial test suite to prevent `setup.sh` from racing with teardown of another DMS test container ([#4701](https://github.com/docker-mailserver/docker-mailserver/issues/4701), [#4785](https://github.com/docker-mailserver/docker-mailserver/pull/4785))
- Excluded `saslauthd` from the process kill/restart assertion because its forked parent process is not reliably reaped by the test ([#4785](https://github.com/docker-mailserver/docker-mailserver/pull/4785))

## [v16.0.1](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v16.0.1)

### Added

- **Dovecot**
  - `dovecot-solr` is included by default again; using it is optional and requires manual configuration by the user (consult the documentation) ([#4782](https://github.com/docker-mailserver/docker-mailserver/pull/4782))

### Fixed

- **Dovecot**
  - `ENABLE_QUOTAS=1` no longer rejects aliases that forward to external addresses. Restored the `quota_status_*` responses dropped during the Dovecot 2.3 to 2.4 migration ([#4769](https://github.com/docker-mailserver/docker-mailserver/pull/4769), [#4767](https://github.com/docker-mailserver/docker-mailserver/issues/4767))
  - LDAP `DOVECOT_PASS_ATTRS`, `DOVECOT_USER_ATTRS`, and `DOVECOT_AUTH_BIND` now configure Dovecot 2.4 LDAP fields and authentication binds correctly ([#4770](https://github.com/docker-mailserver/docker-mailserver/pull/4770), [#4777](https://github.com/docker-mailserver/docker-mailserver/issues/4777))
- **Internal**
  - `/var/mail` permission repair now runs `chown -R` only on paths `find` reports as mismatched (within `-maxdepth 3`), instead of `chown -R` on the entire tree. Account creation sets ownership on the new mailbox directory (`mail_path`) so change detection no longer needs to scan `/var/mail` ([#4696](https://github.com/docker-mailserver/docker-mailserver/pull/4696), [#4112](https://github.com/docker-mailserver/docker-mailserver/issues/4112))
- **Documentation**
  - Revised the FTS documentation for Dovecot 2.4 (Solr 10.x, Flatcurve, and Xapian) ([#4773](https://github.com/docker-mailserver/docker-mailserver/pull/4773), [#4783](https://github.com/docker-mailserver/docker-mailserver/pull/4783))
  - Updated mail-crypt documentation for Dovecot 2.4 ([#4764](https://github.com/docker-mailserver/docker-mailserver/pull/4764))

## [v16.0.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v16.0.0)

> [!note]
>
> This release updates the base image from Debian 12 to Debian 13 (Dovecot 2.3 → 2.4). Review custom Dovecot and LDAP config before upgrading. A file at `/tmp/docker-mailserver/dhparams.pem` is no longer applied.

### Breaking

- **Environment Variables:**
  - `SA_SPAM_SUBJECT` is no longer accepted. Use `SPAM_SUBJECT` instead.

### Updated

- **Base Image**
  - the base image has been updated from Debian 12 to Debian 13 ([#4536](https://github.com/docker-mailserver/docker-mailserver/pull/4536))
- **Documentation:**
  - The maintenance page (covering `watchtower` guidance) was revised and migrated to direct users to the maintained community fork [`nicholas-fedor/watchtower`](https://github.com/nicholas-fedor/watchtower) ([#4641](https://github.com/docker-mailserver/docker-mailserver/pull/4641))
  - Clarified summary of `postfix-master.cf` file ([#4727](https://github.com/docker-mailserver/docker-mailserver/pull/4727))
  - Docs builder image `mkdocs-material` updated from `9.6` to `9.7` ([#4757](https://github.com/docker-mailserver/docker-mailserver/pull/4757))
- **Internal:**
  - Aligning with the change in upstream Debian, APT package repositories added by DMS have migrated the format from `.list` to `.sources` ([DEB822](https://repolib.readthedocs.io/en/latest/deb822-format.html)) ([#4556](https://github.com/docker-mailserver/docker-mailserver/pull/4556))
  - Third-party sourced CLI tools updated ([#4557](https://github.com/docker-mailserver/docker-mailserver/pull/4557)):
    - `jaq` from `2.1.0` to [`3.1.1`](https://github.com/01mf02/jaq/releases/tag/v3.1.1)
    - `step` CLI from `0.28.2` to [`0.30.6`](https://github.com/smallstep/cli/releases/tag/v0.30.6)
  - DMS logs now all output to STDERR (formerly only warning/error logs) ([#4586](https://github.com/docker-mailserver/docker-mailserver/pull/4586))
- **Dovecot**
  - Upgraded from 2.3 to 2.4. Custom `dovecot.cf` using 2.3 syntax will not load ([#4536](https://github.com/docker-mailserver/docker-mailserver/pull/4536))
  - `dovecot-flatcurve` is now installed ([#4759](https://github.com/docker-mailserver/docker-mailserver/pull/4759))
  - Quota grace remains 10% of each mailbox. Dovecot 2.4 `quota_storage_grace` is a size (not a percentage), so per-user quotas now set it explicitly
  - LDAP: `mailStorageDirectory` is now a filesystem path only (drop the `maildir:` prefix); Dovecot maps it to `mail_path` instead of `mail`
  - Updated the FTS plugin Xapian from `1.9` to [`1.9.1`](https://github.com/grosjo/fts-xapian/releases/tag/1.9.1) which adds Dovecot 2.4 compatibility ([#4557](https://github.com/docker-mailserver/docker-mailserver/pull/4557))
- **Postfix**
  - Replaced `disable_dns_lookups` with `smtp_dns_support_level` in Amavis configuration ([#4568](https://github.com/docker-mailserver/docker-mailserver/pull/4568))
- **Fail2Ban**
  - Fail2Ban (`1.1.0` => [`1.1.1`](https://github.com/fail2ban/fail2ban/releases/tag/1.1.1)). The Postfix and Dovecot jails are pinned to the file backend because Debian paths now default to the systemd journal ([#4755](https://github.com/docker-mailserver/docker-mailserver/pull/4755)).

### Fixed

- **Dovecot:**
  - The passwd-file `home:default` fallback now uses `%{user | username}` (local-part) so it matches `mail_home` / `mail_path` ([#4744](https://github.com/docker-mailserver/docker-mailserver/issues/4744))
  - `auth_username_format` in the passwd-file and master passdbs now uses Dovecot's documented default `%{user | lower}` ([#4744](https://github.com/docker-mailserver/docker-mailserver/issues/4744))
- **Rspamd:**
  - Configuration changes now trigger a service reload instead of a restart ([#4632](https://github.com/docker-mailserver/docker-mailserver/pull/4632))
  - `expand_keys = true` has been removed from the Redis configuration ([#4689](https://github.com/docker-mailserver/docker-mailserver/pull/4689))
- **OpenDKIM:**
  - The `OmitHeaders` setting no longer ends with a stray `<Paste>` string. The final entry parsed as a header named `DKIM-Signature<Paste>`, so `DKIM-Signature` was never actually omitted ([#4750](https://github.com/docker-mailserver/docker-mailserver/issues/4750))
- **Internal:**
  - `ENABLE_QUOTAS=1` - When an alias has multiple addresses, the first local mailbox address found will be used for the Dovecot dummy account workaround ([#4581](https://github.com/docker-mailserver/docker-mailserver/pull/4581))
  - Change Detection service - Added support for responding to updated DMS config (_Rspamd and TLS certificates_) to `ACCOUNT_PROVISIONER=LDAP` ([#4627](https://github.com/docker-mailserver/docker-mailserver/pull/4627))
  - The `Dockerfile` has changed the source of `dovecot-fts-xapian` package from the [upstream Github repo source](https://github.com/grosjo/fts-xapian) (_which is presently unaccessible_) to instead use the [Debian package source files](https://deb.debian.org/debian/pool/main/d/dovecot-fts-xapian/) ([#4700](https://github.com/docker-mailserver/docker-mailserver/pull/4700))
  - Added the command `dms-healthcheck` to ease implementing a healthcheck for services enabled in DMS. ([#4706](https://github.com/docker-mailserver/docker-mailserver/pull/4706))
    - Includes a default [`HEALTHCHECK`](https://docs.docker.com/reference/dockerfile/#healthcheck) in the `Dockerfile` for container runtimes that support it.
    - Runtimes like k8s or podman must configure a healthcheck explicitly. The DMS Helm chart (`docker-mailserver-helm`) will be [updated to use `dms-healthcheck`](https://github.com/docker-mailserver/docker-mailserver-helm/pull/135).
- **Tests:**
  - Make the helper method `_get_container_ip()` compatible with Docker 29 ([#4606](https://github.com/docker-mailserver/docker-mailserver/pull/4606))
  - Wait for Dovecot and an empty Postfix queue in `special_use_folders.bats` before asserting delivery ([#4562](https://github.com/docker-mailserver/docker-mailserver/pull/4562))
- **Pflogsumm:**
  - Fix wrong daily reporting when mail log retention is greater than one year ([#4709](https://github.com/docker-mailserver/docker-mailserver/pull/4709), [#4722](https://github.com/docker-mailserver/docker-mailserver/pull/4722))

### Removed

- **TLS:**
  - Removed the bundled RFC 7919 `ffdhe4096` DH parameters and the `/tmp/docker-mailserver/dhparams.pem` override. Postfix `smtpd_tls_dh1024_param_file` and Dovecot `ssl_server_dh_file` are unset; a `dhparams.pem` file is ignored without a warning. DHE cipher suites are no longer offered on the authenticated ports (587/465, 143/993, 110/995) for Postfix or Dovecot; port 25 is unchanged. [Restore DHE via config overrides](https://docker-mailserver.github.io/docker-mailserver/v16.0/config/security/ssl/#using-custom-dh-parameters) ([#4562](https://github.com/docker-mailserver/docker-mailserver/pull/4562), [#4538](https://github.com/docker-mailserver/docker-mailserver/issues/4538))
- **SpamAssassin:**
  - Removed Pyzor + Razor due to maintenance concerns. From observations it is unlikely to have any notable regression ([#4548](https://github.com/docker-mailserver/docker-mailserver/pull/4548))

### CI

- Improved GitHub Actions caching ([#4753](https://github.com/docker-mailserver/docker-mailserver/pull/4753))

## [v15.1.0](https://github.com/docker-mailserver/docker-mailserver/compare/v15.1.0...HEAD)

> [!NOTE]
>
> This release is the last release before we start with breaking changes for the transition to Debian 13.

### Added

- **Environment Variables:**
  - [ENV can be declared with a `__FILE` suffix](https://docker-mailserver.github.io/docker-mailserver/v15.1/config/environment/) to read a value from a file during initial DMS setup scripts ([#4359](https://github.com/docker-mailserver/docker-mailserver/pull/4359))
  - Improved docs for the ENV `OVERRIDE_HOSTNAME` ([#4492](https://github.com/docker-mailserver/docker-mailserver/pull/4492))
- **Internal:**
  - [`DMS_CONFIG_POLL`](https://docker-mailserver.github.io/docker-mailserver/v15.1/config/environment/#dms_config_poll) supports adjusting the polling rate (seconds) for the change detection service `check-for-changes.sh` ([#4450](https://github.com/docker-mailserver/docker-mailserver/pull/4450))

### Fixes

- **DKIM**
  - `setup config dkim domain subdomain.example.com` no longer throws an error if the owner of config/opendkim/keys does not exist in the container ([#4517](https://github.com/docker-mailserver/docker-mailserver/pull/4517))
- **Fail2Ban**
  - Configure logrotate only when Fail2Ban is enabled ([#4493](https://github.com/docker-mailserver/docker-mailserver/pull/4523))
- **Internal:**
  - The DMS _Config Volume_ (`/tmp/docker-mailserver`) will now ensure it's file tree is accessible for services when the volume was created with missing executable bit ([#4487](https://github.com/docker-mailserver/docker-mailserver/pull/4487))
  - Removed the build-time hostname workaround for Postfix as Debian has since patched their post-install script ([#4493](https://github.com/docker-mailserver/docker-mailserver/pull/4493))
  - Fixed various typos across codebase ([#4552](https://github.com/docker-mailserver/docker-mailserver/pull/4552))

### Updates

- **Documentation:**
  - Added a compatibility note for a Dovecot + Solr 9.8 breaking change ([#4433](https://github.com/docker-mailserver/docker-mailserver/pull/4433))
  - Updated the Podman documentation with deprecation warnings and up-to-date technologies such as rootless Quadlets and Pasta networking ([#4183](https://github.com/docker-mailserver/docker-mailserver/pull/4183))
  - `setup config dkim` (rspamd) - Corrected the expected path for the generated `dkim_signing.conf` file is now found in the DMS config volume ([#4521](https://github.com/docker-mailserver/docker-mailserver/issues/4521))
- **Internal:**
  - Refactored `setup config dkim` (`open-dkim`) ([#4375](https://github.com/docker-mailserver/docker-mailserver/pull/4375))
  - `setup email list` and the default `ENABLE_QUOTAS=1` ENV now better communicates when config is incompatible ([#4453](https://github.com/docker-mailserver/docker-mailserver/pull/4453))

### Removed

- **Fail2Ban**
  - Removed `postfix-sasl` jail by default as it is covered by `postfix[mode=extra]` already ([#4535](https://github.com/docker-mailserver/docker-mailserver/pull/4535))

## [v15.0.2](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v15.0.2)

### Fixes

- **Postfix**
  - Avoid modifying the message body when filtering sender headers. This regression was introduced from [#4120](https://github.com/docker-mailserver/docker-mailserver/pull/4120) as part of DMS v15.0.0 ([#4429](https://github.com/docker-mailserver/docker-mailserver/pull/4429))

## [v15.0.1](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v15.0.1)

### Added

- **Internal:**
  - Added the Smallstep `step` CLI command for future internal usage ([#4376](https://github.com/docker-mailserver/docker-mailserver/pull/4376))

### Fixes

- **Postfix:**
  - `setup email restrict` generated configs now only prepend to `dms_smtpd_sender_restrictions` ([#4379](https://github.com/docker-mailserver/docker-mailserver/pull/4379))
- **Rspamd:**
  - Change detection support now monitors all files found within the DMS _Config Volume_ Rspamd directory ([#4418](https://github.com/docker-mailserver/docker-mailserver/pull/4418))
- **Internal:**
  - A permissions fix for `/var/log/mail` that was [added in DMS v15]((https://github.com/docker-mailserver/docker-mailserver/pull/4374)) no longer encounters an error when no log files are present during a container restart, such as with a `tmpfs` volume mount ([#4391](https://github.com/docker-mailserver/docker-mailserver/pull/4391))
  - The DMS _State Volume_ (`/var/mail-state`) will now ensure it's file tree is accessible for services when the volume was created with missing executable bit ([#4420](https://github.com/docker-mailserver/docker-mailserver/pull/4420))
  - The DMS _Config Volume_ (`/tmp/docker-mailserver`) now correctly updates permissions on container restarts ([#4417](https://github.com/docker-mailserver/docker-mailserver/pull/4417))

### Updates

- **Internal:**
  - Minor improvements to `_install_utils()` in `packages.sh` ([#4376](https://github.com/docker-mailserver/docker-mailserver/pull/4376))

## [v15.0.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v15.0.0)

### Breaking

- **saslauthd** mechanism support via ENV `SASLAUTHD_MECHANISMS` with `pam`, `shadow`, `mysql` values has been removed. Only `ldap` and `rimap` remain supported ([#4259](https://github.com/docker-mailserver/docker-mailserver/pull/4259))
- **getmail6** has been refactored: ([#4156](https://github.com/docker-mailserver/docker-mailserver/pull/4156))
  - The [DMS config volume](https://docker-mailserver.github.io/docker-mailserver/v15.0/config/advanced/optional-config/#volumes) now has support for `getmailrc_general.cf` for overriding [common default settings](https://docker-mailserver.github.io/docker-mailserver/v15.0/config/advanced/mail-getmail/#common-options). If you previously mounted this config file directly to `/etc/getmailrc_general` you should switch to our config volume support.
  - Generated getmail configuration files no longer set the `message_log` option. Instead of individual log files per config, the [default base settings DMS configures](https://github.com/docker-mailserver/docker-mailserver/tree/v15.0.0/target/getmail/getmailrc_general) now enables `message_log_syslog`. This aligns with how other services in DMS log to syslog where it is captured in `mail.log`.
  - Getmail configurations have changed location from the base of the DMS Config Volume, to the `getmail/` subdirectory. Any existing configurations **must be migrated manually.**
  - **DMS v14 mistakenly** relocated the _getmail state directory_ to the _DMS Config Volume_ as a `getmail/` subdirectory.
    - This has been corrected to `/var/lib/getmail` (_if you have mounted a DMS State Volume to `/var/mail-state`, `/var/lib/getmail` will be symlinked to `/var/mail-state/lib-getmail`_).
    - To preserve this state when upgrading to DMS v15, **you must manually migrate `getmail/` from the _DMS Config Volume_ to `lib-getmail/` in the _DMS State Volume_.**
  - `setup email delete <EMAIL ADDRESS>` now requires explicit confirmation if the mailbox data should be deleted ([#4365](https://github.com/docker-mailserver/docker-mailserver/pull/4365)).
- **Rspamd:** Removed deprecated file path check (_DMS config volume: `./rspamd-modules.conf` => `./rspamd/custom-commands.conf`_) ([#4373](https://github.com/docker-mailserver/docker-mailserver/pull/4373))

### Added

- **Internal:**
  - Add password confirmation to several `setup` CLI subcommands ([#4072](https://github.com/docker-mailserver/docker-mailserver/pull/4072))
  - Added a `debug getmail` subcommand to `setup` ([#4346](https://github.com/docker-mailserver/docker-mailserver/pull/4346))

### Updates

- **Internal:**
  - **Removed `VERSION` file** from the repo. Releases of DMS prior to v13 (Nov 2023) would check this to detect new releases ([#3677](https://github.com/docker-mailserver/docker-mailserver/issues/3677), [#4321](https://github.com/docker-mailserver/docker-mailserver/pull/4321))
  - During image build, ensure a secure connection when downloading the `fail2ban` package ([#4080](https://github.com/docker-mailserver/docker-mailserver/pull/4080))
- **Documentation:**
  - Account Management and Authentication pages have been rewritten and better organized ([#4122](https://github.com/docker-mailserver/docker-mailserver/pull/4122))
  - Add a caveat for `DMS_VMAIL_UID` not being compatible with `0` / root ([#4143](https://github.com/docker-mailserver/docker-mailserver/pull/4143))
- **Getmail:** ([#4156](https://github.com/docker-mailserver/docker-mailserver/pull/4156))
  - Added `getmail` as a new service for `supervisor` to manage, replacing cron for periodic polling.
  - IMAP/POP3 example configs added to our [`config-examples`](https://github.com/docker-mailserver/docker-mailserver/tree/v15.0.0/config-examples/getmail).
  - ENV [`GETMAIL_POLL`](https://docker-mailserver.github.io/docker-mailserver/v15.0/config/environment/#getmail_poll) now supports values above 30 minutes.
- **Postfix:**
  - By default opt-out from _Microsoft reactions_ for outbound mail ([#4120](https://github.com/docker-mailserver/docker-mailserver/pull/4120))
- **Rspamd:**
  - Updated GTube settings and tests ([#4191](https://github.com/docker-mailserver/docker-mailserver/pull/4191))
- Updated externally installed software ([#4357](https://github.com/docker-mailserver/docker-mailserver/pull/4357)):
  - `DOVECOT_COMMUNITY_REPO=1` custom image build ARG now supports the latest Dovecot [`2.4.x`](https://github.com/dovecot/core/releases/tag/2.4.0) (_DMS provides Dovecot `2.3.19` by default_)
  - Dovecot FTS Xapian module (`1.7.12` => [`1.9.0`](https://github.com/grosjo/fts-xapian/releases/tag/1.9))
  - `jaq` (`1.3.0` => [`2.1.0`](https://github.com/01mf02/jaq/releases/tag/v2.1.0))
  - Fail2Ban (`1.0.2-2` => [`1.1.0`](https://github.com/fail2ban/fail2ban/releases/tag/1.1.0)) ([#4045](https://github.com/docker-mailserver/docker-mailserver/pull/4045))
  - Rspamd (`3.8.4` => [`3.11.0`](https://github.com/rspamd/rspamd/releases/tag/3.11.0)) - Implicitly upgraded during image build, as the third-party repo lacks version pinning support.

### Fixes

- **Dovecot:**
  - The logwatch `ignore.conf` now also excludes Xapian messages about pending documents ([#4060](https://github.com/docker-mailserver/docker-mailserver/pull/4060))
  - `dovecot-fts-xapian` plugin was updated, fixing a regression with indexing ([#4095](https://github.com/docker-mailserver/docker-mailserver/pull/4095))
  - The "dummy account" workaround for _Dovecot Quota_ feature support no longer treats the alias as a regex when checking the Dovecot UserDB ([#4222](https://github.com/docker-mailserver/docker-mailserver/pull/4222))
- **LDAP:**
  - Correctly apply a compatibility fix for OAuth2 introduced in DMS `v13.3.1` which had not been applied to the actual LDAP config changes ([#4175](https://github.com/docker-mailserver/docker-mailserver/pull/4175))
- **Internal:**
  - The main `mail.log` (_which is piped to stdout via `tail`_) now correctly begins from the first log line of the active container run. Previously some daemon logs and potential warnings/errors were omitted ([#4146](https://github.com/docker-mailserver/docker-mailserver/pull/4146))
  - `start-mailserver.sh` removed unused `shopt -s inherit_errexit` ([#4161](https://github.com/docker-mailserver/docker-mailserver/pull/4161))
  - Fixed a regression introduced in DMS v14 where `postfix-main.cf` appended `stderr` output into `/etc/postfix/main.cf`, causing Postfix startup to fail ([#4147](https://github.com/docker-mailserver/docker-mailserver/pull/4147))
  - Fixed a regression introduced in DMS v14 to better support running `start-mailserver.sh` with container restarts, which now only skip calling `_setup()` ([#4323](https://github.com/docker-mailserver/docker-mailserver/pull/4323#issuecomment-2629559254), [#4374](https://github.com/docker-mailserver/docker-mailserver/pull/4374))
  - The command `swaks --help` is now functional ([#4282](https://github.com/docker-mailserver/docker-mailserver/pull/4282))
- **Rspamd:**
  - DKIM private key path checking is now performed only on paths that do not contain `$` ([#4201](https://github.com/docker-mailserver/docker-mailserver/pull/4201))

### CI

- Removed `CONTRIBUTORS.md`, `.all-contributorsrc`, and workflow ([#4141](https://github.com/docker-mailserver/docker-mailserver/pull/4141))
- Refactored the workflows to be more secure for generating documentation previews on PRs ([#4267](https://github.com/docker-mailserver/docker-mailserver/pull/4267), [#4264](https://github.com/docker-mailserver/docker-mailserver/pull/4264), [#4262](https://github.com/docker-mailserver/docker-mailserver/pull/4262), [#4247](https://github.com/docker-mailserver/docker-mailserver/pull/4247), [#4244](https://github.com/docker-mailserver/docker-mailserver/pull/4244))

## [v14.0.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v14.0.0)

The most noteworthy change of this release is the update of the container's base image from Debian 11 ("Bullseye") to Debian 12 ("Bookworm"). This update alone involves breaking changes and requires a careful update!

### Breaking

- **Updated base image to Debian 12** ([#3403](https://github.com/docker-mailserver/docker-mailserver/pull/3403))
  - Changed the default of `DOVECOT_COMMUNITY_REPO` to `0` (disabled) - the Dovecot community repo will (for now) not be the default when building the DMS.
    - While Debian 12 (Bookworm) was released in June 2023 and the latest Dovecot `2.3.21` in Sep 2023, as of Jan 2024 there is no [Dovecot community repo available for Debian 12](https://repo.dovecot.org).
    - This results in the Dovecot version being downgraded from `2.3.21` (DMS v13.3) to `2.3.19`, which [may affect functionality when you've explicitly configured for these features](https://github.com/dovecot/core/blob/30cde20f63650d8dcc4c7ad45418986f03159946/NEWS#L1-L158):
      - OAuth2 (_mostly regarding JWT usage, or POST requests (`introspection_mode = post`) with `client_id` + `client_secret`_).
      - Lua HTTP client (_DNS related_).
  - Updated packages. For an overview, [we have a review comment on the PR that introduces Debian 12](https://github.com/docker-mailserver/docker-mailserver/pull/3403#issuecomment-1694563615)
    - Notable major version bump: `openssl 3`, `clamav 1`, `spamassassin 4`, `redis-server 7`.
    - Notable minor version bump: `postfix 3.5.23 => 3.7.9`
    - Notable minor version bump + downgrade: `dovecot 2.3.13 => 2.3.19` (_Previous release provided `2.3.21` via community repo, `2.3.19` is now the default_)
  - Updates to `packages.sh`:
    - Removed custom installations of Fail2Ban, getmail6 and Rspamd
    - Updated packages lists and added comments for maintainability
- OpenDMARC upgrade: `v1.4.0` => `v1.4.2` ([#3841](https://github.com/docker-mailserver/docker-mailserver/pull/3841))
  - Previous versions of OpenDMARC would place incoming mail from domains announcing `p=quarantine` (_that fail the DMARC check_) into the [Postfix "hold" queue](https://www.postfix.org/QSHAPE_README.html#hold_queue) until administrative intervention.
  - [OpenDMARC v1.4.2 has disabled that feature by default](https://github.com/trusteddomainproject/OpenDMARC/issues/105), but it can be enabled again by adding the setting `HoldQuarantinedMessages true` to [`/etc/opendmarc.conf`](https://github.com/docker-mailserver/docker-mailserver/blob/v13.3.1/target/opendmarc/opendmarc.conf) (_provided from DMS_).
    - [Our `user-patches.sh` feature](https://docker-mailserver.github.io/docker-mailserver/latest/config/advanced/override-defaults/user-patches/) provides a convenient approach to updating that config file.
    - Please let us know if you disagree with the upstream default being carried with DMS, or the value of providing alternative configuration support within DMS.
- **Postfix:**
  - Postfix upgrade from 3.5 to 3.7 ([#3403](https://github.com/docker-mailserver/docker-mailserver/pull/3403))
    - `compatibility_level` was raised from `2` to `3.6`
    - Postfix has deprecated the usage of `whitelist` / `blacklist` in config parameters and logging in favor of `allowlist` / `denylist` and similar variations. ([#3403](https://github.com/docker-mailserver/docker-mailserver/pull/3403/files#r1306356328))
      - This [may affect monitoring / analysis of logs output from Postfix](https://www.postfix.org/COMPATIBILITY_README.html#respectful_logging) that expects to match patterns on the prior terminology used.
      - DMS `main.cf` has renamed `postscreen_dnsbl_whitelist_threshold` to `postscreen_dnsbl_allowlist_threshold` as part of this change.
    - `smtpd_relay_restrictions` (relay policy) is now evaluated after `smtpd_recipient_restrictions` (spam policy). Previously it was evaluated before `smtpd_recipient_restrictions`. Mail to be relayed via DMS must now pass through the spam policy first.
    - The TLS fingerprint policy has changed the default from MD5 to SHA256 (_DMS does not modify this Postfix parameter, but may affect any user customizations that do_).
- **Dovecot**
  - The "Junk" mailbox (folder) is now referenced by it's [special-use flag `\Junk`](https://docker-mailserver.github.io/docker-mailserver/v13.3/examples/use-cases/imap-folders/) instead of an explicit mailbox. ([#3925](https://github.com/docker-mailserver/docker-mailserver/pull/3925))
    - This provides compatibility for the Junk mailbox when it's folder name differs (_eg: Renamed to "Spam"_).
    - Potential breakage if your deployment modifies our `spam_to_junk.sieve` sieve script (_which is created during container startup when ENV `MOVE_SPAM_TO_JUNK=1`_) that handles storing spam mail into a users "Junk" mailbox folder.
  - **Removed support for Solr integration:** ([#4025](https://github.com/docker-mailserver/docker-mailserver/pull/4025))
    - This was a community contributed feature for FTS (Full Text Search), the docs advise using an image that has not been maintained for over 2 years and lacks ARM64 support. Based on user engagement over the years this feature has very niche value to continue to support, thus is being removed.
    - If you use Solr, support can be restored if you're willing to contribute docs for the feature that resolves the concerns raised
- **Log:**
  - The format of DMS specific logs (_from our scripts, not running services_) has been changed. The new format is `<RFC 3339 TIMESTAMP> <LOG LEVEL> <LOG EVENT SRC>: <MESSAGE>` ([#4035](https://github.com/docker-mailserver/docker-mailserver/pull/4035))
- **rsyslog:**
  - Debian 12 adjusted the `rsyslog` configuration for the default file template from `RSYSLOG_TraditionalFileFormat` to `RSYSLOG_FileFormat` (_upstream default since 2012_). This change may affect you if you have any monitoring / analysis of log output (_eg: `mail.log` / `docker logs`_).
    - The two formats are roughly equivalent to [RFC 3164](https://www.rfc-editor.org/rfc/rfc3164)) and [RFC 5424](https://datatracker.ietf.org/doc/html/rfc5424#section-1) respectively.
    - A notable difference is the change to [RFC 3339](https://www.rfc-editor.org/rfc/rfc3339.html#appendix-A) timestamps (_a strict subset of ISO 8601_). The [previous non-standardized timestamp format was defined in RFC 3164](https://www.rfc-editor.org/rfc/rfc3164.html#section-4.1.2) as `Mmm dd hh:mm:ss`.
    - To revert this change you can add `sedfile -i '1i module(load="builtin:omfile" template="RSYSLOG_TraditionalFileFormat")' /etc/rsyslog.conf` via [our `user-patches.sh` feature](https://docker-mailserver.github.io/docker-mailserver/v14.0/config/advanced/override-defaults/user-patches/).
  - Rsyslog now creates fewer log files:
    - The files `/var/log/mail/mail.{info,warn,err}` are no longer created. These files represented `/var/log/mail.log` filtered into separate priority levels. As `/var/log/mail.log` contains all mail related messages, these files (_and their rotated counterparts_) can be deleted safely.
    - `/var/log/messages`, `/var/log/debug` and several other log files not relevant to DMS were configured by default by Debian previously. These are not part of the `/var/log/mail/` volume mount, so should not impact anyone.
- **Features:**
  - The relay host feature was refactored ([#3845](https://github.com/docker-mailserver/docker-mailserver/pull/3845))
    - The only breaking change this should introduce is with the Change Detection service (`check-for-changes.sh`).
    - When credentials are configured for relays, change events that trigger the relayhost logic now reapply the relevant Postfix settings:
      - `smtp_sasl_auth_enable = yes` (_SASL auth to outbound MTA connections is enabled_)
      - `smtp_sasl_security_options = noanonymous` (_credentials are mandatory for outbound mail delivery_)
      - `smtp_tls_security_level = encrypt` (_the outbound MTA connection must always be secure due to credentials sent_)
- **Environment Variables:**
  - `SA_SPAM_SUBJECT` has been renamed into `SPAM_SUBJECT` to become anti-spam service agnostic. ([#3820](https://github.com/docker-mailserver/docker-mailserver/pull/3820))
    - As this functionality is now handled in Dovecot via a Sieve script instead of the respective anti-spam service during Postfix processing, this feature will only apply to mail stored in Dovecot. If you have relied on this feature in a different context, it will no longer be available.
    - Rspamd previously handled this functionality via the `rewrite_subject` action which as now been disabled by default in favor of the new approach with `SPAM_SUBJECT`.
    - `SA_SPAM_SUBJECT` is now deprecated and will log a warning if used. The value is copied as a fallback to `SPAM_SUBJECT`.
    - The default has changed to not prepend any prefix to the subject unless configured to do so. If you relied on the implicit prefix, you will now need to provide one explicitly.
    - `undef` was previously supported as an opt-out with `SA_SPAM_SUBJECT`. This is no longer valid, the equivalent opt-out value is now an empty value (_or rather the omission of this ENV being configured_).
    - The feature to include [`_SCORE_` tag](https://spamassassin.apache.org/full/4.0.x/doc/Mail_SpamAssassin_Conf.html#rewrite_header-subject-from-to-STRING) in your value to be replaced by the associated spam score is no longer available.
- **Supervisord:**
  - `supervisor-app.conf` renamed to `dms-services.conf` ([#3908](https://github.com/docker-mailserver/docker-mailserver/pull/3908))
- **Rspamd:**
  - The Redis history key has been changed in order to not incorporate the hostname of the container (which is desirable in Kubernetes environments) ([#3927](https://github.com/docker-mailserver/docker-mailserver/pull/3927))
- **Account Management:**
  - Addresses (accounts) are now normalized to lowercase automatically and a warning is logged in case uppercase letters are supplied ([#4033](https://github.com/docker-mailserver/docker-mailserver/pull/4033))

### Added

- **Documentation:**
  - A guide for configuring a public server to relay inbound and outbound mail from DMS on a private server ([#3973](https://github.com/docker-mailserver/docker-mailserver/pull/3973))
- **Environment Variables:**
  - `LOGROTATE_COUNT` defines the number of files kept by logrotate ([#3907](https://github.com/docker-mailserver/docker-mailserver/pull/3907))
    - The fail2ban log file is now also taken into account by `LOGROTATE_COUNT` and `LOGROTATE_INTERVAL` ([#3915](https://github.com/docker-mailserver/docker-mailserver/pull/3915), [#3919](https://github.com/docker-mailserver/docker-mailserver/pull/3919))

- **Internal:**
  - Regular container restarts are now better supported. Setup scripts that ran previously will now be skipped ([#3929](https://github.com/docker-mailserver/docker-mailserver/pull/3929))

### Updates

- **Environment Variables:**
  - `ONE_DIR` has been removed (legacy ENV) ([#3840](https://github.com/docker-mailserver/docker-mailserver/pull/3840))
    - It's only functionality remaining was to opt-out of run-time state consolidation with `ONE_DIR=0` (_when a volume was already mounted to `/var/mail-state`_).
- **Internal:**
  - Changed the Postgrey whitelist retrieved during build to  [source directly from Github](https://github.com/schweikert/postgrey/blob/master/postgrey_whitelist_clients) as the list is updated more frequently than the [author publishes at their website](https://postgrey.schweikert.ch) ([#3879](https://github.com/docker-mailserver/docker-mailserver/pull/3879))
  - Enable spamassassin only, when amavis is enabled too. ([#3943](https://github.com/docker-mailserver/docker-mailserver/pull/3943))
- **Tests:**
  - Refactored helper methods for sending e-mails with specific `Message-ID` headers and the helpers for retrieving + filtering logs, which together help isolate logs relevant to specific mail when multiple mails have been processed within a single test. ([#3786](https://github.com/docker-mailserver/docker-mailserver/pull/3786))
- **Rspamd:**
  - The `rewrite_subject` action, is now disabled by default. It has been replaced with the new `SPAM_SUBJECT` environment variable, which implements the functionality via a Sieve script instead which is anti-spam service agnostic ([#3820](https://github.com/docker-mailserver/docker-mailserver/pull/3820))
  - `RSPAMD_NEURAL` was added and is disabled by default. If switched on it will enable the experimental Rspamd "Neural network" module to add a layer of analysis to spam detection ([#3833](https://github.com/docker-mailserver/docker-mailserver/pull/3833))
  - The symbol weights of SPF, DKIM and DMARC have been adjusted again. Fixes a bug and includes more appropriate combinations of symbols ([#3913](https://github.com/docker-mailserver/docker-mailserver/pull/3913), [#3923](https://github.com/docker-mailserver/docker-mailserver/pull/3923))
- **Dovecot:**
  - `logwatch` now filters out non-error logs related to the status of the `index-worker` process for FTS indexing. ([#4012](https://github.com/docker-mailserver/docker-mailserver/pull/4012))
  - updated FTS Xapian from version 1.5.5 to 1.7.12

### Fixes

- DMS config:
  - Files that are parsed line by line are now more robust to parse by detecting and fixing line-endings ([#3819](https://github.com/docker-mailserver/docker-mailserver/pull/3819))
  - The override config `postfix-main.cf` now retains custom parameters intended for use with `postfix-master.cf` ([#3880](https://github.com/docker-mailserver/docker-mailserver/pull/3880))
- Variables related to Rspamd are declared as `readonly`, which would cause warnings in the log when being re-declared; we now guard against this issue ([#3837](https://github.com/docker-mailserver/docker-mailserver/pull/3837))
- Relay host feature refactored ([#3845](https://github.com/docker-mailserver/docker-mailserver/pull/3845))
  - `DEFAULT_RELAY_HOST` ENV can now also use the `RELAY_USER` + `RELAY_PASSWORD` ENV for supplying credentials.
  - `RELAY_HOST` ENV no longer enforces configuring outbound SMTP to require credentials. Like `DEFAULT_RELAY_HOST` it can now configure a relay where credentials are optional.
  - Restarting DMS should not be required when configuring relay hosts without these ENV, but solely via `setup relay ...`, as change detection events now apply relevant Postfix setting changes for supporting credentials too.
- Rspamd configuration: Add a missing comma in `local_networks` so that all internal IP addresses are actually considered as internal ([#3862](https://github.com/docker-mailserver/docker-mailserver/pull/3862))
- Ensure correct SELinux security context labels for files and directories moved to the mail-state volume during setup ([#3890](https://github.com/docker-mailserver/docker-mailserver/pull/3890))
- Use correct environment variable for fetchmail ([#3901](https://github.com/docker-mailserver/docker-mailserver/pull/3901))
- When using `ENABLE_GETMAIL=1` the undocumented internal location `/var/lib/getmail/` usage has been removed. Only the config volume `/tmp/docker-mailserver/getmail/` location is supported when Getmail has not been configured to deliver mail to Dovecot as advised in the DMS docs ([#4018](https://github.com/docker-mailserver/docker-mailserver/pull/4018))
- Dovecot dummy accounts (_virtual alias workaround for dovecot feature `ENABLE_QUOTAS=1`_) now correctly matches the home location of the user for that alias ([#3997](https://github.com/docker-mailserver/docker-mailserver/pull/3997))

## [v13.3.1](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v13.3.1)

### Fixes

- **Dovecot:**
  - Restrict the auth mechanisms for PassDB configs we manage (oauth2, passwd-file, ldap) ([#3812](https://github.com/docker-mailserver/docker-mailserver/pull/3812))
    - Prevents misleading auth failures from attempting to authenticate against a PassDB with incompatible auth mechanisms.
    - When the new OAuth2 feature was enabled, it introduced false-positives with logged auth failures which triggered Fail2Ban to ban the IP.
- **Rspamd:**
  - Ensure correct ownership (`_rspamd:_rspamd`) for the Rspamd DKIM directory + files `/tmp/docker-mailserver/rspamd/dkim/` ([#3813](https://github.com/docker-mailserver/docker-mailserver/pull/3813))

## [v13.3.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v13.3.0)

### Features

- **Authentication with OIDC / OAuth 2.0** 🎉
  - DMS now supports authentication via OAuth2 (_via `XOAUTH2` or `OAUTHBEARER` SASL mechanisms_) from capable services (_like Roundcube_).
    - This does not replace the need for an `ACCOUNT_PROVISIONER` (`FILE` / `LDAP`), which is required for an account to receive or send mail.
    - Successful authentication (_via Dovecot PassDB_) still requires an existing account (_lookup via Dovecot UserDB_).
- **MTA-STS** (_Optional support for mandatory outgoing TLS encryption_)
  - If enabled and the outbound recipient has an MTA-STS policy set, TLS is mandatory for delivering to that recipient.
    - Enable via the ENV `ENABLE_MTA_STS=1`
    - Supported by major email service providers like Gmail, Yahoo and Outlook.

### Added

- **Documentation:**
  - An example for how to bind outbound SMTP connections to a specific network interface ([#3465](https://github.com/docker-mailserver/docker-mailserver/pull/3465))

### Updates

- **Tests:**
  - Revised OAuth2 test ([#3795](https://github.com/docker-mailserver/docker-mailserver/pull/3795))
  - Replace `wc -l` with `grep -c` ([#3752](https://github.com/docker-mailserver/docker-mailserver/pull/3752))
  - Revised testing of service process management (supervisord) to be more robust ([#3780](https://github.com/docker-mailserver/docker-mailserver/pull/3780))
  - Refactored mail sending ([#3747](https://github.com/docker-mailserver/docker-mailserver/pull/3747) & [#3772](https://github.com/docker-mailserver/docker-mailserver/pull/3772)):
    - This change is a follow-up to [#3732](https://github.com/docker-mailserver/docker-mailserver/pull/3732) from DMS v13.2.
    - `swaks` version is now the latest from Github releases instead of the Debian package.
    - `_nc_wrapper`, `_send_mail` and related helpers expect the `.txt` filepath extension again.
    - `sending.bash` helper methods were refactored to better integrate `swaks` and accommodate different usage contexts.
    - `test/files/emails/existing/` files were removed similar to previous removal of SMTP auth files as they became redundant with `swaks`.
- **Internal:**
  - Postfix is now configured with `smtputf8_enable = no` in our default `main.cf` config (_instead of during container startup_). ([#3750](https://github.com/docker-mailserver/docker-mailserver/pull/3750))
- **Rspamd:** ([#3726](https://github.com/docker-mailserver/docker-mailserver/pull/3726)):
  - Symbol scores for SPF, DKIM & DMARC were updated to more closely align with [RFC7489](https://www.rfc-editor.org/rfc/rfc7489#page-24). Please note that complete alignment is undesirable as other symbols may be added as well, which changes the overall score calculation again, see [this issue](https://github.com/docker-mailserver/docker-mailserver/issues/3690#issuecomment-1866871996)
- **Documentation:**
  - Revised the SpamAssassin ENV docs to better communicate configuration and their relation to other ENV settings. ([#3756](https://github.com/docker-mailserver/docker-mailserver/pull/3756))
  - Detailed how mail received is assigned a spam score by Rspamd and processed accordingly ([#3773](https://github.com/docker-mailserver/docker-mailserver/pull/3773))

### Fixes

- **Setup:**
  - `setup` CLI - `setup dkim domain` now creates the keys files with the user owning the key directory ([#3783](https://github.com/docker-mailserver/docker-mailserver/pull/3783))
- **Dovecot:**
  - During container startup for Dovecot Sieve, `.sievec` source files compiled to `.svbin` now have their `mtime` adjusted post setup to ensure it is always older than the associated `.svbin` file. This avoids superfluous error logs for sieve scripts that don't actually need to be compiled again ([#3779](https://github.com/docker-mailserver/docker-mailserver/pull/3779))
- **Internal:**
  - `.gitattributes`: Always use LF line endings on checkout for files with shell script content ([#3755](https://github.com/docker-mailserver/docker-mailserver/pull/3755))
  - Fix missing 'jaq' binary for ARM architecture ([#3766](https://github.com/docker-mailserver/docker-mailserver/pull/3766))

## [v13.2.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v13.2.0)

### Security

DMS is now secured against the [recently published spoofing attack "SMTP Smuggling"](https://www.postfix.org/smtp-smuggling.html) that affected Postfix ([#3727](https://github.com/docker-mailserver/docker-mailserver/pull/3727)):

- Postfix upgraded from `3.5.18` to `3.5.23` which provides the [long-term fix with `smtpd_forbid_bare_newline = yes`](https://www.postfix.org/smtp-smuggling.html#long)
- If you are unable to upgrade to this release of DMS, you may follow [these instructions](https://github.com/docker-mailserver/docker-mailserver/issues/3719#issuecomment-1870865118) for applying the [short-term workaround](https://www.postfix.org/smtp-smuggling.html#short).
- This change should not cause compatibility concerns for legitimate mail clients, however if you use software like `netcat` to send mail to DMS (_like our test-suite previously did_) it may now be rejected (_especially with the the short-term workaround `smtpd_data_restrictions = reject_unauth_pipelining`_).
- **NOTE:** This Postfix update also includes the new parameter [`smtpd_forbid_bare_newline_exclusions`](https://www.postfix.org/postconf.5.html#smtpd_forbid_bare_newline_exclusions) which defaults to `$mynetworks` for excluding trusted mail clients excluded from the restriction.
  - With our default `PERMIT_DOCKER=none` this is not a concern.
  - Presently the Docker daemon config has `user-proxy: true` enabled by default.
    - On a host that can be reached by IPv6, this will route to a DMS IPv4 only container implicitly through the Docker network bridge gateway which rewrites the source address.
    - If your `PERMIT_DOCKER` setting allows that gateway IP, then it is part of `$mynetworks` and this attack would not be prevented from such connections.
    - If this affects your deployment, refer to [our IPv6 docs](https://docker-mailserver.github.io/docker-mailserver/v13.2/config/advanced/ipv6/) for advice on handling IPv6 correctly in Docker. Alternatively [use our `postfix-main.cf`](https://docker-mailserver.github.io/docker-mailserver/v13.2/config/advanced/override-defaults/postfix/) to set `smtpd_forbid_bare_newline_exclusions=` as empty.

### Updates

- The test suite now uses `swaks` instead of `nc`, which has multiple benefits ([#3732](https://github.com/docker-mailserver/docker-mailserver/pull/3732)):
  - `swaks` handles pipelining correctly, hence we can now use `reject_unauth_pipelining` in Postfix's configuration.
  - `swaks` provides better CLI options that make many files superfluous.
  - `swaks` can also replace `openssl s_client` and handles authentication on submission ports better.
- **Postfix:**
  - We now defer rejection from unauthorized pipelining until the SMTP `DATA` command via `smtpd_data_restrictions` (_i.e. at the end of the mail transfer transaction_) ([#3744](https://github.com/docker-mailserver/docker-mailserver/pull/3744))
    - Previously our configuration only handled this during the client and recipient restriction stages. Postfix will flag this activity when encountered, but the rejection now is handled at `DATA` where unauthorized pipelining would have been valid from this point.
    - If you had the Amavis service enabled (default), this restriction was already in place. Otherwise the concerns expressed with `smtpd_data_restrictions = reject_unauth_pipelining` from the security section above apply. We have permitted trusted clients (_`$mynetworks` or authenticated_) to bypass this restriction.

## [v13.1.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v13.1.0)

### Added

- **Dovecot:**
  - ENV `ENABLE_IMAP` ([#3703](https://github.com/docker-mailserver/docker-mailserver/pull/3703))
- **Tests:**
  - You can now use `make run-local-instance` to run a DMS image that was built locally to test changes ([#3663](https://github.com/docker-mailserver/docker-mailserver/pull/3663))
- **Internal:**
  - Log a warning when update-check is enabled, but no stable release image is used ([#3684](https://github.com/docker-mailserver/docker-mailserver/pull/3684))

### Updates

- **Documentation:**
  - Debugging - Raise awareness in the troubleshooting page for a common misconfiguration when deviating from our advice by using a bare domain ([#3680](https://github.com/docker-mailserver/docker-mailserver/pull/3680))
  - Debugging - Raise awareness of temporary downtime during certificate renewal that can cause a failure to deliver local mail ([#3718](https://github.com/docker-mailserver/docker-mailserver/pull/3718))
- **Internal:**
  - Postfix configures `virtual_mailbox_maps` and `virtual_transport` during startup instead of using defaults (configured for Dovecot) via our `main.cf` ([#3681](https://github.com/docker-mailserver/docker-mailserver/pull/3681))
- **Rspamd:**
  - Upgraded to version `3.7.5`. This was previously inconsistent between our AMD64 (`3.5`) and ARM64 (`3.4`) images ([#3686](https://github.com/docker-mailserver/docker-mailserver/pull/3686))

### Fixed

- **Internal:**
  - The container startup welcome log message now references `DMS_RELEASE` ([#3676](https://github.com/docker-mailserver/docker-mailserver/pull/3676))
  - `VERSION` was incremented for prior releases to be notified of the v13.0.1 patch release ([#3676](https://github.com/docker-mailserver/docker-mailserver/pull/3676))
  - `VERSION` is no longer included in the image ([#3711](https://github.com/docker-mailserver/docker-mailserver/pull/3711))
  - Update-check: fix 'read' exit status ([#3688](https://github.com/docker-mailserver/docker-mailserver/pull/3688))
  - `ENABLE_QUOTAS=0` no longer tries to remove non-existent config ([#3715](https://github.com/docker-mailserver/docker-mailserver/pull/3715))
  - The `postgrey` service now writes logs to the supervisor directory like all other services. Previously this was `/var/log/mail/mail.log` ([#3724](https://github.com/docker-mailserver/docker-mailserver/pull/3724))
- **Rspamd:**
  - Switch to official arm64 packages to avoid segfaults ([#3686](https://github.com/docker-mailserver/docker-mailserver/pull/3686))
- **CI / Automation:**
  - The lint workflow can now be manually triggered by maintainers ([#3714]https://github.com/docker-mailserver/docker-mailserver/pull/3714)

## [v13.0.1](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v13.0.1)

This patch release fixes two bugs that Rspamd users encountered with the `v13.0.0` release. Big thanks to the those that helped to identify these issues! ❤️

### Fixed

- **Internal:**
  - The update check service now queries the latest GH release for a version tag (_instead of from a `VERSION` file at the GH repo_). This should provide more reliable update notifications ([#3666](https://github.com/docker-mailserver/docker-mailserver/pull/3666))
- **Rspamd:**
  - The check for correct permission on the private key when signing e-mails with DKIM was flawed. The result was that a false warning was emitted ([#3669](https://github.com/docker-mailserver/docker-mailserver/pull/3669))
  - When [`RSPAMD_CHECK_AUTHENTICATED=0`][docs::env-rspamd-check-auth], DKIM signing for outbound e-mail was disabled, which is undesirable ([#3669](https://github.com/docker-mailserver/docker-mailserver/pull/3669)). **Make sure to check the documentation of [`RSPAMD_CHECK_AUTHENTICATED`][docs::env-rspamd-check-auth]**!

[docs::env-rspamd-check-auth]: https://docker-mailserver.github.io/docker-mailserver/v13.0/config/environment/#rspamd_check_authenticated

## [v13.0.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v13.0.0)

### Breaking

- **LDAP:**
  - ENV `LDAP_SERVER_HOST`, `DOVECOT_URIS`, and `SASLAUTHD_LDAP_SERVER` will now log an error if the LDAP URI scheme is missing. Previously there was an implicit fallback to `ldap://` ([#3522](https://github.com/docker-mailserver/docker-mailserver/pull/3522))
  - `ENABLE_LDAP=1` is no longer supported, please use `ACCOUNT_PROVISIONER=LDAP` ([#3507](https://github.com/docker-mailserver/docker-mailserver/pull/3507))
- **Rspamd:**
  - The deprecated path for the Rspamd custom commands file (`/tmp/docker-mailserver/rspamd-modules.conf`) now prevents successful startup. The correct path is `/tmp/docker-mailserver/rspamd/custom-commands.conf`.
- **Dovecot:**
  - Dovecot mail storage per account in `/var/mail` previously shared the same path for the accounts home directory ([#3335](https://github.com/docker-mailserver/docker-mailserver/pull/3335))
    - The home directory now is a subdirectory `home/`. This change better supports sieve scripts.
    - **NOTE:** The change has not yet been implemented for `ACCOUNT_PROVISIONER=LDAP`.
- **Postfix:**
  - `/etc/postfix/master.cf` has renamed the "smtps" service to "submissions" ([#3235](https://github.com/docker-mailserver/docker-mailserver/pull/3235))
    - This is the modern `/etc/services` name for port 465, aligning with the similar "submission" port 587.
    - If you have configured Proxy Protocol support with a reverse proxy via `postfix-master.cf` (_as [per our docs guide](https://docker-mailserver.github.io/docker-mailserver/v13.0/examples/tutorials/mailserver-behind-proxy/)_), you will want to update `smtps` to `submissions` there.
  - Postfix now defaults to supporting DSNs (_[Delivery Status Notifications](https://github.com/docker-mailserver/docker-mailserver/pull/3572#issuecomment-1751880574)_) only for authenticated users (_via ports 465 + 587_). This is a security measure to reduce spammer abuse of your DMS instance as a backscatter source. ([#3572](https://github.com/docker-mailserver/docker-mailserver/pull/3572))
    - If you need to modify this change, please let us know by opening an issue / discussion.
    - You can [opt out (_enable DSNs_) via the `postfix-main.cf` override support](https://docker-mailserver.github.io/docker-mailserver/v12.1/config/advanced/override-defaults/postfix/) using the contents: `smtpd_discard_ehlo_keywords =`.
    - Likewise for authenticated users, the submission(s) ports (465 + 587) are configured internally via `master.cf` to keep DSNs enabled (_since authentication protects from abuse_).

      If necessary, DSNs for authenticated users can be disabled via the `postfix-master.cf` override with the following contents:

      ```cf
      submission/inet/smtpd_discard_ehlo_keywords=silent-discard,dsn
      submissions/inet/smtpd_discard_ehlo_keywords=silent-discard,dsn
      ```

### Added

- **Features:**
  - `getmail` as an alternative to `fetchmail` ([#2803](https://github.com/docker-mailserver/docker-mailserver/pull/2803))
  - `setup` CLI - `setup fail2ban` gained a new `status <JAIL>` subcommand ([#3455](https://github.com/docker-mailserver/docker-mailserver/pull/3455))
- **Environment Variables:**
  - `MARK_SPAM_AS_READ`. When set to `1`, marks incoming spam as "read" to avoid unwanted "new mail" notifications for junk mail ([#3489](https://github.com/docker-mailserver/docker-mailserver/pull/3489))
  - `DMS_VMAIL_UID` and `DMS_VMAIL_GID` allow changing the default ID values (`5000:5000`) for the Dovecot vmail user and group ([#3550](https://github.com/docker-mailserver/docker-mailserver/pull/3550))
  - `RSPAMD_CHECK_AUTHENTICATED` allows authenticated users to avoid additional security checks by Rspamd ([#3440](https://github.com/docker-mailserver/docker-mailserver/pull/3440))
- **Documentation:**
  - Use-case examples / tutorials:
    - iOS mail push support ([#3513](https://github.com/docker-mailserver/docker-mailserver/pull/3513))
    - Guide for setting up Dovecot Authentication via Lua ([#3579](https://github.com/docker-mailserver/docker-mailserver/pull/3579))
    - Guide for integrating with the Crowdsec service ([#3651](https://github.com/docker-mailserver/docker-mailserver/pull/3651))
  - Debugging page:
    - New compatibility section ([#3404](https://github.com/docker-mailserver/docker-mailserver/pull/3404))
    - Now advises how to (re)start DMS correctly ([#3654](https://github.com/docker-mailserver/docker-mailserver/pull/3654))
  - Better communicate distinction between DMS FQDN and DMS mail accounts ([#3372](https://github.com/docker-mailserver/docker-mailserver/pull/3372))
  - Traefik example now includes `passthrough=true` on implicit ports ([#3568](https://github.com/docker-mailserver/docker-mailserver/pull/3568))
  - Rspamd docs have received a variety of revisions ([#3318](https://github.com/docker-mailserver/docker-mailserver/pull/3318), [#3325](https://github.com/docker-mailserver/docker-mailserver/pull/3325), [#3329](https://github.com/docker-mailserver/docker-mailserver/pull/3329))
  - IPv6 config examples with content tabs ([#3436](https://github.com/docker-mailserver/docker-mailserver/pull/3436))
  - Mention [internet.nl](https://internet.nl/test-mail/) as another testing service ([#3445](https://github.com/docker-mailserver/docker-mailserver/pull/3445))
  - `setup alias add ...` CLI help message now includes an example for aliasing to multiple recipients ([#3600](https://github.com/docker-mailserver/docker-mailserver/pull/3600))
  - `SPAMASSASSIN_SPAM_TO_INBOX=1`, now emits a debug log to raise awareness that `SA_KILL` will be ignored ([#3360](https://github.com/docker-mailserver/docker-mailserver/pull/3360))
  - `CLAMAV_MESSAGE_SIZE_LIMIT` now logs a warning when the value exceeds what ClamAV is capable of supporting (4GiB max scan size [#3332](https://github.com/docker-mailserver/docker-mailserver/pull/3332), 2GiB max file size [#3341](https://github.com/docker-mailserver/docker-mailserver/pull/3341))
  - Added note to caution against changing `mydestination` in Postfix's `main.cf` ([#3316](https://github.com/docker-mailserver/docker-mailserver/pull/3316))
- **Internal:**
  - Added a wrapper to update Postfix configuration safely ([#3484](https://github.com/docker-mailserver/docker-mailserver/pull/3484), [#3503](https://github.com/docker-mailserver/docker-mailserver/pull/3503))
  - Add debug group to `packages.sh` ([#3578](https://github.com/docker-mailserver/docker-mailserver/pull/3578))
- **Tests:**
  - Additional linting check for BASH syntax ([#3369](https://github.com/docker-mailserver/docker-mailserver/pull/3369))

### Updates

- **Misc:**
  - Changed `setup config dkim` default key size to `2048` (`open-dkim`) ([#3508](https://github.com/docker-mailserver/docker-mailserver/pull/3508))
- **Postfix:**
  - Dropped special bits from `maildrop/` and `public/` directory permissions ([#3625](https://github.com/docker-mailserver/docker-mailserver/pull/3625))
- **Rspamd:**
  - Adjusted learning of ham ([#3334](https://github.com/docker-mailserver/docker-mailserver/pull/3334))
  - Adjusted `antivirus.conf` ([#3331](https://github.com/docker-mailserver/docker-mailserver/pull/3331))
  - `logrotate` setup + Rspamd log path + tests log helper fallback path ([#3576](https://github.com/docker-mailserver/docker-mailserver/pull/3576))
  - Setup during container startup is now more resilient ([#3578](https://github.com/docker-mailserver/docker-mailserver/pull/3578))
  - Changed DKIM default config location ([#3597](https://github.com/docker-mailserver/docker-mailserver/pull/3597))
  - Removed the symlink for the `override.d/` directory in favor of using `cp`, integrated into the changedetector service, added a `--force` option for the Rspamd DKIM management, and provided a dedicated helper script for common ENV variables ([#3599](https://github.com/docker-mailserver/docker-mailserver/pull/3599))
  - Required permissions are now verified for DKIM private key files ([#3627](https://github.com/docker-mailserver/docker-mailserver/pull/3627))
- **Documentation:**
  - Documentation aligned to Compose v2 conventions, `docker-compose` command changed to `docker compose`, `docker-compose.yaml` to `compose.yaml` ([#3295](https://github.com/docker-mailserver/docker-mailserver/pull/3295))
  - Restored missing edit button ([#3338](https://github.com/docker-mailserver/docker-mailserver/pull/3338))
  - Complete rewrite of the IPv6 page ([#3244](https://github.com/docker-mailserver/docker-mailserver/pull/3244), [#3531](https://github.com/docker-mailserver/docker-mailserver/pull/3531))
  - Complete rewrite of the "Update and Cleanup" maintenance page ([#3539](https://github.com/docker-mailserver/docker-mailserver/pull/3539), [#3583](https://github.com/docker-mailserver/docker-mailserver/pull/3583))
  - Improved debugging page advice on working with logs ([#3626](https://github.com/docker-mailserver/docker-mailserver/pull/3626), [#3640](https://github.com/docker-mailserver/docker-mailserver/pull/3640))
  - Clarified the default for ENV `FETCHMAIL_PARALLEL` ([#3603](https://github.com/docker-mailserver/docker-mailserver/pull/3603))
  - Removed port 25 from FAQ entry for mail client ports supporting authenticated submission ([#3496](https://github.com/docker-mailserver/docker-mailserver/pull/3496))
  - Updated home path in docs for Dovecot Sieve ([#3370](https://github.com/docker-mailserver/docker-mailserver/pull/3370), [#3650](https://github.com/docker-mailserver/docker-mailserver/pull/3650))
  - Fixed path to `rspamd.log` ([#3585](https://github.com/docker-mailserver/docker-mailserver/pull/3585))
  - "Optional Config" page now uses consistent lowercase convention for directory names ([#3629](https://github.com/docker-mailserver/docker-mailserver/pull/3629))
  - `CONTRIBUTORS.md`: Removed redundant "All Contributors" section ([#3638](https://github.com/docker-mailserver/docker-mailserver/pull/3638))
- **Internal:**
  - LDAP config improvements (Removed implicit `ldap://` LDAP URI scheme fallback) ([#3522](https://github.com/docker-mailserver/docker-mailserver/pull/3522))
  - Changed style conventions for internal scripts ([#3361](https://github.com/docker-mailserver/docker-mailserver/pull/3361), [#3364](https://github.com/docker-mailserver/docker-mailserver/pull/3364), [#3365](https://github.com/docker-mailserver/docker-mailserver/pull/3365), [#3366](https://github.com/docker-mailserver/docker-mailserver/pull/3366), [#3368](https://github.com/docker-mailserver/docker-mailserver/pull/3368), [#3464](https://github.com/docker-mailserver/docker-mailserver/pull/3464))
- **CI / Automation:**
  - `.gitattributes` now ensures files are committed with `eol=lf` ([#3527](https://github.com/docker-mailserver/docker-mailserver/pull/3527))
  - Revised the GitHub issue bug report template ([#3317](https://github.com/docker-mailserver/docker-mailserver/pull/3317), [#3381](https://github.com/docker-mailserver/docker-mailserver/pull/3381), [#3435](https://github.com/docker-mailserver/docker-mailserver/pull/3435))
  - Clarified that the issue tracker is not for personal support ([#3498](https://github.com/docker-mailserver/docker-mailserver/pull/3498), [#3502](https://github.com/docker-mailserver/docker-mailserver/pull/3502))
  - Bumped versions of miscellaneous software (also shoutout to @dependabot) ([#3371](https://github.com/docker-mailserver/docker-mailserver/pull/3371), [#3584](https://github.com/docker-mailserver/docker-mailserver/pull/3584), [#3504](https://github.com/docker-mailserver/docker-mailserver/pull/3504), [#3516](https://github.com/docker-mailserver/docker-mailserver/pull/3516))
- **Tests:**
  - Refactored LDAP tests to current conventions ([#3483](https://github.com/docker-mailserver/docker-mailserver/pull/3483))
  - Changed OpenLDAP image to `bitnami/openldap` ([#3494](https://github.com/docker-mailserver/docker-mailserver/pull/3494))
  - Revised LDAP config + setup ([#3514](https://github.com/docker-mailserver/docker-mailserver/pull/3514))
  - Added tests for the helper function `_add_to_or_update_postfix_main()` ([#3505](https://github.com/docker-mailserver/docker-mailserver/pull/3505))
  - EditorConfig Checker lint now uses a mount path to `/check` instead of `/ci` ([#3655](https://github.com/docker-mailserver/docker-mailserver/pull/3655))

### Fixed

- **Security:**
  - Fixed issue with concatenating `$dmarc_milter` and `$dkim_milter` in `main.cf` ([#3380](https://github.com/docker-mailserver/docker-mailserver/pull/3380))
  - Fixed Rspamd DKIM signing for inbound emails ([#3439](https://github.com/docker-mailserver/docker-mailserver/pull/3439), [#3453](https://github.com/docker-mailserver/docker-mailserver/pull/3453))
  - OpenDKIM key generation is no longer broken when Rspamd is also enabled ([#3535](https://github.com/docker-mailserver/docker-mailserver/pull/3535))
- **Internal:**
  - The "database" files (_for managing users and aliases_) now correctly filters within lookup query ([#3359](https://github.com/docker-mailserver/docker-mailserver/pull/3359))
  - `_setup_spam_to_junk()` no longer registered when `SMTP_ONLY=1` ([#3385](https://github.com/docker-mailserver/docker-mailserver/pull/3385))
  - Dovecot `fts_xapian` is now compiled from source to match the Dovecot package ABI ([#3373](https://github.com/docker-mailserver/docker-mailserver/pull/3373))
- **CI:**
  - Scheduled build now have the correct permissions to run successfully ([#3345](https://github.com/docker-mailserver/docker-mailserver/pull/3345))
- **Documentation:**
  - Miscellaneous spelling and wording improvements ([#3324](https://github.com/docker-mailserver/docker-mailserver/pull/3324), [#3330](https://github.com/docker-mailserver/docker-mailserver/pull/3330), [#3337](https://github.com/docker-mailserver/docker-mailserver/pull/3337), [#3339](https://github.com/docker-mailserver/docker-mailserver/pull/3339), [#3344](https://github.com/docker-mailserver/docker-mailserver/pull/3344), [#3367](https://github.com/docker-mailserver/docker-mailserver/pull/3367), [#3411](https://github.com/docker-mailserver/docker-mailserver/pull/3411), [#3443](https://github.com/docker-mailserver/docker-mailserver/pull/3443))
- **Tests:**
  - Run `pgrep` within the actual container ([#3553](https://github.com/docker-mailserver/docker-mailserver/pull/3553))
  - `lmtp_ip.bats` improved partial failure output ([#3552](https://github.com/docker-mailserver/docker-mailserver/pull/3552))
  - Improvements to LDIF test data ([#3506](https://github.com/docker-mailserver/docker-mailserver/pull/3506))
  - Normalized for `.gitattributes` + improved `eclint` coverage ([#3566](https://github.com/docker-mailserver/docker-mailserver/pull/3566))
  - Fixed ShellCheck linting for BATS tests ([#3347](https://github.com/docker-mailserver/docker-mailserver/pull/3347))

## [v12.1.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v12.1.0)

### Added

- Rspamd:
  - note about Rspamd's web interface ([#3245](https://github.com/docker-mailserver/docker-mailserver/pull/3245))
  - add greylisting option & code refactoring ([#3206](https://github.com/docker-mailserver/docker-mailserver/pull/3206))
  - added `HFILTER_HOSTNAME_UNKNOWN` and make it configurable ([#3248](https://github.com/docker-mailserver/docker-mailserver/pull/3248))
  - add option to re-enable `reject_unknown_client_hostname` after #3248 ([#3255](https://github.com/docker-mailserver/docker-mailserver/pull/3255))
  - add DKIM helper script ([#3286](https://github.com/docker-mailserver/docker-mailserver/pull/3286))
- make `policyd-spf` configurable ([#3246](https://github.com/docker-mailserver/docker-mailserver/pull/3246))
- add 'log' command to set up for Fail2Ban ([#3299](https://github.com/docker-mailserver/docker-mailserver/pull/3299))
- `setup` command now expects accounts and aliases to be mutually exclusive ([#3270](https://github.com/docker-mailserver/docker-mailserver/pull/3270))

### Updated

- update DKIM/DMARC/SPF docs ([#3231](https://github.com/docker-mailserver/docker-mailserver/pull/3231))
- Fail2Ban:
  - made config more aggressive ([#3243](https://github.com/docker-mailserver/docker-mailserver/pull/3243) & [#3288](https://github.com/docker-mailserver/docker-mailserver/pull/3288))
  - update fail2ban config examples with current DMS default values ([#3258](https://github.com/docker-mailserver/docker-mailserver/pull/3258))
  - make Fail2Ban log persistent ([#3269](https://github.com/docker-mailserver/docker-mailserver/pull/3269))
  - update F2B docs & bind mount links ([#3293](https://github.com/docker-mailserver/docker-mailserver/pull/3293))
- Rspamd:
  - improve Rspamd docs ([#3257](https://github.com/docker-mailserver/docker-mailserver/pull/3257))
  - script stabilization ([#3261](https://github.com/docker-mailserver/docker-mailserver/pull/3261) & [#3282](https://github.com/docker-mailserver/docker-mailserver/pull/3282))
  - remove WIP warnings ([#3283](https://github.com/docker-mailserver/docker-mailserver/pull/3283))
- improve shutdown function by making PANIC_STRATEGY obsolete ([#3265](https://github.com/docker-mailserver/docker-mailserver/pull/3265))
- update `bug_report.yml` ([#3275](https://github.com/docker-mailserver/docker-mailserver/pull/3275))
- simplify `bug_report.yml` ([#3276](https://github.com/docker-mailserver/docker-mailserver/pull/3276))
- revised the contributor workflow ([#2227](https://github.com/docker-mailserver/docker-mailserver/pull/2227))

### Changed

- default registry changed from DockerHub (`docker.io`) to GHCR (`ghcr.io`) ([#3233](https://github.com/docker-mailserver/docker-mailserver/pull/3233))
- consistent namings in docs ([#3242](https://github.com/docker-mailserver/docker-mailserver/pull/3242))
- get all `policyd-spf` setup in one place ([#3263](https://github.com/docker-mailserver/docker-mailserver/pull/3263))
- miscellaneous script improvements ([#3281](https://github.com/docker-mailserver/docker-mailserver/pull/3281))
- update FAQ entries ([#3294](https://github.com/docker-mailserver/docker-mailserver/pull/3294))

### Fixed

- GitHub Actions docs update workflow ([#3241](https://github.com/docker-mailserver/docker-mailserver/pull/3241))
- fix dovecot: ldap mail delivery works ([#3252](https://github.com/docker-mailserver/docker-mailserver/pull/3252))
- shellcheck: do not check .git folder ([#3267](https://github.com/docker-mailserver/docker-mailserver/pull/3267))
- add missing -E for extended regexes in `smtpd_sender_restrictions` ([#3272](https://github.com/docker-mailserver/docker-mailserver/pull/3272))
- fix setting `SRS_EXCLUDE_DOMAINS` during startup ([#3271](https://github.com/docker-mailserver/docker-mailserver/pull/3271))
- remove superfluous `EOF` in `dmarc_dkim_spf.sh` ([#3266](https://github.com/docker-mailserver/docker-mailserver/pull/3266))
- apply fixes to helpers when using `set -eE` ([#3285](https://github.com/docker-mailserver/docker-mailserver/pull/3285))

## [12.0.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v12.0.0)

Notable changes are:

- Rspamd feature is promoted from preview status
- Services no longer use `chroot`
- Fail2Ban major version upgrade
- ARMv7 platform is no longer supported
- TLS 1.2 is the minimum supported protocol
- SMTP authentication on port 25 disabled
- The value of `smtpd_sender_restrictions` for Postfix has replaced the value ([#3127](https://github.com/docker-mailserver/docker-mailserver/pull/3127)):
  - In `main.cf` with `$dms_smtpd_sender_restrictions`
  - In `master.cf` inbound submissions ports 465 + 587 extend this inherited `smtpd` restriction with `$mua_sender_restrictions`

### Added

- **security**: Rspamd support:
  - integration into scripts, provisioning of configuration & documentation ([#2902](https://github.com/docker-mailserver/docker-mailserver/pull/2902),[#3016](https://github.com/docker-mailserver/docker-mailserver/pull/3016),[#3039](https://github.com/docker-mailserver/docker-mailserver/pull/3039))
  - easily adjust options & modules ([#3059](https://github.com/docker-mailserver/docker-mailserver/pull/3059))
  - advanced documentation ([#3104](https://github.com/docker-mailserver/docker-mailserver/pull/3104))
  - make disabling Redis possible ([#3132](https://github.com/docker-mailserver/docker-mailserver/pull/3132))
  - persistence for Redis ([#3143](https://github.com/docker-mailserver/docker-mailserver/pull/3143))
  - integrate into `MOVE_SPAM_TO_JUNK` ([#3159](https://github.com/docker-mailserver/docker-mailserver/pull/3159))
  - make it possible to learn from user actions ([#3159](https://github.com/docker-mailserver/docker-mailserver/pull/3159))
- heavily updated CI & tests:
  - added functionality to send mail with a helper function ([#3026](https://github.com/docker-mailserver/docker-mailserver/pull/3026),[#3103](https://github.com/docker-mailserver/docker-mailserver/pull/3103),[#3105](https://github.com/docker-mailserver/docker-mailserver/pull/3105))
  - add a dedicated page for tests with more information ([#3019](https://github.com/docker-mailserver/docker-mailserver/pull/3019))
- add information to Logwatch's mailer so `Envelope From` is properly set ([#3081](https://github.com/docker-mailserver/docker-mailserver/pull/3081))
- add vulnerability scanning workflow & security policy ([#3106](https://github.com/docker-mailserver/docker-mailserver/pull/3106))
- Add tools (ping & dig) to the image ([2989](https://github.com/docker-mailserver/docker-mailserver/pull/2989))

### Updates

- Fail2Ban major version updated to v1.0.2 ([#2959](https://github.com/docker-mailserver/docker-mailserver/pull/2959))
- heavily updated CI & tests:
  - we now run more tests in parallel bringing down overall time to build and test AMD64 to 6 minutes ([#2938](https://github.com/docker-mailserver/docker-mailserver/pull/2938),[#3038](https://github.com/docker-mailserver/docker-mailserver/pull/3038),[#3018](https://github.com/docker-mailserver/docker-mailserver/pull/3018),[#3062](https://github.com/docker-mailserver/docker-mailserver/pull/3062))
  - remove CI ENV & disable fail-fast strategy ([#3065](https://github.com/docker-mailserver/docker-mailserver/pull/3065))
  - streamlined GH Actions runners ([#3025](https://github.com/docker-mailserver/docker-mailserver/pull/3025))
  - updated BATS & helper + minor updates to BATS variables ([#2988](https://github.com/docker-mailserver/docker-mailserver/pull/2988))
  - improved consistency and documentation for test helpers ([#3012](https://github.com/docker-mailserver/docker-mailserver/pull/3012))
- improve the `clean` recipe (don't require `sudo` anymore) ([#3020](https://github.com/docker-mailserver/docker-mailserver/pull/3020))
- improve Amavis setup routine ([#3079](https://github.com/docker-mailserver/docker-mailserver/pull/3079))
- completely refactor README & parts of docs ([#3097](https://github.com/docker-mailserver/docker-mailserver/pull/3097))
- TLS setup (self-signed) error message now includes `SS_CA_CERT` ([#3168](https://github.com/docker-mailserver/docker-mailserver/pull/3168))
- Better default value for SA_KILL variable ([#3058](https://github.com/docker-mailserver/docker-mailserver/pull/3058))

### Fixed

- `restrict-access` avoid inserting duplicates ([#3067](https://github.com/docker-mailserver/docker-mailserver/pull/3067))
- correct the casing for Mime vs. MIME ([#3040](https://github.com/docker-mailserver/docker-mailserver/pull/3040))
- Dovecot:
  - Quota plugin is now properly configured via `mail_plugins` at setup ([#2958](https://github.com/docker-mailserver/docker-mailserver/pull/2958))
  - `quota-status` service (port 65265) now only binds to `127.0.0.1` ([#3057](https://github.com/docker-mailserver/docker-mailserver/pull/3057))
- OpenDMARC - Change default policy to reject ([#2933](https://github.com/docker-mailserver/docker-mailserver/pull/2933))
- Change Detection service - Use service `reload` instead of restarting process to minimize downtime ([#2947](https://github.com/docker-mailserver/docker-mailserver/pull/2947))
- Slightly faster container startup via `postconf` workaround ([#2998](https://github.com/docker-mailserver/docker-mailserver/pull/2998))
- Better group ownership to `/var/mail-state` + ClamAV in `Dockerfile` ([#3011](https://github.com/docker-mailserver/docker-mailserver/pull/3011))
- Dropping Postfix `chroot` mode:
  - Remove syslog socket created by Debian ([#3134](https://github.com/docker-mailserver/docker-mailserver/pull/3134))
  - Supervisor proxy signals for `postfix start-fg` via PID ([#3118](https://github.com/docker-mailserver/docker-mailserver/pull/3118))
- Fixed several typos ([#2990](https://github.com/docker-mailserver/docker-mailserver/pull/2990)) ([#2993](https://github.com/docker-mailserver/docker-mailserver/pull/2993))
- SRS setup fixed ([#3158](https://github.com/docker-mailserver/docker-mailserver/pull/3158))
- Postsrsd restart loop fixed ([#3160](https://github.com/docker-mailserver/docker-mailserver/pull/3160))
- Order of DKIM/DMARC milters matters ([#3082](https://github.com/docker-mailserver/docker-mailserver/pull/3082))
- Make logrotate state persistant ([#3077](https://github.com/docker-mailserver/docker-mailserver/pull/3077))

### Changed

- the Dovecot community repository is now the default ([#2901](https://github.com/docker-mailserver/docker-mailserver/pull/2901))
- moved SASL authentication socket location ([#3131](https://github.com/docker-mailserver/docker-mailserver/pull/3131))
- only add Amavis configuration to Postfix when enabled ([#3046](https://github.com/docker-mailserver/docker-mailserver/pull/3046))
- improve bug report template ([#3080](https://github.com/docker-mailserver/docker-mailserver/pull/3080))
- remove Postfix DNSBLs ([#3069](https://github.com/docker-mailserver/docker-mailserver/pull/3069))
- bigger script updates:
  - split `setup-stack.sh` ([#3115](https://github.com/docker-mailserver/docker-mailserver/pull/3115))
  - housekeeping & cleanup setup ([#3121](https://github.com/docker-mailserver/docker-mailserver/pull/3121),[#3123](https://github.com/docker-mailserver/docker-mailserver/pull/3123))
  - issue warning in case of improper restart ([#3129](https://github.com/docker-mailserver/docker-mailserver/pull/3129))
  - remove PostSRSD wrapper ([#3128](https://github.com/docker-mailserver/docker-mailserver/pull/3128))
  - miscellaneous small improvements ([#3144](https://github.com/docker-mailserver/docker-mailserver/pull/3144))
- improve Postfix config for spoof protection ([#3127](https://github.com/docker-mailserver/docker-mailserver/pull/3127))
- Change Detection service - Remove 10 sec start-up delay ([#3064](https://github.com/docker-mailserver/docker-mailserver/pull/3064))
- Postfix:
  - Stop using `chroot` + remove wrapper script ([#3033](https://github.com/docker-mailserver/docker-mailserver/pull/3033))
  - SMTP Authentication via port 25 disabled ([#3006](https://github.com/docker-mailserver/docker-mailserver/pull/3006))
- Fail2Ban - Added support packages + remove wrapper script ([#3032](https://github.com/docker-mailserver/docker-mailserver/pull/3032))
- Replace path with variable in mail_state.sh ([#3153](https://github.com/docker-mailserver/docker-mailserver/pull/3153))

### Removed

- configomat (submodule) ([#3045](https://github.com/docker-mailserver/docker-mailserver/pull/3045))
- Due to deprecation:
  - ARMv7 image support ([#2943](https://github.com/docker-mailserver/docker-mailserver/pull/2943))
  - TLS 1.2 is now the minimum supported protocol ([#2945](https://github.com/docker-mailserver/docker-mailserver/pull/2945))
  - ENV `SASL_PASSWD` ([#2946](https://github.com/docker-mailserver/docker-mailserver/pull/2946))
- Redundant:
  - Makefile `backup` target ([#3000](https://github.com/docker-mailserver/docker-mailserver/pull/3000))
  - ENV `ENABLE_POSTFIX_VIRTUAL_TRANSPORT` ([#3004](https://github.com/docker-mailserver/docker-mailserver/pull/3004))
  - `gamin` package ([#3030](https://github.com/docker-mailserver/docker-mailserver/pull/3030))

## [11.3.1](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v11.3.1)

### Fixed

- **build**:  Fix dovecot-fts-xapian dependency, when using dovecot community repository ([#2937](https://github.com/docker-mailserver/docker-mailserver/pull/2937))

## [11.3.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v11.3.0)

### Added

- **scripts**: Fail2ban - Enable network bans ([#2818](https://github.com/docker-mailserver/docker-mailserver/pull/2818))
- **ci**: run tests in parallel ([#2857](https://github.com/docker-mailserver/docker-mailserver/pull/2857))
- **docs**: added note about Docker version to documentation ([#2799](https://github.com/docker-mailserver/docker-mailserver/pull/2799))

### Changed

- **configuration**: Run fetchmail not in verbose mode ([#2859](https://github.com/docker-mailserver/docker-mailserver/pull/2859))
- **build**: cleaned up `Makefile` and its targets ([#2833](https://github.com/docker-mailserver/docker-mailserver/pull/2833))
- **configuration**: adjust handling of DNSBL return codes ([#2890](https://github.com/docker-mailserver/docker-mailserver/pull/2890))

### Updates

- **ci**: change to new output format in GH actions ([#2892](https://github.com/docker-mailserver/docker-mailserver/pull/2892))
- **build**: cleaned up Makefile ([#2833](https://github.com/docker-mailserver/docker-mailserver/pull/2833))
- **tests**: miscellaneous enhancements ([#2815](https://github.com/docker-mailserver/docker-mailserver/pull/2815))

### Fixed

- **scripts**: `./setup.sh email list` did not display aliases correctly ([#2877](https://github.com/docker-mailserver/docker-mailserver/issues/2877))
- **scripts**: Improve error handling, when parameters are missing ([#2854](https://github.com/docker-mailserver/docker-mailserver/pull/2854))
- **scripts**: Fix unbound variable error ([#2849](https://github.com/docker-mailserver/docker-mailserver/pull/2849), [#2853](https://github.com/docker-mailserver/docker-mailserver/pull/2853))
- **scripts**: Make fetchmail data persistent ([#2851](https://github.com/docker-mailserver/docker-mailserver/pull/2851))
- **scripts**: Run `user-patches.sh` right before starting daemons ([#2817](https://github.com/docker-mailserver/docker-mailserver/pull/2817))
- **scripts**: Run Amavis cron job only when Amavis is enabled ([#2831](https://github.com/docker-mailserver/docker-mailserver/pull/2831))
- **config**: `opendmarc.conf` - Change the default OpenDMARC policy to reject ([#2933](https://github.com/docker-mailserver/docker-mailserver/pull/2933))

### Deprecation Notice

- **Removing TLS 1.0 and TLS 1.1 ciphersuites from `TLS_LEVEL=intermediate`**
  You should not realistically need support for TLS 1.0 or TLS 1.1, except in niche scenarios such as an old printer/scanner device that refuses to negotiate a compatible non-vulnerable cipher. [More details covered here](https://github.com/docker-mailserver/docker-mailserver/issues/2679).
- **`SASL_PASSWD` ENV**
  An old ENV `SASL_PASSWD` has been around for supporting relay-host authentication, but since superceded by the `postfix-sasl-password.cf` config file. It will be removed in a future major release as detailed [here](https://github.com/docker-mailserver/docker-mailserver/pull/2605).
- **Platform Support - ARMv7**
  This is a very old platform, superceded by ARMv8 and newer with broad product availability around 2016 onwards.
  Support was introduced primarily for users of the older generations of Raspberry Pi. ARM64 is the modern target for ARM devices.

  If you require ARMv7 support, [please let us know](https://github.com/docker-mailserver/docker-mailserver/issues/2642).

## [11.2.0](https://github.com/docker-mailserver/docker-mailserver/releases/tag/v11.2.0)

### Summary

This release features a lot of small and medium-sized changes, many related to how the image is build and tested during CI. The build now multi-stage based and requires Docker Buildkit, as the ClamAV Signatures are added via `COPY --link ...` during build-time.

### Deprecated

- The environment variable `ENABLE_LDAP` is deprecated and will be removed in [13.0.0]. Use `ACCOUNT_PROVISIONER=LDAP` now.

### Added

- **documentation**: improve cron tasks documentation and fix link in documentation
- **documentation**: added link to brakkee.org for setup of docker-mailserver on Kubernetes
- **CI**: better build caching for CI
- **CI**: improve GitHub Action CI with re-usable workflows
- **tests**: ensure excessive FD limits are avoided
- **configuration**: added `reject_unknown_client_hostname` to main.cf

### Changed

- **documentation**: update and improve K8s documentation
- **scripts**: set configomat output to loglevel debug
- **scripts**: refactor CLI commands for database management
- **scripts**: simplify Fail2Ban output
- **tests**: update submodules for BATS
- **scripts**: rework environment variables setup
- **scripts**: revised linting script
- **scripts**: `addmailuser` - remove delaying completion until `/var/mail` is ready
- **configuration**: remove unnecessary postconf switch '-e' and use single quotes where possible
- **build**: streamline COPY statements in Dockerfile
- **scripts**: improve `helpers/log.sh`
- **build**: adjust build arguments
- **build**: enhance build process

### Removed

- **configuration**: remove unnecessary configuration files

### Fixed

- **documentation**: update documentation to fix regression causing broken links
- **scripts**: `_create_accounts()` should run after waiting
- **scripts**: only calculate checksums, when there are files to monitor.
- **tests**: wait at least 30 seconds before checking the health state of the container
- **CI**: add `outputs` to `workflow_call` on `generic_build`

### Security

There are no security-related changes in this release.

---

> **Note**: This part of the changelog was created before switching to the "Keep a Changelog"-format.

## `v11.1.0`

In this release the relay-host support saw [significant internal refactoring](https://github.com/docker-mailserver/docker-mailserver/pull/2604) in preparation for a future breaking change. Similar extensive restructuring through the codebase also occurred, where [each PR provides more details](https://github.com/docker-mailserver/docker-mailserver/milestone/17?closed=1). Care was taken to avoid breakage, but there may be some risk affecting unsupported third-party customizations which our test suite is unaware of.

### Features

- There is now support for [Dovecot-Master accounts](https://docker-mailserver.github.io/docker-mailserver/v11.1/config/advanced/dovecot-master-accounts/) that provide admin access to all mail accounts ([#2535](https://github.com/docker-mailserver/docker-mailserver/pull/2535))

### Fixes

- Using Port 465 to authenticate with a relay-host no longer breaks the Amavis transport for Postfix ([#2607](https://github.com/docker-mailserver/docker-mailserver/pull/2607))
- When mounting `/var/mail-state`, disabled services will no longer copy over data redundantly ([#2608](https://github.com/docker-mailserver/docker-mailserver/pull/2608))
- Amavis is now aware of new domains detected during Change Detection, no longer skipping virus and spam filtering ([#2616](https://github.com/docker-mailserver/docker-mailserver/pull/2616))
- `setup.sh -c <container name>` no longer ignores `<container name>` when more than 1 `docker-mailserver` container is running ([#2622](https://github.com/docker-mailserver/docker-mailserver/pull/2622))

### Improvements

- The Change Detector service will now only process relevant changes ([#2615](https://github.com/docker-mailserver/docker-mailserver/pull/2615)), in addition to now monitoring `postfix-sasl-password.cf`, `postfix-relaymap.cf`, and `postfix-regexp.cf` ([#2623](https://github.com/docker-mailserver/docker-mailserver/pull/2623))
- For LDAP users that only need to support a single mail domain, `setup config dkim` should now detect the domain implicitly ([#2620](https://github.com/docker-mailserver/docker-mailserver/pull/2620))
- The container capability `SYS_PTRACE` is no longer necessary ([#2624](https://github.com/docker-mailserver/docker-mailserver/pull/2624))
- Added an example for configuring a basic container `healthcheck` command ([#2625](https://github.com/docker-mailserver/docker-mailserver/pull/2625))
- Postfix `main.cf` setting `compatibility_level` was set to `2` during our startup scripts. This is now part of our default shipped `main.cf` config ([#2597](https://github.com/docker-mailserver/docker-mailserver/pull/2597))
- The Postfix `main.cf` override/extension support via `postfix-main.cf` has been improved to support multi-line values, instead of the previous single-line only support ([#2598](https://github.com/docker-mailserver/docker-mailserver/pull/2598))

### Deprecation Notice

- **`SASL_PASSWD` ENV**
  An old ENV `SASL_PASSWD` has been around for supporting relay-host authentication, but since superceded by the `postfix-sasl-password.cf` config file. It will be removed in a future major release as detailed [here](https://github.com/docker-mailserver/docker-mailserver/pull/2605).
- **Platform Support - ARMv7**
  This is a very old platform, superceded by ARMv8 and newer with broad product availability around 2016 onwards.
  Support was introduced primarily for users the older generations of Raspberry Pi. ARM64 is the modern target for ARM devices.

  If you require ARMv7 support, [please let us know](https://github.com/docker-mailserver/docker-mailserver/issues/2642).

## `v11.0.0`

### Major Changes

1. [**Internal logging has been refactored**](https://github.com/docker-mailserver/docker-mailserver/pull/2493). The environment variable `DMS_DEBUG` has been replaced by [`LOG_LEVEL`](https://docker-mailserver.github.io/docker-mailserver/v11.0/config/environment/#log_level) to better control the verbosity of logs we output. The new logger is more structured and follows standard log conventions. `LOG_LEVEL` can be set to: `error`, `warn`, `info` (default), `debug` and `trace`.
2. [**`iptables` has been replaced by `nftables`**](https://github.com/docker-mailserver/docker-mailserver/pull/2505). The Fail2Ban configuration was adjusted accordingly. If you use `iptables` yourself (e.g. in `user-patches.sh`), make sure to update the scripts.
3. **[`PERMIT_DOCKER`](https://docker-mailserver.github.io/docker-mailserver/v11.0/config/environment/#permit_docker) has a new default value of `none`**. This change [better secures Podman](https://github.com/docker-mailserver/docker-mailserver/pull/2424); to keep the old behaviour (_adding the container IP address to Postfix's `mynetworks`_), use `PERMIT_DOCKER=container`.

### Minor Changes

1. **Many** minor improvements were made (cleanup & refactoring). Please refer to the section below to get an overview over all improvements. Moreover, there was a lot of cleanup in the scripts and in the tests. The documentation was adjusted accordingly.
2. New environment variables were added:
    1. [`CLAMAV_MESSAGE_SIZE_LIMIT`](https://docker-mailserver.github.io/docker-mailserver/v11.0/config/environment/#clamav_message_size_limit)
    2. [`TZ`](https://docker-mailserver.github.io/docker-mailserver/v11.0/config/environment/#tz)
3. SpamAssassin KAM was added with [`ENABLE_SPAMASSASSIN_KAM`](https://docker-mailserver.github.io/docker-mailserver/v11.0/config/environment/#enable_spamassassin_kam).
4. The `fail2ban` command was reworked and can now ban IP addresses as well.
5. There were a few small fixes, especially when it comes to bugs in scripts and service restart loops (no functionality changes, only fixes of existing functionality). When building an image from the Dockerfile - Installation of Postfix on modern Linux distributions should now always succeed.
6. Some default values for environment values changed: these are mostly non-critical, please refer to [#2428](https://github.com/docker-mailserver/docker-mailserver/pull/2428) and [#2487](https://github.com/docker-mailserver/docker-mailserver/pull/2487).

### Merged Pull Requests

- **[improvement]** tests: remove legacy functions / tests [#2434](https://github.com/docker-mailserver/docker-mailserver/pull/2434)
- **[improvement]** `PERMIT_DOCKER=none` as new default value [#2424](https://github.com/docker-mailserver/docker-mailserver/pull/2424)
- **[improvement]** Adjust environment variables to more sensible defaults [#2428](https://github.com/docker-mailserver/docker-mailserver/pull/2428)
- **[fix]** macOS linting support [#2448](https://github.com/docker-mailserver/docker-mailserver/pull/2448)
- **[improvement]** Rename config examples directory [#2438](https://github.com/docker-mailserver/docker-mailserver/pull/2438)
- **[docs]** FAQ - Update naked/bare domain section [#2446](https://github.com/docker-mailserver/docker-mailserver/pull/2446)
- **[improvement]** Remove obsolete `setup.sh debug inspect` command from usage description [#2454](https://github.com/docker-mailserver/docker-mailserver/pull/2454)
- **[feature]** Introduce `CLAMAV_MESSAGE_SIZE_LIMIT` env [#2453](https://github.com/docker-mailserver/docker-mailserver/pull/2453)
- **[fix]** remove SA reload for KAM [#2456](https://github.com/docker-mailserver/docker-mailserver/pull/2456)
- **[docs]** Enhance logrotate description [#2469](https://github.com/docker-mailserver/docker-mailserver/pull/2469)
- **[improvement]** Remove macOS specific code / support + shellcheck should avoid python, regardless of permissions [#2466](https://github.com/docker-mailserver/docker-mailserver/pull/2466)
- **[docs]** Update fail2ban.md [#2484](https://github.com/docker-mailserver/docker-mailserver/pull/2484)
- **[fix]** Makefile: Remove backup/restore of obsolete config directory [#2479](https://github.com/docker-mailserver/docker-mailserver/pull/2479)
- **[improvement]** scripts: small refactorings [#2485](https://github.com/docker-mailserver/docker-mailserver/pull/2485)
- **[fix]** Building on Ubuntu 21.10 failing to install postfix [#2468](https://github.com/docker-mailserver/docker-mailserver/pull/2468)
- **[improvement]** Use FQDN as `REPORT_SENDER` default value [#2487](https://github.com/docker-mailserver/docker-mailserver/pull/2487)
- **[improvement]** Improve test, get rid of sleep [#2492](https://github.com/docker-mailserver/docker-mailserver/pull/2492)
- **[feature]** scripts: new log [#2493](https://github.com/docker-mailserver/docker-mailserver/pull/2493)
- **[fix]** Restart supervisord early [#2494](https://github.com/docker-mailserver/docker-mailserver/pull/2494)
- **[improvement]** scripts: renamed function `_errex` -> `_exit_with_error` [#2497](https://github.com/docker-mailserver/docker-mailserver/pull/2497)
- **[improvement]** Remove invalid URL from SPF message [#2503](https://github.com/docker-mailserver/docker-mailserver/pull/2503)
- **[improvement]** scripts: refactored scripts located under `target/bin/` [#2500](https://github.com/docker-mailserver/docker-mailserver/pull/2500)
- **[improvement]** scripts: refactoring & miscellaneous small changes [#2499](https://github.com/docker-mailserver/docker-mailserver/pull/2499)
- **[improvement]** scripts: refactored `daemon-stack.sh` [#2496](https://github.com/docker-mailserver/docker-mailserver/pull/2496)
- **[fix]** add compatibility for Bash 4 to setup.sh [#2519](https://github.com/docker-mailserver/docker-mailserver/pull/2519)
- **[fix]** tests: disabled "quota exceeded" test [#2511](https://github.com/docker-mailserver/docker-mailserver/pull/2511)
- **[fix]** typo in setup-stack.sh [#2521](https://github.com/docker-mailserver/docker-mailserver/pull/2521)
- **[improvement]** scripts: introduce `_log` to `sedfile` [#2507](https://github.com/docker-mailserver/docker-mailserver/pull/2507)
- **[feature]** create `.github/FUNDING.yml` [#2512](https://github.com/docker-mailserver/docker-mailserver/pull/2512)
- **[improvement]** scripts: refactored `check-for-changes.sh` [#2498](https://github.com/docker-mailserver/docker-mailserver/pull/2498)
- **[improvement]** scripts: remove `DMS_DEBUG` [#2523](https://github.com/docker-mailserver/docker-mailserver/pull/2523)
- **[feature]** firewall: replace `iptables` with `nftables` [#2505](https://github.com/docker-mailserver/docker-mailserver/pull/2505)
- **[improvement]** log: adjust level and message(s) slightly for four messages [#2532](https://github.com/docker-mailserver/docker-mailserver/pull/2532)
- **[improvement]** log: introduce proper log level fallback and env getter function [#2506](https://github.com/docker-mailserver/docker-mailserver/pull/2506)
- **[feature]** scripts: added `TZ` environment variable to set timezone [#2530](https://github.com/docker-mailserver/docker-mailserver/pull/2530)
- **[improvement]** setup: added grace period for account creation [#2531](https://github.com/docker-mailserver/docker-mailserver/pull/2531)
- **[improvement]** refactor: letsencrypt implicit location discovery [#2525](https://github.com/docker-mailserver/docker-mailserver/pull/2525)
- **[improvement]** setup.sh/setup: show usage when no argument is given [#2540](https://github.com/docker-mailserver/docker-mailserver/pull/2540)
- **[improvement]** Dockerfile: Remove not needed ENVs and add comment [#2541](https://github.com/docker-mailserver/docker-mailserver/pull/2541)
- **[improvement]** chore: (setup-stack.sh) Fix a small typo [#2552](https://github.com/docker-mailserver/docker-mailserver/pull/2552)
- **[feature]** Add ban feature to fail2ban script [#2538](https://github.com/docker-mailserver/docker-mailserver/pull/2538)
- **[fix]** Fix changedetector restart loop [#2548](https://github.com/docker-mailserver/docker-mailserver/pull/2548)
- **[improvement]** chore: Drop `setup.sh` DATABASE fallback ENV [#2556](https://github.com/docker-mailserver/docker-mailserver/pull/2556)

## `v10.5.0`

### Critical Changes

1. This release fixes a critical issue for LDAP users, installing a needed package on Debian 11 on build-time. Moreover, a race-condition was eliminated ([#2341](https://github.com/docker-mailserver/docker-mailserver/pull/2341)).
2. A resource leak in `check-for-changes.sh` was fixed ([#2401](https://github.com/docker-mailserver/docker-mailserver/pull/2401))

### Other Minor Changes

1. `SPAMASSASSIN_SPAM_TO_INBOX`'s default changed to `1`. ([#2361](https://github.com/docker-mailserver/docker-mailserver/pull/2361))
2. Changedetector functionality was added to `SSL_TYPE=manual`-setups. ([#2404](https://github.com/docker-mailserver/docker-mailserver/pull/2404))
3. Four new environment variables were introduced: `LOGWATCH_SENDER`, `ENABLE_DNSBL`, `DOVECOT_INET_PROTOCOLS` and `ENABLE_SPAMASSASSIN_KAM`. ([#2362](https://github.com/docker-mailserver/docker-mailserver/pull/2362), [#2342](https://github.com/docker-mailserver/docker-mailserver/pull/2342), [#2358](https://github.com/docker-mailserver/docker-mailserver/pull/2358), [#2418](https://github.com/docker-mailserver/docker-mailserver/pull/2418))
4. There are plenty of bug fixes and documentation enhancements with this release.

### Merged Pull Requests

- **[fix]** added `libldap-common` to packages in Dockerfile in [#2341](https://github.com/docker-mailserver/docker-mailserver/pull/2341)
- **[fix]** Prevent race condition on supervisorctl reload in [#2343](https://github.com/docker-mailserver/docker-mailserver/pull/2343)
- **[docs]** Update links to dovecot docs in [#2351](https://github.com/docker-mailserver/docker-mailserver/pull/2351)
- **[fix]** tests(fix): Align with upstream `testssl` field name change in [#2353](https://github.com/docker-mailserver/docker-mailserver/pull/2353)
- **[improvement]** Make TLS tests more reliable in [#2354](https://github.com/docker-mailserver/docker-mailserver/pull/2354)
- **[feature]** Introduce ENABLE_DNSBL env in [#2342](https://github.com/docker-mailserver/docker-mailserver/pull/2342)
- **[feature]** Introduce DOVECOT_INET_PROTOCOLS env in [#2358](https://github.com/docker-mailserver/docker-mailserver/pull/2358)
- **[fix]** Fix harmless startup errors in [#2357](https://github.com/docker-mailserver/docker-mailserver/pull/2357)
- **[improvement]** Add tests for sedfile wrapper in [#2363](https://github.com/docker-mailserver/docker-mailserver/pull/2363)
- **[feature]** add env var `LOGWATCH_SENDER` in [#2362](https://github.com/docker-mailserver/docker-mailserver/pull/2362)
- **[fix]** Fixed non-number-argument in `listmailuser` in [#2382](https://github.com/docker-mailserver/docker-mailserver/pull/2382)
- **[fix]** docs: Fail2Ban - Fix links for rootless podman in [#2384](https://github.com/docker-mailserver/docker-mailserver/pull/2384)
- **[fix]** docs(kubernetes): fix image name in example in [#2385](https://github.com/docker-mailserver/docker-mailserver/pull/2385)
- **[fix]** SSL documentation contains a small bug #2381 [#2383](https://github.com/docker-mailserver/docker-mailserver/pull/2383)
- **[fix]** get rid of subshell + `exec` in `helper-functions.sh` in [#2401](https://github.com/docker-mailserver/docker-mailserver/pull/2401)
- **[docs]** Rootless Podman security update [#2393](https://github.com/docker-mailserver/docker-mailserver/pull/2393)
- **[fix]** fix: double occurrence of `/etc/postfix/regexp` in [#2397](https://github.com/docker-mailserver/docker-mailserver/pull/2397)
- **[improvement]** consistently make 1 the default value for `SPAMASSASSIN_SPAM_TO_INBOX` in [#2361](https://github.com/docker-mailserver/docker-mailserver/pull/2361)
- **[docs]** added sieve example for subaddress sorting in [#2410](https://github.com/docker-mailserver/docker-mailserver/pull/2410)
- **[feature]** Add changedetector functionality for `${SSL_TYPE} == manual` in [#2404](https://github.com/docker-mailserver/docker-mailserver/pull/2404)
- **[docs]** docs(deps): bump mkdocs-material to v8.2.1 in [#2422](https://github.com/docker-mailserver/docker-mailserver/pull/2422)
- **[feature]** Add SpamAssassin KAM in [#2418](https://github.com/docker-mailserver/docker-mailserver/pull/2418)
- **[improvement]** refactoring: split helper functions into smaller scripts in [#2420](https://github.com/docker-mailserver/docker-mailserver/pull/2420)
- **[fix]** fix: do not add accounts that already exists to account files in [#2419](https://github.com/docker-mailserver/docker-mailserver/pull/2419)

## `v10.4.0`

This release upgrades our base image from Debian 10 to Debian 11.
There is also an important regression fixed for `SSL_TYPE=letsencrypt` users.

- **[fix]** A regression with `check-for-changes.sh` introduced in `v10.3.0` affected `SSL_TYPE=letsencrypt`, preventing detection of cert renewals to restart services (_unless using `acme.json`_) [#2326](https://github.com/docker-mailserver/docker-mailserver/pull/2326)
- **[improvement]** Base image upgraded from Debian 10 Buster to Debian 11 Bullseye [#2116](https://github.com/docker-mailserver/docker-mailserver/pull/2116)
  - Postfix upgraded from `3.4` to `3.5`. Dovecot upgraded from `2.3.4` to `2.3.13`. Python 2 is no longer included in the image, Python 3 remains (_[more information](https://github.com/docker-mailserver/docker-mailserver/pull/2116#issuecomment-955615529)_).
  - `yescrypt` is now supported upstream as a password hash algorithm, `docker-mailserver` continues to use `SHA512-CRYPT` (_[more information](https://github.com/docker-mailserver/docker-mailserver/pull/2116#issuecomment-955800544)_).
- **[chore]** Dovecot statistics service disabled [#2292](https://github.com/docker-mailserver/docker-mailserver/pull/2292)

## `v10.3.0`

**WARNING:** This release had a small regression affecting the detection of changes for certificates provisioned in `/etc/letsencrypt` with the config ENV `SSL_TYPE=letsencrypt`, unless you use Traefik's `acme.json`. If you rely on this functionality to restart Postfix and Dovecot when updating your cert files, this will not work and it is advised to upgrade to `v10.4.0` or newer prior to renewal of your certificates.

- **[fix]** The Dovecot `userdb` will now additionally create "dummy" accounts for basic alias maps (_alias maps to a single real account managed by Dovecot, relaying to external providers aren't affected_) when `ENABLE_QUOTAS=1` (default) as a workaround for Postfix `quota-status` plugin querying Dovecot with inbound mail for a user, which Postfix uses to reject mail if quota has been exceeded (_to avoid risk of blacklisting from spammers abusing backscatter_) [#2248](https://github.com/docker-mailserver/docker-mailserver/pull/2248)
  - **NOTE:** If using aliases that map to another alias or multiple addresses, _this remains a risk_.
- **[fix]** `setup email list` command will no longer attempt to query Dovecot quota status when `ENABLE_QUOTAS` is disabled [#2264](https://github.com/docker-mailserver/docker-mailserver/pull/2264)
- **[fix]** `SSL_DOMAIN` ENV should now work much more reliably [#2274](https://github.com/docker-mailserver/docker-mailserver/pull/2274), [#2278](https://github.com/docker-mailserver/docker-mailserver/pull/2278), [#2279](https://github.com/docker-mailserver/docker-mailserver/pull/2279)
- **[fix]** DKIM - Removed `refile:` (_regex type_) from KeyTable entry in `opendkim.conf`, fixes validation error output from `opendkim-testkey` [#2249](https://github.com/docker-mailserver/docker-mailserver/pull/2249)
- **[fix]** DMARC - Removed quotes around the hostname value in `opendmarc.conf`. This avoids an authentication failure where an OpenDKIM header was previously ignored [#2291](https://github.com/docker-mailserver/docker-mailserver/pull/2291)
- **[fix]** When using `ONE_DIR=1` (default), the `spool-postfix` folder now has the correct permissions carried over. This resolves some failures notably with sieve filters [#2273](https://github.com/docker-mailserver/docker-mailserver/pull/2273)
- **[improvement]** Warnings are now logged for ClamAV and SpamAssassin if they are enabled but Amavis is disabled (_which is required for them to work correctly_) [#2251](https://github.com/docker-mailserver/docker-mailserver/pull/2251)
- **[improvement]** `user-patches.sh` is now invoked via `bash` to assist Kubernetes deployments with `ConfigMap` [#2295](https://github.com/docker-mailserver/docker-mailserver/pull/2295)

### Internal

These changes are primarily internal and are only likely relevant to users that maintain their own modifications related to the changed files.

- **[chore]** Redundant config from Postfix `master.cf` has been removed, it should not affect any users as our images have not included any of the related processes [#2272](https://github.com/docker-mailserver/docker-mailserver/pull/2272)
- **[refactor]** `check-for-changes.sh` was carrying some duplicate code from `setup-stack.sh` that was falling out of sync, they now share common code [#2260](https://github.com/docker-mailserver/docker-mailserver/pull/2260)
- **[refactor]** `acme.json` extraction was refactored into a CLI utility and updated to Python 3 (_required for future upgrade to Debian 11 Bullseye base image_) [#2274](https://github.com/docker-mailserver/docker-mailserver/pull/2274)
- **[refactor]** As part of the Traefik `acme.json` and `SSL_DOMAIN` work, logic for `SSL_TYPE=letsencrypt` was also revised [#2278](https://github.com/docker-mailserver/docker-mailserver/pull/2278)
- **[improvement]** Some minor tweaks to how we derive the internal `HOSTNAME` and `DOMAINNAME` from user configured `hostname` and `domainname` settings [#2280](https://github.com/docker-mailserver/docker-mailserver/pull/2280)

## `v10.2.0`

- You no longer need to maintain a copy of `setup.sh` matching your version release from v10.2 of `docker-mailserver` onwards. Version specific functionality of `setup.sh` has moved into the container itself, while `setup.sh` remains as a convenient wrapper to: `docker exec -it <container name> setup <command>`.
- [`ONE_DIR`](https://docker-mailserver.github.io/docker-mailserver/v10.2/config/environment/#one_dir) now defaults to enabled (`1`).
- For anyone relying on internal location of certificates (_internal copy of mounted files at startup_), the Postfix and Dovecot location of `/etc/postfix/ssl` has changed to `/etc/dms/tls`. This may affect any third-party `user-patches.sh` scripts that depended on this path to update certs.
- The [_Let's Encrypt_ section of our SSL / TLS docs](https://docker-mailserver.github.io/docker-mailserver/v10.2/config/security/ssl#lets-encrypt-recommended) has been brought up to date.

### Bigger scripts-related improvements

- **[scripts]** update `setup.sh` to now use a running container first if one exists [#2134](https://github.com/docker-mailserver/docker-mailserver/pull/2134)
- **[scripts]** included `setup.sh` functionality inside the container to be version independent again [#2174](https://github.com/docker-mailserver/docker-mailserver/pull/2174)
- **[scripts]** `HOSTNAME` and `DOMAINNAME` setup improved [#2175](https://github.com/docker-mailserver/docker-mailserver/pull/2175)
- **[scripts]** `delmailuser` can now delete mailboxed without TLD [#2172](https://github.com/docker-mailserver/docker-mailserver/pull/2172)
- **[scripts]** properly exit on failure ([#2199](https://github.com/docker-mailserver/docker-mailserver/pull/2199) in conjunction with [#2196](https://github.com/docker-mailserver/docker-mailserver/pull/2196))
- **[scripts]** make `setup.sh` completely non-interactive for Podman users [#2201](https://github.com/docker-mailserver/docker-mailserver/pull/2201)

### Security

Some internal refactoring and fixes happened this release cycle in [#2196](https://github.com/docker-mailserver/docker-mailserver/pull/2196):

- **[improve]** The Postfix and Dovecot location of `/etc/postfix/ssl` has changed to `/etc/dms/tls`
- **[improve]** An invalid `SSL_TYPE` or a valid value with an invalid configuration will now panic, exiting the container and emitting a fatal error to the logs
- **[fix]** An unconfigured/empty `SSL_TYPE` ENV now correctly disables SSL support for Dovecot and general Postfix configurations. A reminder that this is unsupported officially, and is only intended for tests and troubleshooting. Use only [a valid `SSL_TYPE`](https://docker-mailserver.github.io/docker-mailserver/v10.2/config/environment/#ssl_type) (_`letsencrypt` and `manual` are recommended_) for production deployments
- **[fix]** `TLS_LEVEL=intermediate` now modifies the system (container) `openssl.cnf` config to set the minimum protocol to TLS 1.0 (_from 1.2_) and cipher-suite support to `DEFAULT@SECLEVEL=1` (_from `2`_). This change is required for Dovecot in upcoming Debian Bullseye upgrade, to be compatible with the `TLS_LEVEL=intermediate` cipher-suite profile. It may affect other software within the container that relies on this openssl config, should you extend the Docker image [#2193](https://github.com/docker-mailserver/docker-mailserver/pull/2193)
- **[fix]** Provide DH parameters (_default: RFC 7919 group `ffdhe406.pem`_) at build-time, instead of during startup. Custom DH parameters regardless of `ONE_DIR` are now only detected when mounted to `/tmp/docker-mailserver/dhparams.pem` [#2192](https://github.com/docker-mailserver/docker-mailserver/pull/2192)
- **[docs]** Revise the _Let's Encrypt_ section of our SSL / TLS docs [#2209](https://github.com/docker-mailserver/docker-mailserver/pull/2209)

### Miscellaneous small additions and changes

- **[ci]** improved caching [#2197](https://github.com/docker-mailserver/docker-mailserver/pull/2197)
- **[ci]** refactored spam tests and introduced common container setup template [#2198](https://github.com/docker-mailserver/docker-mailserver/pull/2198)
- **[fix]** update Fail2Ban wrapper to propagate errors to user [#2170](https://github.com/docker-mailserver/docker-mailserver/pull/2170)
- **[fix]** Dockerfile `sed`'s are now checked [#2158](https://github.com/docker-mailserver/docker-mailserver/pull/2158)
- **[general]** Updated default value of `ONE_DIR` to `1` [#2148](https://github.com/docker-mailserver/docker-mailserver/pull/2148)
- **[docs]** updated Kubernetes documentation [#2111](https://github.com/docker-mailserver/docker-mailserver/pull/2111)
- **[docs]** introduced dedicated Podman documentation [#2179](https://github.com/docker-mailserver/docker-mailserver/pull/2179)
- **[docs]** miscellaneous documentation improvements
- **[misc]** introduced GitHub issue forms for issue templates [#2160](https://github.com/docker-mailserver/docker-mailserver/pull/2160)
- **[misc]** Removed the internal `mkcert.sh` script for Dovecot as it is no longer needed [#2196](https://github.com/docker-mailserver/docker-mailserver/pull/2196)

## `v10.1.2`

This is bug fix release. It reverts [a regression](https://github.com/docker-mailserver/docker-mailserver/issues/2154) introduced with [#2104](https://github.com/docker-mailserver/docker-mailserver/pull/2104).

## `v10.1.1`

This release mainly improves on `v10.1.0` with small bugfixes/improvements and dependency updates

- **[feat]** Add logwatch maillog.conf file to support /var/log/mail/ ([#2112](https://github.com/docker-mailserver/docker-mailserver/pull/2112))
- **[docs]** `CONTRIBUTORS.md` now also shows every code contributor from the past ([#2143](https://github.com/docker-mailserver/docker-mailserver/pull/2143))
- **[improve]** Avoid chmod +x when not needed ([#2127](https://github.com/docker-mailserver/docker-mailserver/pull/2127))
- **[improve]** check-for-changes: performance improvements ([#2104](https://github.com/docker-mailserver/docker-mailserver/pull/2104))
- **[dependency]** Update various dependencies through docs and base image
- **[security]** This release contains also [security fixes for OpenSSL](https://www.openssl.org/news/secadv/20210824.txt)

## `v10.1.0`

This release mainly improves on `v10.0.0` with many bugfixes.

- **[docs]** Various documentation updates ([#2105](https://github.com/docker-mailserver/docker-mailserver/pull/2105), [#2045](https://github.com/docker-mailserver/docker-mailserver/pull/2045), [#2043](https://github.com/docker-mailserver/docker-mailserver/pull/2043), [#2035](https://github.com/docker-mailserver/docker-mailserver/pull/2035), [#2001](https://github.com/docker-mailserver/docker-mailserver/pull/2001))
- **[misc]** Fixed a lot of small bugs, updated dependencies and improved functionality ([#2095](https://github.com/docker-mailserver/docker-mailserver/pull/2095), [#2047](https://github.com/docker-mailserver/docker-mailserver/pull/2047), [#2046](https://github.com/docker-mailserver/docker-mailserver/pull/2046), [#2041](https://github.com/docker-mailserver/docker-mailserver/pull/2041), [#1980](https://github.com/docker-mailserver/docker-mailserver/pull/1980), [#2030](https://github.com/docker-mailserver/docker-mailserver/pull/2030), [#2024](https://github.com/docker-mailserver/docker-mailserver/pull/2024), [#2001](https://github.com/docker-mailserver/docker-mailserver/pull/2001), [#2000](https://github.com/docker-mailserver/docker-mailserver/pull/2000), [#2059](https://github.com/docker-mailserver/docker-mailserver/pull/2059))
- **[feat]** Added dovecot-fts-xapian ([#2064](https://github.com/docker-mailserver/docker-mailserver/pull/2064))
- **[security]** Switch GPG keyserver ([#2051](https://github.com/docker-mailserver/docker-mailserver/pull/2051))

## `v10.0.0`

This release improves on `9.1.0` in many aspect, including general fixes, Fail2Ban, LDAP and documentation. This release contains breaking changes.

- **[general]** Fixed many prose errors (spelling, grammar, indentation).
- **[general]** Documentation is better integrated into the development process and it's visibility within the project increased ([#1878](https://github.com/docker-mailserver/docker-mailserver/pull/1878)).
- **[general]** Added `stop_grace_period:` to example Compose file and supervisord ([#1896](https://github.com/docker-mailserver/docker-mailserver/pull/1896) [#1945](https://github.com/docker-mailserver/docker-mailserver/pull/1945))
- **[general]** `./setup.sh email list` was enhanced, now showing information neatly ([#1898](https://github.com/docker-mailserver/docker-mailserver/pull/1898))
- **[general]** Added update check and notification ([#1976](https://github.com/docker-mailserver/docker-mailserver/pull/1976), [#1951](https://github.com/docker-mailserver/docker-mailserver/pull/1951))
- **[general]** Moved environment variables to the documentation and improvements ([#1948](https://github.com/docker-mailserver/docker-mailserver/pull/1948), [#1947](https://github.com/docker-mailserver/docker-mailserver/pull/1947), [#1931](https://github.com/docker-mailserver/docker-mailserver/pull/1931))
- **[security]** Major Fail2Ban improvements (cleanup, update and breaking changes, see below)
- **[fix]** `./setup.sh email del ...` now works properly
- **[code]** Added color variables to `setup.sh` and improved the script as a whole ([#1879](https://github.com/docker-mailserver/docker-mailserver/pull/1879), [#1886](https://github.com/docker-mailserver/docker-mailserver/pull/1886))
- **[ldap]** Added `LDAP_QUERY_FILTER_SENDERS` ([#1902](https://github.com/docker-mailserver/docker-mailserver/pull/1902))
- **[ldap]** Use dovecots LDAP `uris` connect option instead of `hosts` ([#1901](https://github.com/docker-mailserver/docker-mailserver/pull/1901))
- **[ldap]** Complete rework of LDAP documentation ([#1921](https://github.com/docker-mailserver/docker-mailserver/pull/1921))
- **[docs]** PRs that contain changes to docs will now be commented with a preview link ([#1988](https://github.com/docker-mailserver/docker-mailserver/pull/1988))

### Breaking Changes

- **[security]** Fail2Ban adjustments:
  - Fail2ban v0.11.2 is now used ([#1965](https://github.com/docker-mailserver/docker-mailserver/pull/1965)).
  - The previous F2B config (from an old Debian release) has been replaced with the latest default config for F2B shipped by Debian 10.
  - The new default blocktype is now `DROP`, not `REJECT` ([#1914](https://github.com/docker-mailserver/docker-mailserver/pull/1914)).
  - A ban now applies to all ports (`iptables-allports`), not just the ones that were "attacked" ([#1914](https://github.com/docker-mailserver/docker-mailserver/pull/1914)).
  - Fail2ban 0.11 is totally compatible to 0.10, but the database got some new tables and fields (auto-converted during the first start), so once updated to DMS 10.0.0, you have to remove the database `mailstate:/lib-fail2ban/fail2ban.sqlite3` if you would need to downgrade to DMS 9.1.0 for some reason.
- **[ldap]** Removed `SASLAUTHD_LDAP_SSL`. Instead provide a protocol in `SASLAUTHD_LDAP_SERVER` and adjust `SASLAUTHD_LDAP_` default values ([#1989](https://github.com/docker-mailserver/docker-mailserver/pull/1989)).
- **[general]** Removed `stable` release tag ([#1975](https://github.com/docker-mailserver/docker-mailserver/pull/1975)):
  - Scheduled builds are now based off `edge`.
  - Instead of `stable`, please use the latest version tag available (_or the `latest` tag_).
  - The `stable` image tag will be removed from DockerHub in the near future.
- **[setup]** Removed `./setup config ssl` command (_deprecated since v9_). `SSL_TYPE=self-signed` remains supported however. ([`dc8f49de`](https://github.com/docker-mailserver/docker-mailserver/commit/dc8f49de548e2c2e2aa321841585153a99cd3858), [#2021](https://github.com/docker-mailserver/docker-mailserver/pull/2021))

## `v9.1.0`

This release marks the breakpoint where the wiki was transferred to a [reworked documentation](https://docker-mailserver.github.io/docker-mailserver/latest/)

- **[feat]** Introduce ENABLE_AMAVIS env ([#1866](https://github.com/docker-mailserver/docker-mailserver/pull/1866))
- **[docs]** Move wiki to gh-pages ([#1826](https://github.com/docker-mailserver/docker-mailserver/pull/1826)) - Special thanks to @polarathene 👨🏻‍💻
  - You can [edit the docs](https://github.com/docker-mailserver/docker-mailserver/tree/master/docs/content) now directly with your code changes
  - Documentation is now versioned related to docker image versions and viewable here: <https://docker-mailserver.github.io/docker-mailserver/latest/>

## `v9.0.1`

A small update on the notification function which was made more stable as well as minor fixes.

- **[fix]** `_notify` cannot fail anymore - non-zero returns lead to unintended behavior in the past when `DMS_DEBUG` was not set or `0`
- **[refactor]** `check-for-changes.sh` now uses `_notify`

## `v9.0.0`

- **[feat]** Support extra `user_attributes` in accounts configuration ([#1792](https://github.com/docker-mailserver/docker-mailserver/pull/1792))
- **[feat]** Add possibility to use a custom dkim selector ([#1811](https://github.com/docker-mailserver/docker-mailserver/pull/1811))
- **[feat]** TLS: Dual (aka hybrid) certificate support! (eg ECDSA certificate with an RSA fallback for broader compatibility) ([#1801](https://github.com/docker-mailserver/docker-mailserver/pull/1801)).
  - This feature is presently only for `SSL_TYPE=manual`, all you need to do is provide your fallback certificate to the `SSL_ALT_CERT_PATH` and `SSL_ALT_KEY_PATH` ENV vars, just like your primary certificate would be setup for manual mode.
- **[security]** TLS: You can now use ECDSA certificates! ([#1802](https://github.com/docker-mailserver/docker-mailserver/pull/1802))
  - Warning: ECDSA may not be supported by legacy systems (most pre-2014). You can provide an RSA certificate as a fallback.
- **[fix]** TLS: For some docker-compose setups when restarting the docker-mailserver container, internal config state may have been persisted despite making changes that should reconfigure TLS (eg changing `SSL_TYPE` or replacing the certificate file) ([#1801](https://github.com/docker-mailserver/docker-mailserver/pull/1801)).
- **[refactor]** Split `start-mailserver.sh` ([#1820](https://github.com/docker-mailserver/docker-mailserver/pull/1820))
- **[fix]** Linting now uses local path to remove the sudo dependency ([#1831](https://github.com/docker-mailserver/docker-mailserver/pull/1831)).

### Breaking Changes

- **[security]** TLS: `TLS_LEVEL=modern` has changed the server-side preference order to 128-bit before 256-bit encryption ([#1802](https://github.com/docker-mailserver/docker-mailserver/pull/1802)).
  - NOTE: This is still very secure but may result in misleading lower scores/grades from security audit websites.
- **[security]** TLS: `TLS_LEVEL=modern` removed support for AES-CBC cipher suites and follows best practices by supporting only AEAD cipher suites ([#1802](https://github.com/docker-mailserver/docker-mailserver/pull/1802)).
  - NOTE: As TLS 1.2 is the minimum required for modern already, AEAD cipher suites should already be supported and preferred.
- **[security]** TLS: `TLS_LEVEL=intermediate` has removed support for cipher suites using RSA for key exchange (only available with an RSA certificate) ([#1802](https://github.com/docker-mailserver/docker-mailserver/pull/1802)).
  - NOTE: This only affects Dovecot which supported 5 extra cipher suites using AES-CBC and AES-GCM. Your users MUA clients should be unaffected, preferring ECDHE or DHE for key exchange.
- **[refactor]** Complete refactoring of opendkim script ([#1812](https://github.com/docker-mailserver/docker-mailserver/pull/1812)).
  - NOTE: Use `./setup.sh config dkim help` to see the new syntax.

## `v8.0.1`

This release is a hotfix for #1781.

- **[spam]** `bl.spamcop.net` was removed from the list of spam lists since the domain expired and became unusable

## `v8.0.0`

The transfer of the old repository to the new organization has completed. This release marks the new starting point for `docker-mailserver` in the `docker-mailserver` organization. Various improvements were made, small bugs fixed and the complete CI was transferred.

- **[general]** transferred the whole repository to `docker-mailserver/docker-mailserver`
- **[general]** adjusted `README.md` and split off `ENVIRONMENT.md`
- **[ci]** usage of the GitHub Container Registry
- **[ci]** switched from TravisCI to **GitHub Actions for CI/CD**
  - now building images for `amd64` and `arm/v7` and `arm/64`
  - integrated stale issues action to automatically close stale issues
  - adjusted issue templates
- **[build]** completely refactored and improved the `Dockerfile`
- **[build]** improved the `Makefile`
- **[image improvement]** added a proper init process
- **[image improvement]** improved logging significantly
- **[image improvement]** major LDAP improvements
- **[bugfixes]** miscellaneous bug fixes and improvements

### Breaking changes of release `8.0.0`

- **[image improvement]** log-level now defaults to `warn`
- **[image improvement]** DKIM default key size now 4096
- **[general]** the `:latest` tag is now the latest release and `:edge` represents the latest push on `master`
- **[general]** URL changed from `tomav/...` to `docker-mailserver/...`

## `v7.2.0`

- **[scripts]** refactored `target/bin/`
- **[scripts]** redesigned environment variable use
- **[general]** added Code of Conduct
- **[general]** added missing Dovecot descriptions
- **[tests]** enhanced and refactored all tests

## `v7.1.0`

- **[scripts]** use of default variables has changed slightly (consult [environment variables](./ENVIRONMENT.md))
- **[scripts]** Added coherent coding style and linting
- **[scripts]** Added option to use non-default network interface
- **[general]** new contributing guidelines were added
- **[general]** SELinux is now supported
