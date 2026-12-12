#!/bin/bash
set -ex

# PWD should be at the project docs/ folder.
# `--user` is required for build output file ownership to match the CI user,
#  instead of the internal root user of the container.
# `build --strict` fails the build on warnings.
docker run \
  --rm \
  --quiet \
  --user "$(id -u):$(id -g)" \
  --volume "./:/docs" \
  --name "build-docs" \
  docker.io/zensical/zensical:0.1.6 build --strict

# The site uses the DMS favicon instead.
rm 'site/assets/images/favicon.png'
