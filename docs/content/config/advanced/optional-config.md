---
title: 'Advanced | Optional Configuration'
hide:
  - toc # Hide Table of Contents for this page
---

## Volumes

DMS has several locations in the container which may be worth persisting externally via [Docker Volumes][docker-docs::volumes].

- Often you will want to prefer [bind mount volumes][docker-docs::volumes::bind-mount] for easy access to files at a local location on your filesystem.
- As a convention for our docs and example configs, the local location has the common prefix `docker-data/dms/` for grouping these related volumes.
- DMS changes file ownership and permissions in these volumes. Read about [volume permissions and network storage][docs-debugging-volumes] before using remote storage.

/// info | Reference - Volumes for DMS

Our docs may refer to these DMS specific volumes only by name, or the host/container path for brevity.

- [Config](#volumes-config): `docker-data/dms/config/` => `/tmp/docker-mailserver/`
- [Mail Storage](#volumes-mail): `docker-data/dms/mail-data/` => `/var/mail/`
- [State](#volumes-state): `docker-data/dms/mail-state/` => `/var/mail-state/`
- [Logs](#volumes-log): `docker-data/dms/mail-logs/` => `/var/log/mail/`
///

### Mail Storage Volume { #volumes-mail }

This is the location where mail is delivered to your mailboxes.

### State Volume { #volumes-state }

Run-time specific state lives here, but so does some data you may want to keep if a failure event occurs (_crash, power loss_).

/// example | Examples of relevant data

- The Postfix queue (eg: mail pending delivery attempt)
- Fail2Ban blocks.
- The ClamAV signature database (_[downloaded on the first start][docs::env::enable-clamav]_).
- Valkey storage for Rspamd.
///

/// info | When a volume is mounted to `/var/mail-state/`

- Service run-time data is [consolidated into the `/var/mail-state/` directory][mail-state-folders]. Otherwise the original locations vary and would need to be mounted individually.
- The original locations are updated with symlinks to redirect to their new path in `/var/mail-state/` (_eg: `/var/lib/valkey` => `/var/mail-state/lib-valkey/`_).

Supported services: Postfix, Dovecot, Fail2Ban, Amavis, PostGrey, ClamAV, SpamAssassin, Rspamd & Valkey, Fetchmail, Getmail, LogRotate, PostSRSd, MTA-STS.
///

/// tip

Sometimes it is helpful to disable this volume when troubleshooting to verify if the data stored here is in a bad state (_eg: caused by a failure event_).
///

[mail-state-folders]: https://github.com/docker-mailserver/docker-mailserver/blob/master/rootfs/usr/local/lib/dms/startup/setup.d/mail_state.sh

### Logs Volume { #volumes-log }

This can be a useful volume to persist for troubleshooting needs for the full set of log files.

### Config Volume { #volumes-config }

Most configuration files for Postfix, Dovecot, etc. are persisted here.

This is a list of all configuration files and directories which are optional, automatically generated / updated by our `setup` CLI, or other internal scripts.

#### Providing files from `compose.yaml` { #configs-compose }

Instead of creating a file in the config volume, you can embed it in `compose.yaml` with [Compose `configs`][docker-docs::compose-configs] (_`content` requires Docker Compose `v2.23.1` or newer_). For example, to provision accounts in advance for an automated deployment:

```yaml title="compose.yaml"
services:
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    environment:
      - DMS_FQDN=mail.example.com
      # Without TLS, only for testing:
      - DMS_SSL_TYPE=none
    configs:
      - source: dms-accounts
        target: /tmp/docker-mailserver/postfix-accounts.cf

configs:
  dms-accounts:
    # Password of this example account: `secret`
    content: |
      user@example.com|{SHA512-CRYPT}$$6$$sbgFRCmQ.KWS5ryb$$EsWrlYosiadgdUOxCBHY0DQ3qFbeudDhNMqHs6jZt.8gmxUwiLVy738knqkHD4zj4amkb296HFqQ3yDq4UXt8.
```

Create the line for your own account with the command below, then replace every `$` with `$$` so that Compose does not treat it as a variable:

```sh
docker run --rm -it ghcr.io/docker-mailserver/docker-mailserver:latest bash -c 'setup email add admin@example.com && cat /tmp/docker-mailserver/postfix-accounts.cf'
```

/// warning | `compose.yaml` is the source of such a file

Changes made to it inside the container, for example with `setup email add`, are lost when the container is recreated. Also do not use `configs` for a file that exists in your config volume: Compose writes into the volume and overwrites it.
///

#### Directories

- **sieve-filter:** directory for sieve filter scripts. (Docs: [Sieve][docs-sieve])
- **sieve-pipe:** directory for sieve pipe scripts. (Docs: [Sieve][docs-sieve])
- **opendkim:** DKIM directory. Auto-configurable via [`setup.sh config dkim`][docs-setupsh]. (Docs: [DKIM][docs-dkim])
- **ssl:** SSL Certificate directory if `DMS_SSL_TYPE` is set to `self-signed` or `custom`. (Docs: [SSL][docs-ssl])
- **rspamd:** Override directory for custom settings when using Rspamd (Docs: [Rspamd][docs-rspamd-override-d])

#### Files

- **{user_email_address}.dovecot.sieve:** User specific Sieve filter file. (Docs: [Sieve][docs-sieve])
- **before.dovecot.sieve:** Global Sieve filter file, applied prior to the `${login}.dovecot.sieve` filter. (Docs: [Sieve][docs-sieve])
- **after.dovecot.sieve**: Global Sieve filter file, applied after the `${login}.dovecot.sieve` filter. (Docs: [Sieve][docs-sieve])
- **postfix-main.cf:** Every line will be added to the postfix main configuration. (Docs: [Override Postfix Defaults][docs-override-postfix])
- **postfix-master.cf:** Every line will be passed through `postconf -P`, it is **not** appended as a whole. (Docs: [Override Postfix Defaults][docs-override-postfix])
- **postfix-accounts.cf:** User accounts file. Modify via the [`setup.sh email`][docs-setupsh] script.
- **postfix-send-access.cf:** List of users denied sending. Modify via [`setup.sh email restrict`][docs-setupsh]. (Docs: [Restrict Senders and Recipients][docs-restrict-access])
- **postfix-receive-access.cf:** List of users denied receiving. Modify via [`setup.sh email restrict`][docs-setupsh]. (Docs: [Restrict Senders and Recipients][docs-restrict-access])
- **postfix-virtual.cf:** Alias configuration file. Modify via [`setup.sh alias`][docs-setupsh].
- **postfix-sasl-password.cf:** listing of relayed domains with their respective `<username>:<password>`. Modify via `setup.sh relay add-auth <domain> <username> [<password>]` and `setup.sh relay del <domain>`. (Docs: [Relay-Hosts Auth][docs::relay-hosts::advanced])
- **postfix-relaymap.cf:** domain-specific relays and exclusions. Modify via `setup.sh relay add-domain`, `setup.sh relay exclude-domain` and `setup.sh relay del`. (Docs: [Relay-Hosts Senders][docs::relay-hosts::advanced])
- **postfix-regexp.cf:** Regular expression alias file. (Docs: [Aliases][docs-aliases-regex])
- **postfix-senders.cf:** Additional sender addresses that accounts may use with `DMS_SPOOF_PROTECTION=1`. (Docs: [Additional Sender Addresses][docs-additional-senders])
- **ldap-{users,groups,aliases,domains,senders}.cf:** Settings for the Postfix LDAP lookup tables, merged into the generated configs `/etc/postfix/ldap/*.cf`. (Docs: [LDAP][docs-ldap-postfix])
- **whitelist_clients.local:** Whitelisted domains, not considered by postgrey. Enter one host or domain per line.
- **whitelist_recipients:** Recipients which postgrey does not greylist, one per line. Replaces the default list (`postmaster@` and `abuse@`), so keep those two entries in your file.
- **spamassassin-rules.cf:** Anti-spam rules for Spamassassin. (Docs: [FAQ - SpamAssassin Rules][docs-faq-spamrules])
- **fail2ban-fail2ban.cf:** Additional config options for `fail2ban.cf`. (Docs: [Fail2Ban][docs-fail2ban])
- **fail2ban-jail.cf:** Additional config options for fail2ban's jail behavior. (Docs: [Fail2Ban][docs-fail2ban])
- **amavis.cf:** replaces the `/etc/amavis/conf.d/50-user` file
- **dovecot.cf:** replaces `/etc/dovecot/local.conf`. (Docs: [Override Dovecot Defaults][docs-override-dovecot])
- **dovecot-app-passwords.cf:** app-specific passwords, only used if you configure them in `dovecot.cf`. (Docs: [App-Specific Passwords][docs-app-passwords])
- **dovecot-quotas.cf:** list of custom quotas per mailbox. (Docs: [Accounts][docs-accounts-quota])
- **dovecot-shares.cf:** list of shared mailbox rights. (Docs: [Shared Mailboxes][docs-shared-mailboxes])
- **user-patches.sh:** this file will be run after all configuration files are set up, but before the postfix, amavis and other daemons are started. (Docs: [FAQ - How to adjust settings with the `user-patches.sh` script][docs-faq-userpatches])
- **rspamd/custom-commands.conf:** list of simple commands to adjust Rspamd modules in an easy way (Docs: [Rspamd][docs-rspamd-commands])

[docker-docs::compose-configs]: https://docs.docker.com/reference/compose-file/configs/
[docker-docs::volumes]: https://docs.docker.com/engine/storage/volumes/
[docker-docs::volumes::bind-mount]: https://docs.docker.com/engine/storage/bind-mounts/

[docs-accounts-quota]: ../../config/account-management/provisioner/file.md#quotas
[docs-additional-senders]: ../../config/account-management/provisioner/file.md#additional-sender-addresses
[docs-aliases-regex]: ../../config/account-management/provisioner/file.md#configuring-regex-aliases
[docs-dkim]: ../../config/best-practices/dkim_dmarc_spf.md#dkim
[docs-fail2ban]: ../../config/security/fail2ban.md
[docs-faq-spamrules]: ../../faq.md#how-can-i-manage-my-custom-spamassassin-rules
[docs-faq-userpatches]: ../../faq.md#how-to-adjust-settings-with-the-user-patchessh-script
[docs::env::enable-clamav]: ../environment.md#dms_enable_clamav
[docs-override-postfix]: ./override-defaults/postfix.md
[docs-restrict-access]: ../../config/account-management/supplementary/restrict-access.md
[docs-app-passwords]: ../account-management/supplementary/app-passwords.md
[docs-override-dovecot]: ./override-defaults/dovecot.md
[docs::relay-hosts::advanced]: ./mail-forwarding/relay-hosts.md#advanced-configuration
[docs-sieve]: ./mail-sieve.md
[docs-debugging-volumes]: ../debugging.md#volumes
[docs-setupsh]: ../../config/setup.sh.md
[docs-ssl]: ../../config/security/ssl.md
[docs-rspamd-override-d]: ../security/rspamd.md#providing-custom-settings-overriding-settings
[docs-rspamd-commands]: ../security/rspamd.md#with-the-help-of-a-custom-file
[docs-ldap-postfix]: ../../config/account-management/provisioner/ldap.md#dms_postfix_kind_query_filter
[docs-shared-mailboxes]: ../../config/account-management/supplementary/shared-mailboxes.md
