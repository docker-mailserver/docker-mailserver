---
title: 'Best Practices | Auto-discovery'
hide:
  - toc # Hide Table of Contents for this page
---

# Auto-Discovery of Services

Email auto-discovery means a client email is able to automagically find out about what ports and security options to use, based on the mail server URI. It can help simplify the tedious / confusing task of adding own's email account for non-tech savvy users.

Email clients will search for auto-discoverable settings and prefill almost everything when a user enters its email address :heart:

[autodiscover-email-settings] (image `ghcr.io/freifunkmuc/autodiscover-email-settings`) is a maintained fork of [monogramm/autodiscover-email-settings], whose Docker Hub image has not been updated since 2024.
It provides IMAP, POP3, and SMTP settings through Autodiscover for Outlook and AutoConfig for Thunderbird.
On iOS, iPadOS, and macOS, users must download and install an Apple Mail configuration profile, which can also include an LDAP address book.

[autodiscover-email-settings]: https://github.com/freifunkMUC/autodiscover-email-settings
[monogramm/autodiscover-email-settings]: https://github.com/Monogramm/autodiscover-email-settings
