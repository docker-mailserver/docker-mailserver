---
title: 'Advanced | Email Gathering with Getmail'
---

To enable the [getmail][getmail-website] service to retrieve e-mails set the environment variable `DMS_ENABLE_GETMAIL` to `1`. Your `compose.yaml` file should include the following:

```yaml
environment:
  - DMS_ENABLE_GETMAIL=1
  - DMS_GETMAIL_POLL=5
```

In your DMS config volume (eg: `docker-data/dms/config/`), add a subdirectory `getmail/` for including your getmail config files (eg: `imap-example.cf`) for each remote account that you want to retrieve mail from and deliver to the mailbox of a DMS account.

The content of these config files is documented in the next section with an IMAP and POP3 example to reference.

The directory structure should look similar to this:

```txt
├── docker-data/dms/config
│   ├── dovecot.cf
│   ├── getmail
│   │   ├── getmailrc_general.cf
│   │   ├── remote-account1.cf
│   │   ├── remote-account2.cf
│   ├── postfix-accounts.cf
│   └── postfix-virtual.cf
├── docker-compose.yml
└── README.md
```

## Configuration

A detailed description of the configuration options can be found in the [online version of the manual page][getmail-docs].

### Common Options

The default options added to each `getmail` config are:

```ini
[options]
verbose = 0
read_all = false
delete = false
max_messages_per_session = 500
received = false
delivered_to = false
```

The DMS integration for Getmail generates a `getmailrc` config that prepends the common options of the base config to each remote account config file (`*.cf`) found in the DMS Config Volume `getmail/` directory.

/// tip | Change the base options

Add your own base config as `getmail/getmailrc_general.cf` into the DMS Config Volume. It will replace the DMS defaults shown above.
///

/// details | IMAP Configuration
    type: example

This example will:

1. Connect to the remote IMAP server from Gmail.
2. Retrieve mail from the gmail account `alice` with password `notsecure`.
3. Store any mail retrieved from the remote mail-server into DMS for the `user1@example.com` account that DMS manages.

```ini
[retriever]
type = SimpleIMAPSSLRetriever
server = imap.gmail.com
username = alice
password = notsecure
[destination]
type = MDA_external
path = /usr/lib/dovecot/deliver
allow_root_commands = true
arguments =("-d","user1@example.com","-e")
```
///

/// details | POP3 Configuration
    type: example

Just like the IMAP example above, but instead via POP3 protocol if you prefer that over IMAP.

```ini
[retriever]
type = SimplePOP3SSLRetriever
server = pop3.gmail.com
username = alice
password = notsecure
[destination]
type = MDA_external
path = /usr/lib/dovecot/deliver
allow_root_commands = true
arguments =("-d","user1@example.com","-e")
```
///

/// info | The `-e` argument of `deliver`

With `-e`, `deliver` reports a rejection (_e.g. because the mailbox is full_) to Getmail, which then tries again on the next poll. Without it, Getmail considers the message delivered although it was not stored: it is not fetched again, and with `delete = true` it is removed from the remote server.

///

### Polling Interval

By default the `getmail` service checks external mail accounts for new mail every 5 minutes. That polling interval is configurable via the `DMS_GETMAIL_POLL` ENV variable, with a value in minutes (_default: 5, min: 1_):

```yaml
environment:
  - DMS_GETMAIL_POLL=1
```

### IMAP IDLE support

IDLE is an IMAP feature described in RFC 2177 that allows a client to indicate to the server that it is ready to accept notifications in real time.
This allows email users to receive near instant delivery of a new email.

IDLE requires [`DMS_GETMAIL_PARALLEL=1`][docs-environment-getmail-parallel], which runs a separate `getmail` service per config file. [`DMS_GETMAIL_IDLE`][docs-environment-getmail-idle] selects the configs by their file name without the `.cf` extension (_e.g. `user1` for `user1.cf`_), or `auto` for all IMAP configs.
By default the folder `INBOX` is watched; this can be changed by appending the folder with a colon (_e.g. `DMS_GETMAIL_IDLE=user1:MY_FOLDER`_).

```yaml
environment:
  - DMS_GETMAIL_PARALLEL=1
  - DMS_GETMAIL_IDLE=auto
```

/// warning | Config file names

With `DMS_GETMAIL_PARALLEL=1`, config files whose name contains characters other than `A-Z`, `a-z`, `0-9`, `.`, `_` and `-` are skipped.
///

### XOAUTH2 Authentication

It is possible to utilize the `getmail-gmail-xoauth-tokens` helper to provide authentication using `xoauth2` for [gmail (example 12)][getmail-docs-xoauth-12] or [Microsoft Office 365 (example 13)][getmail-docs-xoauth-13]

[docs-environment-getmail-parallel]: ../environment.md#dms_getmail_parallel
[docs-environment-getmail-idle]: ../environment.md#dms_getmail_idle
[getmail-website]: https://getmail6.org/
[getmail-docs]: https://getmail6.org/configuration.html
[getmail-docs-xoauth-12]: https://github.com/getmail6/getmail6/blob/v6.19.10/docs/getmailrc-examples#L286
[getmail-docs-xoauth-13]: https://github.com/getmail6/getmail6/blob/v6.19.10/docs/getmailrc-examples#L351

## Debugging

/// details | `Warning: Failed to parse return-path header`
    type: note

`getmail` adds a `Return-Path` header to every message. When the retrieved message has none, or an empty one, it writes `Return-Path: <unknown>`, which Dovecot cannot parse. Dovecot logs this warning and still delivers the message.
///

To debug your `getmail` configurations, run this `setup debug` command:

```sh
docker exec -it dms-container-name setup debug getmail
```
