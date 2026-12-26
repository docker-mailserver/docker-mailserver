---
title: 'Advanced | Podman'
---

## Introduction

Podman is a daemonless container engine for developing, managing, and running OCI Containers on your Linux System.

/// warning | About Support for Podman

Please note that Podman **is not** officially supported as DMS is built and verified on top of the _Docker Engine_. This content is entirely community supported. If you find errors, please open an issue and provide a PR.
///

/// info | About this Guide

This guide requires Podman 5.3 or newer. The commands were tested with Podman 5.7 and 6.2 on Ubuntu 26.04 (_IPv4 only_).
///

/// warning | About Security

In rootless mode, the network mode decides whether DMS sees the IP address of the client. Make sure to read [Client IP in Rootless Mode](#client-ip-in-rootless-mode).
///

## Installation in Rootful Mode

Podman provides an API that is compatible with the Docker API, so you can use Docker Compose with Podman. Install Podman and Docker Compose with your package manager first (_the package names differ between distributions_), for example on Fedora:

```bash
sudo dnf install podman docker-compose
```

Then enable the socket of the API, and start DMS with [`podman compose`][podman-docs::cli::compose], which runs Docker Compose with this socket:

```bash
sudo systemctl enable --now podman.socket
sudo podman compose up -d mailserver
sudo podman compose ps
```

Use `podman exec -it mailserver setup` where this documentation uses `docker exec -it mailserver setup`.

## Installation in Rootless Mode

Running [rootless containers][podman-docs::rootless-mode] is one of Podman's major features. Rootless mode is not about running as a non-root user inside the container, but about mapping `root` inside the container to a normal user on the host.

Compared to rootful mode:

- You have to [allow your user to bind the mail ports](#ports-below-1024).
- You have to use the `pasta` network mode, otherwise [DMS does not see the IP address of the client](#client-ip-in-rootless-mode).
- Containers only run while your user is logged in, unless you [enable lingering](#start-dms-at-boot).

You can use either Docker Compose or a [Quadlet](#rootless-quadlet).

### Rootless Docker Compose

Set the network mode in your `compose.yaml`. The default of Docker Compose is a bridge network:

```yaml
services:
  mailserver:
    network_mode: pasta
```

Then enable the socket as your user (_without `sudo`_), and start DMS:

```bash
systemctl --user enable --now podman.socket
podman compose up -d mailserver
podman compose ps
```

### Rootless Quadlet

/// info | What is a Quadlet?

A [Quadlet][podman::quadlet::introduction] file uses the [systemd config format][systemd-docs::config-syntax] which is similar to the INI format.

[Quadlets define your podman configuration][podman-docs::quadlet::example-configs] (_pods, volumes, networks, images, etc_) which are [adapted into the equivalent systemd service config files][podman::quadlet::generated-output-example] at [boot or when reloading the systemd daemon][podman-docs::config::quadlet-generation] (`systemctl daemon-reload` / `systemctl --user daemon-reload`).
///

/// tip | Rootless compatibility

Quadlets can [support rootless with a few differences][podman::rootless-differences]:

- [`pasta`][network-driver::pasta] is the default network mode, so the example below does not set `Network=`.
- `WantedBy=default.target` starts your Quadlet at login, or at boot when you [enable lingering](#start-dms-at-boot).
- [Config locations between rootful vs rootless][podman-docs::quadlet::config-search-path].
///

#### Example Quadlet file

/// details
    type: example
    open: True

1. Create your DMS Quadlet at `~/.config/containers/systemd/dms.container` with the example content shown below.
    - Adjust settings like `DMS_FQDN` as needed. You may prefer a different convention for your `Volume` host paths.
    - The example publishes ports below 1024, which you have to [allow first](#ports-below-1024).
    - Some syntax like systemd specifiers and Podman's `UIDMap` value are explained in detail after this example.
2. Run [`systemctl --user daemon-reload`][systemd-docs::systemctl::daemon-reload], which will trigger the Quadlet service generator. This command is required whenever you adjust config in `dms.container`.
3. You should now be able to start the service with `systemctl --user start dms`.

```ini title="dms.container"
[Unit]
Description="Docker Mail Server"
Documentation=https://docker-mailserver.github.io/docker-mailserver/latest

[Service]
Restart=always
# Optional - This will run before the container starts:
# - It ensures all the DMS volumes have the host directories created for you.
# - For `mkdir` command to leverage the shell brace expansion syntax, you need to run it via bash.
ExecStartPre=/usr/bin/bash -c 'mkdir -p %h/volumes/%N/{mail-data,mail-state,mail-logs,config}'

# This section enables the service at generation, avoids requiring `systemctl --user enable dms`:
# - `multi-user.target` => root
# - `default.target` => rootless
[Install]
WantedBy=default.target

[Container]
ContainerName=%N
Environment=DMS_FQDN=mail.example.com
Image=docker.io/mailserver/docker-mailserver:latest

PublishPort=25:25
PublishPort=143:143
PublishPort=465:465
PublishPort=587:587
PublishPort=993:993

# The container UID for root will be mapped to the host UID running this Quadlet service.
# All other UIDs in the container are mapped via the sub-id range for that user from host configs `/etc/subuid` + `/etc/subgid`.
UIDMap=+0:@%U

# Volumes (Base location example: `%h/volumes/%N` => `~/volumes/dms`)
# NOTE: If your host has SELinux enabled, avoid permission errors by appending the mount option `:Z`.
Volume=%h/volumes/%N/mail-data:/var/mail
Volume=%h/volumes/%N/mail-state:/var/mail-state
Volume=%h/volumes/%N/mail-logs:/var/log/mail
Volume=%h/volumes/%N/config:/tmp/docker-mailserver
# Optional - Additional mounts:
# NOTE: For SELinux, when using the `z` or `Z` mount options:
#   Take caution if choosing a host location not belonging to your user. Consider using `SecurityLabelDisable=true` instead.
#   https://docs.podman.io/en/latest/markdown/podman-run.1.html#volume-v-source-volume-host-dir-container-dir-options
Volume=%h/volumes/certbot/certs:/etc/letsencrypt:ro

# Podman can create a timer (defaults to daily at midnight) to check the `registry` or `local` storage for detecting if the
# image tag points to a new digest, if so it updates the image and restarts the service (similar to `containrrr/watchtower`):
# https://docs.podman.io/en/latest/markdown/podman-auto-update.1.html
AutoUpdate=registry

# Podman Quadlet has a better alternative instead of a volume directly bind mounting `/etc/localtime` to match the host TZ:
# https://docs.podman.io/en/latest/markdown/podman-run.1.html#tz-timezone
# NOTE: Should the host modify the system TZ, neither approach will sync the change to the `/etc/localtime` inside the running container.
Timezone=local

Environment=DMS_SSL_TYPE=letsencrypt

# Required for `DMS_ENABLE_FAIL2BAN=1`:
# AddCapability=NET_ADMIN
```
///

/// details | Systemd specifiers
    type: info

Systemd has a [variety of specifiers][systemd-docs::config-specifiers] (_prefixed with `%`_) that help manage configs.

Here are the ones used in the Quadlet config example:

- **`%h`:** Location of the users home directory. Use this instead of `~` (_which would only work in a shell, not this config_).
- **`%N`:** Represents the unit service name, which is taken from the filename excluding the extension (_thus `dms.container` => `dms`_).
- **`%U`:** The UID of the user running this service. The next section details the relevance with `UIDMap`.

---

If you prefer the conventional XDG locations, you may prefer `%D` + `%E` + `%S` as part of your `Volume` host paths.
///

Stopping the service also removes the container, and starting or restarting the service creates a new one. You do not need to enable services with Quadlet (_`systemctl --user enable` fails for them_).

```bash
systemctl --user start dms
systemctl --user stop dms
```

The container is named after the Quadlet, so use `podman exec -it dms setup` to run the `setup` command.

To manage the service of the rootless user as `root` (_e.g. with Ansible_), use one of these commands:

```bash
systemctl --user --machine=<username>@ start dms
machinectl -q shell <username>@ /bin/systemctl --user start dms
```

#### Mapping ownership between container and host users

Podman supports a few different approaches for this functionality. For rootless Quadlets you will likely want to use `UIDMap` (_`GIDMap` will use this same mapping by default_).

- `UIDMap` + `GIDMap` works by mapping user and group IDs from a container, to IDs associated for a user on the host [configured in `/etc/subuid` + `/etc/subgid`][podman-docs::rootless-mode] (_this isn't necessary for rootful Podman_).
- Each mapping must be unique, thus only a single container UID can map to your rootless UID on the host. Every other container UID mapped must be within the configured range from `/etc/subuid`.
- Rootless containers have one additional level of mapping involved. This is an offset from their `/etc/subuid` entry starting from `0`, but can be inferred when the intended UID on the host is prefixed with `@`

/// details | Why should I prefer `UIDMap=+0:@%U`? How does the `@` syntax work?
    type: tip

The most common case is to map the containers root user (UID `0`) to your host user ID.

For a rootless user with the UID `1000` on the host, any of the following `UIDMap` values are equivalent:

- **`UIDMap=+0:0`:** The 1st `0` is the container root ID and the 2nd `0` refers to host mapping ID. For rootless the mapping ID is an indirect offset to their user entry in `/etc/subuid` where `0` maps to their host user ID, while `1` or higher maps to the users subuid range.
- **`UIDMap=+0:@1000`:** A rootless Quadlet can also use `@` as a prefix which Podman will then instead lookup as the host ID in `/etc/subuid` to get the offset value. If the host user ID was `1000`, then `@1000` would resolve that to `0`.
- **`UIDMap=+0:@%U`:** Instead of providing the explicit rootless UID, a better approach is to leverage `%U` (_a [systemd specifier][systemd-docs::config-specifiers]_) which will resolve to the UID of your rootless user that starts the Quadlet service.
///

/// details | What is the `+` syntax used with `UIDMap`?
    type: tip

Prefixing the container ID with `+` is a a podman feature similar to `@`, which ensures `/etc/subuid` is mapped fully.

For example `UIDMap=+5000:@%U` is the short-hand equivalent to:

```ini
UIDMap=5000:0:1
UIDMap=0:1:5000
UIDMap=5001:5001:60536
```

The third value is the amount of IDs to map from the `container:host` pair as an offset/range. It defaults to `1`.

In addition to our explicit `5000:0` mapping, the `+` ensures:

- That we have a mapping of all container ID prior to `5000` to IDs from our rootless user entry in `/etc/subuid` on the host.
- It also adds a mapping after this value for the remainder of the range configured in `/etc/subuid` which covers the `nobody` user in the container.

Within the container you can view these mappings via `cat /proc/self/uid_map`.
///

/// details | Impact on disk usage of images with Rootless
    type: warning

**NOTE:** This should not usually be a concern, but is documented here to explain the impact of creating new user namespaces (_such as by running a container with settings like `UIDMap` that differ between runs_).

---

Rootless containers [perform a copy of the image with `chown`][caveat::podman::rootless::image-chown] during the first pull/run of the image.

- The larger the image to copy, the longer the initial delay on first use.
- This process will be repeated if the `UIDMap` / `GIDMap` settings are changed to a value that has not been used previously (_accumulating more disk usage with additional image layer copies_).
- Only when the original image is removed will any of these associated `chown` image copies be purged from storage.

When you specify a `UIDMap` like demonstrated in the earlier tip for the `+` syntax with `UIDMap=+0:5000`, if the `/proc/self/uid_map` shows a row with the first two columns as equivalent then no excess `chown` should be applied.

- `UIDMap=+0:@%U` is equivalent from ID 2 onwards.
- `UIDMap=+5000:@%U` is equivalent from ID 5001 onwards. This is relevant with DMS as the container UID 200 is assigned to ClamAV, the offset introduced will now incur a `chown` copy of 230MB.
///

### Ports Below 1024

By default, only `root` can bind ports below 1024. Allow all users of the host to bind ports from 25 upwards:

```bash
echo 'net.ipv4.ip_unprivileged_port_start = 25' | sudo tee /etc/sysctl.d/99-rootless-ports.conf
sudo sysctl --system
```

This also applies to IPv6.

/// details | Alternative: Forward the ports with `firewalld`
    type: tip

If other users of the host should not be able to bind these ports, publish ports above 1024 instead (_e.g. `10025:25`_), and forward the mail ports to them. DMS still sees the IP address of the client. Repeat this for every port:

```bash
sudo firewall-cmd --permanent --add-forward-port=port=25:proto=tcp:toport=10025
sudo firewall-cmd --reload
```

The forwarding only applies to connections from other machines. On the host itself, connect to the published port (_e.g. `10025`_).
///

### Client IP in Rootless Mode

DMS needs the IP address of the client, for example for Fail2Ban, SPF and DNS block lists. In rootless mode, this depends on the network mode:

| Network mode                                     | Client IP that DMS sees                 |
| :----------------------------------------------- | :-------------------------------------- |
| `pasta` (_default of `podman run` and Quadlets_) | IP address of the client                |
| Bridge network (_default of Docker Compose_)     | IP address of the container (_Podman 6.2 and older_) |
| `slirp4netns`                                    | [Removed in Podman 6][gh::podman::release-6.0], use `pasta` |

/// danger | Bridge networks

With a rootless bridge network, all clients can appear to have the IP address of the container:

- `DMS_TRUSTED_NETWORKS=host` and `DMS_TRUSTED_NETWORKS=subnet` turn DMS into an [open relay](https://en.wikipedia.org/wiki/Open_mail_relay). Keep the default `DMS_TRUSTED_NETWORKS=none`.
- Fail2Ban bans all clients at once.
///

/// warning | Trusted networks with `pasta`

`pasta` copies the IP address and the network of the host to the container. `DMS_TRUSTED_NETWORKS=host` therefore trusts every process on the host, and `DMS_TRUSTED_NETWORKS=subnet` trusts all machines in the network of the host.
///

`pasta` cannot be combined with other networks, so other containers cannot reach DMS by its name. If you need a bridge network, Podman 6 has an [experimental option][podman-docs::network-mode] that preserves the IP address of the client (_for IPv6 since Podman 6.1_). Podman 5 ignores this option. In Podman 6, it applies to all rootless bridge networks of your user:

```ini title="~/.config/containers/containers.conf"
[network]
rootless_port_forwarder="pasta"
```

Remove all rootless containers that use a bridge network before you set this option (_e.g. with `podman compose down`_), and create them again a few seconds afterwards (_the API service of Podman has to stop first to read the option_). Then check in the log that DMS sees the IP address of the client.

## Start DMS at Boot

Podman has no daemon that starts containers at boot. A [Quadlet](#rootless-quadlet) is started by systemd. With Docker Compose, enable the service that starts all containers with `restart: always`:

If you created a service with the deprecated `podman generate systemd` before, disable and remove it first.

//// tab | Rootful

```bash
sudo systemctl enable podman-restart.service
```
////

//// tab | Rootless

This service does not wait for the network by itself, and without the network DNS may not work in the container. Add this drop-in first:

```ini title="~/.config/systemd/user/podman-restart.service.d/network.conf"
[Unit]
Wants=podman-user-wait-network-online.service
After=podman-user-wait-network-online.service
```

If DMS then starts only after 90 seconds, no system service requests `network-online.target` on your host.

```bash
systemctl --user daemon-reload
systemctl --user enable podman-restart.service
```
////

The services of a user only run while that user is logged in. In rootless mode, enable [lingering][systemd-docs::loginctl::linger] to start them at boot and to keep them running after logout:

```bash
sudo loginctl enable-linger <username>
```

[gh::podman::release-6.0]: https://github.com/podman-container-tools/podman/releases/tag/v6.0.0
[network-driver::pasta]: https://passt.top/passt/about/#pasta

[podman::quadlet::introduction]: https://mo8it.com/blog/quadlet/
[podman::quadlet::generated-output-example]: https://web.archive.org/web/20260729222930/https://blog.while-true-do.io/podman-quadlets/#writing-quadlets
[podman::rootless-differences]: https://matduggan.com/replace-compose-with-quadlet/#rootless

[podman-docs::rootless-mode]: https://docs.podman.io/en/stable/markdown/podman.1.html#rootless-mode
[podman-docs::cli::compose]: https://docs.podman.io/en/latest/markdown/podman-compose.1.html
[podman-docs::network-mode]: https://docs.podman.io/en/latest/markdown/podman-run.1.html#network-mode-net
[podman-docs::quadlet::example-configs]: https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html#examples
[podman-docs::config::quadlet-generation]: https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html#description
[podman-docs::quadlet::config-search-path]: https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html#podman-rootful-unit-search-path

[systemd-docs::config-syntax]: https://www.freedesktop.org/software/systemd/man/latest/systemd.syntax.html
[systemd-docs::config-specifiers]: https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html#Specifiers
[systemd-docs::loginctl::linger]: https://www.freedesktop.org/software/systemd/man/latest/loginctl.html#enable-linger%20USER%E2%80%A6
[systemd-docs::systemctl::daemon-reload]: https://www.freedesktop.org/software/systemd/man/latest/systemctl.html#daemon-reload

[caveat::podman::rootless::image-chown]: https://github.com/podman-container-tools/podman/issues/16541#issuecomment-1352790422
