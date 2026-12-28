---
title: 'Account Management | Provisioner (File)'
---

# Provisioner - File

## Management via the `setup` CLI

The best way to manage DMS accounts and related config files is through our `setup` CLI provided within the container.

//// example | Using the `setup` CLI

Try the following within the DMS container (`docker exec -it <CONTAINER NAME> bash`):

- Add an account: `setup email add <EMAIL ADDRESS>`
- Add an alias: `setup alias add <FROM ALIAS> <TO TARGET ADDRESS>`
- Learn more about the available subcommands via: `setup help`

```bash
# Starts a basic DMS instance and then shells into the container to use the `setup` CLI:
docker run --rm -itd --name dms --env DMS_FQDN=mail.example.com --env DMS_SSL_TYPE=none mailserver/docker-mailserver
docker exec -it dms bash

# Create an account:
setup email add hello@example.com your-password-here

# Create an alias:
setup alias add your-alias-here@example.com hello@example.com

# Limit the mailbox capacity to 10 MiB:
setup quota set hello@example.com 10M
```

/// details | Secure password input
    type: tip

When you don't provide a password to the command, you will be prompted for one. This avoids the password being captured in your shell history.

```bash
# As you input your password it will not update.
# Press the ENTER key to apply the hidden password input.
$ setup email add hello@example.com
Enter Password:
Confirm Password:
```
///
////

/// note | Account removal via `setup email del`

When you remove a DMS account with this command, it will also remove any associated aliases and quota.

The command will also prompt for deleting the account mailbox from disk, or can be forced with the `-y` flag.
///

## Config Reference

These config files belong to the [Config Volume][docs::volumes::config].

### Accounts

//// info

**Config file:** `docker-data/dms/config/postfix-accounts.cf`

---

The config format is line-based with two fields separated by the delimiter `|`:

- **User:** The primary email address for the account mailbox to use.
- **Password:** A SHA512-CRYPT hash of the account password (_in this example it is `secret`_).

/// details | Password hash without the `setup email add` command
    type: tip

A compatible password hash can be generated with:

```bash
doveadm pw -s SHA512-CRYPT -u hello@example.com -p secret
```
///
////

/// example | `postfix-accounts.cf` config file

In this example DMS manages mail for the domain `example.com`:

```ini title="postfix-accounts.cf"
hello@example.com|{SHA512-CRYPT}$6$W4rxRQwI6HNMt9n3$riCi5/OqUxnU8eZsOlZwoCnrNgu1gBGPkJc.ER.LhJCu7sOg9i1kBrRIistlBIp938GdBgMlYuoXYUU5A4Qiv0
```

---

**Dovecot "extra fields"**

[Appending a third column will customize "extra fields"][gh-issue::provisioner-file::accounts-extra-fields] when converting account data into a Dovecot UserDB entry.

DMS is not aware of these customizations beyond carrying them over, expect potential for bugs when this feature breaks any assumed conventions used in the scripts (_such as changing the mailbox path or type_).
///

/// note

Account creation will normalize the provided email address to lowercase, as DMS does not support multiple case-sensitive address variants.

The email address chosen will also represent the _login username_ credential for mail clients to authenticate with.
///

### Aliases

/// info

**Config file:** `docker-data/dms/config/postfix-virtual.cf`

---

The config format is line-based with key value pairs (**alias** --> **target address**), with white-space as a delimiter.
///

/// example | `postfix-virtual.cf` config file

In this example DMS manages mail for the domain `example.com`:

```ini-extra title="postfix-virtual.cf"
# Alias delivers to an existing account:
alias1@example.com hello@example.com

# Alias forwards to an external email address:
alias2@example.com external-account@gmail.com

# Several recipients, an entry continues on the next line if that starts with white-space:
alias3@example.com hello@example.com,
  external-account@gmail.com
```
///

/// details | Known Issues
    type: warning

**`setup` CLI prevents an alias and account sharing an address:**

You cannot presently add a new account (`setup email add`) or alias (`setup alias add`) with an address which already exists as an alias or account in DMS.

This [restriction was enforced][gh-issue::bugs::account-alias-overlap] due to [problems it could cause][gh-issue::bugs::account-alias-overlap-problem], although there are [use-cases where you may legitimately require this functionality][gh-issue::feature-request::allow-account-alias-overlap].

For now you must manually edit the `postfix-virtual.cf` file as a workaround. There are no run-time checks outside of the `setup` CLI related to this restriction.

If you only want to keep mail in the mailbox and forward a copy to another address, [a BCC map][docs::faq::bcc-copy] does that without an alias.

---

**Wildcard catch-all support (`@example.com`):**

While this type of alias without a local-part is supported, you must keep in mind that aliases in Postfix have a higher precedence than a real address associated to a DMS account.

As a result, the wildcard would be matched first and direct mail for that entire domain to the alias target address, including the mail of your accounts. DMS prevents this: for each account in `postfix-accounts.cf` on a domain with a wildcard alias, it adds an alias to itself (`hello@example.com hello@example.com`) to the Postfix config it generates from `postfix-virtual.cf`. You do not need to add these aliases yourself, and `postfix-virtual.cf` is not modified. An alias for an account that you added manually is kept as it is.

Postfix looks up a recipient in the [search order of the virtual alias table][postfix-docs::virtual-search-order], not in the order of the lines: an alias for `user@example.com` is preferred over the wildcard `@example.com`, wherever you declare it.

A wildcard alias drops the [subaddress][docs::accounts::subaddressing] of the recipient: with `@example.com hello@example.com`, mail for `unknown+tag@example.com` is delivered to `hello@example.com` without `+tag`. Accounts and aliases with their own entry keep it.

---

**Aliasing to another alias or multiple recipients:**

[While aliasing to multiple recipients is possible][gh-discussions::no-support::alias-multiple-targets], DMS does not officially support that.

- You may experience issues when our feature integrations don't expect more than one target per alias.
- These concerns also apply to the usage of nested aliases (_where the recipient target provided is to an alias instead of a real address_).
///

#### Configuring RegEx aliases

/// info

**Config file:** `docker-data/dms/config/postfix-regexp.cf`

---

This config file is similar to the above `postfix-virtual.cf`, but the alias value is instead configured with a regex pattern.

There is **no `setup` CLI support** for this feature, it is config only.
///

/// example | `postfix-regexp.cf` config file

Deliver all mail for `test` users to `qa@example.com` instead:

```ini-extra title="postfix-regexp.cf"
# Remember to escape regex tokens like `.` => `\.`, otherwise
# your alias pattern may be more permissive than you intended:
/^test[0-9][0-9]*@example\.com/ qa@example.com
```
///

/// details | Technical Details
    type: abstract

`postfix-virtual.cf` has precedence, `postfix-regexp.cf` will only be checked if no alias match was found in `postfix-virtual.cf`.

These files are both copied internally to `/etc/postfix/` and configured in `main.cf` for the `virtual_alias_maps` setting. As `postfix-virtual.cf` is declared first for that setting, it will be processed before using `postfix-regexp.cf` as a fallback.
///

### Additional Sender Addresses

/// info

**Config file:** `docker-data/dms/config/postfix-senders.cf`

---

With [`DMS_SPOOF_PROTECTION=1`][docs::env::spoof-protection] (_default_), an account may only send from its own address and its aliases (_a wildcard alias like `@example.com` does not count, add the domain to this file instead_). This file allows additional sender addresses. It has no effect with `DMS_SPOOF_PROTECTION=0`, where accounts may use any sender address.

The config format is line-based with key value pairs (**sender address** --> **account**), with white-space as a delimiter:

- **Sender address:** A full address, or `@example.com` for every address of that domain (_without its subdomains_).
- **Account:** The account(s) in `postfix-accounts.cf` that may send from this address, separated by commas.

There is **no `setup` CLI support** for this feature, it is config only.
///

/// example | `postfix-senders.cf` config file

```ini-extra title="postfix-senders.cf"
# `hello@example.com` may also send from an address that DMS does not manage:
noreply@example.net hello@example.com

# Two accounts may send from the same address:
support@example.com hello@example.com, jane@example.com

# `app@example.com` may send from every address of the domain `example.org`:
@example.org app@example.com
```
///

/// warning

- **Whole domains include other accounts:** With `@example.com`, an account may also send from the addresses of all other accounts on that domain.
- **One line per sender address:** If an address is listed more than once, Postfix only uses the first line. List all accounts on the same line instead.
- **Do not indent entries:** Postfix treats a line that starts with white-space as part of the previous line. Its accounts would get the permission of that line instead.
- **Only the envelope sender is checked:** `DMS_SPOOF_PROTECTION=1` compares the account with the address in `MAIL FROM`, not with the `From:` header.
- **Entries are not removed with the account:** `setup email del` does not modify this file. To withdraw a permission, remove its line. Do not delete the whole file, as [change detection][docs::change-detection] would not apply that.
///

/// note | These addresses are only for sending

Unlike an alias, an entry does not make DMS accept mail for that address or manage its domain. Replies are delivered to wherever the MX record of the domain points to. The [SPF, DKIM and DMARC records][docs::dkim-dmarc-spf] of the domain should allow DMS to send its mail.
///

### Quotas

/// info

**Config file:** `docker-data/dms/config/dovecot-quotas.cf`

----

The config format is line-based with two fields separated by the delimiter `:`:

- **Dovecot UserDB account:** The user DMS account. It should have a matching field in `postfix-accounts.cf`.
- **Quota limit:** Expressed in bytes (_binary unit suffix is supported: `M` => `MiB`, `G` => `GiB`_).
///

/// example | `dovecot-quotas.cf` config file

For the account with the mailbox address of `hello@example.com`, it may not exceed 5 GiB in storage:

```ini-extra title="dovecot-quotas.cf"
hello@example.com:5G
```
///

[docs::volumes::config]: ../../advanced/optional-config.md#volumes-config
[docs::env::spoof-protection]: ../../environment.md#dms_spoof_protection
[docs::change-detection]: ../../advanced/change-detection.md
[docs::dkim-dmarc-spf]: ../../best-practices/dkim_dmarc_spf.md
[docs::faq::bcc-copy]: ../../../faq.md#how-can-i-send-a-copy-of-mail-to-another-address
[docs::accounts::subaddressing]: ../overview.md#sub-addressing
[postfix-docs::virtual-search-order]: https://www.postfix.org/virtual.5.html
[gh-issue::provisioner-file::accounts-extra-fields]: https://github.com/docker-mailserver/docker-mailserver/issues/4117
[gh-issue::feature-request::allow-account-alias-overlap]: https://github.com/docker-mailserver/docker-mailserver/issues/3528
[gh-issue::bugs::account-alias-overlap-problem]: https://github.com/docker-mailserver/docker-mailserver/issues/3350#issuecomment-1550528898
[gh-issue::bugs::account-alias-overlap]: https://github.com/docker-mailserver/docker-mailserver/issues/3022#issuecomment-1807816689
[gh-discussions::no-support::alias-multiple-targets]: https://github.com/orgs/docker-mailserver/discussions/3805#discussioncomment-8215417
