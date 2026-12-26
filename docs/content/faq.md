---
title: 'FAQ'
---

### What kind of database are you using?

None! No database is required. The filesystem is the database. This image is based on config files that can be persisted using bind mounts (default) or Docker volumes, and as such versioned, backed up and so forth.

### Where are emails stored?

Mails are stored in `/var/mail/${domain}/${username}`. Since `v9.0.0` it is possible to add custom `user_attributes` for each accounts to have a different mailbox configuration (See [#1792][github-issue-1792]).

### How are IMAP mailboxes (_aka IMAP Folders_) set up?

`INBOX` is setup by default with the special IMAP folders `Drafts`, `Sent`, `Junk` and `Trash`. You can learn how to modify or add your own folders (_including additional special folders like `Archive`_) by visiting our docs page [_Customizing IMAP Folders_](./examples/use-cases/imap-folders.md) for more information.

### How do I update DMS?

**Make sure to read the [CHANGELOG](https://github.com/docker-mailserver/docker-mailserver/blob/master/CHANGELOG.md)** before updating to new versions, to be prepared for possible breaking changes.

Then, run the following commands:

``` BASH
docker compose pull
docker compose down
docker compose up -d
```

You should see the new version number on startup, for example: `[   INF   ]  Welcome to docker-mailserver 11.3.1`. And you're done! Don't forget to have a look at the remaining functions of the `setup.sh` script with `./setup.sh help`.

### Which operating systems are supported?

- Linux is officially supported.
- Windows and macOS are _not_ supported and users and have reported various issues running the image on these hosts.

As you'll realistically be deploying to production on a Linux host, if you are on Windows or macOS and want to run the image locally first, it's advised to do so via a VM guest running Linux if you have issues running DMS on your host system.

### What are the system requirements?

#### Recommended

- 1 vCore
- 2GB RAM
- Swap enabled for the container

#### Minimum

- 1 vCore
- 512MB RAM
- You'll need to avoid running some services like ClamAV (_disabled by default_) to be able to run on a host with 512MB of RAM.

/// warning

ClamAV can consume a lot of memory, as it reads the entire signature database into RAM.

Current figure is about 850M and growing. If you get errors about ClamAV or amavis failing to allocate memory you need more RAM or more swap and of course docker must be allowed to use swap (not always the case). If you can't use swap at all you may need 3G RAM.
///

### How to alter a running DMS instance _without_ relaunching the container?

DMS aggregates multiple "sub-services", such as Postfix, Dovecot, Fail2ban, SpamAssassin, etc. In many cases, one may edit a sub-service's config and reload that very sub-service, without stopping and relaunching the whole mail server.

In order to do so, you'll probably want to push your config updates to your server through a Docker volume (these docs use: `./docker-data/dms/config/:/tmp/docker-mailserver/`), then restart the sub-service to apply your changes, using `supervisorctl`. For instance, after editing fail2ban's config: `supervisorctl restart fail2ban`.

See the [documentation for `supervisorctl`](https://supervisord.org/running.html#running-supervisorctl).

/// tip
To add, update or delete an email account; there is no need to restart postfix / dovecot service inside the container after using `setup.sh` script.

For more information, see [#1639][github-issue-1639].
///

### How can I sync the container and host date/time?

Share the host's [`/etc/localtime`](https://www.freedesktop.org/software/systemd/man/latest/localtime.html) with the container, e.g. by using a bind mount:

```yaml
volumes:
  - /etc/localtime:/etc/localtime:ro
```

Optionally, you can set the `TZ` ENV variable; e.g. `TZ=Europe/Berlin`. Check [this list](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones) for which values are allowed.

### What About DNS Servers?

Properly working DNS servers are crucial for differentiating spam from legitimate e-mails. Records like `SPF`, `DKIM` and `DMARC` records, as well as working name (resolving `A` records) and reverse name (resolving `PTR` records) resolution ensures legitimate e-mails arrive while e-mails that are more likely phishing and spam do not.

Anti-spam measures (like SpamAssassin or Rspamd) make use of DNS block lists. To learn more check out our [Rspamd documentation on this topic][docs::rspamd-rbl-dnsbl]. In case you want to utilize RBL/DNSBLs, you need a recursive DNS resolver (_not big custom resolvers like Cloudflare, Quad9, Google, etc._).

DMS does not integrate support for an internal DNS service as this is a [responsibility that is sensitive to the host environment][gh-discussion::dms-avoid-maintaining-internal-dns]. You can configure internal services within DMS to use your own managed DNS server, or configure for such at the host or container level (_such as with [`compose.yaml`][docker-compose::docs::config-dns]_).

### What is the file format?

All files are using the Unix format with `LF` line endings. Please do not use `CRLF`.

### Do you support multiple domains?

DMS supports multiple domains out of the box, so you can do this:

``` BASH
./setup.sh email add user1@example.com
./setup.sh email add user1@example.de
./setup.sh email add user1@server.example.org
```

You do not need a certificate per mail domain, only one for [the FQDN of DMS][docs-ssl-fqdn].

### What about backups?

#### Bind mounts (default)

From the location of your `compose.yaml`, create a compressed archive of your `docker-data/dms/config/` and `docker-data/dms/mail-*` folders:

```bash
tar --gzip -cf "backup-$(date +%F).tar.gz" ./docker-data/dms
```

Then to restore `docker-data/dms/config/` and `docker-data/dms/mail-*` folders from your backup file:

```bash
tar --gzip -xf backup-date.tar.gz
```

#### Volumes

Assuming that you use `docker-compose` and data volumes, you can backup the configuration, emails and logs like this:

```sh
# create backup
docker run --rm -it \
  -v "${PWD}/docker-data/dms/config/:/tmp/docker-mailserver/" \
  -v "${PWD}/docker-data/dms-backups/:/backup/" \
  --volumes-from mailserver \
  alpine:latest \
  tar czf "/backup/mail-$(date +%F).tar.gz" /var/mail /var/mail-state /var/log/mail /tmp/docker-mailserver

# delete backups older than 30 days
find "${PWD}/docker-data/dms-backups/" -type f -mtime +30 -delete
```

### I Want to Know More About the Ports

See [this part of the documentation](./config/security/understanding-the-ports.md) for further details and best practice advice, **especially regarding security concerns**.

### How can I configure my email client?

Login is full email address (`<user>@<domain>`).

```properties
# IMAP
username:           <user1@example.com>
password:           <mypassword>
server:             <mail.example.com>
imap port:          143 or 993 with STARTTLS/SSL (recommended)
imap path prefix:   INBOX

# SMTP
smtp port:          587 or 465 with STARTTLS/SSL (recommended)
username:           <user1@example.com>
password:           <mypassword>
```

DMS is properly configured for port 587, if possible, we recommend using port 465 for SMTP though. See [this section to learn more about ports](#i-want-to-know-more-about-the-ports).

### Can I use a naked/bare domain (i.e. no hostname)?

Yes, but not without some configuration changes. Normally it is assumed that DMS runs on a host with a name, so the fully qualified host name might be `mail.example.com` with the domain `example.com`. The MX records point to `mail.example.com`.

To use a bare domain (_where the host name is `example.com` and the domain is also `example.com`_), change `mydestination`:

- From: `mydestination = $myhostname, localhost.$mydomain, localhost`
- To: `mydestination = localhost.$mydomain, localhost`

Add the latter line to `docker-data/dms/config/postfix-main.cf`. If that doesn't work, make sure that [`DMS_FQDN` is blank in your `mailserver.env` file][github-comment-override-hostname]. Without these changes there will be warnings in the logs like:

```txt
warning: do not list domain example.com in BOTH mydestination and virtual_mailbox_domains
```

Plus of course mail delivery fails.

Also you need to define `hostname: example.com` in your `compose.yaml`.

/// tip | You might not want a bare domain

We encourage you to consider using a subdomain where possible.

- There are [benefits][github-comment-baredomain] to preferring a subdomain.
- A bare domain is not required to have `user@example.com`, that is distinct from your hostname which is identified by a DNS MX record.
///

### How can I configure a catch-all?

Considering you want to redirect all incoming e-mails for the domain `example.com` to `user1@example.com`, add the following line to `docker-data/dms/config/postfix-virtual.cf`:

```ini
@example.com user1@example.com
```

Accounts of that domain (`setup email add`) keep receiving their own mail, only mail to the other addresses of the domain is redirected.

### How can I send a copy of mail to another address?

Postfix can add a hidden recipient (_BCC_) to mail that passes through DMS. Use one or more of these settings in `docker-data/dms/config/postfix-main.cf`:

```ini title="docker-data/dms/config/postfix-main.cf"
# A copy of every mail:
always_bcc = archive@example.com
# A copy of mail for the listed recipients:
recipient_bcc_maps = texthash:/tmp/docker-mailserver/recipient-bcc.cf
# A copy of mail from the listed senders (the envelope sender):
sender_bcc_maps = texthash:/tmp/docker-mailserver/sender-bcc.cf
```

The two files have one address and the address that receives the copy per line:

```ini title="docker-data/dms/config/recipient-bcc.cf"
user@example.com copy@example.org
```

Recreate the container to apply the settings.

With `recipient_bcc_maps`, mail is delivered to a mailbox and a copy is forwarded to another server, which `setup alias add` does not support for the address of an account. The copy is forwarded mail, so consider [`DMS_ENABLE_SRS=1`][docs::env::enable-srs].

### How can I delete all the emails for a specific user?

First of all, create a special alias named `devnull` by editing `docker-data/dms/config/postfix-aliases.cf`:

```ini
devnull: /dev/null
```

Considering you want to delete all the e-mails received for `baduser@example.com`, add the following line to `docker-data/dms/config/postfix-virtual.cf`:

```ini
baduser@example.com devnull
```

/// tip | Important

If you use a catch-all rule for the main/sub domain, you need another entry in `docker-data/dms/config/postfix-virtual.cf`:

```ini
@mail.example.com hello@example.com
baduser@example.com devnull
devnull@mail.example.com devnull
```
///

### What kind of SSL certificates can I use?

Both RSA and ECDSA certs are supported. You can provide your own cert files manually, or mount a `letsencrypt` generated directory (_with alternative support for Traefik's `acme.json`_). Check out the [`DMS_SSL_TYPE` documentation](./config/environment.md#dms_ssl_type) for more details.

### I just moved from my old mail server to DMS, but "it doesn't work"?

If this migration implies a DNS modification, be sure to wait for DNS propagation before opening an issue.
Few examples of symptoms can be found [here][github-issue-95] or [here][github-issue-97].

This could be related to a modification of your `MX` record, or the IP mapped to `mail.example.com`. Additionally, [validate your DNS configuration](https://intodns.com/).

If everything is OK regarding DNS, please provide [formatted logs](https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax) and config files. This will allow us to help you.

If we're blind, we won't be able to do anything.

### Connection refused or No response at all

You see errors like "Connection Refused" and "Connection closed by foreign host", or you cannot connect at all? You may not be able to connect with your mail client (MUA)? Make sure to check Fail2Ban did not ban you (for exceeding the number of tried logins for example)! You can run

```bash
docker exec <CONTAINER NAME> setup fail2ban
```

and check whether your IP address appears. Use

```bash
docker exec <CONTAINER NAME> setup fail2ban unban <YOUR IP>
```

to unban the IP address.

### How can I authenticate users with `DMS_SMTP_ONLY=1`?

With `DMS_SMTP_ONLY=1`, Dovecot does not run. To authenticate on the submission ports (465 or 587), set [`DMS_ENABLE_SASLAUTHD=1`][docs::env::enable-saslauthd] and choose a backend:

- `DMS_SASLAUTHD_MECHANISMS=ldap`: authenticate against an LDAP directory. See the [LDAP forwarding example][docs::examples::smtp-only-ldap].
- `DMS_SASLAUTHD_MECHANISMS=rimap`: authenticate against an existing IMAP server. Configure its address with [`DMS_SASLAUTHD_MECH_OPTIONS`][docs::env::saslauthd-mech-options].

Accounts created with `setup email add` (stored in `postfix-accounts.cf`) cannot authenticate in this mode. See [#1247][github-issue-1247] for background and [#3477][github-issue-3477] for work on send-only setups.

If clients on a trusted network need to relay without authentication, use port 25 and restrict [`DMS_TRUSTED_NETWORKS`][docs::env::dms-trusted-networks] to those clients. This does not bypass authentication on ports 465 or 587.

### How can my applications send mail through a relay host without authentication?

DMS can accept mail from applications on port 25 without a login and forward it to an authenticated [relay host][docs::relay-hosts]. Give these applications a dedicated network and trust only that one:

```yaml title="compose.yaml"
services:
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    hostname: mail.example.com
    environment:
      - DMS_SMTP_ONLY=1
      # Only disables TLS for your applications, the connection to the relay host is encrypted:
      - DMS_SSL_TYPE=none
      - DMS_DEFAULT_RELAY_HOST=[smtp.relay-service.example]:587
      - DMS_RELAY_USER=your-username
      - DMS_RELAY_PASSWORD=your-password
      # Clients in this network can send mail without authentication:
      - DMS_TRUSTED_NETWORKS=10.123.45.0/24
    networks:
      - mail-clients
    # Do not publish any `ports`.

networks:
  mail-clients:
    ipam:
      config:
        - subnet: 10.123.45.0/24
```

Attach your applications to the `mail-clients` network and configure them to use `mailserver` on port 25, without TLS and authentication.

/// warning | Beware of creating an open relay

Every client in a trusted network can send mail to anyone, with any sender address. Never trust a network that receives connections from the internet. See [`DMS_TRUSTED_NETWORKS`][docs::env::dms-trusted-networks].
///

If forwarding mail to a relay host is all you need, a dedicated SMTP relay is a smaller alternative to DMS.

### Can DMS be a backup MX?

A backup MX accepts mail for a domain that is hosted on another mail server, and passes it on once that server is reachable. DMS has no ENV for this, configure Postfix instead. The domain must not have any accounts or aliases in DMS:

```ini-extra title="docker-data/dms/config/postfix-main.cf"
relay_domains = example.com
relay_recipient_maps = texthash:/tmp/docker-mailserver/relay-recipients
transport_maps = inline:{ example.com=relay:[mail.example.com]:25 }
```

```ini-extra title="docker-data/dms/config/relay-recipients"
john.doe@example.com  OK
jane.doe@example.com  OK
```

List every valid address. With a wildcard entry (`@example.com`), DMS accepts mail for addresses that do not exist, and later sends bounces to forged senders (_backscatter_). Run `docker compose restart` after changing the list.

The other server receives this mail from the IP of DMS, so it should not reject it by SPF checks.

### Common Errors

#### Creating an alias or account with an address for `hostname`

Normally you will assign DMS a `hostname` such as `mail.example.com`. If you instead use a bare domain (_such as `example.com`_) or add an alias / account with the same value as your `hostname`, this can cause a conflict for mail addressed to `@hostname` as Postfix gets confused where to deliver the mail (_`hostname` is configured for only system accounts via the Postfix `main.cf` setting `mydestination`_).

When this conflict is detected you'll find logs similar to this:

```txt
warning: do not list domain mail.example.com in BOTH mydestination and virtual_mailbox_domains
...
NOQUEUE: reject: RCPT from HOST[IP]: 550 5.1.1 <RECIPIENT>: Recipient address rejected: User unknown in local recipient table; ...
```

Opt-out of mail being directed to services by excluding `$myhostname` as a destination with a [`postfix-main.cf`][docs-override-postfix] override config:

```ini
mydestination = localhost.$mydomain, localhost
```

/// tip

You may want to configure a `postmaster` alias via `setup alias add` to receive system notifications.
///

/// warning

Internal mail destined for `root`, `amavis` or other accounts will now no longer be received without an alias or account created for them.
///

### How to use DMS behind a proxy

[Using `user-patches.sh`][docs-userpatches], update the container file `/etc/postfix/main.cf` to include:

```ini
proxy_interfaces = X.X.X.X (your public IP)
```

For reverse proxy support you will want to view [our dedicated guide][docs::examples::reverse-proxy].

### How to restrict login by IP?

There are a few ways you could approach this, see [this discussion answer][gh-discussion::restrict-login-by-ip] for advice.

To accept mail submission (_ports 465 and 587_) only from certain networks, list them in a [CIDR table][postfix-docs::cidr-table] and check it before the authentication:

```ini title="docker-data/dms/config/submission-clients.cidr"
192.0.2.0/24  DUNNO
0.0.0.0/0     REJECT
::/0          REJECT
```

```ini title="docker-data/dms/config/postfix-master.cf"
submission/inet/smtpd_client_restrictions=check_client_access,cidr:/tmp/docker-mailserver/submission-clients.cidr,permit_sasl_authenticated,reject
submissions/inet/smtpd_client_restrictions=check_client_access,cidr:/tmp/docker-mailserver/submission-clients.cidr,permit_sasl_authenticated,reject
```

Recreate the container to apply it. Clients from the listed networks still have to authenticate, IMAP and POP3 are not affected. DMS has to see the real IP address of the client, which is not the case behind a proxy without [PROXY protocol][docs::examples::reverse-proxy].

### Why do logins through my webmail all show the same IP?

Dovecot sees the address of the webmail, not of the user. It accepts the original address from the IMAP `ID` command (`x-originating-ip`), but only from [`login_trusted_networks`][dovecot-docs::login-trusted-networks]. Set it in `docker-data/dms/config/dovecot.cf` to the address of your webmail:

```ini
login_trusted_networks = 172.16.42.10
```

Your webmail must also send that command, check its documentation or plugins. List only hosts you control: they can claim any client address, and may log in without TLS unless `ssl = required` is set.

### How to adjust settings with the `user-patches.sh` script

Suppose you want to change a number of settings that are not listed as variables or add things to the server that are not included?

DMS has a built-in way to do post-install processes. If you place a script called **`user-patches.sh`** in the config directory it will be run after all configuration files are set up, but before the postfix, amavis and other daemons are started.

It is common to use a local directory for config added to `docker-mailsever` via a volume mount in your `compose.yaml` (eg: `./docker-data/dms/config/:/tmp/docker-mailserver/`).

Add or create the script file to your config directory:

```sh
cd ./docker-data/dms/config
touch user-patches.sh
chmod +x user-patches.sh
```

Then fill `user-patches.sh` with suitable code.

If you want to test it you can move into the running container, run it and see if it does what you want. For instance:

```sh
# start shell in container
./setup.sh debug login

# check the file
cat /tmp/docker-mailserver/user-patches.sh

# run the script
/tmp/docker-mailserver/user-patches.sh

# exit the container shell back to the host shell
exit
```

You can do a lot of things with such a script. You can find an example `user-patches.sh` script here: [example `user-patches.sh` script][hanscees-userpatches].

We also have a [very similar docs page][docs-userpatches] specifically about this feature!

/// warning | Special use-case - patching the `supervisord` configuration

It seems worth noting, that the `user-patches.sh` gets executed through `supervisord`. If you need to patch some supervisord config (e.g. `/etc/supervisor/conf.d/saslauth.conf`), the patching happens too late.

An easy workaround is to make the `user-patches.sh` reload the supervisord config after patching it:

```bash
#!/bin/bash
sed -i 's/rimap -r/rimap/' /etc/supervisor/conf.d/saslauth.conf
supervisorctl update
```
///

### How to ban custom IP addresses with Fail2ban

Use the following command:

```bash
./setup.sh fail2ban ban <IP>
```

The default bantime is 180 days. This value can be [customized][fail2ban-customize].

### What to do in case of SPF/Forwarding problems

If you got any problems with SPF and/or forwarding mails, give [SRS](https://github.com/roehling/postsrsd/blob/main/README.rst) a try. You enable SRS by setting `DMS_ENABLE_SRS=1`. See the variable description for further information.

### Why are my emails not being delivered?

There are many reasons why email might be rejected, common causes are:

- Wrong or untrustworthy SSL certificate.
- A TLD (your domain) or IP address with a bad reputation.
- Misconfigured DNS records.

DMS does not manage those concerns, verify they are not causing your delivery problems before reporting a bug on our issue tracker. Resources that can help you troubleshoot:

- [mail-tester](https://mail-tester.com/) can test your deliverability.
- [helloinbox](https://www.helloinbox.email/) provides a checklist of things to improve your deliverability.

### SpamAssassin

#### How can I manage my custom SpamAssassin rules?

Anti-spam rules are managed in `docker-data/dms/config/spamassassin-rules.cf`.

#### Why are SpamAssassin `x-headers` not inserted into my `subdomain.example.com` subdomain emails?

Amavis only adds these headers to mail for local domains. DMS configures them with `@local_domains_maps`, which has all domains of your accounts and aliases (`/etc/postfix/vhost`). A subdomain is included as soon as it has an account or alias. With `DMS_ACCOUNT_PROVISIONER=LDAP`, only the domain of DMS itself is included.

#### How can I make SpamAssassin better recognize spam?

Put received spams in `.Junk/` imap folder using `DMS_SPAMASSASSIN_SPAM_TO_INBOX=1` and `DMS_MOVE_SPAM_TO_JUNK=1` and add a _user_ cron like the following:

/// example

**NOTE:** This example assumes you have a [`/var/mail-state` volume][docs::dms-volumes-state] mounted.

```ini
# m h dom mon dow command
# Everyday 2:00AM, learn spam from a specific user
0 2 * * * docker exec mailserver sa-learn --spam /var/mail/example.com/username/.Junk --dbpath /var/mail-state/lib-amavis/.spamassassin
```
///

With `docker-compose` you can more easily use the internal instance of `cron` within DMS. This is less problematic than the simple solution shown above, because it decouples the learning from the host on which DMS is running, and avoids errors if the mail server is not running.

The following configuration works nicely:

/// details
    type: example

**NOTE:** This example assumes you have a [`/var/mail-state` volume][docs::dms-volumes-state] mounted.

Create a _system_ cron file:

```sh
# in the compose.yaml root directory
mkdir -p ./docker-data/dms/cron
touch ./docker-data/dms/cron/sa-learn
chown root:root ./docker-data/dms/cron/sa-learn
chmod 0644 ./docker-data/dms/cron/sa-learn
```

Edit the system cron file `nano ./docker-data/dms/cron/sa-learn`, and set an appropriate configuration:

```ini
# '> /dev/null' to send error notifications from 'stderr' to 'postmaster@example.com'
#
# m h dom mon dow user command
#
# Everyday 2:00AM, learn spam from a specific user
# spam: junk directory
0  2 * * * root  sa-learn --spam /var/mail/example.com/username/.Junk --dbpath /var/mail-state/lib-amavis/.spamassassin > /dev/null
# ham: archive directories
15 2 * * * root  sa-learn --ham /var/mail/example.com/username/.Archive* --dbpath /var/mail-state/lib-amavis/.spamassassin > /dev/null
# ham: inbox subdirectories
30 2 * * * root  sa-learn --ham /var/mail/example.com/username/cur* --dbpath /var/mail-state/lib-amavis/.spamassassin > /dev/null
#
# Everyday 3:00AM, learn spam from all users of a domain
# spam: junk directory
0  3 * * * root  sa-learn --spam /var/mail/not-example.com/*/.Junk --dbpath /var/mail-state/lib-amavis/.spamassassin > /dev/null
# ham: archive directories
15 3 * * * root  sa-learn --ham /var/mail/not-example.com/*/.Archive* --dbpath /var/mail-state/lib-amavis/.spamassassin > /dev/null
# ham: inbox subdirectories
30 3 * * * root  sa-learn --ham /var/mail/not-example.com/*/cur* --dbpath /var/mail-state/lib-amavis/.spamassassin > /dev/null
```

Then with `compose.yaml`:

```yaml
services:
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    volumes:
      - ./docker-data/dms/cron/sa-learn:/etc/cron.d/sa-learn
```

Or with [Docker Swarm](https://docs.docker.com/engine/swarm/configs/):

```yaml
services:
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    # ...
    configs:
      - source: my_sa_crontab
        target: /etc/cron.d/sa-learn

configs:
  my_sa_crontab:
    file: ./docker-data/dms/cron/sa-learn
```
///

With the default settings, SpamAssassin will require 200 mails trained for spam (for example with the method explained above) and 200 mails trained for ham (using the same command as above but using `--ham` and providing it with some ham mails).

- Until you provided these 200+200 mails, SpamAssassin will not take the learned mails into account.
- For further reference, see the [SpamAssassin Wiki](https://cwiki.apache.org/confluence/spaces/SPAMASSASSIN/pages/119541389/BayesNotWorking).

#### How do I have more control about what SpamAssassin is filtering?

This is related to Amavis processing the mail after SpamAssassin has analyzed it and assigned a spam score.

- DMS provides some [common SA tunables via ENV][docs::env::sa_env].
- Additional configuration can be managed with the DMS config volume by providing `docker-data/dms/config/amavis.cf`.

#### How can I exempt an address from Amavis checks?

These options apply to Amavis (`DMS_ENABLE_AMAVIS=1`), not to Rspamd. Recreate the DMS container after changing the files.

- **A sender, spam score only** (_requires `DMS_ENABLE_SPAMASSASSIN=1`_): add `welcomelist_from jane@example.org` to `docker-data/dms/config/spamassassin-rules.cf`.
- **A recipient**: add the check to skip to `docker-data/dms/config/amavis.cf`:

    ```perl
    @bypass_header_checks_maps = ( { "john\@example.com" => 1 } );
    # Likewise: @bypass_spam_checks_maps, @bypass_banned_checks_maps
    ```

- **A sender, spam, header and banned attachment checks**: let Postfix pass mail from this sender to a second Amavis port with its own [policy bank][amavis-docs::pbanks]:

    ```perl
    # docker-data/dms/config/amavis.cf
    $inet_socket_port = [10024, 10026];
    $interface_policy{'10026'} = 'ALLOWSENDER';
    $policy_bank{'ALLOWSENDER'} = {
      bypass_spam_checks_maps   => [1],
      bypass_banned_checks_maps => [1],
      bypass_header_checks_maps => [1],
    };
    ```

    ```
    # docker-data/dms/config/postfix-send-access.cf
    jane@example.org FILTER smtp-amavis:[127.0.0.1]:10026
    ```

/// warning

A sender address is easy to forge: whoever uses an exempted address skips these checks too.
///

To test the result, send mail from another host, for example with `swaks` from a second container. `/var/log/mail/mail.log` shows how Amavis handled it. `welcomelist_from` only lowers the spam score by 100 points, so a welcomelisted sender is still treated as spam with the GTUBE pattern (_1000 points_):

```bash
# Spam (GTUBE test pattern)
swaks --server mail.example.com --from jane@example.org --to john@example.com \
  --body 'XJS*C4JDBQADN1.NSBN3*2IDNEN*GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X'

# Invalid header (no `Date` header)
swaks --server mail.example.com --from jane@example.org --to john@example.com \
  --data $'From: %FROM_ADDRESS%\nTo: %TO_ADDRESS%\nSubject: test\n\ntest\n'
```

#### How can I send quarantined mail to a mailbox?

SPAM and INFECTED emails that [reach the `DMS_SA_KILL` threshold are archived into quarantine][docs::env::sa_kill].

Instead of a quarantine folder, you can use a dedicated mailbox instead. Create an account like `quarantine@example.com` and create `docker-data/dms/config/amavis.cf`:

```ini
$clean_quarantine_to      = "quarantine\@example.com";
$virus_quarantine_to      = "quarantine\@example.com";
$banned_quarantine_to     = "quarantine\@example.com";
$bad_header_quarantine_to = "quarantine\@example.com";
$spam_quarantine_to       = "quarantine\@example.com";
```

[fail2ban-customize]: ./config/security/fail2ban.md
[amavis-docs::pbanks]: https://www.ijs.si/software/amavisd/amavisd-new-docs.html#pbanks
[docs::dms-volumes-state]: ./config/advanced/optional-config.md#volumes-state
[docs::rspamd-rbl-dnsbl]: ./config/security/rspamd.md#rspamd-module-rbl
[docs-ssl-fqdn]: ./config/security/ssl.md#the-fqdn
[docs-maintenance]: ./config/advanced/maintenance/update-and-cleanup.md
[docs-override-postfix]: ./config/advanced/override-defaults/postfix.md
[docs-userpatches]: ./config/advanced/override-defaults/user-patches.md
[docs::env::enable-srs]: ./config/environment.md#dms_enable_srs
[docs::env::dms-trusted-networks]: ./config/environment.md#dms_trusted_networks
[docs::env::enable-saslauthd]: ./config/environment.md#dms_enable_saslauthd
[docs::relay-hosts]: ./config/advanced/mail-forwarding/relay-hosts.md
[docs::env::sa_env]: ./config/environment.md#spamassassin
[docs::env::sa_kill]: ./config/environment.md#dms_sa_kill
[docs::env::saslauthd-mech-options]: ./config/environment.md#dms_saslauthd_mech_options
[docs::examples::reverse-proxy]: ./examples/tutorials/mailserver-behind-proxy.md
[docs::examples::smtp-only-ldap]: ./examples/use-cases/forward-only-mailserver-with-ldap-authentication.md#authenticating-with-ldap
[github-comment-baredomain]: https://github.com/docker-mailserver/docker-mailserver/issues/3048#issuecomment-1432358353
[github-comment-override-hostname]: https://github.com/docker-mailserver/docker-mailserver/issues/1731#issuecomment-753968425
[github-issue-95]: https://github.com/docker-mailserver/docker-mailserver/issues/95
[github-issue-97]: https://github.com/docker-mailserver/docker-mailserver/issues/97
[github-issue-1247]: https://github.com/docker-mailserver/docker-mailserver/issues/1247
[github-issue-1405-comment]: https://github.com/docker-mailserver/docker-mailserver/issues/1405#issuecomment-590106498
[github-issue-1639]: https://github.com/docker-mailserver/docker-mailserver/issues/1639
[github-issue-1792]: https://github.com/docker-mailserver/docker-mailserver/pull/1792
[github-issue-3477]: https://github.com/docker-mailserver/docker-mailserver/issues/3477
[gh-discussion::dms-avoid-maintaining-internal-dns]: https://github.com/orgs/docker-mailserver/discussions/3959#discussioncomment-8956322
[dovecot-docs::login-trusted-networks]: https://doc.dovecot.org/main/core/summaries/settings.html#login_trusted_networks
[gh-discussion::restrict-login-by-ip]: https://github.com/orgs/docker-mailserver/discussions/3847
[postfix-docs::cidr-table]: https://www.postfix.org/cidr_table.5.html
[docker-compose::docs::config-dns]: https://docs.docker.com/reference/compose-file/container-spec/#dns
[hanscees-userpatches]: https://github.com/hanscees/dockerscripts/blob/master/scripts/tomav-user-patches.sh
