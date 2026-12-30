# DKIM, DMARC & SPF

Cloudflare has written an [article about DKIM, DMARC and SPF][cloudflare-dkim-dmarc-spf] that we highly recommend you to read to get acquainted with the topic.

/// note | Rspamd vs Individual validators

Since v18, Rspamd is the default for these validations. It performs validations for DKIM, DMARC and SPF as part of the `spam-score-calculation` for an email. DMS provides individual alternatives for each validation that can be used instead of deferring to Rspamd (_they are disabled by default, and require `DMS_ENABLE_RSPAMD=0`_):

- DKIM: `opendkim` (`DMS_ENABLE_OPENDKIM=1`) is used as a milter (like Rspamd)
- DMARC: `opendmarc` (`DMS_ENABLE_OPENDMARC=1`) is used as a milter (like Rspamd)
- SPF: `policyd-spf` (`DMS_ENABLE_POLICYD_SPF=1`) is used in Postfix's `smtpd_recipient_restrictions`

These alternatives are legacy services. A deprecation notice will be issued prior to their removal.
///

/// warning | DNS Caches & Propagation

While modern DNS providers are quick, it may take minutes or even hours for new DNS records to become available / propagate.
///

## DKIM

/// quote | What is DKIM

DomainKeys Identified Mail (DKIM) is an email authentication method designed to detect forged sender addresses in email (email spoofing), a technique often used in phishing and email spam.

[Source][wikipedia-dkim]
///

When DKIM is enabled:

1. Inbound mail will verify any included DKIM signatures
2. Outbound mail is signed (_when your sending domain has a configured DKIM key_)

DKIM requires a public/private key pair to enable **signing (_via private key_)** your outgoing mail, while the receiving end must query DNS to **verify (_via public key_)** that the signature is trustworthy.

/// details | Verification expiry
    type: info

Unlike your TLS certificate, your DKIM keypair does not have a fixed expiry associated to it.


Instead, an expiry may be included in your DKIM signature for each mail sent, where a receiver will [refuse to validate the signature for an email after that expiry date][dkim-verification-expiry-refusal]. This is an added precaution to mitigate malicious activity like "DKIM replay attacks", where an already delivered email from a third-party with a trustworthy DKIM signature is leveraged by a spammer when sending mail to an MTA which verifies the DKIM signature successfully, enabling the spammer to bypass spam protections.

Unlike a TLS handshake where you are authenticating trust with future communications, with DKIM once the mail has been received and trust of the signature has been verified, the value of verifying the signature again at a later date is less meaningful since the signature was to ensure no tampering had occurred during delivery through the network.
///

/// details | DKIM key rotation
    type: tip

You can rotate your DKIM keypair by switching to a new DKIM selector (_and DNS updates_), while the previous key and selector remains valid for verification until the last mail signed with that key reaches it's expiry.

DMS does not provide any automation or support for key rotation, [nor is it likely to provide a notable security benefit][gh-discussion::dkim-key-rotation-expiry] to the typical small scale DMS deployment.
///

### Generating Keys

You'll need to repeat this process if you add any new domains.

You should have:

- At least one [email account setup][docs-accounts]
- Attached a [volume for config][docs-volumes-config] to persist the generated files to local storage

/// example | Creating DKIM Keys

DKIM keys can be generated with good defaults by running:

```bash
docker exec -it <CONTAINER NAME> setup config dkim
```

If you need to generate your keys with different settings, check the `help` output for supported config options and examples:

```bash
docker exec -it <CONTAINER NAME> setup config dkim help
```

As described by the help output, you may need to use the `domain` option explicitly when you're using LDAP or Rspamd.

You can also create keys before you start DMS, in a temporary container with your config volume. Run it once for each domain:

```bash
docker run --rm -v <CONFIG DIRECTORY>:/tmp/docker-mailserver <IMAGE> setup config dkim domain example.com
```

This creates keys for Rspamd. For OpenDKIM, add `--env DMS_ENABLE_RSPAMD=0 --env DMS_ENABLE_OPENDKIM=1`.
///

//// details | Changing the key size
    type: info

The keypair generated for using with DKIM presently defaults to RSA-2048. This is a good size but you can lower the security to `1024-bit`, or increase it to `4096-bit` (_discouraged as that is excessive_).

To generate a key with different size (_for RSA 1024-bit_) run:

```sh
setup config dkim keysize 1024
```

/// warning | RSA Key Sizes >= 4096 Bit

According to [RFC 8301][rfc-8301], keys are preferably between 1024 and 2048 bits. Keys of size 4096-bit or larger may not be compatible to all systems your mail is intended for.

You [should not need a key length beyond 2048-bit][gh-issue::dkim-length]. If 2048-bit does not meet your security needs, you may want to instead consider adopting key rotation or switching from RSA to ECC keys for DKIM.
///
////

//// details | You may need to specify mail domains explicitly
    type: note

Required when using LDAP and Rspamd.

`setup config dkim` will generate DKIM keys for what is assumed as the primary mail domain (_derived from the FQDN assigned to DMS, minus any subdomain_).

When the DMS FQDN is `mail.example.com` or `example.com`, by default this command will generate DKIM keys for `example.com` as the primary domain for your users mail accounts (eg: `hello@example.com`).

The DKIM generation does not have support to query LDAP for additional mail domains it should know about. If the primary mail domain is not sufficient, then you must explicitly specify any extra domains via the `domain` option:

```sh
# DMS_ENABLE_RSPAMD=1 (default):
setup config dkim domain example.com
setup config dkim domain another-example.com

# DMS_ENABLE_RSPAMD=0 + DMS_ENABLE_OPENDKIM=1:
setup config dkim domain 'example.com,another-example.com'
```

/// info | OpenDKIM with `DMS_ACCOUNT_PROVISIONER=FILE`

When DMS uses this configuration, it will by default also detect mail domains (_from accounts added via `setup email add`_), generating additional DKIM keys.
///
////

Both OpenDKIM and Rspamd sign with `relaxed/relaxed` canonicalization, so whitespace changes made by forwarding servers do not invalidate the signature.

DKIM is currently supported by either OpenDKIM or Rspamd:

//// tab | Rspamd

Enabled by default via [`DMS_ENABLE_RSPAMD=1`][docs-env-rspamd] (_OpenDKIM is disabled by default: `DMS_ENABLE_OPENDKIM=0`_).

Rspamd provides DKIM support through two separate modules:

1. [Verifying DKIM signatures from inbound mail][rspamd-docs-dkim-checks] is enabled by default.
2. [Signing outbound mail with your DKIM key][rspamd-docs-dkim-signing] needs additional setup (key + dns + config).

After running `setup config dkim`, the key files for your primary domain will be located in `/tmp/docker-mailserver/rspamd/dkim/` using the `<domain>-<selector>.private` naming convention (default: `example.com-mail.private`). A basic signing configuration is created in `/tmp/docker-mailserver/rspamd/override.d/dkim_signing.conf`. You can modify this configuration manually if you have advanced needs.

If you have multiple domains, run `setup config dkim domain <DOMAIN>` for each one to create additional keys. The default config uses a `$domain-$selector` path template, so one `dkim_signing.conf` covers every domain that has a matching key file. Custom selectors are recorded in `/tmp/docker-mailserver/rspamd/dkim_selectors.map`.

An existing `dkim_signing.conf` is never changed. If it does not use the path template (_e.g. one with a `domain` block, as supplied by DMS v16 and earlier_), `setup config dkim` warns and shows the entry to add for a new domain or selector.

/// warning | Migration from OpenDKIM to Rspamd

To migrate a key from OpenDKIM:

1. Run `setup config dkim domain <domain> selector <selector>` with the domain and selector of the existing key. This creates the signing configuration that Rspamd needs, and a new key. Run it before you copy the existing key: if a key file for this domain and selector exists, the command aborts and does not create the configuration.
2. Replace `/tmp/docker-mailserver/rspamd/dkim/<domain>-<selector>.private` with `/tmp/docker-mailserver/opendkim/keys/<domain>/<selector>.private`.
3. Keep your current DNS record. Ignore the one that the command printed and delete the two `<domain>-<selector>.public*` files, as they belong to the replaced key.
4. Restart DMS, which also corrects the owner of the copied key.

Keys generated by earlier DMS Rspamd releases were named `<keytype>-<keysize>-<selector>-<domain>.private.txt` (for example `rsa-2048-mail-example.com.private.txt`) and must be renamed to the new layout.
///

/// warning | Upgrading with existing OpenDKIM keys

DMS does not use keys in `docker-data/dms/config/opendkim/` unless you enable OpenDKIM. Outbound mail is not signed until you do one of the following:

- To keep OpenDKIM, set `DMS_ENABLE_OPENDKIM=1` and `DMS_ENABLE_RSPAMD=0` (_plus any other [legacy service][docs-rspamd-legacy] you use_).
- To switch to Rspamd, migrate your keys as described above.
///

/// details | Support for DKIM Keys using ED25519
    type: warning

This modern elliptic curve is supported by Rspamd, but support by third-parties for [verifying Ed25519 DKIM signatures is unreliable][dkim-ed25519-support].

Ed25519 and RSA cannot share a selector (each selector has one DNS TXT record). Generate the RSA fallback with a different selector, then add both keys to a domain-specific `selectors` array in `dkim_signing.conf`:

```sh
setup config dkim
setup config dkim keytype ed25519 selector mail-ed25519
```

```ini
domain {
    example.com {
        selectors [
            {
                path = "/tmp/docker-mailserver/rspamd/dkim/example.com-mail.private";
                selector = "mail";
            },
            {
                path = "/tmp/docker-mailserver/rspamd/dkim/example.com-mail-ed25519.private";
                selector = "mail-ed25519";
            }
        ]
    }
}
```
///
////

//// tab | OpenDKIM

OpenDKIM is disabled by default. It requires [`DMS_ENABLE_OPENDKIM=1`][docs-env-opendkim] and `DMS_ENABLE_RSPAMD=0`.

After running `setup config dkim`, your new DKIM key files (_and OpenDKIM config_) have been added to `/tmp/docker-mailserver/opendkim/`.

Existing keys are kept. To replace them, run `setup config dkim --force domain <DOMAIN>` (_`--force` is rejected without the `domain` option_). Existing lines in `SigningTable` are not changed either: when you add a new selector, the old one stays in use until you remove its line.

/// info | Recreating the container is required

After recreating the DMS container (`docker compose up --force-recreate`), outgoing mail will now be signed with your new DKIM key(s) 🎉 A restart (_e.g. `docker compose restart`_) is not enough, as it does not copy the new keys.
///
////

### DNS Record { #dkim-dns }

When mail signed with your DKIM key is sent from your mail server, the receiver needs to check a DNS `TXT` record to verify the DKIM signature is trustworthy.

//// example | Configuring DNS - DKIM record

When you generated your key in the previous step, the DNS data was saved into a file. With Rspamd, that is `rspamd/dkim/<domain>-<selector>.public.dns.txt` (default: `example.com-mail.public.dns.txt`), with OpenDKIM `opendkim/keys/<domain>/<selector>.txt` (default: `mail.txt`). Use this content to update your [DNS via Web Interface][dns::example-webui] or directly edit your [DNS Zone file][dns::wikipedia-zonefile]:

/// tab | Web Interface

Create a new record:

| Field | Value                                                                          |
| ----- | ------------------------------------------------------------------------------ |
| Type  | `TXT`                                                                          |
| Name  | `<selector>._domainkey` (_default: `mail._domainkey`_)                         |
| TTL   | Use the default (_otherwise [3600 seconds is appropriate][dns::digicert-ttl]_) |
| Data  | File content within `( ... )` (_formatted as advised below_)                   |

When using Rspamd, the helper script has already provided you with the contents (the "Data" field) of the DNS record you need to create - you can just copy-paste this text.
///

/// tab | DNS Zone file

`<selector>.txt` is already formatted as a snippet for adding to your [DNS Zone file][dns::wikipedia-zonefile].

Just copy/paste the file contents into your existing DNS zone. The `TXT` value has been split into separate strings every 255 characters for compatibility.
///
////

/// details | `<selector>.txt` - Formatting the `TXT` record value correctly
    type: info

This file was generated for use within a [DNS zone file][dns::wikipedia-zonefile]. The file name uses the DKIM selector it was generated with (default DKIM selector is `mail`, which creates `mail.txt`_).

For your DNS setup, DKIM support needs to create a `TXT` record to store the public key for mail clients to use. `TXT` records with values that are longer than 255 characters need to be split into multiple parts. This is why the generated `<selector>.txt` file (_containing your public key for use with DKIM_) has multiple value parts wrapped within double-quotes between `(` and `)`.

A DNS web-interface may handle this separation internally instead, and [could expect the value provided all as a single line][dns::webui-dkim] instead of split. When that is required, you'll need to manually format the value as described below.

Your generated DNS record file (`<selector>.txt`) should look similar to this:

```txt
mail._domainkey IN TXT ( "v=DKIM1; k=rsa; "
"p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAqQMMqhb1S52Rg7VFS3EC6JQIMxNDdiBmOKZvY5fiVtD3Z+yd9ZV+V8e4IARVoMXWcJWSR6xkloitzfrRtJRwOYvmrcgugOalkmM0V4Gy/2aXeamuiBuUc4esDQEI3egmtAsHcVY1XCoYfs+9VqoHEq3vdr3UQ8zP/l+FP5UfcaJFCK/ZllqcO2P1GjIDVSHLdPpRHbMP/tU1a9mNZ"
"5QMZBJ/JuJK/s+2bp8gpxKn8rh1akSQjlynlV9NI+7J3CC7CUf3bGvoXIrb37C/lpJehS39KNtcGdaRufKauSfqx/7SxA0zyZC+r13f7ASbMaQFzm+/RRusTqozY/p/MsWx8QIDAQAB"
) ;
```

Take the content between `( ... )`, and combine all the quote wrapped content and remove the double-quotes including the white-space between them. That is your `TXT` record value, the above example would become this:

```txt
v=DKIM1; k=rsa; p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAqQMMqhb1S52Rg7VFS3EC6JQIMxNDdiBmOKZvY5fiVtD3Z+yd9ZV+V8e4IARVoMXWcJWSR6xkloitzfrRtJRwOYvmrcgugOalkmM0V4Gy/2aXeamuiBuUc4esDQEI3egmtAsHcVY1XCoYfs+9VqoHEq3vdr3UQ8zP/l+FP5UfcaJFCK/ZllqcO2P1GjIDVSHLdPpRHbMP/tU1a9mNZ5QMZBJ/JuJK/s+2bp8gpxKn8rh1akSQjlynlV9NI+7J3CC7CUf3bGvoXIrb37C/lpJehS39KNtcGdaRufKauSfqx/7SxA0zyZC+r13f7ASbMaQFzm+/RRusTqozY/p/MsWx8QIDAQAB
```

To test that your new DKIM record is correct, query it with the `dig` command. The `TXT` value response should be a single line split into multiple parts wrapped in double-quotes:

```console
$ dig +short TXT mail._domainkey.example.com
"v=DKIM1; k=rsa; p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAqQMMqhb1S52Rg7VFS3EC6JQIMxNDdiBmOKZvY5fiVtD3Z+yd9ZV+V8e4IARVoMXWcJWSR6xkloitzfrRtJRwOYvmrcgugOalkmM0V4Gy/2aXeamuiBuUc4esDQEI3egmtAsHcVY1XCoYfs+9VqoHEq3vdr3UQ8zP/l+FP5UfcaJFCK/ZllqcO2P1GjIDVSHLdPpRHbMP/tU1a9mNZ5QMZBJ/JuJK/s+2bp8gpxKn8rh1akSQjlynlV9NI+7J3CC7CUf3bGvoXIrb37C/lpJehS39" "KNtcGdaRufKauSfqx/7SxA0zyZC+r13f7ASbMaQFzm+/RRusTqozY/p/MsWx8QIDAQAB"
```
///

### Troubleshooting { #dkim-debug }

[MxToolbox has a DKIM Verifier][mxtoolbox-dkim-verifier] that you can use to check your DKIM DNS record(s). [uChecker has a DKIM checker][uchecker-dkim] that you can use to check your DKIM DNS record.

With Rspamd, send a mail from your mail client, then check that it was signed. The entry names the domain and selector (_e.g. `DKIM_SIGNED(0.00){example.com:s=mail;}`_):

```bash
docker exec <CONTAINER NAME> grep DKIM_SIGNED /var/log/mail/rspamd.log
```

The `dkim_signing.conf` generated by DMS sets `check_pubkey = true;`. Rspamd then checks whether your private key matches your public key, and you can check possible mismatches by looking at `/var/log/mail/rspamd.log`.

### Signatures Broken by Long Lines { #dkim-long-lines }

SMTP limits a line to 998 characters, but some software sends longer ones. Postfix accepts them and breaks them when it sends the mail on, which is after it was signed. The receiver then finds that the body does not match the DKIM signature. For forwarded mail this also affects the signature of the original sender and the ARC seal. `/var/log/mail/mail.log` shows:

```log
postfix/smtp[1661]: AD3A62347BC4: breaking line > 998 bytes with <CR><LF>SPACE
```

To send long lines unchanged, set [`smtp_line_length_limit`][postfix-docs::smtp_line_length_limit] in `docker-data/dms/config/postfix-main.cf` and recreate the container:

```cf title="postfix-main.cf"
smtp_line_length_limit = 0
```

Such mail exceeds the SMTP limit, so a receiving server may refuse it. Delivery to local mailboxes is not affected by this setting.

/// warning | Do not use `force_mime_input_conversion` for this

`force_mime_input_conversion = yes` converts every mail that declares 8-bit content, received mail included, to `quoted-printable` before Rspamd checks it. That breaks the signatures of incoming 8-bit mail, even without long lines. It also leaves long lines in 7-bit mail as they are.

///

## DMARC

With DMS, DMARC is pre-configured out of the box, Rspamd performs the DMARC checks. The legacy OpenDMARC service is disabled by default ([`DMS_ENABLE_OPENDMARC=0`][docs-env-opendmarc]).

The only thing you need to do in order to enable DMARC on a "DNS-level" is to add new `TXT`. In contrast to [DKIM](#dkim), DMARC DNS entries do not require any keys, but merely setting the [configuration values][dmarc-howto-configtags]. You can either handcraft the entry by yourself or use one of available generators (like [this one][dmarc-tool-gca]).

Typically something like this should be good to start with:

```txt
_dmarc.example.com. IN TXT "v=DMARC1; p=none; sp=none; fo=0; adkim=r; aspf=r; pct=100; rf=afrf; ri=86400; rua=mailto:dmarc.report@example.com; ruf=mailto:dmarc.report@example.com"
```

Or a bit more strict policies (_mind `p=quarantine` and `sp=quarantine`_):

```txt
_dmarc.example.com. IN TXT "v=DMARC1; p=quarantine; sp=quarantine; fo=0; adkim=r; aspf=r; pct=100; rf=afrf; ri=86400; rua=mailto:dmarc.report@example.com; ruf=mailto:dmarc.report@example.com"
```

The DMARC status may not be displayed instantly due to delays in DNS (caches). Dmarcian has [a few tools][dmarcian-tools] you can use to verify your DNS records.

## SPF

/// quote | What is SPF

Sender Policy Framework (SPF) is a simple email-validation system designed to detect email spoofing by providing a mechanism to allow receiving mail exchangers to check that incoming mail from a domain comes from a host authorized by that domain's administrators.

[Source][wikipedia-spf]
///

/// tip | Using the legacy SPF service `policyd-spf`

Rspamd handles SPF by default. Set [`DMS_ENABLE_POLICYD_SPF=1`][docs-env-spf-policyd] (_and `DMS_ENABLE_RSPAMD=0`_) to use the legacy SPF service instead.
///

### Adding an SPF Record

To add a SPF record in your DNS, insert the following line in your DNS zone:

```txt
example.com. IN TXT "v=spf1 mx ~all"
```

This enables the _Softfail_ mode for SPF. You could first add this SPF record with a very low TTL. _SoftFail_ is a good setting for getting started and testing, as it lets all email through, with spams tagged as such in the mailbox.

After verification, you _might_ want to change your SPF record to `v=spf1 mx -all` so as to enforce the _HardFail_ policy. See [RFC 7208](https://datatracker.ietf.org/doc/html/rfc7208#section-2.6) for more details about the possible SPF results.

In any case, increment the SPF record's TTL to its final value.

### Backup MX & Secondary MX for `policyd-spf`

When using the legacy SPF service (`DMS_ENABLE_POLICYD_SPF=1`), for whitelisting an IP Address from the SPF test, you can create a config file (see [`policyd-spf.conf`](https://manpages.debian.org/trixie/postfix-policyd-spf-python/policyd-spf.conf.5.en.html)) and mount that file into `/etc/postfix-policyd-spf-python/policyd-spf.conf`.

**Example:** Create and edit a `policyd-spf.conf` file at `docker-data/dms/config/postfix-policyd-spf.conf`:

```ini
debugLevel = 1
#0(only errors)-4(complete data received)

skip_addresses = 127.0.0.0/8,::ffff:127.0.0.0/104,::1

# Preferably use IP-Addresses for whitelist lookups:
Whitelist = 192.168.0.0/31,192.168.1.0/30
# Domain_Whitelist = mx1.not-example.com,mx2.not-example.com
```

Then add this line to `compose.yaml`:

```yaml
volumes:
  - ./docker-data/dms/config/postfix-policyd-spf.conf:/etc/postfix-policyd-spf-python/policyd-spf.conf
```

[docs-accounts]: ../account-management/overview.md#accounts
[docs-volumes-config]: ../advanced/optional-config.md#volumes-config
[docs-env-opendkim]: ../environment.md#dms_enable_opendkim
[docs-env-opendmarc]: ../environment.md#dms_enable_opendmarc
[docs-env-rspamd]: ../environment.md#dms_enable_rspamd
[docs-rspamd-legacy]: ../security/rspamd.md#rspamd-and-the-legacy-services
[docs-env-spf-policyd]: ../environment.md#dms_enable_policyd_spf
[cloudflare-dkim-dmarc-spf]: https://www.cloudflare.com/learning/email-security/dmarc-dkim-spf/
[rfc-8301]: https://datatracker.ietf.org/doc/html/rfc8301#section-3.2
[gh-discussion::dkim-key-rotation-expiry]: https://github.com/orgs/docker-mailserver/discussions/4068#discussioncomment-9784263
[gh-issue::dkim-length]: https://github.com/docker-mailserver/docker-mailserver/issues/1854#issuecomment-806280929
[rspamd-docs-dkim-checks]: https://docs.rspamd.com/modules/dkim/
[rspamd-docs-dkim-signing]: https://docs.rspamd.com/modules/dkim_signing/
[dns::example-webui]: https://www.vultr.com/docs/introduction-to-vultr-dns/
[dns::digicert-ttl]: https://www.digicert.com/faq/dns/what-is-ttl
[dns::wikipedia-zonefile]: https://en.wikipedia.org/wiki/Zone_file
[dns::webui-dkim]: https://serverfault.com/questions/763815/route-53-doesnt-allow-adding-dkim-keys-because-length-is-too-long
[postfix-docs::smtp_line_length_limit]: https://www.postfix.org/postconf.5.html#smtp_line_length_limit
[dkim-ed25519-support]: https://serverfault.com/questions/1023674/is-ed25519-well-supported-for-the-dkim-validation/1074545#1074545
[dkim-verification-expiry-refusal]: https://mxtoolbox.com/problem/dkim/dkim-signature-expiration
[mxtoolbox-dkim-verifier]: https://mxtoolbox.com/dkim.aspx
[uchecker-dkim]: https://uchecker.net/dkim-checker
[dmarc-howto-configtags]: https://github.com/internetstandards/toolbox-wiki/blob/master/DMARC-how-to.md#overview-of-dmarc-configuration-tags
[dmarc-tool-gca]: https://globalcyberalliance.org/domain-security-checker/
[dmarcian-tools]: https://dmarcian.com/dmarc-tools/
[wikipedia-dkim]: https://en.wikipedia.org/wiki/DomainKeys_Identified_Mail
[wikipedia-spf]: https://en.wikipedia.org/wiki/Sender_Policy_Framework
