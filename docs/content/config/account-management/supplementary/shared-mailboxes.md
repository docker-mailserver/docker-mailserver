---
title: 'Account Management | Shared Mailboxes (Dovecot)'
hide:
  - toc # Hide Table of Contents for this page
---

Users can share their mailboxes with other users via the IMAP [ACL extension][rfc::4314]. The mailbox owner decides who gets which rights, and each user keeps their own read state (`\Seen`) for a shared mailbox.

/// info

A _team mailbox_ is a regular DMS account (`team@example.com`) that other users get rights on. Mail sent to it lands in its `INBOX`, quota and Sieve work as for any account.

This feature is supported with `DMS_ACCOUNT_PROVISIONER=FILE` and `LDAP` ([see below](#ldap)).
///

## Configuration

Set [`DMS_ENABLE_SHARED_MAILBOXES=1`][docs::env::shared-mailboxes]. The shared mailboxes of other users then appear below the prefix `shared/<owner>/`.

/// warning | Folder separator

DMS then uses `/` as the hierarchy separator for all folders, whereas Dovecot defaults to `.` for the `maildir` format. Before enabling this on an existing installation, update nested folder references in mail clients, Sieve scripts (for example, `fileinto "Archive.2024"` becomes `fileinto "Archive/2024"`), and `dovecot.cf` overrides.
///

/// info | Technical Details

The feature loads the Dovecot ACL plugins and a shared namespace ([`features/shared-mailboxes.conf`][dms::config::shared-mailboxes]). The users that get access to a mailbox are listed in the sharing map `/var/lib/dovecot/shared-mailboxes/sharing.db`.
///

/// tip | Persistence
Mount the [state volume][docs::volumes::state] at `/var/mail-state` to persist the sharing map in `/var/lib/dovecot`. Without this mount, shared folders can disappear from IMAP listings after container replacement even though the mailbox ACLs are still present. It also holds the grants applied from `dovecot-shares.cf`, which are needed to revoke a removed line after a container replacement.
///

## Granting Access

/// tab | `setup share`
```bash
# Allow bob to see, read and keep his own read state (\Seen) of the team INBOX (default rights):
docker exec mailserver setup share add team@example.com INBOX bob@example.com
# Choose the rights explicitly:
docker exec mailserver setup share add team@example.com Sent bob@example.com lookup read write write-seen
# Every user on the server (only admins can set this):
docker exec mailserver setup share add team@example.com Announcements authenticated lookup read
# List and remove grants:
docker exec mailserver setup share list team@example.com
docker exec mailserver setup share del team@example.com INBOX bob@example.com
```

The grants are stored in [`dovecot-shares.cf`](#config-file) and applied by the [change detection][docs::change-detection] service, so they are recreated from the config volume. Adding a grant for the same owner, mailbox and user replaces its rights.
///

/// tab | `doveadm`
```bash
docker exec mailserver doveadm acl set -u team@example.com INBOX user=bob@example.com lookup read write-seen
docker exec mailserver doveadm acl get -u team@example.com INBOX
docker exec mailserver doveadm acl delete -u team@example.com INBOX user=bob@example.com
```
///

/// tab | IMAP

Clients with ACL support (_Roundcube, Nextcloud Mail_) do this in their folder settings. Directly, as the owner:

```
a1 SETACL INBOX bob@example.com lrs
a2 GETACL INBOX
a3 DELETEACL INBOX bob@example.com
```

The rights `lrs` mean lookup, read and keeping the `\Seen` flag. Add `w` (_flags_), `i` (_insert_), `t` (_delete flag_) and `e` (_expunge_) to allow changes. See [RFC 4314][rfc::4314::rights] and the [Dovecot ACL plugin][dovecot-docs::acl].
///

The mailbox shows up for `bob@example.com` as `shared/team@example.com/INBOX`. Folders other than `INBOX` need their own rights (_rights are not inherited_).

/// tip | Prefer `setup share` for admin-managed grants
Grants made with `doveadm` or IMAP are not recorded in the config volume. Dovecot refuses `authenticated` and `anyone` in IMAP `SETACL`, so a grant to all users needs `setup share` or `doveadm`.
///

## Config File

`dovecot-shares.cf` in the config volume has one grant per line: `<OWNER>|<MAILBOX>|<USER>|<RIGHTS>`. Empty lines and lines starting with `#` are ignored.

```cf-extra title="dovecot-shares.cf"
# Team members get the default rights on the team INBOX:
team@example.com|INBOX|bob@example.com|lookup read write-seen
# Everyone on the server may read a subfolder:
team@example.com|Projects/2026|authenticated|lookup read
```

- `OWNER` and `USER` are existing accounts in lower case. `USER` can also be `authenticated` (_every user on the server_).
- `MAILBOX` is a folder of the owner with `/` as separator. Rights are not inherited by subfolders.
- `RIGHTS` is a space-separated list of `lookup`, `read`, `write`, `write-seen`, `write-deleted`, `insert`, `post`, `expunge`, `create`, `delete` and `admin` (_the [Dovecot rights][dovecot-docs::acl::rights]_). `setup share add` uses `lookup read write-seen` when none are given.

/// info
- The file only controls its own entries. Removing a line revokes that grant, while grants that users made via IMAP are left alone, unless they have the same owner, mailbox and user as a line in the file.
- `setup email del` removes the lines where the account is owner or user, and revokes all grants of the account as owner and to the account (_also those made via IMAP_), so they do not return with a new account of the same address.
- Changes are applied when the container starts and when `dovecot-shares.cf` or `postfix-accounts.cf` changes. A grant for a missing account or mailbox is skipped with a warning in the logs.
///

/// warning
- Only `doveadm acl`, `setup share` and IMAP `SETACL` update the sharing map. After losing it, rebuild it per owner with `doveadm acl recalc -u team@example.com`.
- Shared mailboxes count against the quota of the owner.
///

## LDAP

With `DMS_ACCOUNT_PROVISIONER=LDAP`, the shared namespace uses the home of the owner from the userdb (`mailHomeDirectory` by default) as its mail location, so the mail storage of each account must be its home (`mailStorageDirectory` equal to `mailHomeDirectory`). Otherwise, override `mail_path` of `namespace shared` in [`dovecot.cf`][docs::dovecot-override]. For example, when the usernames are addresses and the mail is stored in the default location:

```cf-extra title="dovecot.cf"
namespace shared {
  mail_path = /var/mail/%{owner_user | domain}/%{owner_user | username}
}
```

Owners and users are Dovecot usernames, i.e. the name a login resolves to (the `user` field of the passdb, `uniqueIdentifier` by default), not necessarily an address. `setup share` checks them against the userdb and stores the username that the passdb returns, so any name that can be used to login works as input.

/// warning | Usernames must be lower case
`setup share` and `dovecot-shares.cf` use lower case names, and Dovecot compares the user of a grant case-sensitively. If the directory returns `John.Doe` as the username, a grant to `john.doe` has no effect for that login. Use lower case values in the directory, or convert the username at login:

```yaml
- DMS_DOVECOT_PASS_ATTRS==user=%{ldap:uniqueIdentifier | lower},userPassword=password
```
///

/// warning | Before deleting an account from the directory
`setup email del` does not apply to LDAP accounts, and `setup share del` does not revoke grants made via IMAP. These stay in the mail storage of the owner, and a new account with the same username inherits them. `doveadm` can only change the grants of an owner that exists in the directory, so clean up first:

1. Remove the shares of the account (_as owner and as user_) with `setup share del`.
2. Check each folder of the account, and the folders that others share with it (_`shared/<OWNER>/...` in `doveadm mailbox list -u <USER>`_), for remaining grants and delete them:

    ```bash
    doveadm acl get -u <OWNER> <MAILBOX>
    doveadm acl delete -u <OWNER> <MAILBOX> user=<USER>
    ```

Avoid reusing the username of a deleted account.
///

[docs::env::shared-mailboxes]: ../../environment.md#dms_enable_shared_mailboxes
[dms::config::shared-mailboxes]: https://github.com/docker-mailserver/docker-mailserver/blob/master/rootfs/etc/dovecot/features/shared-mailboxes.conf
[rfc::4314]: https://datatracker.ietf.org/doc/html/rfc4314
[rfc::4314::rights]: https://datatracker.ietf.org/doc/html/rfc4314#section-2.1
[dovecot-docs::acl]: https://doc.dovecot.org/main/core/plugins/acl.html
[dovecot-docs::acl::rights]: https://doc.dovecot.org/main/core/plugins/acl.html#supported-acls
[docs::change-detection]: ../../advanced/change-detection.md
[docs::dovecot-override]: ../../advanced/override-defaults/dovecot.md
[docs::volumes::state]: ../../advanced/optional-config.md#volumes-state
