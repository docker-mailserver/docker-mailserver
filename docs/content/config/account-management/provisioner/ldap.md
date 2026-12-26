---
title: 'Account Management | Provisioner (LDAP)'
---

## Introduction

Getting started with ldap and DMS we need to take 3 parts in account:

- `postfix` for incoming & outgoing email
- `dovecot` for accessing mailboxes
- `saslauthd` for SMTP authentication (this can also be delegated to dovecot)

## Variables to Control Provisioning by the Container

Have a look at [the ENV page][docs-environment] for information on the default values.

### `DMS_POSTFIX_<KIND>_QUERY_FILTER`

Those variables contain the LDAP lookup filters for postfix, using `%s` as the placeholder for the domain or email address in question. This means that...

- ...for incoming email, the domain must return an entry for the `DOMAINS` filter (see [`virtual_mailbox_domains`](http://www.postfix.org/postconf.5.html#virtual_mailbox_domains)).
- ...for incoming email, the inboxes which receive the email are chosen by the `USERS`, `ALIASES` and `GROUPS` filters.
    - The `USERS` filter specifies personal mailboxes, for which only one should exist per address, for example `(mail=%s)` (also see [`virtual_mailbox_maps`](http://www.postfix.org/postconf.5.html#virtual_mailbox_maps))
    - The `ALIASES` filter specifies aliases for mailboxes, using [`virtual_alias_maps`](http://www.postfix.org/postconf.5.html#virtual_alias_maps), for example `(mailAlias=%s)`
    - The `GROUPS` filter specifies the personal mailboxes in a group (for emails that multiple people shall receive), using [`virtual_alias_maps`](http://www.postfix.org/postconf.5.html#virtual_alias_maps), for example `(mailGroupMember=%s)`.
    - Technically, there is no difference between `ALIASES` and `GROUPS`, but ideally you should use `ALIASES` for personal aliases for a singular person (like `ceo@example.org`) and `GROUPS` for multiple people (like `hr@example.org`).
- ...for outgoing email, the sender address is put through the `SENDERS` filter, and only if the authenticated user is one of the returned entries, the email can be sent.
    - This only applies if `DMS_SPOOF_PROTECTION=1` (_default_).
    - If the `SENDERS` filter is missing, the `USERS`, `ALIASES` and `GROUPS` lookup tables are used instead.
    - To for example allow users from the `admin` group to spoof any sender email address, and to force everyone else to only use their personal mailbox address for outgoing email, you can use something like this: `(|(memberOf=cn=admin,*)(mail=%s))`
    - The returned values are compared to the login name of the authenticated user, as it is known to Postfix. The `SENDERS` lookup table returns `mail` and `uid` by default, the `USERS`, `ALIASES` and `GROUPS` lookup tables only return `mail`. If no returned value is the login name, the user cannot send any mail. The login name depends on the service that authenticates the user:
        - Dovecot (_default_): the attribute that `DMS_DOVECOT_PASS_ATTRS` maps to `user` (_default: `uid`_), regardless of what the user typed. If this is not `mail`, set a `SENDERS` filter. If it is not `uid` either (_e.g. `uniqueIdentifier`_), also set `DMS_POSTFIX_SENDERS_RESULT_ATTRIBUTE`.
        - `DMS_ENABLE_SASLAUTHD=1`: what the user typed. Without a domain, the domain of the DMS hostname is added (_e.g. `jane` => `jane@example.org`_). If this is not the `mail` attribute, set a `SENDERS` filter with `DMS_POSTFIX_SENDERS_RESULT_ATTRIBUTE` and `DMS_POSTFIX_SENDERS_RESULT_FORMAT` (_e.g. `uid` and `%s@example.org`_).
    - To allow members of a mail group to send with the group address, see [Sending as a group address](#sending-as-a-group-address).

A lookup table without a filter is disabled, Postfix will then not query LDAP for it.

/// warning | Only return domains that DMS is responsible for

Every domain that the `DOMAINS` filter returns is treated as local: Postfix does not send mail for it to other servers, and rejects its unknown recipients with `User unknown in virtual mailbox table`. With a filter like `(mail=*@%s)`, a single entry with an external address (_e.g. `jane@gmail.com`_) is enough to stop your users from reaching anyone else at `gmail.com`.

Restrict the filter (_or the search base_) to entries with addresses on your own domains. `postmap -q gmail.com ldap:/etc/postfix/ldap/domains.cf` run in the container prints a result if the domain is treated as local.

///

/// info | Other Postfix LDAP settings

DMS generates the config `/etc/postfix/ldap/<kind>.cf` for each lookup table. Any [`ldap_table(5)`](https://www.postfix.org/ldap_table.5.html) setting can be configured, later sources take precedence:

1. Defaults: `version = 3`, `result_attribute = mail` (`senders`: `mail, uid`), `tls_require_cert = yes`.
2. `DMS_LDAP_<SETTING>` ENV for all lookup tables (_e.g. `DMS_LDAP_SERVER_HOST` => `server_host`_).
3. A custom config `ldap-<kind>.cf` in your DMS config volume (_e.g. `docker-data/dms/config/ldap-groups.cf`_).
4. `DMS_POSTFIX_<KIND>_<SETTING>` ENV for a single lookup table (_e.g. `DMS_POSTFIX_GROUPS_RESULT_ATTRIBUTE` => `result_attribute` in `groups.cf`_).
///

/// details
    type: example
    open: True

A really simple configuration, using only the _users filter_ and allowing only `admin@*` to spoof any sender addresses.

```yaml
- DMS_LDAP_START_TLS=yes
- DMS_ACCOUNT_PROVISIONER=LDAP
- DMS_LDAP_SERVER_HOST=ldap://ldap.example.org
- DMS_LDAP_SEARCH_BASE=dc=example,dc=org
- DMS_LDAP_BIND_DN=cn=admin,dc=example,dc=org
- DMS_LDAP_BIND_PW=mypassword
- DMS_SPOOF_PROTECTION=1

- DMS_POSTFIX_DOMAINS_QUERY_FILTER=(mail=*@%s)
- DMS_POSTFIX_USERS_QUERY_FILTER=(mail=%s)
- DMS_POSTFIX_SENDERS_QUERY_FILTER=(|(mail=%s)(mail=admin@*))
```
///

#### Sending as a Group Address

How a user is allowed to send with the address of a mail group depends on how the group is stored in the directory:

- **Group address as an attribute of each member** (_like `mailGroupMember` from the postfix-book schema_): the sender address is found on the entries of the members, which then return their own `mail`. This works with the default fallback (`GROUPS` lookup table) and with a `SENDERS` filter that contains the attribute, for example `(|(mail=%s)(mailAlias=%s)(mailGroupMember=%s))`.
- **Group entry with member DNs** (_`groupOfNames` with `member` or `groupOfUniqueNames` with `uniqueMember`, and an own `mail` attribute_): the sender address is found on the group entry, which only holds the DNs of its members. Tell Postfix to follow these DNs with `special_result_attribute`, so that it returns the `mail` and `uid` of the members instead. The search base must include the group entries.

/// details | Example for both models
    type: example

```yaml
- DMS_POSTFIX_SENDERS_SEARCH_BASE=dc=example,dc=org
- DMS_POSTFIX_SENDERS_QUERY_FILTER=(|(mail=%s)(mailAlias=%s)(mailGroupMember=%s))
- DMS_POSTFIX_SENDERS_SPECIAL_RESULT_ATTRIBUTE=member, uniqueMember
```

With `postmap -q hr@example.org ldap:/etc/postfix/ldap/senders.cf` in the container you can check which login names are allowed to send as an address. A login name that is not in the output is rejected with `Sender address rejected: not owned by user`.

///

If the LDAP server cannot be reached while checking the sender, Postfix does not accept the mail but answers with a temporary error (`451 4.3.0 ... Temporary lookup failure`).

### `DMS_DOVECOT_*_FILTER` & `DMS_DOVECOT_*_ATTRS`

These variables specify the LDAP filters that dovecot uses to determine if a user can log in to their IMAP account, and which mailbox is responsible to receive email for a specific postfix user.

This is split into the following two lookups, both using `%{user}` as the placeholder for the full login name ([see Dovecot documentation for a full list of placeholders](https://doc.dovecot.org/2.4.1/core/settings/variables.html#user-variables)). Usually you only need to set `DMS_DOVECOT_USERDB_LDAP_FILTER`, in which case it will be used for both filters.

- `DMS_DOVECOT_USERDB_LDAP_FILTER` is used to get the account details (home directory, quota, ...) of a user.
- `DMS_DOVECOT_PASSDB_LDAP_FILTER` is used to get the password information of the user, and is in pretty much all cases identical to `DMS_DOVECOT_USERDB_LDAP_FILTER` (which is the default behavior if left away).

If your directory doesn't have the [postfix-book schema](https://github.com/variablenix/ldap-mail-schema/blob/master/postfix-book.schema) installed, then you must change the internal attribute handling for Dovecot. For this you have to change the `pass_attr` and `user_attr` mappings, as shown in the example below:

```yaml
- DMS_DOVECOT_PASS_ATTRS=<YOUR_USER_IDENTIFIER_ATTRIBUTE>=user,<YOUR_USER_PASSWORD_ATTRIBUTE>=password
- DMS_DOVECOT_USER_ATTRS=<YOUR_USER_HOME_DIRECTORY_ATTRIBUTE>=home,<YOUR_USER_MAILSTORE_ATTRIBUTE>=mail
```

/// warning | Do not map `uid` and `gid` from LDAP

DMS changes the owner of all files in `/var/mail` to [`DMS_VMAIL_UID`][docs::env::vmail-uid] and `DMS_VMAIL_GID` at startup, and uses these IDs for all LDAP accounts. With other IDs from LDAP, an account can log in but not access its mailbox (`Permission denied` in the logs).
///

/// note

For `DMS_DOVECOT_*_ATTRS`, you can replace `ldapAttr=dovecotAttr` with `=dovecotAttr=%{ldap:ldapAttr}` for more flexibility, like for example `=home=/var/mail/%{ldap:uid}`. DMS converts these legacy mappings to Dovecot 2.4 `fields { }` entries. The `mail` field is converted to `mail_path`, and a leading `maildir:` prefix is removed.

A list of dovecot attributes can be found [in the dovecot documentation](https://doc.dovecot.org/2.4.1/core/config/auth/userdb.html).
///

/// details | Defaults
    type: example
    open: True

```yaml
- DMS_DOVECOT_USER_ATTRS=mailHomeDirectory=home,mailStorageDirectory=mail
- DMS_DOVECOT_PASS_ATTRS=uid=user,userPassword=password
- DMS_DOVECOT_USERDB_LDAP_FILTER=(&(objectClass=PostfixBookMailAccount)(uid=%{user | username}))
```
///

/// details
    type: example
    open: True

Setup for a directory that has the [qmail-schema](https://github.com/amery/qmail/blob/master/qmail.schema) installed and uses `uid`:

```yaml
- DMS_DOVECOT_PASS_ATTRS=uid=user,userPassword=password
- DMS_DOVECOT_USER_ATTRS=homeDirectory=home,mailMessageStore=mail
- DMS_DOVECOT_USERDB_LDAP_FILTER=(&(objectClass=qmailUser)(uid=%{user})(accountStatus=active))
```
///

The LDAP server configuration for dovecot will be taken mostly from postfix, other options can be found in [the environment section in the docs][docs-environment].

### Quotas

Quotas are opt-in with LDAP: set [`DMS_ENABLE_QUOTAS=1`][docs-environment-quotas] explicitly (the default is `0` for LDAP). It sets up the quota plugin and the Postfix quota check for all mailboxes. No mailbox limit applies unless one is configured. Either set a default for all accounts with `DMS_POSTFIX_MAILBOX_SIZE_LIMIT`, or return a limit per account from LDAP by adding the Dovecot setting `quota_storage_size` to `DMS_DOVECOT_USER_ATTRS`:

```yaml
- DMS_DOVECOT_USER_ATTRS=mailHomeDirectory=home,mailStorageDirectory=mail,=quota_storage_size=%{ldap:mailQuota | default(0)}k
```

The `postfix-book` attribute `mailQuota` is in kibibytes, hence the `k` suffix (`0` is unlimited). The `default(0)` filter is required: without it, Dovecot fails the lookup (no login, no delivery) for every account that lacks the attribute. Such accounts are unlimited. A value that is not a valid size (such as `abc`) fails the same way, but only for that account. The default `quota_storage_grace` (`10M`, extra space the last delivery may use) applies on top of every account quota, add `=quota_storage_grace=<size>` to lower it for small quotas. Other directories can use any attribute that holds a [Dovecot size][dovecot-docs-size], such as `10M`, without the suffix.

Postfix asks Dovecot about every recipient address before accepting mail, and rejects it with `552` when the mailbox is over its quota. Recipients that Dovecot does not find as a user (for example aliases) are accepted at this point and checked at delivery.

/// warning | Multiple domains

The default `DMS_DOVECOT_USERDB_LDAP_FILTER` matches the local part only (`uid=%{user | username}`). An alias such as `info@example.org` then resolves to whichever account has `uid: info`, possibly in another domain, and mail to the alias is rejected when that unrelated account is over its quota. This only applies once a limit is configured. With several domains, use a filter that matches the full address instead, and let the password lookup return that address as the user name:

```yaml
- DMS_DOVECOT_USERDB_LDAP_FILTER=(&(objectClass=PostfixBookMailAccount)(mail=%{user}))
- DMS_DOVECOT_PASS_ATTRS=mail=user,userPassword=password
```

Without the second line, the default mapping replaces the login name with the value of `uid`, so that the account is not found and the login fails. Users then log in with their full address.
///

`setup quota` is not supported with LDAP.

[docs-environment-quotas]: ../../environment.md#dms_enable_quotas
[dovecot-docs-size]: https://doc.dovecot.org/2.4.1/core/settings/types.html#size

### `DMS_DOVECOT_PASSDB_LDAP_BIND`

Set this to `yes` to enable authentication binds ([more details in the Dovecot documentation](https://doc.dovecot.org/2.4.4/core/config/auth/databases/ldap.html#authentication-binds)). Dovecot verifies the supplied password by binding as the user, so the `password` field in `DMS_DOVECOT_PASS_ATTRS` is ignored.

### Authentication Cache

With `DMS_ACCOUNT_PROVISIONER=LDAP`, Dovecot caches the results of its passdb and userdb lookups (_logins, SMTP authentication through Dovecot, and mail delivery_), so repeated logins do not each query the LDAP server. The defaults are:

```cf
auth_cache_size         = 10M
auth_cache_ttl          = 5 min
auth_cache_negative_ttl = 1 min
```

Changes in LDAP take effect after the TTL at the latest:

- The old password stays valid for up to `auth_cache_ttl` after it was changed. When a login with a different password follows a successful one, Dovecot looks the account up again, so the new password usually works at once. After a failed attempt it does not, and the new password is rejected until the TTL expires or the cache is flushed.
- A disabled or deleted account can still log in and receive mail for up to `auth_cache_ttl`.
- An unknown account stays unknown for up to `auth_cache_negative_ttl`, even after it was created in LDAP.
- While the LDAP server is unreachable, Dovecot also uses expired cache entries: accounts that logged in before can still log in with their last known password, also after the TTL. Accounts that are not in the cache get a temporary error.

To apply a change at once, flush the cache: `docker exec <CONTAINER NAME> doveadm auth cache flush` (optionally followed by a user name). To change the values or to turn the cache off, set them in [`dovecot.cf`][docs-dovecot] (`auth_cache_size = 0` disables it).

### `DMS_SASLAUTHD_LDAP_FILTER`

This filter is used for `saslauthd`, which is called by postfix when someone is authenticating through SMTP (assuming that `DMS_SASLAUTHD_MECHANISMS=ldap` is being used). Note that you'll need to set up the LDAP server for saslauthd separately from postfix.

The filter variables are explained in detail [in the `LDAP_SASLAUTHD` file](https://github.com/winlibs/cyrus-sasl/blob/master/saslauthd/LDAP_SASLAUTHD#L121), but unfortunately, this method doesn't really support domains right now - that means that `%U` is the only token that makes sense in this variable.

/// note | When to use this and how to avoid it

Using a separate filter for SMTP authentication allows you to for example allow `noreply@example.org` to send email, but not log in to IMAP or receive email: `(&(mail=%U@example.org)(|(memberOf=cn=email,*)(mail=noreply@example.org)))`

If you don't want to use a separate filter for SMTP authentication, you can set `DMS_SASLAUTHD_MECHANISMS=rimap` and `DMS_SASLAUTHD_MECH_OPTIONS=127.0.0.1` to authenticate against dovecot instead - this means that the `DMS_DOVECOT_USERDB_LDAP_FILTER` and `DMS_DOVECOT_PASSDB_LDAP_FILTER` will be used for SMTP authentication as well.
///

/// details | Configure LDAP with `saslauthd`
    type: example
    open: True

```yaml
- DMS_ENABLE_SASLAUTHD=1
- DMS_SASLAUTHD_MECHANISMS=ldap
- DMS_SASLAUTHD_LDAP_FILTER=(mail=%U@example.org)
```
///

## Secure Connection with LDAPS or StartTLS

To enable LDAPS, all you need to do is to add the protocol to `DMS_LDAP_SERVER_HOST`, for example `ldaps://example.org:636`.

To enable LDAP over StartTLS (on port 389), you need to set the following environment variables instead (the **protocol must not be `ldaps://`** in this case!):

```yaml
- DMS_LDAP_START_TLS=yes
- DMS_DOVECOT_TLS=yes
- DMS_SASLAUTHD_LDAP_START_TLS=yes
```

Dovecot, Postfix and `saslauthd` verify the certificate of the LDAP server: it must be signed by a trusted CA and match the host name in the URI. For a certificate from a private CA, see [Private CA](#private-ca).

/// warning | Disabling the verification

Without the verification, an attacker in the network can impersonate the LDAP server and read passwords. If you accept this, disable it for Postfix and `saslauthd`:

```yaml
- DMS_LDAP_TLS_REQUIRE_CERT=no
- DMS_SASLAUTHD_LDAP_TLS_CHECK_PEER=no
```

For Dovecot, set `ssl_client_require_valid_cert = no` in [`dovecot.cf`][docs-dovecot].
///

### Private CA

If the LDAP server certificate is signed by a private CA, add the CA certificate to the trust store of the DMS container. Dovecot, Postfix and `saslauthd` then all use it, without per-service settings.

Mount the CA certificate (PEM format, file extension `.crt`) into `/usr/local/share/ca-certificates/`, and run `update-ca-certificates` from [`user-patches.sh`][docs::user-patches]:

```yaml title="compose.yaml"
services:
  mailserver:
    volumes:
      - ./docker-data/dms/config/:/tmp/docker-mailserver/
      - ./private-ca.crt:/usr/local/share/ca-certificates/private-ca.crt:ro
```

```bash title="docker-data/dms/config/user-patches.sh"
#!/bin/bash

update-ca-certificates >/dev/null
```

To verify, run `doveadm auth test <user> <password>` (Dovecot), `postmap -q <address> ldap:/etc/postfix/ldap/users.cf` (Postfix) and `testsaslauthd -u <user> -p <password>` (`saslauthd`) in the container. Without the CA in the trust store, these fail with a TLS connection error in the logs.

## Active Directory Configurations (Tested with Samba4 AD Implementation)

In addition to LDAP explanation above, when Docker Mailserver is intended to be used with Active Directory (or the equivalent implementations like Samba4 AD DC) the following points should be taken into consideration:

- Samba4 Active Directory requires a **secure connection** to the domain controller (DC), either via SSL/TLS (LDAPS) or via StartTLS.
- The username equivalent in Active Directory is: `sAMAccountName`.
- `proxyAddresses` can be used to store email aliases of single users. The convention is to prefix the email aliases with `smtp:` (e.g: `smtp:some.name@example.com`).
- Active Directory is used typically not only as LDAP Directory storage, but also as a _domain controller_, i.e., it will do many things including authenticating users. Mixing Linux and Windows clients requires the usage of [RFC2307 attributes](https://wiki.samba.org/index.php/Administer_Unix_Attributes_in_AD_using_samba-tool_and_ldb-tools), namely `uidNumber`, `gidNumber` instead of the typical `uid`. These attributes are not relevant for DMS, all mailboxes belong to [`DMS_VMAIL_UID`][docs::env::vmail-uid] and `DMS_VMAIL_GID`.
- To deliver the emails to different members of Active Directory **Security Group** or **Distribution Group** (similar to mailing lists), the groups lookup table needs `leaf_result_attribute = mail` and `special_result_attribute = member`. This is configured via `DMS_POSTFIX_GROUPS_LEAF_RESULT_ATTRIBUTE` and `DMS_POSTFIX_GROUPS_SPECIAL_RESULT_ATTRIBUTE` in the example below. The configuration shown to get the Group to work is from [here](https://web.archive.org/web/20180122015934/https://doc.zarafa.com/trunk/Administrator_Manual/en-US/html/_MTAIntegration.html) and [here](https://web.archive.org/web/20230131060648/https://kb.kopano.io/display/WIKI/Postfix).

- If the certificate of the domain controller is signed by a private CA, add that CA to the trust store as described in [Private CA](#private-ca).

The changes on the configurations necessary to work with Active Directory (**only changes are listed, the rest of the LDAP configuration can be taken from the other examples** shown in this documentation):

```yaml
# If StartTLS is the chosen method to establish a secure connection with Active Directory.
- DMS_LDAP_START_TLS=yes
- DMS_SASLAUTHD_LDAP_START_TLS=yes
- DMS_DOVECOT_TLS=yes

- DMS_POSTFIX_USERS_QUERY_FILTER=(&(objectclass=person)(mail=%s))
- DMS_POSTFIX_ALIASES_QUERY_FILTER=(&(objectclass=person)(proxyAddresses=smtp:%s))
# Filters Active Directory groups (mail lists), with the additional settings described above:
- DMS_POSTFIX_GROUPS_QUERY_FILTER=(&(objectClass=group)(mail=%s))
- DMS_POSTFIX_GROUPS_LEAF_RESULT_ATTRIBUTE=mail
- DMS_POSTFIX_GROUPS_SPECIAL_RESULT_ATTRIBUTE=member
- DMS_POSTFIX_DOMAINS_QUERY_FILTER=(mail=*@%s)
# Allows only Domain admins to send any sender email address, otherwise the sender address must match the LDAP attribute `mail`.
- DMS_SPOOF_PROTECTION=1
- DMS_POSTFIX_SENDERS_QUERY_FILTER=(|(mail=%s)(proxyAddresses=smtp:%s)(memberOf=cn=Domain Admins,cn=Users,dc=*))

- DMS_DOVECOT_USERDB_LDAP_FILTER=(&(objectclass=person)(sAMAccountName=%{user | username}))
- DMS_DOVECOT_USER_ATTRS==home=/var/mail/%{user | username},=mail=maildir:~/Maildir
- DMS_DOVECOT_PASS_ATTRS=sAMAccountName=user,userPassword=password
- DMS_SASLAUTHD_LDAP_FILTER=(&(sAMAccountName=%U)(objectClass=person))
```

## LDAP Setup Examples

/// details | Basic Setup
    type: example
    open: True

```yaml
services:
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    container_name: mailserver

    ports:
      - "25:25"
      - "143:143"
      - "587:587"
      - "993:993"

    volumes:
      - ./docker-data/dms/mail-data/:/var/mail/
      - ./docker-data/dms/mail-state/:/var/mail-state/
      - ./docker-data/dms/mail-logs/:/var/log/mail/
      - ./docker-data/dms/config/:/tmp/docker-mailserver/
      - /etc/localtime:/etc/localtime:ro

    environment:
      - DMS_FQDN=mail.example.com
      - DMS_ENABLE_CLAMAV=1
      - DMS_ENABLE_FAIL2BAN=1
      - DMS_ENABLE_POSTGREY=1

      # >>> Postfix LDAP Integration
      - DMS_ACCOUNT_PROVISIONER=LDAP
      - DMS_LDAP_SERVER_HOST=ldap://ldap.example.org
      - DMS_LDAP_BIND_DN=cn=admin,ou=users,dc=example,dc=org
      - DMS_LDAP_BIND_PW=mypassword
      - DMS_LDAP_SEARCH_BASE=dc=example,dc=org
      - DMS_POSTFIX_DOMAINS_QUERY_FILTER=(|(mail=*@%s)(mailAlias=*@%s)(mailGroupMember=*@%s))
      - DMS_POSTFIX_USERS_QUERY_FILTER=(&(objectClass=inetOrgPerson)(mail=%s))
      - DMS_POSTFIX_ALIASES_QUERY_FILTER=(&(objectClass=inetOrgPerson)(mailAlias=%s))
      - DMS_POSTFIX_GROUPS_QUERY_FILTER=(&(objectClass=inetOrgPerson)(mailGroupMember=%s))
      - DMS_POSTFIX_SENDERS_QUERY_FILTER=(&(objectClass=inetOrgPerson)(|(mail=%s)(mailAlias=%s)(mailGroupMember=%s)))
      - DMS_SPOOF_PROTECTION=1
      # <<< Postfix LDAP Integration

      # >>> Dovecot LDAP Integration
      - DMS_DOVECOT_USERDB_LDAP_FILTER=(&(objectClass=inetOrgPerson)(mail=%{user}))
      - DMS_DOVECOT_PASS_ATTRS=uid=user,userPassword=password
      - DMS_DOVECOT_USER_ATTRS==home=/var/mail/%{ldap:uid},=mail=maildir:~/Maildir
      # <<< Dovecot LDAP Integration

      # >>> SASL LDAP Authentication
      - DMS_ENABLE_SASLAUTHD=1
      - DMS_SASLAUTHD_MECHANISMS=ldap
      - DMS_SASLAUTHD_LDAP_FILTER=(&(mail=%U@example.org)(objectClass=inetOrgPerson))
      # <<< SASL LDAP Authentication

      - DMS_SSL_TYPE=letsencrypt

    cap_add:
      - NET_ADMIN
```
///

/// details | Kopano / Zarafa
    type: example

```yaml
services:
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    container_name: mailserver

    ports:
      - "25:25"
      - "143:143"
      - "587:587"
      - "993:993"

    volumes:
      - ./docker-data/dms/mail-data/:/var/mail/
      - ./docker-data/dms/mail-state/:/var/mail-state/
      - ./docker-data/dms/config/:/tmp/docker-mailserver/

    environment:
      - DMS_FQDN=mail.example.com
      # We are not using dovecot here
      - DMS_SMTP_ONLY=1
      - DMS_ENABLE_CLAMAV=1
      - DMS_ENABLE_FAIL2BAN=1
      - DMS_ENABLE_POSTGREY=1

      # >>> SASL Authentication
      - DMS_ENABLE_SASLAUTHD=1
      - DMS_SASLAUTHD_LDAP_FILTER=(&(sAMAccountName=%U)(objectClass=person))
      - DMS_SASLAUTHD_MECHANISMS=ldap
      # <<< SASL Authentication

      # >>> Postfix Ldap Integration
      - DMS_ACCOUNT_PROVISIONER=LDAP
      - DMS_LDAP_SERVER_HOST=ldap://<yourLdapContainer/yourLdapServer>
      - DMS_LDAP_SEARCH_BASE=dc=mydomain,dc=loc
      - DMS_LDAP_BIND_DN=cn=Administrator,cn=Users,dc=mydomain,dc=loc
      - DMS_LDAP_BIND_PW=mypassword
      - DMS_POSTFIX_USERS_QUERY_FILTER=(&(objectClass=user)(mail=%s))
      - DMS_POSTFIX_GROUPS_QUERY_FILTER=(&(objectclass=group)(mail=%s))
      - DMS_POSTFIX_ALIASES_QUERY_FILTER=(&(objectClass=user)(otherMailbox=%s))
      - DMS_POSTFIX_DOMAINS_QUERY_FILTER=(&(|(mail=*@%s)(mailalias=*@%s)(mailGroupMember=*@%s))(mailEnabled=TRUE))
      # Users may send from their own address and their aliases. They log in as `<sAMAccountName>` or `<sAMAccountName>@example.com`:
      - DMS_POSTFIX_SENDERS_QUERY_FILTER=(&(objectClass=user)(|(mail=%s)(otherMailbox=%s)))
      - DMS_POSTFIX_SENDERS_RESULT_ATTRIBUTE=sAMAccountName
      - DMS_POSTFIX_SENDERS_RESULT_FORMAT=%s@example.com
      # <<< Postfix Ldap Integration

      # >>> Kopano Integration
      - DMS_POSTFIX_DAGENT=lmtp:kopano:2003
      # <<< Kopano Integration

      - DMS_SSL_TYPE=letsencrypt

    cap_add:
      - NET_ADMIN
```
///

[docs-dovecot]: ../../advanced/override-defaults/dovecot.md
[docs-environment]: ../../environment.md
[docs::env::vmail-uid]: ../../environment.md#dms_vmail_uid
[docs::user-patches]: ../../advanced/override-defaults/user-patches.md
