---
title: 'Advanced | Change Detection'
---

DMS runs a _change detection_ service (`changedetector`) that watches a fixed set of files and applies changes to the running services. This is why `setup email add` and the other `setup` commands that edit the [config volume][docs::optional-config::volumes-config] take effect without restarting the container.

/// info | Overview

- The service is always started, there is no ENV to disable it.
- It polls, it does not use file system notifications. The wait between two checks is [`DMS_CONFIG_POLL`][docs::env::dms-config-poll] seconds (_default: `2`_), so a change is applied a short while after it was made.
- It compares the SHA-512 hashes of the monitored files. Only a change to the content of a file counts, touching a file does not.
- Only the files listed on this page are monitored. For all other files, see [Other Files](#other-files).
///

## Monitored Files

### Config Volume

These files in `docker-data/dms/config/` (_`/tmp/docker-mailserver/` in the container_) are monitored:

- `postfix-accounts.cf`
- `postfix-virtual.cf`
- `postfix-aliases.cf`
- `postfix-regexp.cf`
- `postfix-senders.cf`
- `postfix-relaymap.cf`
- `postfix-sasl-password.cf`
- `dovecot-quotas.cf`
- `dovecot-masters.cf`
- `dovecot-shares.cf`
- `*.dovecot.sieve` (_the global `before.dovecot.sieve` / `after.dovecot.sieve` and the per-account `<LOGIN>.dovecot.sieve` [Sieve scripts][docs::sieve]_)
- Every file in the `rspamd/` directory (_only with `DMS_ENABLE_RSPAMD=1`_)

A file that does not exist is skipped. When it is created later, that counts as a change.

### TLS Certificates

- With `DMS_SSL_TYPE=manual`: the files that `DMS_SSL_CERT_PATH`, `DMS_SSL_KEY_PATH`, `DMS_SSL_ALT_CERT_PATH` and `DMS_SSL_ALT_KEY_PATH` point to.
- With `DMS_SSL_TYPE=letsencrypt`: `/etc/letsencrypt/acme.json` (_the certificate store of Traefik_) and the `*.pem` files in `/etc/letsencrypt/live/<NAME>/`, where `<NAME>` is each of `DMS_SSL_DOMAIN` (_without a wildcard prefix `*.`_), the FQDN of the container (_`mail.example.com`_) and its domain name (_`example.com`_).

## What Happens on a Change

At the end of the container setup, DMS stores the hash of each monitored file. A change is detected when a hash differs from the stored one (_or is new_). Then the service logs `Change detected`, applies the changes below, and stores the new hashes.

| Changed file                                      | What DMS applies                                                                                                 |
| :------------------------------------------------ | :--------------------------------------------------------------------------------------------------------------- |
| `postfix-accounts.cf`, `postfix-virtual.cf`       | The managed domains (_`/etc/postfix/vhost`_), the Dovecot and Postfix accounts, the virtual aliases, the relay config |
| `postfix-aliases.cf`                              | The Dovecot and Postfix accounts, the system aliases (_`/etc/aliases`_)                                          |
| `postfix-regexp.cf`                               | The regexp aliases                                                                                               |
| `postfix-senders.cf`                              | The additional sender addresses of accounts (_`DMS_SPOOF_PROTECTION=1`_)                                             |
| `dovecot-quotas.cf`                               | The Dovecot and Postfix accounts                                                                                 |
| `dovecot-masters.cf`                              | The Dovecot master accounts                                                                                      |
| `before.dovecot.sieve`, `after.dovecot.sieve`     | The global Sieve scripts are compiled and put into place (_unless `DMS_SMTP_ONLY=1`_). [A script with errors][docs::sieve] does not replace the previous one |
| `<LOGIN>.dovecot.sieve`                           | The Dovecot and Postfix accounts, which copies the script into the home directory of the account. [A script with errors][docs::sieve] does not replace the previous one |
| `dovecot-shares.cf`                               | The shared mailbox rights (_`DMS_ENABLE_SHARED_MAILBOXES=1`_)                                                        |
| `postfix-relaymap.cf`, `postfix-sasl-password.cf` | The relay config                                                                                                 |
| Files in `rspamd/`                                | A change in `override.d/` or to `custom-commands.conf` rebuilds `/etc/rspamd/override.d/`: its contents are replaced with `override.d/`, and `custom-commands.conf` is applied on top. Then Rspamd is reloaded |
| Certificate files of `DMS_SSL_TYPE=manual`            | The certificates are copied to the directory that Postfix and Dovecot use                                        |
| `acme.json`                                       | The certificate is extracted from it. Nothing else is done (_no reload_) when it is the same as before, e.g. after Traefik renewed the certificate of another service |

Every other detected change ends with a reload of Postfix and (_unless `DMS_SMTP_ONLY=1`_) Dovecot. With `DMS_ENABLE_AMAVIS=1`, Amavis is reloaded too when the managed domains changed. Changed `.pem` files in `/etc/letsencrypt/live/` (_without `acme.json`_) only trigger these reloads.

/// note | `DMS_ACCOUNT_PROVISIONER=LDAP`

With the LDAP provisioner only the TLS certificates, `dovecot-masters.cf`, the global Sieve scripts and the `rspamd/` files are handled (_plus the reloads_). The accounts, aliases and relay config of the table above are not processed, as the accounts are not managed through these files.
///

## Other Files

Changes to files that are not monitored, like `postfix-main.cf`, `postfix-master.cf`, `dovecot.cf` or `user-patches.sh`, are only applied when a new container starts. Restarting an existing container skips most of the setup, so recreate it (_for example with `docker compose up -d --force-recreate`_).

## Logs

The service writes to its own log file:

```bash
docker exec <CONTAINER NAME> tail -f /var/log/supervisor/changedetector.log
```

- `Change detected` is logged at the default `DMS_LOG_LEVEL=info`.
- `DMS_LOG_LEVEL=debug` also logs when the services are reloaded and when the handling of the change completed.
- `DMS_LOG_LEVEL=trace` also logs which parts of the config are regenerated, like `Regenerating accounts (Dovecot + Postfix)`.

## Limitations

- Deleting a monitored file is detected, and the services are reloaded, but nothing that is derived from the file is regenerated. Empty the file instead of deleting it, or recreate the container. The exception are the Sieve scripts (_`*.dovecot.sieve`_): their installed copy is removed. The script of an account is kept when it no longer matches the deleted file (_for example after a change through ManageSieve_).
- The files written by `setup email restrict` (_`postfix-send-access.cf` and `postfix-receive-access.cf`_) are not monitored.

/// details | Technical Details
    type: abstract

- The service is the script [`check-for-changes.sh`][gh::check-for-changes], which is started by `supervisord`. The monitored files are listed in [`change-detection.sh`][gh::monitored-configs].
- While the service applies a change, it holds the lock file `check-for-changes.sh.lock` in the config volume. The `setup` commands that change accounts, aliases, quotas, shares, relay hosts or access restrictions hold the same lock. They wait for each other and for the service, also when several containers share a config volume. A lock that is older than one minute is considered stale and removed.
///

[docs::sieve]: ./mail-sieve.md
[docs::env::dms-config-poll]: ../environment.md#dms_config_poll
[docs::optional-config::volumes-config]: ./optional-config.md#volumes-config
[gh::check-for-changes]: https://github.com/docker-mailserver/docker-mailserver/blob/master/rootfs/usr/local/lib/dms/check-for-changes.sh
[gh::monitored-configs]: https://github.com/docker-mailserver/docker-mailserver/blob/master/rootfs/usr/local/lib/dms/helpers/change-detection.sh
