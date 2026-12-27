---
title: 'Security | Rspamd'
---

## About

Rspamd is a ["fast, free and open-source spam filtering system"][rspamd-web]. DMS integrates Rspamd like any other service. We provide a basic but easy to maintain setup of Rspamd. If you want to take a look at the default configuration files for Rspamd that DMS adds, navigate to [`rootfs/etc/rspamd/` inside the repository][dms-repo::default-rspamd-configuration].

### Rspamd and the Legacy Services

Rspamd is the default anti-spam service in DMS since v18, it does not need to be enabled.

DMS offers two anti-spam solutions:

- Rspamd (_Provides equivalent features of software from the legacy solution_)
- Legacy (_Amavis, SpamAssassin, OpenDKIM, OpenDMARC, policyd-spf_)

While you could configure Rspamd to only replace some of the legacy services, it is advised to only use Rspamd with the legacy services disabled.

/// example | Switch to Rspamd

These ENV values are the defaults. Set them explicitly if you keep your configuration from before v18 (_`mailserver.env` and `compose.yaml` of older releases enable the legacy services_):

```env
DMS_ENABLE_RSPAMD=1

# Rspamd replaces the functionality of all these anti-spam services, disable them:
DMS_ENABLE_OPENDKIM=0
DMS_ENABLE_OPENDMARC=0
DMS_ENABLE_POLICYD_SPF=0
DMS_ENABLE_AMAVIS=0
DMS_ENABLE_SPAMASSASSIN=0
# Greylisting is opt-in, if you had enabled Postgrey switch to the Rspamd equivalent:
DMS_ENABLE_POSTGREY=0
DMS_RSPAMD_GREYLISTING=1

# Optional: Add anti-virus support with ClamAV (compatible with Rspamd):
DMS_ENABLE_CLAMAV=1
```
///

/// example | Keep using the legacy services

The legacy services are disabled by default, enable each of them explicitly:

```env
DMS_ENABLE_RSPAMD=0

DMS_ENABLE_AMAVIS=1
DMS_ENABLE_OPENDKIM=1
DMS_ENABLE_OPENDMARC=1
DMS_ENABLE_POLICYD_SPF=1
# Optional, requires DMS_ENABLE_AMAVIS=1:
DMS_ENABLE_SPAMASSASSIN=1
```
///

/// info | Relevant Environment Variables

The following environment variables are related to Rspamd:

1. [`DMS_ENABLE_RSPAMD`](../environment.md#dms_enable_rspamd)
2. [`DMS_ENABLE_RSPAMD_VALKEY`](../environment.md#dms_enable_rspamd_valkey)
3. [`DMS_RSPAMD_CHECK_AUTHENTICATED`](../environment.md#dms_rspamd_check_authenticated)
4. [`DMS_RSPAMD_GREYLISTING`](../environment.md#dms_rspamd_greylisting)
5. [`DMS_RSPAMD_HFILTER`](../environment.md#dms_rspamd_hfilter)
6. [`DMS_RSPAMD_HFILTER_HOSTNAME_UNKNOWN_SCORE`](../environment.md#dms_rspamd_hfilter_hostname_unknown_score)
7. [`DMS_RSPAMD_LEARN`](../environment.md#dms_rspamd_learn)
8. [`DMS_SPAM_SUBJECT`](../environment.md#dms_spam_subject)
9. [`DMS_MOVE_SPAM_TO_JUNK`][docs::spam-to-junk]
10. [`DMS_MARK_SPAM_AS_READ`](../environment.md#dms_mark_spam_as_read)
///

## Overview of Rspamd support

### Mode of Operation

/// note | Attention

Read this section carefully if you want to understand how Rspamd is integrated into DMS and how it works (on a surface level).
///

Rspamd is integrated as a milter into DMS. When enabled, Postfix's `main.cf` configuration file includes the parameter `rspamd_milter = { inet:localhost:11332, default_action=shutdown }`, which is added to `smtpd_milters`. As a milter, Rspamd can inspect incoming and outgoing e-mails.

//// note | Mail is deferred while Rspamd is unavailable

When Postfix cannot reach Rspamd, it answers new connections with the temporary error `421 <DMS_FQDN> Service unavailable - try again later` and closes them. The sending server tries again later. Mail clients cannot send mail in this time either.

/// details | Accept mail without any checks instead
    type: warning

To accept mail while Rspamd is unavailable (_unchecked, and outgoing mail without a DKIM signature_), add this to [`postfix-main.cf`][docs::overrides-postfix]:

```cf title="postfix-main.cf"
rspamd_milter = inet:localhost:11332
```
///
////

Each mail is assigned what Rspamd calls symbols: when an e-mail matches a specific criterion, the e-mail receives a symbol. Afterward, Rspamd applies a _spam score_ (as usual with anti-spam software) to the e-mail.

- The score itself is calculated by adding the values of the individual symbols applied earlier. The higher the spam score is, the more likely the e-mail is spam.
- Symbol values can be negative (i.e., these symbols indicate the mail is legitimate, maybe because [SPF and DKIM][docs::dkim-dmarc-spf] are verified successfully). On the other hand, symbol scores can be positive (i.e., these symbols indicate the e-mail is spam, perhaps because the e-mail contains numerous links).

Rspamd then adds (a few) headers to the e-mail based on the spam score. Most important is `X-Spamd-Result`, which contains an overview of which symbols were applied. It could look like this:

```txt
X-Spamd-Result     default: False [-2.80 / 11.00]; R_SPF_NA(1.50)[no SPF record]; R_DKIM_ALLOW(-1.00)[example.com:s=dtag1]; DWL_DNSWL_LOW(-1.00)[example.com:dkim]; RWL_AMI_LASTHOP(-1.00)[192.0.2.42:from]; DMARC_POLICY_ALLOW(-1.00)[example.com,none]; RWL_MAILSPIKE_EXCELLENT(-0.40)[192.0.2.42:from]; FORGED_SENDER(0.30)[noreply@example.com,some-reply-address@bounce.example.com]; RCVD_IN_DNSWL_LOW(-0.10)[192.0.2.42:from]; MIME_GOOD(-0.10)[multipart/mixed,multipart/related,multipart/alternative,text/plain]; MIME_TRACE(0.00)[0:+,1:+,2:+,3:+,4:~,5:~,6:~]; RCVD_COUNT_THREE(0.00)[3]; RCPT_COUNT_ONE(0.00)[1]; REPLYTO_DN_EQ_FROM_DN(0.00)[]; ARC_NA(0.00)[]; TO_MATCH_ENVRCPT_ALL(0.00)[]; RCVD_TLS_LAST(0.00)[]; DKIM_TRACE(0.00)[example.com:+]; HAS_ATTACHMENT(0.00)[]; TO_DN_NONE(0.00)[]; FROM_NEQ_ENVFROM(0.00)[noreply@example.com,some-reply-address@bounce.example.com]; FROM_HAS_DN(0.00)[]; REPLYTO_DOM_NEQ_FROM_DOM(0.00)[]; PREVIOUSLY_DELIVERED(0.00)[receiver@anotherexample.com]; ASN(0.00)[asn:3320, ipnet:192.0.2.0/24, country:DE]; MID_RHS_MATCH_FROM(0.00)[]; MISSING_XM_UA(0.00)[]; HAS_REPLYTO(0.00)[some-reply-address@dms-reply.example.com]
```

And then there is a corresponding `X-Rspamd-Action` header, which shows the overall result and the action that is taken. In our example, it would be:

```txt
X-Rspamd-Action    no action
```

Since the score is `-2.80`, nothing will happen and the e-mail is not classified as spam. Our custom [`actions.conf`][dms-repo::rspamd-actions-config] defines what to do at certain scores:

1. At a score of 4, the e-mail is to be _greylisted_;
2. At a score of 6, the e-mail is _marked with a header_ (`X-Spam: Yes`);
3. At a score of 11, the e-mail is outright _rejected_.

---

There is more to spam analysis than meets the eye: we have not covered the [Bayes training and filters][rspamd-docs::bayes] here, nor have we discussed [Sieve rules for e-mails that are marked as spam][docs::spam-to-junk].

Even the calculation of the score with the individual symbols has been presented to you in a simplified manner. But with the knowledge from above, you're equipped to read on and use Rspamd confidently. Keep on reading to understand the integration even better - you will want to know about your anti-spam software, not only to keep the bad e-mail out, but also to make sure the good e-mail arrive properly!

### Workers

The proxy worker operates in [self-scan mode][rspamd-docs::proxy-self-scan-mode]. This simplifies the setup as we do not require a normal worker. You can easily change this though by [overriding the configuration by DMS](#providing-custom-settings-overriding-settings).

DMS does not set a default password for the controller worker. You may want to do that yourself. In setups where you already have an authentication provider in front of the Rspamd webpage, you may want to [set the `secure_ip` option to `"0.0.0.0/0, ::/0"` for the controller worker](#with-the-help-of-a-custom-file) to disable password authentication inside Rspamd completely.

If you open the web interface by a host name over plain HTTP, also set the `allowed_origins` option to that host name (_e.g. `set-option-for-controller allowed_origins "rspamd.example.com"`_). Your proxy must then pass on the original `Host` header (_nginx: `proxy_set_header Host $http_host;`_). Otherwise Rspamd still asks the browser for a password. With HTTP and HTTPS, your proxy must not send the `Forwarded` header to Rspamd, because Rspamd then always requires a password.

### Persistence with Valkey

When Rspamd is enabled, we implicitly also start an instance of Valkey in the container:

- Valkey is configured to persist its data via RDB snapshots to disk in the directory `/var/lib/valkey` (_or the [`/var/mail-state/`][docs::dms-volumes-state] volume when present_).
- With the volume mount, the snapshot will restore the Valkey data across container updates, and provide a way to keep a backup.
- Without a volume mount a containers internal state will persist across restarts until the container is recreated due to changes like ENV or upgrading the image for the container.
- Redis state in `/var/mail-state/lib-redis` from DMS v15 or older is migrated automatically. Valkey cannot load the Redis 8 state from DMS v16 (RDB format 12); it is left untouched in `lib-redis` and Valkey starts empty, so Rspamd data such as Bayes must be relearned.

Valkey uses `/etc/valkey/valkey.conf` for configuration:

- We adjust this file when enabling the internal Valkey service.
- If you have an external instance of Valkey (or Redis) to use, the internal Valkey service can be opt-out via setting the ENV [`DMS_ENABLE_RSPAMD_VALKEY=0`][docs::env::enable-valkey] (_link also details required changes to the DMS Rspamd config_).

### Web Interface

Rspamd provides a [web interface][rspamd-docs::web-ui], which contains statistics and data Rspamd collects. The interface is enabled by default and reachable on port 11334.

To use the web interface you will need to configure a password, [otherwise you won't be able to log in][rspamd-docs::web-ui::password].

/// details | Set a custom password
    type: example

Add this line to [your Rspamd `custom-commands.conf` config](#with-the-help-of-a-custom-file) which sets the `password` option of the _controller worker_:

```
set-option-for-controller password "your hashed password here"
```

The password hash can be generated via the `rspamadm pw` command:

```bash
docker exec -it <CONTAINER_NAME> rspamadm pw
```

---

**Related:** A minimal Rspamd `compose.yaml` [example with a reverse-proxy for web access][gh-dms::guide::rspamd-web].
///

### DNS

DMS does not supply custom values for DNS servers (to Rspamd). If you need to use custom DNS servers, which could be required when using [DNS-based deny/allowlists](#rspamd-module-rbl), you need to adjust [`options.inc`][rspamd-docs::config::global] yourself. Make sure to also read our [FAQ page on DNS servers][docs::faq::dns-servers].

/// warning

Rspamd heavily relies on a properly working DNS server that it can use to resolve DNS queries. If your DNS server is misconfigured, you will encounter issues when Rspamd queries DNS to assess if mail is spam. Legitimate mail is then unintentionally marked as spam or worse, rejected entirely.

When Rspamd is deciding if mail is spam, it will check DNS records for SPF, DKIM and DMARC. Each of those has an associated symbol for DNS temporary errors with a non-zero weight assigned. That weight contributes towards the spam score assessed by Rspamd which is normally desirable - provided your network DNS is functioning correctly, otherwise when DNS is broken all mail is biased towards spam due to these failed DNS lookups.
///

/// danger

While we do not provide values for custom DNS servers by default, we set `soft_reject_on_timeout = true;` by default. This setting will cause a soft reject if a task (presumably a DNS request) timeout takes place.

This setting is enabled to not allow spam to proceed just because DNS requests did not succeed. It could deny legitimate e-mails to pass though too in case your DNS setup is incorrect or not functioning properly.
///

//// details | Setup a recursive DNS resolver for DMS to use
    type: example

This example is specifically focused on how to run a local DNS service capable of recursive resolution to [properly support DNSBL services](#rspamd-module-rbl) such as [SpamHaus][spamhaus::faq::what-is-a-dnsbl].

---

Configure your DMS container (`mailserver`) to forward DNS queries through to the added `dns-recursor` container via adding the `dns` service setting as shown below.

This `dns` setting requires an explicit IP address. The [implicit `default` network][docker-docs::compose::default-network] is explicitly configured with a subnet, so that a specific IP address can then be assigned to the `dns-recursor` container.

In this example PowerDNS Recursor was chosen for the `dns-recursor` service, however you can use any DNS server that's capable of functioning as a recursive resolver (_eg: Bind 9, Knot, Technitium, Unbound_).

```yaml title="compose.yaml"
services:
  # Append these settings to your real `compose.yaml`
  mailserver:
    dns:
      - "10.10.10.10"
    depends_on:
      - dns-recursor

  dns-recursor:
    # NOTE: `-master:latest` is the equivalent of DMS `:edge`,
    # PowerDNS stable releases have a naming convention like: `powerdns/pdns-recursor-53:5.3.5`
    # To track the latest stable release, follow their changelog:
    # https://doc.powerdns.com/recursor/changelog/index.html
    # https://github.com/PowerDNS/pdns/blob/master/Docker-README.md
    image: powerdns/pdns-recursor-master:latest
    # Uncomment `command` to enable logging:
    # https://doc.powerdns.com/recursor/settings.html#quiet
    #command: '--quiet=no'
    restart: always
    stop_grace_period: 0s
    networks:
      default:
        ipv4_address: 10.10.10.10

networks:
  default:
    # Advised if your container host can be reached via IPv6:
    enable_ipv6: true
    ipam:
      driver: default
      config:
        - subnet: "10.10.10.0/24"
```

/// info | Docker Compose includes embedded DNS

Docker Compose with user-defined networks (default) first route DNS queries internally to resolve IPs to containers, or perform rDNS on container IPs.

If there is no match by the embedded DNS service (_`127.0.0.11:53`, only reachable within the container_), the DNS query will be forwarded to the configured `dns` service.
///

/// warning | Ensure IPv6 support if your container host routes IPv6

`enable_ipv6: true` will [prevent a security risk][docs::ipv6::security-risks] for published ports that are reachable via IPv6 connections to the container host. This concern isn't specific to the `dns-recursor` service itself, but rather the standard DMS container when publishing ports to it's internal network and the default `0.0.0.0` binding (all interfaces).

If your host does not have an IPv6 enabled interface or you have `"userland-proxy": false` configured in `/etc/docker/daemon.json`, this is additional setting is not required.
///
////

### Logs

You can find the Rspamd logs at `/var/log/mail/rspamd.log`, and the corresponding logs for [Valkey](#persistence-with-valkey), if it is enabled, at `/var/log/supervisor/rspamd-valkey.log`. We recommend inspecting these logs (with `docker exec -it <CONTAINER NAME> less /var/log/mail/rspamd.log`) in case Rspamd does not work as expected.

### Modules

You can find a list of all Rspamd modules [on their website][rspamd-docs::modules].

#### Disabled By Default

DMS disables certain modules (`clickhouse`, `elastic`, `neural`, `reputation`, `spamassassin`, `url_redirector`, `metric_exporter`) by default. We believe these are not required in a standard setup, and they would otherwise needlessly use system resources.

#### Anti-Virus (ClamAV)

You can choose to enable ClamAV, and Rspamd will then use it to check for viruses. Just set the environment variable `DMS_ENABLE_CLAMAV=1`.

//// note | Mail is deferred while ClamAV is unavailable

When a virus scan fails, DMS answers with the temporary error `451 4.7.1 Virus scan failed, try again later`, and the sending server tries again later. This is normal for a short time after each start, while ClamAV loads its signatures, and on the first start until DMS has [downloaded them][docs::env::enable-clamav]. If ClamAV stays down (_e.g. because it runs out of memory_), DMS accepts no mail that Rspamd has to scan until you fix ClamAV or disable it.

The rule is defined in `/etc/rspamd/local.d/force_actions.conf`. If you have your own `rules` in `rspamd/override.d/force_actions.conf`, they replace this rule. Add it to your file to keep it:

```cpp title="rspamd/override.d/force_actions.conf"
rules {
    VIRUS_SCAN_FAILED {
        action = "soft reject";
        expression = "CLAM_VIRUS_FAIL";
        honor_action = ["reject"];
        message = "Virus scan failed, try again later";
    }
}
```

/// details | Deliver mail without a virus scan instead
    type: warning

To deliver mail that could not be scanned, use a file without this rule:

```cpp title="rspamd/override.d/force_actions.conf"
rules {}
```
///
////

##### Using an External ClamAV { #external-clamav }

Rspamd can also use a ClamAV instance that runs outside of the DMS container, for example to give ClamAV its own memory limit, or to share one instance between several mail servers. It does not save memory: `clamd` needs about 1 GB wherever it runs, and about twice as much for a short time when it reloads its signatures.

1. Keep `DMS_ENABLE_CLAMAV=0` (_the default_), so that DMS does not start its own ClamAV.
2. Run ClamAV, for example with the [official image][clamav-docs::docker]. Add this to your `compose.yaml`:

    ```yaml title="compose.yaml"
    services:
      mailserver:
        depends_on:
          clamav:
            condition: service_healthy

      clamav:
        image: docker.io/clamav/clamav-debian:stable
        restart: always
        volumes:
          - clamav-db:/var/lib/clamav

    volumes:
      clamav-db:
    ```

3. Point Rspamd to it. This replaces the whole `ClamAV` section that DMS ships (_the two are not merged_), so it must be complete:

    ```cpp title="rspamd/override.d/antivirus.conf"
    enabled = true;

    ClamAV {
        type = "clamav";
        servers = "clamav:3310";
        action = "reject";
        message = '${SCANNER} FOUND VIRUS "${VIRUS}"';
        scan_mime_parts = false;
        symbol = "CLAM_VIRUS";
        log_clean = true;
        max_size = 25000000;
        timeout = 10;
        retransmits = 2;
    }
    ```

/// warning | Do not expose the port of ClamAV

`clamd` has neither encryption nor authentication, and it receives the full content of your mail. Do not publish port 3310. If ClamAV runs on another host, connect both hosts through a private network or a VPN.
///

/// note | Differences to the built-in ClamAV

- This section only covers Rspamd. DMS configures Amavis for the built-in ClamAV only.
- `DMS_CLAMAV_MESSAGE_SIZE_LIMIT` has no effect. When you raise [`DMS_POSTFIX_MESSAGE_SIZE_LIMIT`][docs::env::postfix-message-size-limit], also raise `max_size` above (_in bytes_), because Rspamd does not scan larger mail. The limits `StreamMaxLength`, `MaxFileSize` and `MaxScanSize` in the `clamd.conf` of ClamAV must not be lower (_the official image defaults to 100 MiB or more_). Otherwise, mail above `StreamMaxLength` is deferred on every attempt, until the sender gives up.
- The health check of DMS does not cover an external ClamAV, so monitor it yourself. Mail is [deferred](#anti-virus-clamav) while Rspamd cannot connect to `clamd` (_e.g. because it was stopped_), and for up to a few minutes after it is back. This requires `symbol = "CLAM_VIRUS"` as shown above.
///

#### RBLs (Real-time Blacklists) / DNSBLs (DNS-based Blacklists) { #rspamd-module-rbl }

The [RBL module][rspamd-docs::modules::rbl] is enabled by default. As a consequence, Rspamd will perform DNS lookups to various blacklists. Whether an RBL or a DNSBL is queried depends on where the domain name was obtained: RBL servers are queried with IP addresses extracted from message headers, DNSBL server are queried with domains and IP addresses extracted from the message body ([source][www::rbl-vs-dnsbl]).

/// details | Rspamd & DNS Blocklists
    type: warning

When the RBL module is enabled, Rspamd will do a variety of DNS requests to (amongst other things) DNSBLs. There are a [variety of issues involved when using DNSBLs][spamhaus::faq::what-is-a-dnsbl]. Rspamd will try to mitigate some of them by properly evaluating all return codes. This evaluation is a best effort though, so if the DNSBL operators change or add return codes, it may take a while for Rspamd to adjust as well.
///

/// danger | Properly querying DNS Blocklists

To use DNS Blocklists (DNSBLs) properly, DMS must use a **private and recursive** DNS resolver.

DNSBL services are rate-limited, thus if your DNS queries are forwarded through a public resolver (_like Cloudflare's `1.1.1.1` or Google's `8.8.8.8`_) caching the DNSBL service responses received from a public DNS resolver will not be reliable when public load has triggered a rate limit.

Instead of relying on forwarding DNS queries, they must be resolved recursively (directly) via running your own private recursive DNS service (_See the [DNS section](#dns) for an example of how to do this_).
///

## Providing Custom Settings & Overriding Settings

/// info | Rspamd config overriding precedence

Rspamd has a layered approach for configuration with [`local.d` and `override.d` config directories][rspamd-docs::config-directories].

- DMS [extends the Rspamd default configs via `/etc/rspamd/local.d/`][dms-repo::default-rspamd-configuration].
- User config changes should be handled separately as overrides via the [DMS Config Volume][docs::dms-volumes-config] (`docker-data/dms/config/`) with either:
    - `./rspamd/override.d/` - Config files placed here are copied to `/etc/rspamd/override.d/` during container startup.
    - [`./rspamd/custom-commands.conf`](#with-the-help-of-a-custom-file) - Applied after copying any provided configs from `rspamd/override.d/` (DMS Config volume) to `/etc/rspamd/override.d/`.
///

/// abstract | Reference docs for Rspamd config

- [Config Overview][rspamd-docs::config::overview], [Quickstart guide][rspamd-docs::config::quickstart], and [Config Syntax (UCL)][rspamd-docs::config::ucl-syntax]
- Global Options ([`options.inc`][rspamd-docs::config::global])
- [Workers][rspamd-docs::config::workers] ([`worker-controller.inc`][rspamd-docs::config::worker-controller], [`worker-proxy.inc`][rspamd-docs::config::worker-proxy])
- [Modules][rspamd-docs::modules] (_view each module page for their specific config options_)
///

/// tip | View rendered config

`rspamadm configdump` will output the full rspamd configuration that is used should you need it for troubleshooting / inspection.

- You can also see which modules are enabled / disabled via `rspamadm configdump --modules-state`
- Specific config sections like `dkim` or `worker` can also be used to filter the output to just those sections: `rspamadm configdump dkim worker`
- Use `--show-help` to include inline documentation for many settings.
///

### Using `custom-commands.conf` { #with-the-help-of-a-custom-file }

For convenience DMS provides a single config file that will directly create or modify multiple configs at `/etc/rspamd/override.d/`. This is handled as the final rspamd configuration step during container startup.

DMS will apply this config when you provide `rspamd/custom-commands.conf` in your DMS Config volume. Configure it with directive lines as documented below.

/// note | Only use this feature for `option = value` changes

`custom-commands.conf` is only suitable for adding or replacing simple `option = value` settings for configs at `/etc/rspamd/override.d/`.

- New settings are appended to the associated config file.
- When replacing an existing setting in an override config, that setting may be any matching line (_allowing for nested scopes, instead of only top-level keys_).

Any changes involving more advanced [UCL config syntax][rspamd-docs::config::ucl-syntax] should instead add UCL config files directly to `rspamd/override.d/` (_in the DMS Config volume_).
///

//// info | `custom-commands.conf` syntax

There are 7 directives available to manage custom Rspamd configurations. Add these directive lines into `custom-commands.conf`, they will be processed sequentially.

**Directives:**

```txt
# For /etc/rspamd/override.d/{options.inc,worker-controller.inc,worker-proxy}.inc
set-common-option         <OPTION NAME> <OPTION VALUE>
set-option-for-controller <OPTION NAME> <OPTION VALUE>
set-option-for-proxy      <OPTION NAME> <OPTION VALUE>

# For /etc/rspamd/override.d/<MODULE NAME>.conf
enable-module         <MODULE NAME>
disable-module        <MODULE NAME>
set-option-for-module <MODULE NAME> <OPTION NAME> <OPTION VALUE>

# For /etc/rspamd/override.d/<FILENAME>
add-line <FILENAME> <CONTENT>
```

**Syntax:**

- Blank lines are ok.
- `#` at the start of a line represents a comment for adding notes.
- `<OPTION VALUE>` and `<CONTENT>` will contain the remaining content of their line, any preceding inputs are delimited by white-space.

---

/// details | `<MODULE NAME>` can also target non-module configs
    type: note

An example is the `statistics` module, which has config to import a separate file (`classifier-bayes.conf`) for easier overrides to this section of the module config.
///
////

/// details
    type: example

```ini title="rspamd/custom-commands.conf"
# If you're confident you've properly secured access to the rspamd web service/API (Default port: 11334)
# with your own auth layer (eg: reverse-proxy) you can bypass rspamd requiring credentials:
# https://docs.rspamd.com/workers/controller/#controller-configuration
set-option-for-controller secure_ip "0.0.0.0/0, ::/0"

# Some settings aren't documented well, you may find them in snippets or Rspamds default config files:
# https://docs.rspamd.com/workers/rspamd_proxy/
# /etc/rspamd/worker-proxy.inc
set-option-for-proxy reject_message "Rejected - Detected as spam"

# Equivalent to the previous example, but `add-line` is more verbose:
add-line worker-proxy.inc reject_message = "Rejected - Detected as spam"

# Enable Bayes auto-learning feature to classify spam based on Rspamd action/score results:
# NOTE: The statistics module imports a separate file for classifier-bayes config
# https://docs.rspamd.com/configuration/statistic/#autolearning
set-option-for-module classifier-bayes autolearn true

# Disable the `chartable` module:
# https://docs.rspamd.com/modules/chartable/
disable-module chartable
```
///

### Adjusting Symbol Scores { #adjusting-symbol-scores }

The `X-Spamd-Result` header of a mail lists the symbols that matched and their scores. To change a score, add the symbol to `rspamd/override.d/groups.conf` in your DMS config volume. Its group and description are kept:

```cpp title="rspamd/override.d/groups.conf"
symbols {
  "FROM_NEQ_ENVFROM" { weight = 2.5; }
}
```

Recreate the container, then check the result:

```bash
# Show the settings of a symbol:
docker exec <CONTAINER NAME> sh -c "rspamadm configdump --symbol-details --json | jaq '.symbols.FROM_NEQ_ENVFROM'"

# Scan a saved mail as if it came from a public IP (local clients skip some checks):
docker exec -i <CONTAINER NAME> rspamc --ip 1.2.3.4 --from sender@example.com < mail.eml
```

### Allow and Block Senders { #allow-and-block-senders }

The [multimap module][rspamd-docs::multimap] can match senders against lists. The example below rejects the envelope senders of one list with your own message. Senders of the other list get a bonus of 10 points, but only when the mail passes DMARC (_so their domain needs a DMARC record_), as anyone can write any address into the `From` header.

```cpp title="rspamd/override.d/multimap.conf"
SENDER_ALLOWLIST {
  type = "header";
  header = "From";
  filter = "email:addr";
  map = "/tmp/docker-mailserver/rspamd/sender-allowlist.map";
}

SENDER_BLOCKLIST {
  type = "from";
  map = "/tmp/docker-mailserver/rspamd/sender-blocklist.map";
  prefilter = true;
  action = "reject";
  message = "Sender is blocked, contact postmaster@example.com";
}
```

```cpp title="rspamd/override.d/composites.conf"
ALLOWLISTED_SENDER {
  expression = "SENDER_ALLOWLIST & DMARC_POLICY_ALLOW";
  score = -10.0;
}
```

Create both map files in the DMS config volume (`rspamd/sender-allowlist.map` and `rspamd/sender-blocklist.map`), with one address per line, then recreate the container.

## Advanced Configuration

### Local Networks

DMS sets [`local_networks`][rspamd-docs::config::global] to IPv4 and IPv6 loopback plus the clients selected by [`DMS_TRUSTED_NETWORKS`][docs::env::trusted-networks]. By default, only loopback is local. Local clients skip some checks (such as SPF and DMARC), but other spam and malware checks can still apply.

To set the local networks without changing who can relay mail, add this line to [`rspamd/custom-commands.conf`](#with-the-help-of-a-custom-file) in your DMS config volume:

```ini title="rspamd/custom-commands.conf"
set-common-option local_networks "127.0.0.0/8, ::1/128, 192.168.0.0/24"
```

This replaces the entire list. Keep the loopback entries so mail delivered locally by Fetchmail and getmail is still treated as local.

/// warning | Use the actual client IP

Only add networks whose mail sources you trust. If forwarded mail arrives with the gateway or proxy's IP instead of the client's, preserve the original address with [native IPv6][docs::ipv6::security-risks] or [PROXY protocol][docs::proxy-protocol].
///

### DKIM Signing

There is a dedicated [section for setting up DKIM with Rspamd in our documentation][docs::dkim-with-rspamd].

Mail from authenticated users is signed (`sign_authenticated`). So is mail that is sent from inside the container with `sendmail` (_e.g. cron jobs and scripts_), Sieve vacation replies and [DMARC aggregate reports](#dmarc-aggregate-reports). Bounces and other notices that Postfix creates itself do not pass any milter, so they are not signed. DMS passes mail that Postfix does not receive via `smtpd` to Rspamd (`non_smtpd_milters`) and adds loopback (`127.0.0.1` and `::1`) to `sign_networks` in `dkim_signing.conf`. Mail from other trusted networks (`DMS_TRUSTED_NETWORKS`) is not signed, unless you set `sign_local = true;`.

An SMTP client on loopback is not trusted for that, as every client appears as loopback in some setups (_e.g. rootless Podman_), and Fetchmail delivers to loopback as well. Mail that comes from elsewhere but is sent on from inside the container must not get a signature, or a forged sender address of your domain would leave with a valid one. DMS therefore passes `sendmail` mail through its own Postfix `cleanup` service (`pickup-cleanup` in `master.cf`) with the milter macro `daemon_name=PICKUP`, which no client can set. For mail from loopback, `/etc/rspamd/lua.local.d/dms_dkim_signing.lua` disables signing, except for:

- Mail from `sendmail`, unless it was redirected by a Sieve `redirect` (it carries the header `X-Sieve-Redirected-From` and keeps the signature it had).
- DMARC reports: their Postfix service on loopback sets `daemon_name=DMARC_REPORT`. It accepts only `DMS_POSTMASTER_ADDRESS` as envelope sender, and mail is only signed if `From` has the same address.
- Mail from authenticated users.

Mail from `sendmail` is only signed, not checked for spam: a [settings][rspamd-docs::settings] rule named `sendmail` with low priority limits it to the `dkim` group, so that a cron report which quotes spam is not rejected.

Mail that a client delivers by SMTP to loopback is therefore not signed, whatever its EHLO name is, e.g. from Fetchmail. Getmail with the Dovecot delivery agent from [the documentation][docs::getmail] does not use Postfix at all.

/// note | Your own Rspamd config

This applies to `sign_local = true;` as well, and regardless of your [settings][rspamd-docs::settings] rules. If your `dkim_signing.conf` sets `sign_networks`, it replaces the DMS default, so add `"127.0.0.1", "::1"` to it to keep signing local mail. If you really need signatures for SMTP clients on loopback, remove the Lua file with [`user-patches.sh`][docs::user-patches].

///

### ARC (Authenticated Received Chain)

[ARC][wikipedia::arc] support in DMS is opt-in via config file. [Enable the ARC Rspamd module][rspamd-docs::arc] by creating a config file at `docker-data/dms/config/rspamd/override.d/arc.conf`.

/// example

For each mail domain you have DMS manage, add the equivalent `example.com` sub-section to `domain` and adjust the `path` + `selector` fields as necessary.

```ini title="rspamd/override.d/arc.conf"
sign_local = true;
sign_authenticated = true;

domain {
    example.com {
        path = "/tmp/docker-mailserver/rspamd/dkim/example.com-mail.private";
        selector = "mail";
    }
}
```
///

/// tip | Using a common keypair

As with DKIM, the keypair can be shared across your configured domains.

Your ARC config can share the same DKIM private key + selector (_with associated DNS record for the public key_).
///

If you forward mail, also see [signatures broken by long lines][docs::dkim-long-lines].

### Limiting Outbound Mail per User { #rate-limiting }

The [Rspamd `ratelimit` module][rspamd-docs::ratelimit] can cap how much mail each authenticated user sends, e.g. to contain a compromised mailbox. DMS sets no limit by default. The module uses [Valkey](#persistence-with-valkey), so it needs the internal Valkey service (or your own instance) for Rspamd.

DMS limits Rspamd to DKIM signing for authenticated users, which skips the `ratelimit` module. Two files are needed, the limits and a settings override that keeps `RATELIMIT_CHECK` enabled for authenticated users:

/// example

```ini title="rspamd/override.d/ratelimit.conf"
rates {
    user = {
        bucket = { burst = 100; rate = "100 / 1h"; }
    }
}
```

```ini title="rspamd/override.d/settings.conf"
authenticated {
    priority = high;
    authenticated = yes;
    apply {
        groups_enabled = [dkim];
        symbols_enabled = ["RATELIMIT_CHECK"];
    }
}
```

///

- A user above the limit gets a temporary error at the end of the `DATA` command (`451 4.7.1 Ratelimit "user" exceeded`). Mail clients usually show this error to the user, who can send the mail again later. Other mail servers or applications that relay through the account typically queue the mail and retry.
- The override replaces the whole `authenticated` block of DMS, so keep `groups_enabled = [dkim]` or DKIM signing of outgoing mail stops.
- With [`DMS_RSPAMD_CHECK_AUTHENTICATED=1`][docs::env::rspamd-check-authenticated] DMS drops that block from its own `settings.conf`, so only `ratelimit.conf` is needed. Remove the `settings.conf` override in this case: DMS does not change your file, and with `groups_enabled = [dkim]` in it the ENV has no effect.
- Other selectors such as `to` or `bounce_to` and the bucket options are described in the [module documentation][rspamd-docs::ratelimit].

### DMARC Aggregate Reports { #dmarc-aggregate-reports }

Domains that publish a DMARC record with an `rua` address can receive [aggregate reports][rspamd-docs::dmarc-reporting] about the mail you received that claims to be from them. Enable this with [`DMS_RSPAMD_DMARC_REPORTS=1`][docs::env::rspamd-dmarc-reports]:

- Rspamd stores the data in Valkey. With [`DMS_ENABLE_RSPAMD_VALKEY=0`][docs::env::enable-valkey] you need to configure an external instance, otherwise a warning is logged at startup and no reports are sent.
- A cron job runs `rspamadm dmarc_report` daily at 00:30 and sends the reports of the previous day. Data that has not been sent yet is lost when the Valkey data is lost (_see [Persistence with Valkey](#persistence-with-valkey)_). The output of the job is written to the mail log, errors with the priority `mail.err`. If Valkey is unreachable, the job only logs `No reports for <date>`; send the reports of that day with `rspamadm dmarc_report <YYYYMMDD>` within about one day, as Rspamd deletes the data after 48 hours by default.
- Reports are submitted to a Postfix service that only listens on `127.0.0.1:10026` (port 25 does not relay for local clients by default) and are delivered like other outgoing mail. This service relays without authentication for everything that can reach it on loopback, but only for mail with the sender address below. With `network_mode: host` that includes all processes on the host, and containers that share the network namespace (e.g. other containers in a Kubernetes pod) can use it too. Reports are signed like other [mail created inside the container](#dkim-signing), if there is a DKIM key for the domain of the sender address. This also applies to other mail submitted to the service, if `From` has that address. The sender address is [`DMS_POSTMASTER_ADDRESS`][docs::env::postmaster-address] (the domain of this address should have a DKIM key on this server or authorize it via SPF), and the organization name is the domain name of the DMS hostname. Mail from [local networks](#local-networks) is not evaluated and hence not reported.

A `local.d/dmarc.conf` that DMS did not write (e.g. a bind mount) is kept as is, then set `reporting` there yourself (with `smtp_port = 10026`). `DMS_POSTMASTER_ADDRESS` must be a plain address (letters, digits and `._+-`), otherwise a warning is logged and the reports are not set up.

To change a setting, such as the organization name or the sender, or to exclude domains, add a `reporting` section to `rspamd/override.d/dmarc.conf`. It replaces the whole `reporting` section that DMS writes (_the two are not merged_), so it must be complete:

```cpp title="rspamd/override.d/dmarc.conf"
reporting {
  enabled = true;
  email = "dmarc-reports@example.com";
  domain = "example.com";
  org_name = "Example Mail";
  exclude_domains = ["example.org"];
  # The report service of DMS, without these two lines the reports are not delivered:
  smtp = "127.0.0.1";
  smtp_port = 10026;
}
```

The report service only accepts `DMS_POSTMASTER_ADDRESS` as sender. If you change `email`, set `DMS_POSTMASTER_ADDRESS` to the same address (`postfix-master.cf` cannot adjust the restriction, as `postconf -P` does not accept whitespace in values).

To test, run `rspamadm dmarc_report -n` in the container (_`-n` keeps the data and does not send_), or `rspamadm dmarc_report -v <YYYYMMDD>` for a specific day.

If you configured reporting manually before, without this ENV, nothing changes.

### _Abusix_ Integration

This subsection provides information about the integration of [Abusix][abusix-web], "a set of blocklists that work as an additional email security layer for your existing mail environment". The setup is straight-forward and well documented:

1. [Create an account][abusix-web::register]
2. Retrieve your API key
3. Navigate to the ["Getting Started" documentation for Rspamd][abusix-docs::rspamd-integration] and follow the steps described there
4. Make sure to change `<APIKEY>` to your private API key

We recommend mounting the files directly into the container, as they are rather big and not manageable with our [`custom-command.conf` script](#with-the-help-of-a-custom-file). If mounted to the correct location, Rspamd will automatically pick them up.

While _Abusix_ can be integrated into Postfix, Postscreen and a multitude of other software, we recommend integrating _Abusix_ only into a single piece of software running in your mail server - everything else would be excessive and wasting queries. Moreover, we recommend the integration into suitable filtering software and not Postfix itself, as software like Postscreen or Rspamd can properly evaluate the return codes and other configuration.

[rspamd-web]: https://rspamd.com/
[rspamd-docs::bayes]: https://docs.rspamd.com/configuration/statistic/
[rspamd-docs::proxy-self-scan-mode]: https://docs.rspamd.com/workers/rspamd_proxy/#self-scan-mode
[rspamd-docs::web-ui]: https://rspamd.com/webui/
[rspamd-docs::web-ui::password]: https://docs.rspamd.com/tutorials/quickstart/#set-the-controller-password
[rspamd-docs::modules]: https://docs.rspamd.com/modules/
[rspamd-docs::modules::rbl]: https://docs.rspamd.com/modules/rbl/
[rspamd-docs::config-directories]: https://docs.rspamd.com/faq/#what-is-the-difference-between-locald-and-overrided
[rspamd-docs::config::ucl-syntax]: https://docs.rspamd.com/configuration/ucl/
[rspamd-docs::config::overview]: https://docs.rspamd.com/configuration/
[rspamd-docs::config::quickstart]: https://docs.rspamd.com/tutorials/quickstart/#understanding-rspamd-configuration
[rspamd-docs::config::global]: https://docs.rspamd.com/configuration/options/
[rspamd-docs::settings]: https://docs.rspamd.com/configuration/settings/
[docs::getmail]: ../advanced/mail-getmail.md
[docs::overrides-postfix]: ../advanced/override-defaults/postfix.md
[docs::user-patches]: ../advanced/override-defaults/user-patches.md
[rspamd-docs::multimap]: https://docs.rspamd.com/modules/multimap/
[rspamd-docs::config::workers]: https://docs.rspamd.com/workers/
[rspamd-docs::config::worker-controller]: https://docs.rspamd.com/workers/controller/
[rspamd-docs::config::worker-proxy]: https://docs.rspamd.com/workers/rspamd_proxy/

[wikipedia::arc]: https://en.wikipedia.org/wiki/Authenticated_Received_Chain
[rspamd-docs::arc]: https://docs.rspamd.com/modules/arc/
[rspamd-docs::ratelimit]: https://docs.rspamd.com/modules/ratelimit/

[www::rbl-vs-dnsbl]: https://forum.eset.com/topic/25277-dnsbl-vs-rbl-mail-security/#comment-119818
[abusix-web]: https://abusix.com/
[abusix-web::register]: https://app.abusix.com/
[abusix-docs::rspamd-integration]: https://docs.abusix.com/docs/abusix-mail/mail-server/Rspamd
[spamhaus::faq::what-is-a-dnsbl]: https://www.spamhaus.org/faqs/dnsbl-usage/#what-is-a-dnsbl
[docker-docs::compose::default-network]: https://docs.docker.com/reference/compose-file/networks/#the-default-network

[dms-repo::rspamd-actions-config]: https://github.com/docker-mailserver/docker-mailserver/blob/v18.0.0/rootfs/etc/rspamd/local.d/actions.conf
[dms-repo::default-rspamd-configuration]: https://github.com/docker-mailserver/docker-mailserver/tree/v18.0.0/rootfs/etc/rspamd
[gh-dms::guide::rspamd-web]: https://github.com/orgs/docker-mailserver/discussions/4269#discussioncomment-11329588

[docs::env::enable-valkey]: ../environment.md#dms_enable_rspamd_valkey
[docs::env::rspamd-check-authenticated]: ../environment.md#dms_rspamd_check_authenticated
[docs::env::rspamd-dmarc-reports]: ../environment.md#dms_rspamd_dmarc_reports
[docs::env::postmaster-address]: ../environment.md#dms_postmaster_address
[rspamd-docs::dmarc-reporting]: https://docs.rspamd.com/modules/dmarc/#reporting
[clamav-docs::docker]: https://docs.clamav.net/manual/Installing/Docker.html
[docs::env::postfix-message-size-limit]: ../environment.md#dms_postfix_message_size_limit
[docs::env::enable-clamav]: ../environment.md#dms_enable_clamav
[docs::env::trusted-networks]: ../environment.md#dms_trusted_networks
[docs::spam-to-junk]: ../environment.md#dms_move_spam_to_junk
[docs::dkim-dmarc-spf]: ../best-practices/dkim_dmarc_spf.md
[docs::dkim-with-rspamd]: ../best-practices/dkim_dmarc_spf.md#dkim
[docs::dkim-long-lines]: ../best-practices/dkim_dmarc_spf.md#dkim-long-lines
[docs::ipv6::security-risks]: ../advanced/ipv6.md#what-can-go-wrong
[docs::proxy-protocol]: ../../examples/tutorials/mailserver-behind-proxy.md
[docs::dms-volumes-config]: ../advanced/optional-config.md#volumes-config
[docs::dms-volumes-state]: ../advanced/optional-config.md#volumes-state
[docs::faq::dns-servers]: ../../faq.md#what-about-dns-servers
