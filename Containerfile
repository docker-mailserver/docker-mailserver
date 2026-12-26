# syntax=docker.io/docker/dockerfile:1

# This Containerfile provides three stages:
# - stage-base:  installs all packages and third-party software
# - stage-main:  adjusts the installed software for DMS and adds `rootfs/`
# - stage-final: sets the runtime configuration (ENV, EXPOSE, ENTRYPOINT, CMD) and the image labels
#
# Only instructions of the OCI image specification are used (no `SHELL`, no `HEALTHCHECK`), so every OCI
# compliant builder (Docker, Podman, Buildah, ...) builds the image without warnings (except Buildah and Podman
# with `--isolation chroot`, which cannot run heredocs that start with a shebang). Without `SHELL`,
# `RUN` uses `/bin/sh`: heredocs start with `set -e`, and those that need Bash start with a shebang.

ARG DEBIAN_FRONTEND=noninteractive
ARG DOVECOT_COMMUNITY_REPO=0

#
# base stage installs all packages
#
# Each step deletes the package lists and documentation it added, otherwise they stay in its layer.
#

FROM docker.io/debian:13-slim AS stage-base

ARG DEBIAN_FRONTEND

# Hadolint does not read the shebang of heredocs and does not see `pipefail` in them (DL4006). `ARG` resets the shell:
# hadolint shell=/bin/bash

# -----------------------------------------------
# --- System ------------------------------------
# -----------------------------------------------

RUN <<EOF
#!/bin/bash
  set -eE -u -o pipefail
  shopt -s inherit_errexit

  apt-get -y update
  apt-get -y upgrade

  EARLY_PACKAGES=(
    # Avoid logging unnecessary warnings:
    apt-utils
    # Required to ensure correct `clamav` ownership (for the associated `COPY` below):
    adduser
    # Required to support adding third-party repos (/etc/apt/sources.list.d) as alternative package sources (eg: Dovecot CE and Rspamd):
    apt-transport-https ca-certificates curl gnupg
    # Avoid problems with SA / Amavis (https://github.com/docker-mailserver/docker-mailserver/pull/3403#pullrequestreview-1596689953):
    systemd-standalone-sysusers
  )
  apt-get -y install --no-install-recommends "${EARLY_PACKAGES[@]}" 2>/dev/null

  # Ensure ownership is assigned to the `clamav` user/group (sync to the UID 200 ownership from the `COPY` instruction below):
  # When the `clamav` package is later installed it will use this UID instead (otherwise value assigned would vary when modifying the package list).
  # https://github.com/docker-mailserver/docker-mailserver/issues/2942#issuecomment-1383512079
  adduser --quiet --system --group --disabled-password --home /var/lib/clamav --no-create-home --uid 200 clamav

  rm -rf /usr/share/doc/* /usr/share/locale/* /usr/share/man/* /var/lib/apt/lists/*
EOF

# -----------------------------------------------
# --- Third-Party Commands ----------------------
# -----------------------------------------------

# hadolint ignore=DL4006
RUN <<EOF
#!/bin/bash
  set -eE -u -o pipefail
  shopt -s inherit_errexit

  # `*.tar.gz` releases tend to forget to reset UID/GID ownership when archiving. When extracting
  # with `tar` as `root` the archived UID/GID is kept, unless using `--no-same-owner`. Likewise,
  # when the binary is in a nested location the full archived path must be provided, and
  # `--strip-components` to extract the file to the target directory. Doing this avoids the need
  # for (`mv` + `rm`) or (`--to-stdout` + `chmod +x`)

  ARCH_DPKG=$(dpkg --print-architecture)
  JAQ_VERSION='v3.1.2'
  STEP_CLI_VERSION='0.31.0'
  # To update a version, also change its checksums:
  case "${ARCH_DPKG}" in
    ( 'amd64' )
      JAQ_SHA256='df94e0ce3658897a5677958417347e1109f91f72b9f75b8fe8f028a70c90b766'
      STEP_CLI_SHA256='82d0a949228b2907ce9550a846cd4b330cfb25ea3617b83ce8b1506f73673272'
      ;;
    ( 'arm64' )
      JAQ_SHA256='1aa1b9c0a3b73f016f6a8d407fa21a89174d01a8e4b9df449eaad49603426734'
      STEP_CLI_SHA256='0f47f2722b495f2611462661ce530a3ad504cc5cd9648249fef074252fc507f0'
      ;;
    ( * )
      echo "ERROR: Unsupported arch: '${ARCH_DPKG}'" >&2
      exit 1
      ;;
  esac

  curl --retry 5 --retry-all-errors -sSfL -o /usr/local/bin/jaq \
    "https://github.com/01mf02/jaq/releases/download/${JAQ_VERSION}/jaq-$(uname --machine)-unknown-linux-gnu"
  echo "${JAQ_SHA256}  /usr/local/bin/jaq" | sha256sum --check --quiet
  chmod +x /usr/local/bin/jaq

  curl --retry 5 --retry-all-errors -sSfL -o /tmp/step-cli.deb \
    "https://github.com/smallstep/cli/releases/download/v${STEP_CLI_VERSION}/step-cli_${ARCH_DPKG}.deb"
  echo "${STEP_CLI_SHA256}  /tmp/step-cli.deb" | sha256sum --check --quiet
  dpkg -i /tmp/step-cli.deb
  rm /tmp/step-cli.deb
EOF

# -----------------------------------------------
# --- Packages ----------------------------------
# -----------------------------------------------

RUN <<EOF
#!/bin/bash
  set -eE -u -o pipefail
  shopt -s inherit_errexit

  ANTI_VIRUS_SPAM_PACKAGES=(
    clamav clamav-daemon
    # spamassassin is used only with amavisd-new
    amavisd-new spamassassin
  )

  # predominantly for Amavis support
  CODECS_PACKAGES=(
    altermime arj bzip2
    cabextract cpio file
    gzip lhasa lz4
    lrzip lzop nomarch
    p7zip-full pax rpm2cpio
    unrar-free unzip xz-utils
  )

  MISCELLANEOUS_PACKAGES=(
    binutils bsd-mailx
    dbconfig-no-thanks dumb-init iproute2
    libdate-manip-perl libldap-common libmail-spf-perl libnet-dns-perl
    locales logwatch netcat-openbsd
    nftables # primarily for Fail2Ban
    swaks perl-doc # required for `swaks --help` to work
    rsyslog supervisor
    # provides the default "snakeoil" cert for Dovecot and Postfix, Debian's `dovecot-core`
    # depends on it but the Dovecot CE package does not:
    ssl-cert
    uuid # used for file-locking
    whois
  )

  POSTFIX_PACKAGES=(
    pflogsumm postgrey postfix postfix-ldap postfix-mta-sts-resolver
    postfix-pcre postfix-policyd-spf-python postsrsd
  )

  MAIL_PROGRAMS_PACKAGES=(
    opendkim opendkim-tools
    opendmarc libsasl2-modules sasl2-bin
  )

  # These packages support community contributed features.
  # If they cause too much maintenance burden in future, they are liable for removal.
  COMMUNITY_PACKAGES=(
    fetchmail getmail6
  )

  # `bind9-dnsutils` provides the `dig` command
  # `iputils-ping` provides the `ping` command
  DEBUG_PACKAGES=(
    bind9-dnsutils iputils-ping less nano
  )

  apt-get -y update
  apt-get -y install --no-install-recommends \
    "${ANTI_VIRUS_SPAM_PACKAGES[@]}" \
    "${CODECS_PACKAGES[@]}" \
    "${MISCELLANEOUS_PACKAGES[@]}" \
    "${POSTFIX_PACKAGES[@]}" \
    "${MAIL_PROGRAMS_PACKAGES[@]}" \
    "${DEBUG_PACKAGES[@]}" \
    "${COMMUNITY_PACKAGES[@]}"

  # Delete sensitive files (secrets)
  rm /etc/postsrsd.secret

  # Delete the default logwatch cronjob
  rm /etc/cron.daily/00logwatch

  # Irrelevant config for DMS:
  # Creating a separate syslog socket was necessary as Debian configured
  # Postfix to run via chroot jail (DMS avoids that intentionally).
  rm /etc/rsyslog.d/postfix.conf

  update-locale
  rm -rf /usr/share/doc/* /usr/share/locale/* /usr/share/man/* /var/lib/apt/lists/*
EOF

# -----------------------------------------------
# --- Dovecot -----------------------------------
# -----------------------------------------------

ARG DOVECOT_COMMUNITY_REPO

# hadolint shell=/bin/bash
# hadolint ignore=DL4006
RUN <<EOF
#!/bin/bash
  set -eE -u -o pipefail
  shopt -s inherit_errexit

  DOVECOT_PACKAGES=(
    dovecot-core
    dovecot-lmtpd
    dovecot-imapd
    dovecot-pop3d
    dovecot-sieve
    dovecot-managesieved
    dovecot-ldap
    dovecot-flatcurve

    # Additional Dovecot packages for supporting the DMS community (docs-only guide contributions)
    dovecot-auth-lua
    dovecot-solr
  )

  # NOTE: (Opt-in via ENV) Change repo source for dovecot packages
  #       to a third-party repo maintained by Dovecot.
  # NOTE: Arch restriction required because AMD64 / x86_64 is the
  #       only arch supported from the Dovecot CE repo.
  # Repo: https://repo.dovecot.org/ce-2.4-latest/debian/trixie/dists/trixie/main/
  # Docs: https://repo.dovecot.org/#debian
  if [[ ${DOVECOT_COMMUNITY_REPO} -eq 1 ]] && [[ $(uname --machine) == 'x86_64' ]]; then
    curl -fsSL https://repo.dovecot.org/DOVECOT-REPO-GPG-2.4 \
      | gpg --dearmor > /usr/share/keyrings/upstream-dovecot.gpg
    cat >/etc/apt/sources.list.d/upstream-dovecot.sources <<SOURCES
Types: deb
URIs: https://repo.dovecot.org/ce-2.4-latest/debian/trixie
Suites: trixie
Components: main
Signed-By: /usr/share/keyrings/upstream-dovecot.gpg
SOURCES

    # This repo instead provides `dovecot-auth-lua` as a transitional package to `dovecot-lua`,
    # thus this extra package is required to retain lua support:
    DOVECOT_PACKAGES+=(dovecot-lua)
  fi

  apt-get -y update
  apt-get -y install --no-install-recommends "${DOVECOT_PACKAGES[@]}"

  # DMS ships its own Dovecot config (`rootfs/etc/dovecot/`, copied below) that does not depend on the
  # layout of Debian's or the Dovecot CE packages. This includes FTS (flatcurve) being disabled by default.
  rm -rf /etc/dovecot/dovecot.conf /etc/dovecot/conf.d

  rm -rf /usr/share/doc/* /usr/share/locale/* /usr/share/man/* /var/lib/apt/lists/*
EOF

# -----------------------------------------------
# --- Rspamd ------------------------------------
# -----------------------------------------------

# DMS only supports the Rspamd package built by the Rspamd project (AMD64 + ARM64),
# as the version in Debian stable is a major version behind.
#
# The release is pinned: The package index of the Rspamd APT repo only lists the newest
# release, so the `.deb` of the pinned release is downloaded from the repo's pool instead
# and verified. The apt repo is not added, so an upgrade of the system packages never
# replaces Rspamd. To update Rspamd, change the version and both checksums.
#
# https://rspamd.com/apt-stable/pool/main/r/rspamd/
# https://rspamd.com/downloads.html#debian-and-ubuntu-linux
# hadolint ignore=DL3015,DL4006
RUN <<EOF
#!/bin/bash
  set -eE -u -o pipefail
  shopt -s inherit_errexit

  RSPAMD_VERSION="4.3.4-1~861c9d4~trixie"
  RSPAMD_ARCH=$(dpkg --print-architecture)
  case "${RSPAMD_ARCH}" in
    ( 'amd64' ) RSPAMD_SHA256='98c38b827cf39bc9d51bd9744a79a8048d11493444cf153b6edd2564b60805bc' ;;
    ( 'arm64' ) RSPAMD_SHA256='2ffd478f4333a2c9c0cbed4dfa334552bd99550c1afad984159b8b623b9c41ea' ;;
    ( * )
      echo "ERROR: Unsupported arch: '${RSPAMD_ARCH}'" >&2
      exit 1
      ;;
  esac

  RSPAMD_DEB="rspamd_${RSPAMD_VERSION}_${RSPAMD_ARCH}.deb"

  apt-get -y update
  curl -fsSLo "/tmp/${RSPAMD_DEB}" "https://rspamd.com/apt-stable/pool/main/r/rspamd/${RSPAMD_DEB}"
  echo "${RSPAMD_SHA256}  /tmp/${RSPAMD_DEB}" | sha256sum --check --quiet
  apt-get -y install "/tmp/${RSPAMD_DEB}" valkey-server
  rm "/tmp/${RSPAMD_DEB}"

  rm -rf /usr/share/doc/* /usr/share/locale/* /usr/share/man/* /var/lib/apt/lists/*
EOF

# -----------------------------------------------
# --- Fail2Ban ----------------------------------
# -----------------------------------------------

# hadolint ignore=DL4006
RUN <<EOF
#!/bin/bash
  set -eE -u -o pipefail
  shopt -s inherit_errexit

  FAIL2BAN_VERSION=1.1.1
  # upstream1 was withdrawn (wrong install paths); use upstream2:
  # https://github.com/fail2ban/fail2ban/issues/4222
  FAIL2BAN_DEB_URL="https://github.com/fail2ban/fail2ban/releases/download/${FAIL2BAN_VERSION}/fail2ban_${FAIL2BAN_VERSION}-1.upstream2_all.deb"
  FAIL2BAN_DEB_ASC_URL="${FAIL2BAN_DEB_URL}.asc"
  FAIL2BAN_GPG_FINGERPRINT='8738 559E 26F6 71DF 9E2C  6D9E 683B F1BE BD0A 882C'
  FAIL2BAN_GPG_PUBLIC_KEY_ID='0x683BF1BEBD0A882C'
  FAIL2BAN_GPG_PUBLIC_KEY_SERVER='hkps://keyserver.ubuntu.com'

  # Dependencies (https://github.com/docker-mailserver/docker-mailserver/pull/3403#discussion_r1306581431):
  apt-get -y update
  apt-get -y install --no-install-recommends python3-pyinotify python3-dnspython python3-systemd

  gpg --keyserver "${FAIL2BAN_GPG_PUBLIC_KEY_SERVER}" --recv-keys "${FAIL2BAN_GPG_PUBLIC_KEY_ID}" 2>&1

  curl -fsSLo fail2ban.deb "${FAIL2BAN_DEB_URL}"
  curl -fsSLo fail2ban.deb.asc "${FAIL2BAN_DEB_ASC_URL}"

  FINGERPRINT=$(LANG=C gpg --verify fail2ban.deb.asc fail2ban.deb |& sed -n 's#Primary key fingerprint: \(.*\)#\1#p')

  if [[ -z ${FINGERPRINT} ]]; then
    echo 'ERROR: Invalid GPG signature!' >&2
    exit 1
  fi

  if [[ ${FINGERPRINT} != "${FAIL2BAN_GPG_FINGERPRINT}" ]]; then
    echo "ERROR: Wrong GPG fingerprint!" >&2
    exit 1
  fi

  dpkg -i fail2ban.deb 2>&1
  rm fail2ban.deb fail2ban.deb.asc

  rm -rf /usr/share/doc/* /usr/share/locale/* /usr/share/man/* /var/lib/apt/lists/*
EOF

#
# main stage adjusts the installed software for DMS and adds config and scripts
#

FROM stage-base AS stage-main

# hadolint shell=/bin/sh

# `sedfile` is used by the `RUN` instructions below
COPY --chmod=+x rootfs/usr/local/bin/sedfile /usr/local/bin/sedfile
COPY rootfs/usr/local/lib/dms/helpers/log.sh /usr/local/lib/dms/helpers/log.sh

# -----------------------------------------------
# --- ClamAV & FreshClam ------------------------
# -----------------------------------------------

# Copy over latest DB updates from official ClamAV image. This is better than running `freshclam`,
# which would require an extra memory of 500MB+ during an image build.
# When using `COPY --link`, the `--chown` option is only compatible with numeric ID values.
# hadolint ignore=DL3021
COPY --link --chown=200 --from=docker.io/clamav/clamav-debian:latest /var/lib/clamav /var/lib/clamav

RUN <<EOF
  set -e
  # `COPY --link --chown=200` has a bug when built by the buildx docker-container driver.
  # Restore ownership of parent dirs (Bug: https://github.com/moby/buildkit/issues/3912)
  chown root:root /var /var/lib

  chmod 644 /etc/clamav/freshclam.conf
  sedfile -i 's/Foreground false/Foreground true/g' /etc/clamav/clamd.conf
  mkdir /var/run/clamav
  chown -R clamav:root /var/run/clamav
  rm -rf /var/log/clamav/
EOF

# -----------------------------------------------
# --- Package Configuration ---------------------
# -----------------------------------------------

# DL4006: the only pipe is `echo | crontab`, `echo` cannot fail
# hadolint ignore=DL4006,SC2016
RUN <<EOF
  set -e

  # SpamAssassin: cron job, update hook and KAM channel key
  # ref: https://github.com/docker-mailserver/docker-mailserver/pull/3403#discussion_r1306282387
  echo 'CRON=1' >/etc/default/spamassassin
  sedfile -i -r 's/^\$INIT restart/supervisorctl restart amavis/g' /etc/spamassassin/sa-update-hooks.d/amavisd-new
  mkdir /etc/spamassassin/kam/
  curl --retry 5 --retry-all-errors -sSfLo /etc/spamassassin/kam/kam.sa-channels.mcgrail.com.key https://mcgrail.com/downloads/kam.sa-channels.mcgrail.com.key

  # Postgrey: run directory and client whitelist
  mkdir /var/run/postgrey
  chown postgrey:postgrey /var/run/postgrey
  curl --retry 5 --retry-all-errors -sSfLo /etc/postgrey/whitelist_clients https://raw.githubusercontent.com/schweikert/postgrey/master/postgrey_whitelist_clients

  # Amavis: enable the `bypass` settings of the content filter mode
  sedfile -i -r 's/#(@|   \\%)bypass/\1bypass/g' /etc/amavis/conf.d/15-content_filter_mode

  # Users and groups
  # add users clamav and amavis to each others group
  adduser clamav amavis
  adduser amavis clamav
  # no syslog user in Debian compared to Ubuntu
  adduser --system syslog
  adduser vmail --system --uid 5000 --group

  # Amavis: delete old quarantined virus mails (see `DMS_VIRUSMAILS_DELETE_DELAY`)
  echo "0 4 * * * /usr/local/bin/virus-wiper" | crontab -

  # postfix-mta-sts-daemon: run directory
  mkdir /var/run/mta-sts
  chown -R _mta-sts:root /var/run/mta-sts

  # Postfix: remove invalid URL from SPF message (https://bugs.launchpad.net/spf-engine/+bug/1896912)
  echo 'Reason_Message = Message {rejectdefer} due to: {spf}.' >>/etc/postfix-policyd-spf-python/policyd-spf.conf
  : >/etc/aliases

  # Fetchmail: start the daemon and provide its run directory
  sedfile -i 's/START_DAEMON=no/START_DAEMON=yes/g' /etc/default/fetchmail
  mkdir /var/run/fetchmail
  chown fetchmail /var/run/fetchmail
EOF

# -----------------------------------------------
# --- Logs --------------------------------------
# -----------------------------------------------

RUN <<EOF
  set -e

  # The logs of all services live in `/var/log/mail/`
  ln -s  /var/log/mail/mail.log     /var/log/mail.log
  ln -sf /var/log/mail/fail2ban.log /var/log/fail2ban.log

  sedfile -i -r "/^#?compress/c\compress\ncopytruncate" /etc/logrotate.conf
  mkdir /var/log/mail
  chown syslog:root /var/log/mail
  touch /var/log/mail/clamav.log
  chown -R clamav:root /var/log/mail/clamav.log
  touch /var/log/mail/freshclam.log
  chown -R clamav:root /var/log/mail/freshclam.log
  sedfile -i -r 's|/var/log/mail|/var/log/mail/mail|g' /etc/rsyslog.conf
  sedfile -i -r 's|;auth,authpriv.none|;mail.none;mail.error;auth,authpriv.none|g' /etc/rsyslog.conf
  sedfile -i -r 's|LogFile /var/log/clamav/|LogFile /var/log/mail/|g' /etc/clamav/clamd.conf
  sedfile -i -r 's|UpdateLogFile /var/log/clamav/|UpdateLogFile /var/log/mail/|g' /etc/clamav/freshclam.conf
  sedfile -i -r 's|/var/log/clamav|/var/log/mail|g' /etc/logrotate.d/clamav-daemon
  sedfile -i -r 's|invoke-rc.d.*|/usr/bin/supervisorctl signal hup clamav >/dev/null \|\| true|g' /etc/logrotate.d/clamav-daemon
  sedfile -i -r 's|/var/log/clamav|/var/log/mail|g' /etc/logrotate.d/clamav-freshclam
  sedfile -i -r '/postrotate/,/endscript/d' /etc/logrotate.d/clamav-freshclam
  sedfile -i -r 's|/var/log/mail|/var/log/mail/mail|g' /etc/logrotate.d/rsyslog
  sedfile -i -r '/\/var\/log\/mail\/mail.log/d' /etc/logrotate.d/rsyslog
  sedfile -i    's|^/var/log/fail2ban.log {$|/var/log/mail/fail2ban.log {|' /etc/logrotate.d/fail2ban
  # prevent syslog logrotate warnings
  sedfile -i -e 's/\(printerror "could not determine current runlevel"\)/#\1/' /usr/sbin/invoke-rc.d
  sedfile -i -e 's/^\(POLICYHELPER=\).*/\1/' /usr/sbin/invoke-rc.d
  # prevent syslog warning about imklog permissions
  sedfile -i -e 's/^module(load=\"imklog\")/#module(load=\"imklog\")/' /etc/rsyslog.conf
  # this change is for our alternative process manager rather than part of
  # a fix related to the change preceding it.
  printf '\n%s\n' '/usr/bin/supervisorctl signal hup rsyslog >/dev/null' >>/usr/lib/rsyslog/rsyslog-rotate
EOF

# `pidproxy` (used for Postfix) checks only every 5 seconds whether its child exited, which outlasts `startsecs`:
RUN sedfile -i 's/time.sleep(5)/time.sleep(0.2)/' /usr/lib/python3/dist-packages/supervisor/pidproxy.py

# -----------------------------------------------
# --- Configuration -----------------------------
# -----------------------------------------------

# `rootfs/` mirrors the filesystem of the container: every file is copied to the same path it has in the image (minus the `rootfs/` prefix).
# It is copied after the `RUN` instructions above, which only modify files shipped by the packages.
#
# DMS owns the complete Dovecot config (`stage-base` removed the one packaged by Debian / Dovecot CE):
# - `features/` holds the optional parts that are available. Startup copies the enabled ones to `features.d/`, which is empty until then.
# - `dovecot.conf` includes `features.d/*.conf` first and `conf.d/*.conf` afterwards, so user supplied files in `conf.d/` can override the features.
# - `masterdb` is the (empty) passdb of Dovecot master users, it is always included by `dovecot.conf`.
COPY rootfs/etc/ /etc/
RUN <<EOF
  set -e
  mkdir /etc/dovecot/conf.d /etc/dovecot/features.d
  install --mode 640 --owner dovecot --group dovecot /dev/null /etc/dovecot/masterdb
  chmod 0 /etc/cron.d/dovecot-purge.disabled
  chmod 644 /etc/amavis/conf.d/*
EOF

# -----------------------------------------------
# --- Scripts -----------------------------------
# -----------------------------------------------

# `rootfs/usr/local/bin/` holds the commands (in `PATH`), `rootfs/usr/local/lib/dms/` holds everything they and the startup sequence `source`.
COPY --chmod=755 rootfs/usr/local/ /usr/local/

#
# final stage focuses only on image config
#

FROM stage-main AS stage-final
ARG DMS_RELEASE=edge
ARG VCS_REVISION=unknown

WORKDIR /
EXPOSE 25 587 143 465 993 110 995 4190
ENTRYPOINT ["/usr/bin/dumb-init", "--"]
CMD ["supervisord", "-c", "/etc/supervisor/supervisord.conf"]

# These ENVs are referenced in the supervisor configs `rootfs/etc/supervisor/conf.d/dms-services.conf` (Postgrey, Fetchmail)
# and `rootfs/etc/supervisor/conf.d/saslauth.conf` (SASLAuthd) and must be present when supervisord starts. Introduced by PR:
# https://github.com/docker-mailserver/docker-mailserver/pull/676
# The defaults of the Postgrey and Fetchmail ENVs are also set in `rootfs/usr/local/lib/dms/startup/variables-stack.sh`.
ENV DMS_FETCHMAIL_POLL=300
ENV DMS_POSTGREY_AUTO_WHITELIST_CLIENTS=5
ENV DMS_POSTGREY_DELAY=300
ENV DMS_POSTGREY_MAX_AGE=35
ENV DMS_POSTGREY_TEXT="Delayed by Postgrey"
ENV DMS_SASLAUTHD_MECH_OPTIONS=""

# Add metadata to image:
LABEL org.opencontainers.image.title="docker-mailserver"
LABEL org.opencontainers.image.vendor="The Docker Mailserver Organization"
LABEL org.opencontainers.image.authors="The Docker Mailserver Organization on GitHub"
LABEL org.opencontainers.image.licenses="MIT"
LABEL org.opencontainers.image.description="A production-ready fullstack but simple containerized mail server that uses only configuration files, no SQL database."
LABEL org.opencontainers.image.url="https://github.com/docker-mailserver"
LABEL org.opencontainers.image.documentation="https://github.com/docker-mailserver/docker-mailserver/blob/master/README.md"
LABEL org.opencontainers.image.source="https://github.com/docker-mailserver/docker-mailserver"
# ARG invalidates cache when it is used by a layer (implicitly affects RUN)
# Thus to maximize cache, keep these lines last:
LABEL org.opencontainers.image.revision=${VCS_REVISION}
LABEL org.opencontainers.image.version=${DMS_RELEASE}
ENV DMS_RELEASE=${DMS_RELEASE}
