#!/bin/bash
set -ex -o pipefail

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

# Keep Mermaid's major version in sync with the Zensical theme.
MERMAID_VERSION='12.4.1'
MERMAID_SHA256='9b5293fd4b93ee841010d1089147c585d2a29a7f9605070d2a0d8d3c32f90820'
MERMAID_LICENSE_SHA256='ec9fb67dcb25eccc416ed56e1aab819222c805a2a4bfe4cb19e7556bf2ffde80'
MERMAID_TMP="$(mktemp -d)"
trap 'rm -rf -- "${MERMAID_TMP}"' EXIT

curl -fsSL "https://registry.npmjs.org/mermaid/-/mermaid-${MERMAID_VERSION}.tgz" -o "${MERMAID_TMP}/mermaid.tgz"
tar -xzOf "${MERMAID_TMP}/mermaid.tgz" 'package/dist/mermaid.min.js' >"${MERMAID_TMP}/mermaid.min.js"
tar -xzOf "${MERMAID_TMP}/mermaid.tgz" 'package/LICENSE' >"${MERMAID_TMP}/mermaid.LICENSE"
sha256sum --check <<EOF
${MERMAID_SHA256}  ${MERMAID_TMP}/mermaid.min.js
${MERMAID_LICENSE_SHA256}  ${MERMAID_TMP}/mermaid.LICENSE
EOF
mv -- "${MERMAID_TMP}/mermaid.min.js" "${MERMAID_TMP}/mermaid.LICENSE" 'site/assets/javascripts/'
