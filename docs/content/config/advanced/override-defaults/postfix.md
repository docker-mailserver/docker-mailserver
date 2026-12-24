---
title: 'Override the Default Configs | Postfix'
---

[Our default Postfix configuration](https://github.com/docker-mailserver/docker-mailserver/blob/master/rootfs/etc/postfix/main.cf) can easily be extended to add parameters or modify existing ones by providing a `docker-data/dms/config/postfix-main.cf`. This file uses the same format as Postfix `main.cf` does ([See official docs](http://www.postfix.org/postconf.5.html) for all parameters and syntax rules).

/// example | Example

One can easily increase the [backwards-compatibility level](http://www.postfix.org/postconf.5.html#compatibility_level) and set new Postscreen options:

```ini
# increase the compatibility level from 2 (default) to 3
compatibility_level = 3
# set a threshold value for Spam detection
postscreen_dnsbl_threshold = 4
```
///


/// question | How are your changes applied?

The custom configuration you supply is appended to the default configuration located at `/etc/postfix/main.cf`, and then `postconf -nf` is run to remove earlier duplicate entries that have since been replaced. This happens early during container startup before Postfix is started.
///

---

Similarly, it is possible to add a custom `docker-data/dms/config/postfix-master.cf` file that will override the standard `master.cf`. **Note**: Each line in this file will be passed to `postconf -P`, i.e. **the file is not appended as a whole** to `/etc/postfix/master.cf` like `docker-data/dms/config/postfix-main.cf`! The expected format is `<service_name>/<type>/<parameter>`, for example:

```ini
# adjust the submission "reject_unlisted_recipient" option
submission/inet/smtpd_reject_unlisted_recipient=no
```

/// warning | Attention
There should be no space between the parameter and the value.
///

Run `postconf -Mf` in the container without arguments to see the active master options.

## Adding Services to `master.cf`

`postfix-master.cf` can only set parameters of a service (`postconf -P`). To add a service, or to replace a whole line of `master.cf`, use `postconf -M` in a [`user-patches.sh`][docs::user-patches] script. `postconf -P` works there as well.

### Example: Pass Mail to a Script

If the mail should still reach the mailbox, consider [Sieve][docs::sieve] first. The script below instead receives the mail for one existing account _instead of_ its mailbox, using the [`pipe`][postfix-docs::pipe] delivery agent:

```bash title="docker-data/dms/config/user-patches.sh"
#!/bin/bash

postconf -M 'mailscript/unix=mailscript unix - n n - 10 pipe flags=Rq user=nobody argv=/bin/bash /tmp/docker-mailserver/process-mail.sh ${sender} ${recipient}'
# One recipient per call of the script
postconf 'mailscript_destination_recipient_limit = 1'
postconf 'transport_maps = inline:{ { script@example.com = mailscript: } }'
```

```bash title="docker-data/dms/config/process-mail.sh"
#!/bin/bash
# $1: envelope sender, $2: recipient, the mail arrives on stdin
set -eu
# Exit code 75 is a temporary failure: Postfix keeps the mail and retries later
trap 'exit 75' ERR

subject=$(sed -n '1,/^$/s/^Subject: //p')
printf 'from=%q to=%q subject=%q\n' "$1" "$2" "$subject" >>/tmp/process-mail.log
```

/// danger | Anyone can send you a mail

The sender, recipient, headers and body are input of an attacker.

- Keep `argv=` calling the script directly. `pipe` does not use a shell, each macro stays one argument. Never wrap the command in `sh -c '... ${sender}'`, which would let a sender run commands.
- In the script, always quote these values, never pass them to `eval`, and put `--` in front of them when you give them to other commands, so that a value starting with `-` is not read as an option.
- Run the script as an unprivileged `user=`. Postfix refuses `root` and `postfix`.
///

## Adding a Header to Outgoing Mail

Mail submitted on ports 587 and 465 is checked against `/etc/postfix/maps/sender_header_filter.pcre`, not against the `header_checks` setting of `main.cf`. To add a header, append a rule to that file with `user-patches.sh`, for example `List-Unsubscribe` for the mail of one sender address:

```bash title="docker-data/dms/config/user-patches.sh"
#!/bin/bash

cat >>/etc/postfix/maps/sender_header_filter.pcre <<'END'
/^From:.*[< ]news@example\.com>?$/ PREPEND List-Unsubscribe: <mailto:unsubscribe@example.com>
END
```

Match a header like `From`. Rules for MIME headers such as `Content-Type` have no effect there.

[docs::user-patches]: ./user-patches.md
[docs::sieve]: ../mail-sieve.md
[postfix-docs::pipe]: https://www.postfix.org/pipe.8.html
