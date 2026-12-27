---
title: 'Tutorials | Docker Build'
---

## Extending the official image

To add a package or a file to DMS you do not need to build from source. Compose can build an image on top of an official release with [`dockerfile_inline`][docker-docs::dockerfile-inline] (_Docker Compose `v2.17` or newer_). This adds PostgreSQL lookup tables to Postfix:

```yaml title="compose.yaml"
services:
  mailserver:
    environment:
      - DMS_FQDN=mail.example.com
    # The name for the image that is built locally
    image: local/docker-mailserver:latest
    pull_policy: build
    build:
      dockerfile_inline: |
        FROM ghcr.io/docker-mailserver/docker-mailserver:latest
        RUN apt-get update && apt-get install -y --no-install-recommends postfix-pgsql && rm -rf /var/lib/apt/lists/*
```

Then add your volumes and settings to the service as usual. To update to a newer release, rebuild with `docker compose build --pull --no-cache` and run `docker compose up -d`.

## Building your own Docker image

### Submodules

You'll need to retrieve the git submodules prior to building your own Docker image. From within your copy of the git repo run the following to retrieve the submodules and build the Docker image:

```sh
git submodule update --init --recursive
docker build --file Containerfile --tag <YOUR CUSTOM IMAGE NAME> .
```

Or, you can clone and retrieve the submodules in one command:

```sh
git clone --recurse-submodules https://github.com/docker-mailserver/docker-mailserver
```

### Containerfile

Docker only finds a file named `Dockerfile` by itself, so `--file` is required. With Compose, set `dockerfile: Containerfile` under `build`. Podman finds the `Containerfile` without the option.

With Podman, version 5.6 or newer is required (_with Buildah, 1.41 or newer_), because older versions do not support `COPY --link`, which the `Containerfile` uses. Buildah and Podman cannot build the image with `--isolation chroot`.

### About Docker

#### Minimum supported version

We make use of build features that require a recent version of Docker. v23.0 or newer is advised, but earlier releases may work.

- To get the latest version for your distribution, please have a look at [the official installation documentation for Docker](https://docs.docker.com/engine/install/).
- If you are using a version of Docker prior to v23.0, you will need to enable BuildKit via the ENV [`DOCKER_BUILDKIT=1`](https://docs.docker.com/build/buildkit/#getting-started).

#### Build Arguments (Optional)

The `Containerfile` includes several build [`ARG`][docker-docs::builder-arg] instructions that can be configured:

- `DOVECOT_COMMUNITY_REPO`: Install Dovecot from the community repo instead of from Debian (default = 0) 
- `DMS_RELEASE`: The image version (default = edge)
- `VCS_REVISION`: The git commit hash used for the build (default = unknown)

/// note

- `DMS_RELEASE` (_when not `edge`_) will be used to check for updates from our GH releases page at runtime due to the default feature [`DMS_ENABLE_UPDATE_CHECK=1`][docs::env-update-check].
- Both `DMS_RELEASE` and `VCS_REVISION` are also used with `opencontainers` metadata [`LABEL`][docker-docs::builder-label] instructions.
///

[docs::env-update-check]: https://docker-mailserver.github.io/docker-mailserver/latest/config/environment/#dms_enable_update_check
[docker-docs::dockerfile-inline]: https://docs.docker.com/reference/compose-file/build/#dockerfile_inline
[docker-docs::builder-arg]: https://docs.docker.com/reference/dockerfile/#using-arg-variables
[docker-docs::builder-label]: https://docs.docker.com/reference/dockerfile/#label
