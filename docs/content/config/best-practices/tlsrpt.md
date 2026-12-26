---
title: 'Best practices | TLSRPT'
---

TLSRPT ([RFC 8460][rfc::tlsrpt]) lets a mail domain ask other mail servers to report how their TLS connections to it went, via a daily summary report. It is most useful together with [MTA-STS][docs::mta-sts] or DANE, as it reveals failures that would otherwise go unnoticed (_expired certificates, missing STARTTLS, downgrade attempts_).

There are two independent parts:

- [**Receiving reports**](#receiving-reports) about mail sent _to_ your domains: only requires a DNS record.
- [**Sending reports**](#sending-reports) about mail DMS sent _to other domains_: requires Postfix support (_present in DMS_) and extra services that DMS does not ship.

## Receiving Reports

Publish a `TXT` record for each of your mail domains. Reports are sent to the address in `rua` (_a `mailto:` or `https:` URI_):

```txt
_smtp._tls.example.com. IN TXT "v=TLSRPTv1; rua=mailto:tlsrpt@example.com"
```

The reports are gzip-compressed JSON attachments, sent by other mail servers to that address.

## Sending Reports

Postfix reports TLS results to a local collector over a Unix socket, and a separate reporter sends the daily summaries:

```txt
Postfix (DMS) --> tlsrpt-collectd --> tlsrpt-reportd --> report address of the receiving domain
              socket           shared database          mail via DMS (or HTTPS)
```

/// info | Requirements

- Postfix only reports for destination domains that publish a TLSRPT record **and** are checked with [MTA-STS][docs::mta-sts] or DANE. Opportunistic TLS to other domains is not reported.
- DMS only uses TLS for outbound mail when [TLS is configured][docs::ssl] (`DMS_SSL_TYPE`), otherwise `smtp_tls_security_level` is `none`.
///

The reporter is [`tlsrpt-reporter`][gh::tlsrpt-reporter] from the TLSRPT authors. It is not packaged for Debian, and no prebuilt image is published, so the example builds the image from a pinned release tag using the Dockerfile in the project's `contrib/docker` directory.

### Compose Example

```yaml title="compose.yaml"
services:
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    hostname: mail.example.com
    environment:
      - DMS_TRUSTED_NETWORKS=172.28.250.2/32 # (1)
      - DMS_SSL_TYPE=letsencrypt
    volumes:
      - ./docker-data/dms/config/:/tmp/docker-mailserver/
      - tlsrpt-socket:/run/tlsrpt # (2)
    networks: [default, tlsrpt]
    # ... ports, mail data, etc.

  tlsrpt-collectd:
    image: tlsrpt-reporter:0.6.0
    build:
      context: https://github.com/sys4/tlsrpt-reporter.git#v0.6.0
      dockerfile: contrib/docker/Dockerfile
    environment:
      MODE: collectd
    restart: always
    volumes:
      - tlsrpt-data:/tlsrpt-data
      - tlsrpt-socket:/tlsrpt-socket

  tlsrpt-reportd:
    image: tlsrpt-reporter:0.6.0
    environment:
      MODE: reportd
      SSMTP_MAILHUB: mailserver:25 # (3)
      TLSRPT_REPORTD_CONTACT_INFO: postmaster@example.com
      TLSRPT_REPORTD_ORGANIZATION_NAME: example.com
      TLSRPT_REPORTD_SENDER_ADDRESS: tlsrpt@example.com # (4)
    restart: always
    volumes:
      - tlsrpt-data:/tlsrpt-data
    networks:
      tlsrpt:
        ipv4_address: 172.28.250.2

networks:
  tlsrpt:
    ipam:
      config:
        - subnet: 172.28.250.0/29
          ip_range: 172.28.250.4/30 # (5)

volumes:
  tlsrpt-data:
  tlsrpt-socket:
```

1. Trusts only the fixed address of `tlsrpt-reportd`, so that it may relay without authenticating. See [Delivering Reports](#delivering-reports).
2. Do not use a path below `/var/spool/postfix`, DMS moves the Postfix spool when [state is persisted][docs::volumes-state].
3. The reporter submits mail via `ssmtp`, and the container configures no authentication.
4. Use an address of a domain that has a [DKIM key][docs::dkim].
5. Containers without a fixed address (_DMS_) get one from this range, so they cannot take the address of `tlsrpt-reportd`.

Enable the collector socket in Postfix with `docker-data/dms/config/postfix-main.cf`:

```cf title="postfix-main.cf"
smtp_tlsrpt_enable = yes
smtp_tlsrpt_socket_name = /run/tlsrpt/collectd.socket
```

[`smtp_tlsrpt_skip_reused_handshakes`][postfix::skip-reused] keeps its default (`yes` as of Postfix 3.10), which only counts new TLS handshakes.

With [`DMS_ENABLE_MTA_STS=1`][docs::env-mta-sts], DMS configures the MTA-STS resolver to return the extra attributes Postfix needs for TLSRPT. Nothing else is required.

### Delivering Reports

`tlsrpt-reportd` needs outbound DNS (_and HTTPS, if a `rua` uses `https:`_). It hands each report to `SSMTP_MAILHUB`. Reports sent by email must carry a valid DKIM signature of the sending domain, or receivers ignore them (RFC 8460, section 3). Reports are also sent with `TLS-Required: no`, so they are not held back by TLS failures.

Sending them through DMS provides the DKIM signature, but needs `tlsrpt-reportd` to be a trusted client:

- [`DMS_TRUSTED_NETWORKS`][docs::env-trusted-networks] lists the networks that may relay without authenticating. The example trusts only the address of `tlsrpt-reportd` (_`/32`_), not the whole `tlsrpt` network: that would include its gateway, which the Docker host and some forwarded connections use as their source address.
- **Rspamd** (default) does not sign mail from trusted (_local_) networks. Create a [DKIM key for the sender domain][docs::dkim-generating-keys], then set `sign_local = true;` in the generated `docker-data/dms/config/rspamd/override.d/dkim_signing.conf`.
- **OpenDKIM** (`DMS_ENABLE_OPENDKIM=1`) signs mail from trusted networks when a DKIM key exists for the sender domain.

/// warning | Trust only what you must

Every trusted client can send mail as any sender through DMS. Do not trust a wider range than the address of `tlsrpt-reportd`.
///

### Verification

- `postconf smtp_tlsrpt_enable smtp_tlsrpt_socket_name` shows your settings, and the Postfix log has no warnings about the socket.
- Postfix logs every reported handshake, once a destination domain qualifies (_see requirements above_):

    ```txt
    postfix/smtp[…]: TLSRPT: status=success, domain=example.org, receiving_mx=mail.example.org[192.0.2.1]
    ```

- The collector stores the counters: `docker compose exec tlsrpt-collectd sh -c 'echo "select day, domain, cntrtotal, cntrfailure from finalresults" | sqlite3 /tlsrpt-data/collectd.sqlite'`
- After the UTC day changes, `tlsrpt-reportd` creates a report for the previous day and sends it within the following ten hours (`TLSRPT_REPORTD_SPREAD_OUT_DELIVERY`, in seconds). `docker compose exec tlsrpt-reportd tlsrptctl status --dbname /tlsrpt-data/reportd.sqlite` lists fetched and sent reports.

[docs::mta-sts]: mta-sts.md
[docs::ssl]: ../security/ssl.md
[docs::volumes-state]: ../advanced/optional-config.md#volumes-state
[docs::dkim]: dkim_dmarc_spf.md#dkim
[docs::dkim-generating-keys]: dkim_dmarc_spf.md#generating-keys
[docs::env-mta-sts]: ../environment.md#dms_enable_mta_sts
[docs::env-trusted-networks]: ../environment.md#dms_trusted_networks
[rfc::tlsrpt]: https://datatracker.ietf.org/doc/html/rfc8460
[gh::tlsrpt-reporter]: https://github.com/sys4/tlsrpt-reporter
[postfix::skip-reused]: https://www.postfix.org/postconf.5.html#smtp_tlsrpt_skip_reused_handshakes
