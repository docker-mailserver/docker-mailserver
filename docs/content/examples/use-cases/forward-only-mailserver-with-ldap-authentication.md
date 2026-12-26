---
title: 'Use Cases | Forward-Only Mail Server with LDAP'
---

## Building a Forward-Only Mail Server

A **forward-only** mail server uses aliases to forward incoming mail to external accounts. Set `DMS_SMTP_ONLY=1` in `compose.yaml` to disable Dovecot, and leave `DMS_POSTFIX_DAGENT` unset.

```yaml
environment:
  - DMS_SMTP_ONLY=1
  # - DMS_TRUSTED_NETWORKS=subnet
```

Inbound forwarding does not require [`DMS_TRUSTED_NETWORKS`][docs::env::dms-trusted-networks]. The optional `subnet` setting allows containers on directly connected networks to relay without authentication on port 25. Leave it at the default (`none`) unless you trust every client on those networks.

Add an alias that points to an external address:

```sh
./setup.sh alias add forward@example.org recipient@example.net
```

Postfix treats managed virtual domains as alias-only. A recipient at one of these domains without a matching alias is rejected at `RCPT TO` (`550 5.1.1 ... User unknown in virtual alias table`). The [old `postfix-main.cf` workaround][github-comment::smtp-only-workaround] is unnecessary on DMS versions that include the [alias domain fix][github-pr::smtp-only-alias-domains].

## Authenticating with LDAP

To let users submit mail on port 465 or 587, use `saslauthd` with an external LDAP directory. Keep `DMS_SMTP_ONLY=1` and configure [TLS for SMTP][docs::tls]. This example uses `mail.example.org` as the DMS hostname, so the LDAP provisioner includes `example.org` as a managed domain.

Add these settings to `compose.yaml`. Replace the bind password and use an LDAP server that supports StartTLS with a certificate trusted by DMS:

```yaml
environment:
  - DMS_ACCOUNT_PROVISIONER=LDAP
  - DMS_LDAP_SERVER_HOST=ldap://ldap.example.org
  - DMS_LDAP_START_TLS=yes
  - DMS_LDAP_SEARCH_BASE=ou=users,dc=example,dc=org
  - DMS_LDAP_BIND_DN=cn=mailserver,dc=example,dc=org
  - DMS_LDAP_BIND_PW=<bind-password>

  - DMS_ENABLE_SASLAUTHD=1
  - DMS_SASLAUTHD_MECHANISMS=ldap
  - DMS_SASLAUTHD_LDAP_START_TLS=yes
  - DMS_SASLAUTHD_LDAP_FILTER=(&(uid=%U)(objectClass=inetOrgPerson))

  - DMS_SPOOF_PROTECTION=1
```

The LDAP entry uses `uid` for the login name and `mail` for the external forwarding address:

```ldif
dn: uid=username,ou=users,dc=example,dc=org
objectClass: inetOrgPerson
uid: username
sn: username
cn: username
userPassword: <password-hash>
mail: external-account@example.net
```

Configure two Postfix LDAP lookups in `compose.yaml`: `aliases` resolves incoming `username@example.org` to the external address, while `senders` tells `DMS_SPOOF_PROTECTION=1` that only the authenticated login `username@example.org` may submit mail with that envelope sender. The other LDAP lookup tables are not needed for this example.

```yaml
environment:
  - DMS_POSTFIX_ALIASES_DOMAIN=example.org
  - DMS_POSTFIX_ALIASES_QUERY_FILTER=(&(uid=%u)(objectClass=inetOrgPerson))
  - DMS_POSTFIX_ALIASES_RESULT_ATTRIBUTE=mail

  - DMS_POSTFIX_SENDERS_DOMAIN=example.org
  - DMS_POSTFIX_SENDERS_QUERY_FILTER=(&(uid=%u)(objectClass=inetOrgPerson))
  - DMS_POSTFIX_SENDERS_RESULT_ATTRIBUTE=uid
  - DMS_POSTFIX_SENDERS_RESULT_FORMAT=%s@example.org
```

The LDAP alias lookup replaces the default file-based alias map. To also use aliases created with `setup alias add`, add this [startup script][docs-userpatches] at `docker-data/dms/config/user-patches.sh`. Postfix checks LDAP first, then the file:

```bash
#!/bin/bash

postconf 'virtual_alias_maps = ldap:/etc/postfix/ldap/aliases.cf texthash:/etc/postfix/virtual'
```

/// note | See also

For more details about using LDAP see: [LDAP managed mail server with Postfix and Dovecot for multiple domains](https://nrdmnn.net/resources/2-LDAP-managed-mail-server-with-Postfix-and-Dovecot-for-multiple-domains)
///

/// note

Another solution that serves as a forward-only mail server is [this](https://gitlab.com/docker-scripts/postfix).
///

[docs-userpatches]: ../../config/advanced/override-defaults/user-patches.md
[docs::env::dms-trusted-networks]: ../../config/environment.md#dms_trusted_networks
[docs::tls]: ../../config/security/ssl.md
[github-comment::smtp-only-workaround]: https://github.com/docker-mailserver/docker-mailserver/issues/4133#issuecomment-2259617725
[github-pr::smtp-only-alias-domains]: https://github.com/docker-mailserver/docker-mailserver/pull/4895
