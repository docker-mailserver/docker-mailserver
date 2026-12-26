---
title: 'Override the Default Configs | Dovecot'
---

## Add Configuration

The Dovecot configuration of DMS can easily be extended providing a `docker-data/dms/config/dovecot.cf` file.
[Dovecot documentation](https://doc.dovecot.org/2.4.1/core/config/overview.html) remains the best place to find configuration options.

Your DMS folder structure should look like this example:

```txt
├── docker-data/dms/config
│   ├── dovecot.cf
│   ├── postfix-accounts.cf
│   └── postfix-virtual.cf
├── compose.yaml
└── README.md
```

One common option to change is the maximum number of connections per user:

```ini
mail_max_userip_connections = 100
```

Another important option is the `default_process_limit` (defaults to `100`). If high-security mode is enabled you'll need to make sure this count is higher than the maximum number of users that can be logged in simultaneously.

This limit is quickly reached if users connect to DMS with multiple end devices.

## Override Configuration

DMS ships its own, self-contained Dovecot configuration. It does not depend on the configuration files that Debian or the Dovecot Community Edition (CE) packages provide. The main file `/etc/dovecot/dovecot.conf` is read by Dovecot in this order:

1. The settings of DMS itself (_`/etc/dovecot/dovecot.conf`, some of them are adjusted at startup according to ENV_)
2. All `*.conf` files in `/etc/dovecot/features.d/` (_features that DMS enabled_)
3. All `*.conf` files in `/etc/dovecot/conf.d/` (_your own files_)
4. `/etc/dovecot/local.conf` (_your `dovecot.cf`_)

Settings that are read later override earlier ones, while sections like `namespace` or `mailbox` and boolean lists like `mail_plugins` are merged. Thus you rarely need to replace a file: add your own file to `/etc/dovecot/conf.d/` instead. It overrides the features, regardless of its file name. For each file you want to add, add a list entry under the `volumes` key:

```yaml
services:
  mailserver:
    volumes:
      - ./docker-data/dms/mail-data/:/var/mail/
      - ./docker-data/dms/config/dovecot/90-custom.conf:/etc/dovecot/conf.d/90-custom.conf:ro
```

/// note | Features

DMS copies the optional features it enables from `/etc/dovecot/features/` to `/etc/dovecot/features.d/` during startup (_`auth-passwdfile.conf`, `auth-ldap.conf`, `auth-oauth2.conf`, `proxy-protocol.conf`, `quota.conf`, `rspamd-learn.conf` and `shared-mailboxes.conf`_). Any file in `conf.d/` overrides them.

To adjust a feature, override its settings in your own file or in `dovecot.cf`. To inspect it, run `docker exec mailserver cat /etc/dovecot/features/<NAME>.conf`.
///

You can obtain the configuration of DMS from the running container (_where `mailserver` is the container name_), to see which settings you can override:

```sh
docker exec mailserver cat /etc/dovecot/dovecot.conf
```

## Store Attachments Separately

With the `sdbox` or `mdbox` mailbox format, Dovecot can store large attachments in a directory of their own, for example on a different disk. With `maildir` (_the default_) the setting has no effect.

/// example

```yaml title="compose.yaml"
services:
  mailserver:
    environment:
      - DMS_DOVECOT_MAILBOX_FORMAT=sdbox
    volumes:
      - ./docker-data/dms/mail-attachments/:/var/mail-attachments/
```

```ini title="docker-data/dms/config/dovecot.cf"
mail_ext_attachment_path = /var/mail-attachments
# Smaller attachments stay in the mail:
mail_ext_attachment_min_size = 128k

# Required: the driver that writes the files
mail_ext_attachment {
  fs posix {
  }
}
```

Dovecot must be able to write to the directory, so make it owned by the user of the mail files (_[`DMS_VMAIL_UID` and `DMS_VMAIL_GID`][docs::env::dms-vmail-uid]_):

```sh
mkdir -p docker-data/dms/mail-attachments
sudo chown 5000:5000 docker-data/dms/mail-attachments
```
///

/// warning

- Back up this directory together with the mail data, one is incomplete without the other.
- Do not change the path once attachments are stored there.
- Changing `DMS_DOVECOT_MAILBOX_FORMAT` does not convert existing mail.
- Dovecot 2.3 named these settings `mail_attachment_dir`, `mail_attachment_min_size` and `mail_attachment_fs`.
///

## Statistics

DMS keeps Dovecot's upstream defaults for the `stats` service. To verify it works, run:

```sh
docker exec -it mailserver doveadm -f table stats dump
```

To collect metrics or expose them via the OpenMetrics `http` listener, add the relevant configuration to `dovecot.cf` as described in the [Dovecot statistics docs](https://doc.dovecot.org/main/core/config/statistics.html).

### OpenMetrics Example

Dovecot only counts what you define as a `metric`. This `dovecot.cf` enables the `http` listener of the `stats` service and counts successful and failed authentications and delivered mails:

```ini
service stats {
  inet_listener http {
    port = 9900
  }
}

metric auth_success {
  filter = event=auth_request_finished AND success=yes
}

metric auth_failures {
  filter = event=auth_request_finished AND NOT success=yes
}

metric mail_delivered {
  filter = event=mail_delivery_finished
}
```

`auth_success` and `auth_failures` count every authentication request, not only IMAP logins (_also SMTP submission and `doveadm auth test`, for example_). User lookups and deliveries via LMTP are not counted.

After recreating the container (_for example with `docker compose up -d --force-recreate`, a restart does not apply `dovecot.cf`_), the metrics are available at `/metrics`. This is the output after one successful login, one failed login and one delivered mail:

```console
$ docker exec mailserver curl -s http://127.0.0.1:9900/metrics
# TYPE dovecot_auth_success counter
dovecot_auth_success_total 1
# TYPE dovecot_auth_failures counter
dovecot_auth_failures_total 1
# TYPE dovecot_mail_delivered counter
dovecot_mail_delivered_total 1
```

The default permissions of the `stats` sockets are sufficient, no further configuration is needed. See the [list of events](https://doc.dovecot.org/main/core/summaries/events.html) for other metrics.

/// warning | The listener has no authentication

Anyone who can reach port `9900` can read the metrics. Do not publish the port (_no `ports:` entry in `compose.yaml`_). The listener binds to all interfaces: with `network_mode: host` it is reachable on every interface of the host, and in Kubernetes from the whole cluster, so restrict it there with a firewall or a `NetworkPolicy`. Let your scraper reach it over a private Docker network that only DMS and the scraper share, for example with this Prometheus `scrape_configs` entry (_`mailserver` is the container or service name_):

```yaml
scrape_configs:
  - job_name: dovecot
    static_configs:
      - targets: ['mailserver:9900']
```

///

## Debugging

To debug your dovecot configuration you can use:

- This command: `./setup.sh debug login doveconf | grep <some-keyword>`
- Or: `docker exec -it mailserver doveconf | grep <some-keyword>`

`doveconf` shows the configuration that Dovecot reads from the files, and it reports errors in them. It does not change anything, use `dovecot.cf` for that.

```sh
# Only the settings that differ from the defaults of Dovecot:
docker exec mailserver doveconf -n
# One setting, its value and its default:
docker exec mailserver doveconf mail_max_userip_connections
docker exec mailserver doveconf -d mail_max_userip_connections
```

Configuration examples written for Dovecot 2.3 often fail with Dovecot 2.4, see the [upgrade notes of Dovecot][dovecot-docs::upgrade].

/// note
[`setup.sh`][github-file-setupsh] is included in the DMS repository. Make sure to use the one matching your image version release.
///

The file `docker-data/dms/config/dovecot.cf` is copied internally to `/etc/dovecot/local.conf`. To verify the file content, run:

```sh
docker exec -it mailserver cat /etc/dovecot/local.conf
```

[docs::env::dms-vmail-uid]: ../../environment.md#dms_vmail_uid
[dovecot-docs::upgrade]: https://doc.dovecot.org/main/installation/upgrade/2.3-to-2.4.html
[github-file-setupsh]: https://github.com/docker-mailserver/docker-mailserver/blob/master/setup.sh
