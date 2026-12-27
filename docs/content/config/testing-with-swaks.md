---
title: 'Testing with swaks'
---

[`swaks`][swaks-docs] is an SMTP client for testing, included in DMS. Only send test mail to your own server.

Run the commands within the container (_`docker exec -it <CONTAINER NAME> bash`_) and replace the example addresses with your accounts. Afterwards check the [logs][docs-debugging-logs] to see what happened to the mail.

## Send A Mail

As another mail server would, on port 25:

```bash
swaks --server localhost --from john.doe@example.com --to jane.doe@example.com
```

As a mail client would, with authentication (_`swaks` asks for the password_). Use `--port 587 -tls` for StartTLS, or `--port 465 -tlsc` for implicit TLS:

```bash
swaks --server localhost --port 465 -tlsc \
  --auth-user john.doe@example.com \
  --from john.doe@example.com --to jane.doe@example.com
```

## Test Spam Filtering

A mail containing the [GTUBE][gtube] test string is treated as spam. Rspamd rejects it with `554 5.7.1 Gtube pattern`:

```bash
swaks --server localhost --to john.doe@example.com \
  --body 'XJS*C4JDBQADN1.NSBN3*2IDNEN*GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X'
```

## Test Virus Scanning

The [EICAR][eicar] test file is detected as a virus. This requires `DMS_ENABLE_CLAMAV=1`, Rspamd then rejects the mail:

```bash
swaks --server localhost --to john.doe@example.com \
  --attach 'X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'
```

/// tip

Add `--dump-mail` to print the mail instead of sending it. See the [`swaks` documentation][swaks-docs] for all options.
///

[swaks-docs]: https://github.com/jetmore/swaks/blob/develop/doc/base.pod
[gtube]: https://docs.rspamd.com/other/gtube_patterns/
[eicar]: https://www.eicar.org/download-anti-malware-testfile/
[docs-debugging-logs]: ./debugging.md#logs
