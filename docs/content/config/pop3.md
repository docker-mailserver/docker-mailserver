---
title: Mail Delivery with POP3
hide:
  - toc # Hide Table of Contents for this page
---

If you want to use POP3(S), you have to add the ports 110 and/or 995 (TLS secured) and the environment variable `DMS_ENABLE_POP3` to your `compose.yaml`:

```yaml
mailserver:
  ports:
    - "25:25"    # SMTP  (explicit TLS => STARTTLS)
    - "143:143"  # IMAP4 (explicit TLS => STARTTLS)
    - "465:465"  # ESMTP (implicit TLS)
    - "587:587"  # ESMTP (explicit TLS => STARTTLS)
    - "993:993"  # IMAP4 (implicit TLS)
    - "110:110"  # POP3
    - "995:995"  # POP3 (with TLS)
  environment:
    - DMS_ENABLE_POP3=1
```

## Spam and POP3

POP3 only gives access to the inbox. By default, DMS [moves mail detected as spam into the Junk folder][docs::env::move-spam-to-junk], so a POP3 client never receives it (_including mail that was wrongly flagged as spam_).

Either read the Junk folder with IMAP (_enabled by default_), for example via a webmail client, or deliver spam to the inbox with a [subject prefix][docs::env::spam-subject] to recognize it:

```yaml
mailserver:
  environment:
    - DMS_ENABLE_POP3=1
    - DMS_MOVE_SPAM_TO_JUNK=0
    # Quote the whole entry to keep the trailing space:
    - "DMS_SPAM_SUBJECT=[SPAM] "
```

Both settings apply to all accounts, including those using IMAP. Mail that is already in a Junk folder stays there.

[docs::env::move-spam-to-junk]: ./environment.md#dms_move_spam_to_junk
[docs::env::spam-subject]: ./environment.md#dms_spam_subject
