---
title: 'Mail Forwarding | Relay Hosts'
---

## What is a Relay Host?

A relay host (_[smarthost][wikipedia::smarthost]_) is another MTA that delivers your outbound mail for you, for example [AWS SES][smarthost::aws-ses], [Mailgun][smarthost::mailgun], [Mailjet][smarthost::mailjet] or [SendGrid][smarthost::sendgrid]. This is helpful when your network provider blocks outbound connections on port 25, or to improve delivery via the established reputation of the relay service.

## Configuration

Most setups only need these three ENV:

```yaml title="compose.yaml"
services:
  mailserver:
    environment:
      - DMS_DEFAULT_RELAY_HOST=[smtp.relay-service.example]:587
      - DMS_RELAY_USER=your-username
      - DMS_RELAY_PASSWORD=your-password
```

- All outbound mail is now sent through the relay host, whatever the sender domain. Incoming mail for your own domains is not affected.
- With credentials configured, DMS requires a TLS connection to the relay host (_STARTTLS on port 587_).
- The `[ ]` around the hostname tells Postfix to connect to that host, instead of looking up its MX records.
- ENV changes only apply to a new container (_`docker compose up -d`_), not after a restart.

/// tip

To keep the password out of your ENV, use `DMS_RELAY_PASSWORD__FILE` with the path of a file (_inside the container_) that contains the password.
///

### Implicit TLS (port 465)

If your relay host requires implicit TLS, set its port in `DMS_DEFAULT_RELAY_HOST` (_eg: `[smtp.relay-service.example]:465`_) and add this line:

```ini-extra title="docker-data/dms/config/postfix-master.cf"
smtp/unix/smtp_tls_wrappermode=yes
```

This applies to every delivery by the Postfix `smtp` service, so all outbound mail must then go to a relay host that accepts implicit TLS. Mail from [excluded domains](#advanced-configuration) is not affected.

## Different Settings per Sender Domain { #advanced-configuration }

Skip this if the ENV above are enough for you. To use another relay host or other credentials for some sender domains, use these commands:

```bash
# Use a specific relay host for a sender domain:
setup relay add-domain <domain> <host> [<port>]

# Relay host credentials for a sender domain:
setup relay add-auth <domain> <username> [<password>]

# Do not relay mail from this sender domain (not with the `DMS_DEFAULT_RELAY_HOST` ENV):
setup relay exclude-domain <domain>

# Remove the relay host (or the opt-out) and the credentials of a sender domain:
setup relay del <domain>

# Show the relay hosts, opt-outs and credentials (without passwords):
setup relay list
```

They manage two files in your config volume, which you can also edit yourself:

```ini-extra title="docker-data/dms/config/postfix-relaymap.cf"
@domain1.com        [smtp.mailgun.org]:587
@domain2.com        [smtp.sendgrid.net]:2525

# Opt-out (not with the `DMS_DEFAULT_RELAY_HOST` ENV):
@domain3.com
```

```ini-extra title="docker-data/dms/config/postfix-sasl-password.cf"
@domain1.com        mailgun-user:secret
@domain2.com        sendgrid-user:secret

# Credentials can also be assigned to a relay host, with exactly the same value
# as in `postfix-relaymap.cf` (not supported by `setup relay`):
[email-smtp.us-west-2.amazonaws.com]:2587 aws-user:secret
```

With credentials configured, TLS is mandatory for outbound mail. The exception is mail from domains that you exclude with `exclude-domain`, which DMS delivers directly to the mail server of the recipient (_TLS is used when available, and credentials are never sent_).

/// note | Other mail that does not go through a relay host

Without `DMS_DEFAULT_RELAY_HOST`, mail from senders that have neither a relay host nor an opt-out is delivered directly too, such as bounces or mail that an alias forwards from an external sender. TLS stays mandatory for this mail, so it is not delivered to servers without TLS support.
///

/// note | Overrides for excluded domains

Mail from excluded domains is sent by the Postfix service `smtp-direct` when credentials are configured. Overrides for only the `smtp` service do not apply to it, repeat them if needed: `smtp-direct/unix/...` in `postfix-master.cf`, and `smtp-direct_destination_...` for `smtp_destination_...` in `postfix-main.cf`.
///

## Combining ENV and Config Files

Both are merged into the same Postfix tables, which can be surprising:

| Configured | Result |
| :--------- | :----- |
| `setup relay add-auth` for a sender domain, plus `DMS_RELAY_USER` and `DMS_RELAY_PASSWORD` | Mail from that domain uses the credentials of `add-auth`. |
| `setup relay add-domain` with a host other than `DMS_DEFAULT_RELAY_HOST` | Mail from that domain goes to the host of `add-domain`. `DMS_RELAY_USER` is not used for it, add credentials with `add-auth`. |
| `DMS_RELAY_HOST` and `DMS_DEFAULT_RELAY_HOST` | Do not combine them. Mail from your domains goes to `DMS_RELAY_HOST`, but `DMS_RELAY_USER` is only used for `DMS_DEFAULT_RELAY_HOST`. |
| `setup relay exclude-domain` with `DMS_DEFAULT_RELAY_HOST` | No effect, the mail is still relayed through `DMS_DEFAULT_RELAY_HOST`. |

If in doubt, use only the ENV: remove `postfix-relaymap.cf` and `postfix-sasl-password.cf` from your config volume and create a new container.

## Local Test Setup

/// details | Try it with two DMS containers
    type: example

`dms-sender` relays all mail through `dms-relay`, which stands in for the relay service. No DNS records or certificates are needed.

```yaml title="compose.yaml"
services:
  dms-sender:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    hostname: mail.example.test
    environment:
      - DMS_DEFAULT_RELAY_HOST=[smtp.relay-service.test]:587
      - DMS_RELAY_USER=relay-user@relay-service.test
      - DMS_RELAY_PASSWORD=secret
      - DMS_SSL_TYPE=none
    configs:
      - source: sender-accounts
        target: /tmp/docker-mailserver/postfix-accounts.cf
      - source: sender-postfix
        target: /tmp/docker-mailserver/postfix-main.cf

  dms-relay:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    hostname: smtp.relay-service.test
    environment:
      - DMS_SSL_TYPE=none
    configs:
      - source: relay-accounts
        target: /tmp/docker-mailserver/postfix-accounts.cf

configs:
  # ONLY FOR THIS TEST: allows sending the password without TLS
  sender-postfix:
    content: |
      smtp_tls_security_level=may
  # The password of each account is `secret` (`$$` escapes `$` in `compose.yaml`):
  sender-accounts:
    content: |
      john.doe@example.test|{SHA512-CRYPT}$$6$$sbgFRCmQ.KWS5ryb$$EsWrlYosiadgdUOxCBHY0DQ3qFbeudDhNMqHs6jZt.8gmxUwiLVy738knqkHD4zj4amkb296HFqQ3yDq4UXt8.
  relay-accounts:
    content: |
      relay-user@relay-service.test|{SHA512-CRYPT}$$6$$o65y1ZXC4ooOPLwZ$$7TF1nYowEtNJpH6BwJBgdj2pPAxaCvhIKQA6ww5zdHm/AA7aemY9eoHC91DOgYNaKj1HLxSeWNDdvrp6mbtUY.
```

Once both containers are ready, send a mail and check where it was delivered:

```sh
docker compose up -d

docker compose exec dms-sender swaks --server localhost --port 587 \
  --auth PLAIN --auth-user john.doe@example.test --auth-password secret \
  --from john.doe@example.test --to relay-user@relay-service.test

docker compose logs | grep -E 'relay=smtp|stored mail'
```
///

## Technical Details

/// abstract | Postfix Settings

This feature is implemented by [`relay.sh`][dms-repo::helpers-relay], which configures these Postfix settings:

```ini-extra
# `DMS_DEFAULT_RELAY_HOST`:
relayhost = [smtp.relay-service.example]:587
# Sender dependent relay hosts (`postfix-relaymap.cf` and `DMS_RELAY_HOST`):
sender_dependent_relayhost_maps = texthash:/etc/postfix/relayhost_map

# Only when credentials are configured:
smtp_sasl_password_maps = texthash:/etc/postfix/sasl_passwd
smtp_sasl_auth_enable = yes
smtp_sasl_security_options = noanonymous
# `encrypt`, or `may` for the service `smtp-direct`:
smtp_tls_security_level = ${{$smtp_sasl_auth_enable} == {no} ? {may} : {encrypt}}
# Excluded domains use the service `smtp-direct` (not with `DMS_DEFAULT_RELAY_HOST`):
sender_dependent_default_transport_maps = texthash:/etc/postfix/sender_transport_map
# Only with `postfix-sasl-password.cf`:
smtp_sender_dependent_authentication = yes
```

All ENV are described in the [Relay Host section][docs::env-relay] of the ENV docs.
///

[smarthost::mailgun]: https://www.mailgun.com/
[smarthost::mailjet]: https://www.mailjet.com
[smarthost::sendgrid]: https://www.twilio.com/en-us/sendgrid
[smarthost::aws-ses]: https://aws.amazon.com/ses/
[wikipedia::smarthost]: https://en.wikipedia.org/wiki/Smart_host

[docs::env-relay]: ../../environment.md#relay-host
[dms-repo::helpers-relay]: https://github.com/docker-mailserver/docker-mailserver/blob/v18.0.0/rootfs/usr/local/lib/dms/helpers/relay.sh
