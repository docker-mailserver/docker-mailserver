---
title: 'Best Practices | Auto-discovery'
hide:
  - toc # Hide Table of Contents for this page
---

# Auto-Discovery of Services

Email auto-discovery means a client email is able to automagically find out about what ports and security options to use, based on the mail server URI. It can help simplify the tedious / confusing task of adding own's email account for non-tech savvy users.

Email clients will search for auto-discoverable settings and prefill almost everything when a user enters its email address ❤️

[autodiscover-email-settings] (image `ghcr.io/freifunkmuc/autodiscover-email-settings`) is a maintained fork of [monogramm/autodiscover-email-settings], whose Docker Hub image has not been updated since 2024.
It provides IMAP, POP3, and SMTP settings through Autodiscover for Outlook and AutoConfig for Thunderbird.
On iOS, iPadOS, and macOS, users must download and install an Apple Mail configuration profile, which can also include an LDAP address book.

[Wdes Mail AutoDiscover-AutoConfig][wdes-mail-autodiscover-autoconfig] (image `wdes/mail-autodiscover-autoconfig`) is a Rust-based alternative.
It provides Autodiscover, AutoConfig, DNS-based auto-discovery records, and Apple Mail configuration profiles (which can optionally be signed).
It has been tested with Apple Mail, Thunderbird, Evolution, KMail, Outlook, FairEmail, K-9 Mail, and other clients.

Configure the hostnames and expose the container over HTTPS at `autoconfig.<domain>` and `autodiscover.<domain>` (your reverse proxy must preserve the `Host` header or set `X-Forwarded-Host`):

```yaml
services:
  mail-autodiscover-autoconfig:
    image: wdes/mail-autodiscover-autoconfig:latest
    restart: unless-stopped
    ports:
      - "8088:80"
    environment:
      ROCKET_PROFILE: production
      ROCKET_ADDRESS: "0.0.0.0"
      ROCKET_PORT: "80"
      IMAP_HOSTNAME: imap.example.com
      POP_HOSTNAME: pop.example.com
      SMTP_HOSTNAME: smtp.example.com
      # Replace both UUIDs with distinct random UUIDs (e.g. run `uuidgen` twice)
      APPLE_MAIL_UUID: ffffffff-ffff-ffff-ffff-ffffffffffff
      APPLE_PROFILE_UUID: ffffffff-ffff-ffff-ffff-ffffffffffff
```

The web interface at `/apple` generates the Apple Mail profile, and `/dns-zone` downloads the DNS zone file to publish for the domain.
See the [project README][wdes-mail-autodiscover-autoconfig] for `CUSTOM_DOMAINS`, signing variables (`SIGN_CERT`, `SIGN_KEY`, `SIGN_CHAIN`), and Kubernetes deployment instructions.

[autodiscover-email-settings]: https://github.com/freifunkMUC/autodiscover-email-settings
[wdes-mail-autodiscover-autoconfig]: https://github.com/wdes/mail-autodiscover-autoconfig
[monogramm/autodiscover-email-settings]: https://github.com/Monogramm/autodiscover-email-settings
