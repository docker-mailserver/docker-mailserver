---
title: 'Advanced | IPv6'
---

/// bug | Ample Opportunities for Issues

Numerous bug reports have been raised in the past about IPv6. Please make sure your setup around DMS is correct when using IPv6!
///

## IPv6 networking problems with Docker defaults

### What can go wrong?

If your host system supports IPv6 and an `AAAA` DNS record exists to direct IPv6 traffic to DMS, you may experience issues when an IPv6 connection is made:

- The original client IP is replaced with the gateway IP of a docker network.
- Connections fail or hang.

The impact of losing the real IP of the client connection can negatively affect DMS:

- Users unable to login (_Fail2Ban action triggered by repeated login failures all seen as from the same internal Gateway IP_)
- Mail inbound to DMS is rejected (_[SPF verification failure][gh-issue-1438-spf], IP mismatch_)
- Delivery failures from [sender reputation][sender-score] being reduced (_due to [bouncing inbound mail][gh-issue-3057-bounce] from rejected IPv6 clients_)
- Some services may be configured to trust connecting clients within the containers subnet, which includes the Gateway IP. This can risk bypassing or relaxing security measures, such as exposing an [open relay][wikipedia-openrelay].

### Why does this happen?

When the host network receives a connection to a containers published port, it is routed to the containers internal network managed by Docker (_typically a bridge network_).

By default, a Docker network only assigns IPv4 addresses to containers. With the daemon setting `userland-proxy: true` (default), a host IPv6 connection to a published port is still accepted by a `docker-proxy` process and [forwarded to the container's IPv4 address][docker-docs-port-publishing-v6-to-v4]. The container then sees the connection as coming from the gateway address of its network (_eg: `172.17.0.1` - Docker allocates networks from a set of [default subnets][docker-subnets]_), not from the original client.

This is fixed by connecting the container to a Docker network that assigns IPv6 addresses, the host then forwards IPv6 connections to the container with NAT (_which preserves the client IP_). Alternatively you could configure the opposite to prevent IPv6 connections being made.

## Prevent IPv6 connections

- Avoiding an `AAAA` DNS record for your DMS FQDN would prevent resolving an IPv6 address to connect to.
- You can also use `userland-proxy: false`, which will fail to establish a remote connection to DMS (_provided no IPv6 address was assigned_).

/// tip | With UFW or Firewalld

When one of these firewall frontends are active, remote clients should fail to connect instead of being masqueraded as the docker network gateway IP. Keep in mind that this only affects remote clients, it does not affect local IPv6 connections originating within the same host.
///

## Enable proper IPv6 support

You can enable IPv6 support in Docker for container networks, however [compatibility concerns][docs-compat] may affect your success.

The [official Docker documentation on enabling IPv6][docker-docs-enable-ipv6] has been improving and is a good resource to reference.

With Docker Engine `v27.0` or newer no daemon configuration is needed: `ip6tables` is [enabled by default and no longer experimental][docker-release-27], so published ports on IPv6-enabled networks use NAT like they do for IPv4.

/// details | Docker `v26` and older
    type: note

Add the following to `/etc/docker/daemon.json` and restart the daemon (`systemctl restart docker`):

```json
{
  "ip6tables": true,
  "experimental" : true
}
```

An IPv6 subnet also needs to be provided explicitly (_`--subnet`, or IPv6 ranges in `default-address-pools`_), as the ULA subnet that is assigned automatically by `v27.0` and newer is not available.

The `userland-proxy` setting [can potentially affect connection behavior][gh-pull-3244-proxy] for local connections.
///

Next, enable IPv6 for the network of your container with any of these examples:

////// details | Create an IPv6 network
    type: example
    open: True

/// details | About these examples
    type: info

- Without a `subnet`, Docker assigns an [IPv6 ULA subnet][wikipedia-ipv6-ula] automatically (_Docker `v27.0` and newer_). The examples below set one explicitly, which is suitable for most users as described in the next section.
- You may prefer a subnet size smaller than `/64` (eg: `/112`, which still provides over 65k IPv6 addresses), especially if instead configuring for an IPv6 GUA subnet.
- The network will also implicitly be assigned an IPv4 subnet (_from the Docker daemon config `default-address-pools`_).
- To enable IPv6 on every user-defined bridge network, add `"default-network-opts": { "bridge": { "com.docker.network.enable_ipv6": "true" } }` to `daemon.json` (_Docker `v27.0` and newer_).
///

///// tab | User-defined Network

The preferred approach is with [user-defined networks][docker-docs-ipv6-create-custom] via `compose.yaml` (recommended) or CLI with `docker network create`:

//// tab | Compose

Create the network in `compose.yaml` and attach a service to it:

```yaml title="compose.yaml"
services:
  mailserver:
    networks:
      - dms-ipv6

networks:
  dms-ipv6:
    enable_ipv6: true
    ipam:
      config:
        - subnet: fd00:cafe:face:feed::/64
```

/// details | Override the implicit `default` network
    type: tip

You can optionally avoid the service assignment by [overriding the `default` user-defined network that Docker Compose generates][docker-docs-network-compose-default]. Just replace `dms-ipv6` with `default`.

The Docker Compose `default` bridge is not affected by settings for the default `bridge` (aka `docker0`) in `/etc/docker/daemon.json`.
///

/// details | Using the network outside of this `compose.yaml`
    type: tip

To reference this network externally (_from other compose files or `docker run`_), assign the [networks `name` key in `compose.yaml`][docker-docs-network-external].
///
////

/// tab | CLI

Create the network via a CLI command (_which can then be used with `docker run --network dms-ipv6`_):

```bash
docker network create --ipv6 --subnet fd00:cafe:face:feed::/64 dms-ipv6
```

Optionally reference it from one or more `compose.yaml` files:

```yaml title="compose.yaml"
services:
  mailserver:
    networks:
      - dms-ipv6

networks:
  dms-ipv6:
    external: true
```
///
/////

//// tab | Default Bridge (daemon)

/// warning | This approach is discouraged

The [`bridge` network is considered legacy][docker-docs-network-bridge-legacy].
///

Add these two IPv6 settings to your daemon config (_`fixed-cidr-v6` is [optional since Docker `v28.0`][docker-release-28]_). They only apply to the [default `bridge` docker network][docker-docs-ipv6-create-default] aka `docker0` (_which containers are attached to by default when using `docker run`_).

```json title="/etc/docker/daemon.json"
{
  "ipv6": true,
  "fixed-cidr-v6": "fd00:cafe:face:feed::/64",
}
```

Compose projects can also use this network via `network_mode`:

```yaml title="compose.yaml"
services:
  mailserver:
    network_mode: bridge
```
////
//////

/// danger | Do not use `2001:db8:1::/64` for your private subnet

The `2001:db8` address prefix is [reserved for documentation][wikipedia-ipv6-reserved]. Avoid creating a subnet with this prefix.

Presently this is used in examples for Dockers IPv6 docs as a placeholder, while mixed in with private IPv4 addresses which can be misleading.
///

### Configuring an IPv6 subnet

If you do not specify a subnet, Docker picks one from the [configured IPv6 address pools in `/etc/docker/daemon.json`][docker-docs-ipv6-supernets], or from an automatic ULA pool. Otherwise if you're unsure what value to provide, here's a quick guide (_Tip: Prefer IPv6 ULA, it's the least hassle_):

- `fd00:cafe:face:feed::/64` is an example of a [IPv6 ULA subnet][wikipedia-ipv6-ula]. ULA addresses are akin to the [private IPv4 subnets][wikipedia-ipv4-private] you may already be familiar with. You can use that example, or choose your own ULA address. This is a good choice for getting Docker containers to their have networks support IPv6 via NAT like they already do by default with IPv4.
- IPv6 without NAT, using public address space like your server is assigned belongs to an [IPv6 GUA subnet][wikipedia-ipv6-gua].
    - Typically these will be a `/64` block assigned to your host, but this varies by provider.
    - Set the network driver option `com.docker.network.bridge.gateway_mode_ipv6=routed` ([Docker `v27.0`][docker-release-27]) to disable NAT for the network. Docker then only allows the container ports listed in `-p` / `ports:` (_the host port is ignored_), and your upstream router or provider must route the subnet to the Docker host. Without NAT, a firewall is what manages which ports are accessible. See [gateway modes][docker-docs-gateway-modes] for details (_including `nat-unprotected` from [Docker `v28.0`][docker-release-28]_).
    - You may want to subdivide the `/64` into smaller subnets for Docker to use only portions of the `/64`. This can reduce some routing features, and [require additional setup / management via a NDP Proxy][gh-pull-3244-gua] for your public interface to know of IPv6 assignments managed by Docker and accept external traffic.

### Verify remote IP is correct

With Docker CLI or Docker Compose, run a `traefik/whoami` container with your IPv6 docker network and port 80 published. You can then send a curl request (or via address in the browser) from another host (as your remote client) with an IPv6 network, the `RemoteAddr` value returned should match your client IPv6 address.

```bash
docker run --rm -d --network dms-ipv6 -p 80:80 traefik/whoami
# On a different host, replace `2001:db8::1` with your DMS host IPv6 address
curl --max-time 5 http://[2001:db8::1]:80
```

/// warning | IPv6 gateway IP

If instead of the remote IPv6 address you see the gateway IP for the network your DMS container belongs to, the connection went through the userland proxy. Common causes:

- The container is not connected to an IPv6-enabled network (_see the examples above_).
- The test connection was made from the Docker host itself via a loopback address (eg: `[::1]`), use a remote client instead.
- Docker `v26` or older without `ip6tables: true` + `experimental: true` in `daemon.json`, or the daemon was not restarted after updating it.
///

/// info | IPv6 ULA address priority

DNS lookups that have records for both IPv4 and IPv6 addresses (_eg: `localhost`_) may prefer IPv4 over IPv6 (ULA) for private addresses, whereas for public addresses IPv6 has priority. This shouldn't be anything to worry about, but can come across as a surprise when testing your IPv6 setup on the same host instead of from a remote client.

The preference can be controlled with [`/etc/gai.conf`][networking-gai], and appears was configured this way based on [the assumption that IPv6 ULA would never be used with NAT][networking-gai-blog]. It should only affect the destination resolved for outgoing connections, which for IPv6 ULA should only really affect connections between your containers / host. In future [IPv6 ULA may also be prioritized][networking-gai-rfc].
///

[docker-subnets]: https://straz.to/2021-09-08-docker-address-pools/#what-are-the-default-address-pools-when-no-configuration-is-given-vanilla-pools
[sender-score]: https://senderscore.org/assess/get-your-score/
[gh-issue-1438-spf]: https://github.com/docker-mailserver/docker-mailserver/issues/1438
[gh-issue-3057-bounce]: https://github.com/docker-mailserver/docker-mailserver/pull/3057#issuecomment-1416700046
[wikipedia-openrelay]: https://en.wikipedia.org/wiki/Open_mail_relay

[docs-compat]: ../debugging.md#compatibility
[docker-release-27]: https://docs.docker.com/engine/release-notes/27/#270
[docker-release-28]: https://docs.docker.com/engine/release-notes/28/#2800
[docker-docs-port-publishing-v6-to-v4]: https://docs.docker.com/engine/network/port-publishing/
[docker-docs-gateway-modes]: https://docs.docker.com/engine/network/port-publishing/#gateway-modes

[gh-pull-3244-proxy]: https://github.com/docker-mailserver/docker-mailserver/pull/3244#issuecomment-1603436809
[docker-docs-enable-ipv6]: https://docs.docker.com/engine/daemon/ipv6/
[docker-docs-ipv6-create-custom]: https://docs.docker.com/engine/daemon/ipv6/#create-an-ipv6-network
[docker-docs-ipv6-create-default]: https://docs.docker.com/engine/daemon/ipv6/#use-ipv6-for-the-default-bridge-network
[docker-docs-ipv6-supernets]: https://docs.docker.com/engine/daemon/ipv6/#dynamic-ipv6-subnet-allocation
[docker-docs-network-external]: https://docs.docker.com/reference/compose-file/networks/#name
[docker-docs-network-compose-default]: https://docs.docker.com/compose/how-tos/networking/#configure-the-default-network
[docker-docs-network-bridge-legacy]: https://docs.docker.com/engine/network/drivers/bridge/#use-the-default-bridge-network

[wikipedia-ipv6-reserved]: https://en.wikipedia.org/wiki/IPv6_address#Documentation
[wikipedia-ipv4-private]: https://en.wikipedia.org/wiki/Private_network#Private_IPv4_addresses
[wikipedia-ipv6-ula]: https://en.wikipedia.org/wiki/Unique_local_address
[wikipedia-ipv6-gua]: https://en.wikipedia.org/wiki/IPv6#Global_addressing
[gh-pull-3244-gua]: https://github.com/docker-mailserver/docker-mailserver/pull/3244#issuecomment-1528984894

[networking-gai]: https://linux.die.net/man/5/gai.conf
[networking-gai-blog]: https://thomas-leister.de/en/lxd-prefer-ipv6-outgoing/
[networking-gai-rfc]:https://datatracker.ietf.org/doc/html/draft-ietf-v6ops-ula
