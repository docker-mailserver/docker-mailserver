---
title: 'Custom User Changes & Patches | Scripting'
---

If you'd like to change, patch or alter files or behavior of DMS, you can use a script.

Create a `docker-data/dms/config/` directory and add the `user-patches.sh` file to it.

``` sh
# 1. Either create the docker-data/dms/config/ directory yourself
#    or let docker-mailserver create it on initial startup
/tmp $ mkdir -p docker-data/dms/config/ && cd docker-data/dms/config/

# 2. Create the user-patches.sh file and edit it
/tmp/docker-data/dms/config $ touch user-patches.sh
/tmp/docker-data/dms/config $ nano user-patches.sh
```

The contents could look like this:

``` sh
#!/bin/bash

cat >/etc/amavis/conf.d/50-user << "END"
use strict;

$undecipherable_subject_tag = undef;
$admin_maps_by_ccat{+CC_UNCHECKED} =  undef;

#------------ Do not modify anything below this line -------------
1;  # ensure a defined return
END

```

And you're done. The user patches script runs right before starting daemons. That means, all the other configuration is in place, so the script can make final adjustments.

/// note | When does the script run?

The script runs when a new container starts. It does not run again when an existing container is restarted (_eg: `docker compose restart`_), as the changes it made are still present in the container. After editing the script, recreate the container with `docker compose up -d --force-recreate`.
///

## Embedded in `compose.yaml`

With [Compose `configs`][docs::compose-configs], the script can be part of your `compose.yaml` instead of a separate file. This example can be used as is:

```yaml title="compose.yaml"
services:
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    environment:
      - DMS_FQDN=mail.example.com
      # Without TLS, only for testing:
      - DMS_SSL_TYPE=none
    configs:
      - source: dms-accounts
        target: /tmp/docker-mailserver/postfix-accounts.cf
      - source: user-patches
        target: /tmp/docker-mailserver/user-patches.sh

configs:
  dms-accounts:
    # DMS needs at least one account. The password of this example account is `secret`
    content: |
      user@example.com|{SHA512-CRYPT}$$6$$sbgFRCmQ.KWS5ryb$$EsWrlYosiadgdUOxCBHY0DQ3qFbeudDhNMqHs6jZt.8gmxUwiLVy738knqkHD4zj4amkb296HFqQ3yDq4UXt8.
  user-patches:
    content: |
      #!/bin/bash
      # `$$` is a literal `$` in `compose.yaml`
      postconf 'smtpd_banner = $$myhostname ESMTP'
```

[docs::compose-configs]: ../optional-config.md#configs-compose

/// note
///
Many "patches" can already be done with the Docker Compose-/Stack-file. Adding hostnames to `/etc/hosts` is done with the `#!yaml extra_hosts:` section, `sysctl` commands can be managed with the `#!yaml sysctls:` section, etc.

/// tip | Patching the supervisord configuration

If the script modifies any supervisord configuration, run `supervisorctl update` or `supervisorctl reload` at the end of it.
///
