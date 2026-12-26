---
title: 'Account Management | App-Specific Passwords'
hide:
  - toc # Hide Table of Contents for this page
---

App-specific passwords give each device or application of a user its own password. When a device is lost, you revoke only its password, and the user never has to store the password of the account on a device. This is useful for mail clients without support for [OAuth2][docs::account-auth::oauth2].

/// info

- DMS has no `setup` command for this feature. You configure Dovecot with an [override][docs::override-dovecot] and manage the passwords in a file.
- An app-specific password belongs to its own login name, like `app-user-phone@example.com`. A login with it opens the mailbox of the account (`user@example.com`).
- This guide is for `DMS_ACCOUNT_PROVISIONER=FILE`.
///

## Setup

1. Add a second password database to `dovecot.cf`:

    ```ini title="docker-data/dms/config/dovecot.cf"
    # The accounts of DMS, for all login names that do not start with `app-`:
    passdb passdb-default {
      username_filter = !app-*
    }

    # App-specific passwords, for all login names that start with `app-`:
    passdb app-passwords {
      driver                  = passwd-file
      passwd_file_path        = /tmp/docker-mailserver/dovecot-app-passwords.cf
      auth_username_format    = %{user | lower}
      mechanisms_filter       = plain login
      default_password_scheme = SHA512-CRYPT
      username_filter         = app-*
    }
    ```

2. Generate a long, random password for each device (_e.g. with `openssl rand -base64 24`_), and hash it. The command asks for the password:

    ```bash
    docker exec -it <CONTAINER NAME> doveadm pw -s SHA512-CRYPT
    ```

3. Add one line for each device. The line starts with the login name and the hash, and ends with the account. Write the login name in lower case:

    ```txt title="docker-data/dms/config/dovecot-app-passwords.cf"
    app-user-phone@example.com:{SHA512-CRYPT}$6$...::::::user=user@example.com
    app-user-laptop@example.com:{SHA512-CRYPT}$6$...::::::user=user@example.com
    ```

4. Allow only Dovecot to read the file:

    ```bash
    docker exec <CONTAINER NAME> sh -c 'chown dovecot:dovecot /tmp/docker-mailserver/dovecot-app-passwords.cf && chmod 600 /tmp/docker-mailserver/dovecot-app-passwords.cf'
    ```

5. Recreate the container to apply `dovecot.cf` (_`docker compose up -d --force-recreate`_). Dovecot applies later changes to `dovecot-app-passwords.cf` immediately. If your editor changes the owner of the file, repeat step 4. The owner also changes on the host, so you may need `sudo` to edit the file.

6. Verify the login. The output must contain `auth succeeded` and `user=user@example.com`:

    ```bash
    docker exec -it <CONTAINER NAME> doveadm auth test app-user-phone@example.com
    ```

In the mail client, use the login name with the `app-` prefix for both IMAP and SMTP, and `user@example.com` as the email address. With `DMS_SPOOF_PROTECTION=1` (_default_), the device may send from the same addresses as the account.

/// warning | Do not leave out `username_filter`

Without these two lines, Dovecot tries both password databases one after another. It then logs `unknown user` for the first one, even when the login succeeds with the second one. [Fail2Ban][docs::fail2ban] counts this as a failed login and bans the users.

No account in DMS can have an address that starts with `app-`, because it could not log in. You can choose a different prefix, but change it in both places.
///

## Revoke a Password

Delete the line of the device from `dovecot-app-passwords.cf`. Connections that are already open are not closed, and an open SMTP connection can still send mail. If the device was lost, close them:

```bash
# IMAP and POP3 connections of the account:
docker exec <CONTAINER NAME> doveadm kick user@example.com
# SMTP connections (of all accounts):
docker exec <CONTAINER NAME> supervisorctl restart postfix
```

/// warning | Delete the lines of deleted accounts

`setup email del` does not change `dovecot-app-passwords.cf`. Without the account, a login via IMAP or POP3 fails, but **the device can still send mail via SMTP**. Delete all lines of the account as well.

A new password for the account (`setup email update`) does not revoke its app-specific passwords either.
///

[docs::account-auth::oauth2]: ./oauth2.md
[docs::override-dovecot]: ../../advanced/override-defaults/dovecot.md#override-configuration
[docs::fail2ban]: ../../security/fail2ban.md
