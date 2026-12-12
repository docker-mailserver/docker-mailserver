---
title: 'Account Management | Shared Mailboxes (Dovecot)'
hide:
  - toc # Hide Table of Contents for this page
---

Users can share their mailboxes with other users via the IMAP [ACL extension][rfc::4314]. The mailbox owner decides who gets which rights, and each user keeps their own read state (`\Seen`) for a shared mailbox.

!!! info

    A _team mailbox_ is a regular DMS account (`team@example.com`) that other users get rights on. Mail sent to it lands in its `INBOX`, quota and Sieve work as for any account.

    This guide is for `ACCOUNT_PROVISIONER=FILE`.

## Configuration

The shared mailboxes of other users appear below the prefix `shared/<owner>/`. This needs the hierarchy separator `/` for all namespaces, whereas Dovecot defaults to `.` for the `maildir` format. **Clients will see `/` instead of `.` as separator for existing folders** after the change.

Add to `docker-data/dms/config/dovecot.cf`:

```title="dovecot.cf"
mail_plugins {
  acl = yes
}
protocol imap {
  mail_plugins {
    imap_acl = yes
  }
}

acl_driver = vfile
# Lists shared mailboxes of a user. It must be persistent and writable by Dovecot.
acl_sharing_map {
  dict file {
    path = /var/lib/dovecot/shared-mailboxes/sharing.db
  }
}

namespace inbox {
  separator = /
}
namespace shared {
  type = shared
  separator = /
  prefix = shared/$user/
  mail_path = /var/mail/%{owner_user | domain}/%{owner_user | username}
  # Private index files: every user has their own \Seen state
  mail_index_private_path = ~/shared/%{owner_user}
  subscriptions = no
  list = children
}
```

Create the directory for the sharing map in `docker-data/dms/config/user-patches.sh` (_make it executable_):

```bash title="user-patches.sh"
#!/bin/bash
mkdir -p /var/lib/dovecot/shared-mailboxes
chown docker:docker /var/lib/dovecot/shared-mailboxes
```

!!! tip "Persistence"

    Mount the [state volume][docs::volumes::state] at `/var/mail-state` to persist the sharing map in `/var/lib/dovecot`. Without this mount, shared folders can disappear from IMAP listings after container replacement even though the mailbox ACLs are still present.

## Granting Access

=== "`doveadm`"

    ```bash
    # Allow bob to see, read and keep his own read state (\Seen) of the team INBOX:
    docker exec mailserver doveadm acl set -u team@example.com INBOX user=bob@example.com lookup read write-seen
    # Show and remove rights:
    docker exec mailserver doveadm acl get -u team@example.com INBOX
    docker exec mailserver doveadm acl delete -u team@example.com INBOX user=bob@example.com
    ```

=== "IMAP"

    Clients with ACL support (_Roundcube, Nextcloud Mail_) do this in their folder settings. Directly, as the owner:

    ```
    a1 SETACL INBOX bob@example.com lrs
    a2 GETACL INBOX
    a3 DELETEACL INBOX bob@example.com
    ```

    The rights `lrs` mean lookup, read and keeping the `\Seen` flag. Add `w` (_flags_), `i` (_insert_), `t` (_delete flag_) and `e` (_expunge_) to allow changes. See [RFC 4314][rfc::4314::rights] and the [Dovecot ACL plugin][dovecot-docs::acl].

The mailbox shows up for `bob@example.com` as `shared/team@example.com/INBOX`. Folders other than `INBOX` need their own rights (_rights are not inherited_), e.g. `doveadm acl set -u team@example.com Sent user=bob@example.com lookup read`.

!!! warning

    - Only `doveadm acl` and IMAP `SETACL` update the sharing map. After losing it, rebuild it per owner with `doveadm acl recalc -u team@example.com`.
    - Shared mailboxes count against the quota of the owner.

[rfc::4314]: https://datatracker.ietf.org/doc/html/rfc4314
[rfc::4314::rights]: https://datatracker.ietf.org/doc/html/rfc4314#section-2.1
[dovecot-docs::acl]: https://doc.dovecot.org/main/core/plugins/acl.html
[docs::volumes::state]: ../../advanced/optional-config.md#volumes-state
