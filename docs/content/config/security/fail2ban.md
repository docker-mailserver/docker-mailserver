---
title: 'Security | Fail2Ban'
hide:
  - toc # Hide Table of Contents for this page
---

/// quote | What is Fail2Ban (F2B)?

Fail2ban is an intrusion prevention software framework. Written in the Python programming language, it is designed to prevent against brute-force attacks. It is able to run on POSIX systems that have an interface to a packet-control system or firewall installed locally, such as \[NFTables\] or TCP Wrapper.

[Source][wikipedia-fail2ban]

[wikipedia-fail2ban]: https://en.wikipedia.org/wiki/Fail2ban
///

## Configuration

Enabling Fail2Ban support can be done via ENV, but also requires granting at least the `NET_ADMIN` capability to interact with the kernel and ban IP addresses.

//// example

/// tab | Docker Compose

```yaml title="compose.yaml"
services:
  mailserver:
    environment:
      - DMS_ENABLE_FAIL2BAN=1
    cap_add:
      - NET_ADMIN
```
///

/// tab | Docker CLI

```bash
docker run --rm -it \
  --cap-add=NET_ADMIN \
  --env DMS_ENABLE_FAIL2BAN=1
```
///
////

/// warning | Security risk of adding non-default capabilities

DMS bundles F2B into the image for convenience to simplify integration and deployment.

The [`NET_ADMIN`][security::cap-net-admin] and [`NET_RAW`][security::cap-net-raw] capabilities are not granted by default to the container root user, as they can be used to compromise security.

If this risk concerns you, it may be wiser to instead prefer only granting these capabilities to a dedicated Fail2Ban container ([example][lsio:f2b-image]).
///

/// bug | Running Fail2Ban on Older Kernels

DMS configures F2B to use [NFTables][network::nftables], not [IPTables (legacy)][network::iptables-legacy].

We have observed that older systems (for example NAS systems), do not support the modern NFTables rules. You will need to configure F2B to use legacy IPTables again. The image does not include `iptables`, so install it with [`user-patches.sh`][docs::user-patches] and change the `banaction`:

```bash title="docker-data/dms/config/user-patches.sh"
#!/bin/bash

apt-get update && apt-get install -y iptables
update-alternatives --set iptables /usr/sbin/iptables-legacy
update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy
```

```ini title="docker-data/dms/config/fail2ban-jail.cf"
[DEFAULT]
banaction = iptables-allports
```

Banned connections are then rejected, `DMS_FAIL2BAN_BLOCKTYPE` has no effect.
///

[docs::user-patches]: ../advanced/override-defaults/user-patches.md
[security::cap-net-admin]: https://0xn3va.gitbook.io/cheat-sheets/container/escaping/excessive-capabilities#cap_net_admin
[security::cap-net-raw]: https://0xn3va.gitbook.io/cheat-sheets/container/escaping/excessive-capabilities#cap_net_raw
[lsio:f2b-image]: https://docs.linuxserver.io/images/docker-fail2ban/
[network::nftables]: https://en.wikipedia.org/wiki/Nftables
[network::iptables-legacy]: https://developers.redhat.com/blog/2020/08/18/iptables-the-two-variants-and-their-relationship-with-nftables#two_variants_of_the_iptables_command

### DMS Defaults

DMS will automatically ban IP addresses of hosts that have generated 6 failed attempts over the course of the last week. The bans themselves last for one week. The Postfix jail is configured to use `mode = extra` in DMS.

### Custom Files

/// question | What is [`docker-data/dms/config/`][docs::dms-volumes-config]?
///

This following configuration files inside the `docker-data/dms/config/` volume will be copied inside the container during startup

1. `fail2ban-jail.cf` is copied to `/etc/fail2ban/jail.d/user-jail.local`
    - with this file, you can adjust the configuration of individual jails and their defaults
    - the DMS defaults are in `/etc/fail2ban/jail.local`
2. `fail2ban-fail2ban.cf` is copied to `/etc/fail2ban/fail2ban.local`
    - with this file, you can adjust F2B behavior in general
    - the F2B defaults are in `/etc/fail2ban/fail2ban.conf`

Both files are applied on top of the defaults, so they only need the settings you want to change. To view the defaults:

```bash
docker exec <CONTAINER NAME> cat /etc/fail2ban/jail.local
docker exec <CONTAINER NAME> cat /etc/fail2ban/fail2ban.conf
```

/// example | Increase the log level of F2B

```ini title="docker-data/dms/config/fail2ban-fail2ban.cf"
[DEFAULT]
loglevel = DEBUG
```
///

[docs::dms-volumes-config]: ../advanced/optional-config.md#volumes-config

### SASL

The `postfix` jail comes with `mode=extra` by default, which covers SASL login errors for our default SASL provider. Hence, the `postfix-sasl` jail has been disabled. If you switch to another SASL provider (e.g., SASLauthd), you may want to turn the `postfix-sasl` jail back on:

```ini title="docker-data/dms/config/fail2ban-jail.cf"
[postfix-sasl]
enabled = true
```

### Viewing All Bans

When just running

```bash
setup fail2ban
```

the script will show all banned IP addresses.

To get a more detailed `status` view, which also lists the ignored IP addresses of each jail, run

```bash
setup fail2ban status
```

### Managing Bans

You can manage F2B with the `setup` script. The usage looks like this:

```bash
docker exec <CONTAINER NAME> setup fail2ban [<ban|unban> <IP>]
```

### Managing Ignores

If there are IPs or IP ranges you would like Fail2Ban to ignore, you can run the following command:

```bash
docker exec <CONTAINER NAME> setup fail2ban [<ignore|consider> <IP OR CIDR RANGE>]
```

`ignore` adds the address to the ignore list of every jail, `consider` removes it again. Hostnames are not accepted. Ignoring an address does not lift an existing ban, so unban it as well if needed. `setup fail2ban status` shows what each jail ignores.

/// note | Ignored addresses are not persisted

Bans are stored in the F2B database, ignored addresses are not. They are lost when F2B reloads its configuration or the container restarts.

To ignore an address permanently, set `ignoreip` in [`fail2ban-jail.cf`](#custom-files). This replaces the DMS default, so keep `127.0.0.1/8` in the list:

```ini title="docker-data/dms/config/fail2ban-jail.cf"
[DEFAULT]
ignoreip = 127.0.0.1/8 192.0.2.0/24
```
///

### Viewing the Log File

```bash
docker exec <CONTAINER NAME> setup fail2ban log
```

## Fail2Ban Fails To Start

DMS shuts down when Fail2Ban cannot start (_`Failed to start fail2ban!` in the container log_), usually due to a mistake in your F2B config files. A common one is a setting in `fail2ban-jail.cf` without a section header such as `[DEFAULT]`.

The container log does not show the cause. To see it, rename the file in the config volume (_eg: to `fail2ban-jail.cf.bad`_), recreate the container with `docker compose up -d --force-recreate` and test the file. A restart is not enough, the broken copy stays in the existing container:

```bash
docker exec <CONTAINER NAME> cp /tmp/docker-mailserver/fail2ban-jail.cf.bad /etc/fail2ban/jail.d/user-jail.local
docker exec <CONTAINER NAME> fail2ban-client -t
```

Fix the reported lines, rename the file back and recreate the container. `fail2ban-client -t` can also be used on a running container to check the current config.

## Running Inside A Rootless Container { #rootless-container }

It is necessary for F2B to have access to the real source IP addresses in order to correctly identify clients. In rootless mode, this depends on how the container runtime forwards ports.

//// tab | Docker

Docker uses [`RootlessKit`][rootless::rootless-kit] for _rootless mode_. By default, RootlessKit uses the [`builtin` port forwarding driver][rootless::port-drivers], which does not propagate source IP addresses. The [`slirp4netns`][rootless::slirp4netns] driver is slower, but does preserve the real source IPs.

[rootless::rootless-kit]: https://github.com/rootless-containers/rootlesskit
[rootless::port-drivers]: https://github.com/rootless-containers/rootlesskit/blob/v0.14.5/docs/port.md#port-drivers
[rootless::slirp4netns]: https://github.com/rootless-containers/slirp4netns

For [rootless mode][rootless::docker] in Docker, create `~/.config/systemd/user/docker.service.d/override.conf` with the following content:

/// danger
    attrs: {class: inline end}

This changes the port driver for all rootless containers managed by Docker. Per container configuration is not supported, if you need that consider Podman instead.
///

```ini
[Service]
Environment="DOCKERD_ROOTLESS_ROOTLESSKIT_PORT_DRIVER=slirp4netns"
```

And then restart the daemon:

```console
$ systemctl --user daemon-reload
$ systemctl --user restart docker
```

[rootless::docker]: https://docs.docker.com/engine/security/rootless
////

//// tab | Podman

Rootless Podman preserves the real source IPs with the `pasta` network mode. It is the default of `podman run` and Quadlets, but not of Docker Compose, where you have to set it in your `compose.yaml`:

/// example

```yaml
services:
  mailserver:
    network_mode: pasta
    environment:
      - DMS_ENABLE_FAIL2BAN=1
      ...
```
///

With a bridge network, all clients can appear to have the IP address of the container, so F2B would ban all of them at once. See the [Podman page][docs::podman::client-ip] for details.

[docs::podman::client-ip]: ../advanced/podman.md#client-ip-in-rootless-mode
////
