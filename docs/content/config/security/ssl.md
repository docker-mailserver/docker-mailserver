---
title: 'Security | TLS (aka SSL)'
---

[`DMS_SSL_TYPE`][docs-env::ssl-type] is required. There are multiple options to enable SSL:

- Using [letsencrypt](#lets-encrypt-recommended) (recommended)
- Using [Caddy](#caddy)
- Using [Traefik](#traefik)
- Using [self-signed certificates](#self-signed-certificates)
- Using [your own certificates](#bring-your-own-certificates)

After installation, you can test your setup with:

- [`checktls.com`](https://www.checktls.com/TestReceiver)
- [`testssl.sh`](https://github.com/testssl/testssl.sh)

/// info | Scores are a guide, not a goal

Scanners rate against generic criteria, so a better score may only mean that fewer clients and servers can connect securely. Use a finding to learn what might be insecure, then decide if it applies to your setup. By default DMS offers TLS 1.2 and 1.3, with [only AEAD cipher suites with forward secrecy](#cipher-suite-support-by-dms_tls_level).

If you want to require TLS 1.3 nevertheless, set [`DMS_TLS_LEVEL=hyper-modern`][docs-env::tls-level]. This also applies to port 25 in both directions, where TLS is optional: mail exchanged with a server that does not support TLS 1.3 may then be transferred unencrypted, rather than with TLS 1.2.
///

/// warning | Exposure of DNS labels through Certificate Transparency

All public Certificate Authorities (CAs) are required to log certificates they issue publicly via [Certificate Transparency][certificate-transparency]. This helps to better establish trust.

When using a public CA for certificates used in private networks, be aware that the associated DNS labels in the certificate are logged publicly and [easily searchable][ct-search]. These logs are _append only_, you **cannot** redact this information.

You could use a [wildcard certificate][wildcard-cert]. This avoids accidentally leaking information to the internet, but keep in mind the [potential security risks][security::wildcard-cert] of wildcard certs.
///

## The FQDN

An [FQDN](https://en.wikipedia.org/wiki/Fully_qualified_domain_name) (_Fully Qualified Domain Name_) such as `mail.example.com` is required for DMS to function correctly, especially for looking up the correct SSL certificate to use.

- `mail.example.com` will still use `user@example.com` as the mail address. You do not need a bare domain for that.
- We usually discourage assigning a bare domain (_When your DNS MX record does not point to a subdomain_) to represent DMS. However, an FQDN of [just `example.com` is also supported][docs-faq-baredomain].
- DMS only needs a certificate for its own FQDN, not for the domains of your mail addresses: point the MX record of each mail domain to that FQDN. A certificate that covers several domains is discouraged, as it has no benefit for mail delivery.
- DMS takes the FQDN from the environment variable [`DMS_FQDN`](../environment.md#dms_fqdn).
- Wildcard certificates (eg: `*.example.com`) are supported for `DMS_SSL_TYPE=letsencrypt`. Your configured FQDN below may be `mail.example.com`, and your wildcard certificate provisioned to `/etc/letsencrypt/live/example.com` which will be checked as a fallback FQDN by DMS.

/// example | Setting the FQDN correctly

Change `mail.example.com` below to your own FQDN.

```sh
# CLI:
docker run --env DMS_FQDN=mail.example.com
```

or

```yaml
# compose.yaml
services:
  mailserver:
    environment:
      - DMS_FQDN=mail.example.com
```
///

## Provisioning methods

### Let's Encrypt (Recommended)

To enable _Let's Encrypt_ for DMS, you have to:

1. Get your certificate using the _Let's Encrypt_ client [Certbot][certbot::github].
2. For your DMS container:

    - Add the environment variable `DMS_SSL_TYPE=letsencrypt`.
    - Mount [your local `letsencrypt` folder][certbot::certs-storage] as a volume to `/etc/letsencrypt`.

You don't have to do anything else. Enjoy!

/// note

`/etc/letsencrypt/live` stores provisioned certificates in individual folders named by their FQDN.

Make sure that the entire folder is mounted to DMS as there are typically symlinks from `/etc/letsencrypt/live/mail.example.com` to `/etc/letsencrypt/archive`.
///

/// example

Add these additions to the `mailserver` service in your [`compose.yaml`][github-file-compose]:

```yaml
services:
  mailserver:
    environment:
      - DMS_FQDN=mail.example.com
      - DMS_SSL_TYPE=letsencrypt
    volumes:
      - /etc/letsencrypt:/etc/letsencrypt
```
///

#### Example using Docker for _Let's Encrypt_ { data-toc-label='Certbot with Docker' }

Certbot provisions certificates to `/etc/letsencrypt`. Add a volume to store these, so that they can later be accessed by DMS container. You may also want to persist Certbot [logs][certbot::log-rotation], just in case you need to troubleshoot.

1. Getting a certificate is this simple! (_Referencing: [Certbot docker instructions][certbot::docker] and [`certonly --standalone` mode][certbot::standalone]_):

    ```sh
    # Requires access to port 80 from the internet, adjust your firewall if needed.
    docker run --rm -it \
      -v "${PWD}/docker-data/certbot/certs/:/etc/letsencrypt/" \
      -v "${PWD}/docker-data/certbot/logs/:/var/log/letsencrypt/" \
      -p 80:80 \
      certbot/certbot certonly --standalone -d mail.example.com
    ```

2. Add a volume for DMS that maps the _local `certbot/certs/` folder_ to the container path `/etc/letsencrypt/`.

    /// example

    Add these additions to the `mailserver` service in your [`compose.yaml`][github-file-compose]:

    ```yaml
    services:
      mailserver:
        environment:
          - DMS_FQDN=mail.example.com
          - DMS_SSL_TYPE=letsencrypt
        volumes:
          - ./docker-data/certbot/certs/:/etc/letsencrypt
    ```
    ///

3. The certificate setup is complete, but remember _it will expire_. Consider automating renewals.

/// tip | Renewing Certificates

When running the above `certonly --standalone` snippet again, the existing certificate is renewed if it would expire within 30 days.

Alternatively, Certbot can look at all the certificates it manages, and only renew those nearing their expiry via the [`renew` command][certbot::renew]:

```sh
# This will need access to port 443 from the internet, adjust your firewall if needed.
docker run --rm -it \
  -v "${PWD}/docker-data/certbot/certs/:/etc/letsencrypt/" \
  -v "${PWD}/docker-data/certbot/logs/:/var/log/letsencrypt/" \
  -p 80:80 \
  -p 443:443 \
  certbot/certbot renew
```

This process can also be [automated via _cron_ or _systemd timers_][certbot::automated-renewal].
- [Example with a systemd timer][certbot::automated-renewal::example-systemd-timer]
///

/// note | Using a different ACME CA

Certbot does support [alternative certificate providers via the `--server`][certbot::custom-ca] option. In most cases you'll want to use the default _Let's Encrypt_.
///

#### Example using `certbot-dns-route53` { data-toc-label='certbot-dns-route53 with Docker' }

```yaml
services:
  certbot-route53-cron-renew: # can be run on a cron job or systemd timer
    image: certbot/dns-route53:latest
    command: renew --dns-route53
    volumes:
      - ./docker-data/certbot/certs/:/etc/letsencrypt/
      - ./docker-data/certbot/certs/:/var/log/letsencrypt/
    secrets:
      - aws-credentials

secrets:
  aws-credentials:
    file: ./aws.ini
```

Command for Cron or Systemd timer:

```bash
docker-compose up --rm certbot-route53-new
```

#### Example using `certbot-dns-cloudflare` with Docker { data-toc-label='certbot-dns-cloudflare with Docker' }

If you are unable get a certificate via the `HTTP-01` (port 80) or `TLS-ALPN-01` (port 443) [challenge types](https://letsencrypt.org/docs/challenge-types/), the `DNS-01` challenge can be useful (_this challenge can additionally issue wildcard certificates_). This guide shows how to use the `DNS-01` challenge with Cloudflare as your DNS provider.

Obtain a Cloudflare API token:

1. Login into your Cloudflare dashboard.
2. Navigate to the [API Tokens page](https://dash.cloudflare.com/profile/api-tokens).
3. Click "Create Token", and choose the `Edit zone DNS` template (_Certbot [requires the `ZONE:DNS:Edit` permission](https://certbot-dns-cloudflare.readthedocs.io/en/stable/#credentials)_).

    /// warning | Only include the necessary Zone resource configuration

    Be sure to configure "Zone Resources" section on this page to `Include -> Specific zone -> <your zone here>`.

    This restricts the API token to only this zone (domain) which is an important security measure.
    ///

4. Store the _API token_ you received in a file `cloudflare.ini` with content:

    ```dosini
    dns_cloudflare_api_token = YOUR_CLOUDFLARE_TOKEN_HERE
    ```

    - As this is sensitive data, you should restrict access to it with `chmod 600` and `chown 0:0`.
    - Store the file in a folder if you like, such as `docker-data/certbot/secrets/`.

5. Your `compose.yaml` should include the following:

    ```yaml
    services:
      mailserver:
        environment:
          # Set SSL certificate type.
          - DMS_SSL_TYPE=letsencrypt
        volumes:
          # Mount the cert folder generated by Certbot:
          - ./docker-data/certbot/certs/:/etc/letsencrypt/:ro

      certbot-cloudflare:
        image: certbot/dns-cloudflare:latest
        command: certonly --dns-cloudflare --dns-cloudflare-credentials /run/secrets/cloudflare-api-token -d mail.example.com
        volumes:
          - ./docker-data/certbot/certs/:/etc/letsencrypt/
          - ./docker-data/certbot/logs/:/var/log/letsencrypt/
        secrets:
          - cloudflare-api-token

    # Docs: https://docs.docker.com/engine/swarm/secrets/#use-secrets-in-compose
    # WARNING: In compose configs without swarm, the long syntax options have no effect,
    # Ensure that you properly `chmod 600` and `chown 0:0` the file on disk. Effectively treated as a bind mount.
    secrets:
      cloudflare-api-token:
        file: ./docker-data/certbot/secrets/cloudflare.ini
    ```

    Alternative using the `docker run` command (`secrets` feature is not available):

      ```sh
      docker run \
        --volume "${PWD}/docker-data/certbot/certs/:/etc/letsencrypt/" \
        --volume "${PWD}/docker-data/certbot/logs/:/var/log/letsencrypt/" \
        --volume "${PWD}/docker-data/certbot/secrets/:/tmp/secrets/certbot/" \
        certbot/dns-cloudflare \
        certonly --dns-cloudflare --dns-cloudflare-credentials /tmp/secrets/certbot/cloudflare.ini -d mail.example.com
      ```

6. Run the service to provision a certificate:

    ```sh
    docker compose run certbot-cloudflare
    ```

7. You should see the following log output:

    ```txt
    Saving debug log to /var/log/letsencrypt/letsencrypt. log | Requesting a certificate for mail.example.com
    Waiting 10 seconds for DNS changes to propagate
    Successfully received certificate.
    Certificate is saved at: /etc/letsencrypt/live/mail.example.com/fullchain.pem
    Key is saved at: /etc/letsencrypt/live/mail.example.com/privkey.pem
    This certificate expires on YYYY-MM-DD.
    These files will be updated when the certificate renews.
    NEXT STEPS:
    - The certificate will need to be renewed before it expires. Certbot can automatically renew the certificate in background, but you may need to take steps to enable that functionality. See https://certbot.org/renewal instructions.
    ```

After completing the steps above, your certificate should be ready to use.

/// details | Renewing a certificate (Optional)
    type: tip

We've only demonstrated how to provision a certificate, but it will expire in 90 days and need to be renewed before then.

In the following example, add a new service (`certbot-cloudflare-renew`) into `compose.yaml` that will handle certificate renewals:

```yaml
services:
  certbot-cloudflare-renew:
    image: certbot/dns-cloudflare:latest
    command: renew --dns-cloudflare --dns-cloudflare-credentials /run/secrets/cloudflare-api-token
    volumes:
      - ./docker-data/certbot/certs/:/etc/letsencrypt/
      - ./docker-data/certbot/logs/:/var/log/letsencrypt/
    secrets:
      - cloudflare-api-token

```

You can manually run this service to renew the cert within 90 days:

```sh
docker compose run certbot-cloudflare-renew
```

You should see the following output
(The following log was generated with `--dry-run` options)

```txt
Saving debug log to /var/log/letsencrypt/letsencrypt.log

- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Processing /etc/letsencrypt/renewal/mail.example.com.conf
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Account registered.
Simulating renewal of an existing certificate for mail.example.com
Waiting 10 seconds for DNS changes to propagate

- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Congratulations, all simulated renewals succeeded:
  /etc/letsencrypt/live/mail.example.com/fullchain.pem (success)
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
```

It is recommended to automate this renewal via a task scheduler like a _systemd timer_ or in `crontab`
(`crontab` example: Checks every day if the certificate should be renewed)

```sh
0 0 * * * docker compose -f PATH_TO_YOUR_DOCKER_COMPOSE_YML up certbot-cloudflare-renew
```
///

#### Example using `nginx-proxy` and `acme-companion` with Docker { data-toc-label='nginx-proxy with Docker' }

If you are running a web server already, port 80 will be in use which Certbot requires. You could use the [Certbot `--webroot`][certbot::webroot] feature, but it is more common to leverage a _reverse proxy_ that manages the provisioning and renewal of certificates for your services automatically.

In the following example, we show how DMS can be run alongside the docker containers [`nginx-proxy`][nginx-proxy::github] and [`acme-companion`][acme-companion::github] (_Referencing: [`acme-companion` documentation][acme-companion::docs]_):

1. Start the _reverse proxy_ (`nginx-proxy`):

    ```sh
    docker run --detach \
      --name nginx-proxy \
      --restart always \
      --publish 80:80 \
      --publish 443:443 \
      --volume "${PWD}/docker-data/nginx-proxy/html/:/usr/share/nginx/html/" \
      --volume "${PWD}/docker-data/nginx-proxy/vhost.d/:/etc/nginx/vhost.d/" \
      --volume "${PWD}/docker-data/acme-companion/certs/:/etc/nginx/certs/:ro" \
      --volume '/var/run/docker.sock:/tmp/docker.sock:ro' \
      nginxproxy/nginx-proxy
    ```

2. Then start the _certificate provisioner_ (`acme-companion`), which will provide certificates to `nginx-proxy`:

    ```sh
    # Inherit `nginx-proxy` volumes via `--volumes-from`, but make `certs/` writeable:
    docker run --detach \
      --name nginx-proxy-acme \
      --restart always \
      --volumes-from nginx-proxy \
      --volume "${PWD}/docker-data/acme-companion/certs/:/etc/nginx/certs/:rw" \
      --volume "${PWD}/docker-data/acme-companion/acme-state/:/etc/acme.sh/" \
      --volume '/var/run/docker.sock:/var/run/docker.sock:ro' \
      --env 'DEFAULT_EMAIL=admin@example.com' \
      nginxproxy/acme-companion
    ```

3. Start the rest of your web server containers as usual.

4. Start a _dummy container_ to provision certificates for your FQDN (eg: `mail.example.com`). `acme-companion` will detect the container and generate a _Let's Encrypt_ certificate for your domain, which can be used by DMS:

    ```sh
    docker run --detach \
      --name webmail \
      --env 'VIRTUAL_HOST=mail.example.com' \
      --env 'LETSENCRYPT_HOST=mail.example.com' \
      --env 'LETSENCRYPT_EMAIL=admin@example.com' \
      nginx
    ```

    You may want to add `--env LETSENCRYPT_TEST=true` to the above while testing, to avoid the _Let's Encrypt_ certificate generation rate limits.

5. Make sure your mount path to the `letsencrypt` certificates directory is correct. Edit your `compose.yaml` for the `mailserver` service to have volumes added like below:

    ```yaml
    volumes:
      - ./docker-data/dms/mail-data/:/var/mail/
      - ./docker-data/dms/mail-state/:/var/mail-state/
      - ./docker-data/dms/config/:/tmp/docker-mailserver/
      - ./docker-data/acme-companion/certs/:/etc/letsencrypt/live/:ro
    ```

6. Then from the `compose.yaml` project directory, run: `docker compose up -d mailserver`.

#### Example using `nginx-proxy` and `acme-companion` with `docker-compose` { data-toc-label='nginx-proxy with docker-compose' }

The following example is the [basic setup][acme-companion::basic-setup] you need for using `nginx-proxy` and `acme-companion` with DMS (_Referencing: [`acme-companion` documentation][acme-companion::docs]_):

/// details | Example: `compose.yaml`
    type: example
    open: True

You should have an existing `compose.yaml` with a `mailserver` service. Below are the modifications to add for integrating with `nginx-proxy` and `acme-companion` services:

```yaml
services:
  # Add the following `environment` and `volumes` to your existing `mailserver` service:
  mailserver:
    environment:
      # DMS_SSL_TYPE:         Uses the `letsencrypt` method to find mounted certificates.
      # VIRTUAL_HOST:     The FQDN that `nginx-proxy` will configure itself to handle for HTTP[S] connections.
      # LETSENCRYPT_HOST: The FQDN for a certificate that `acme-companion` will provision and renew.
      - DMS_SSL_TYPE=letsencrypt
      - VIRTUAL_HOST=mail.example.com
      - LETSENCRYPT_HOST=mail.example.com
    volumes:
      - ./docker-data/acme-companion/certs/:/etc/letsencrypt/live/:ro

  # If you don't yet have your own `nginx-proxy` and `acme-companion` setup,
  # here is an example you can use:
  reverse-proxy:
    image: nginxproxy/nginx-proxy
    container_name: nginx-proxy
    restart: always
    ports:
      # Port  80: Required for HTTP-01 challenges to `acme-companion`.
      # Port 443: Only required for containers that need access over HTTPS. TLS-ALPN-01 challenge not supported.
      - "80:80"
      - "443:443"
    volumes:
      # `certs/`:      Managed by the `acme-companion` container (_read-only_).
      # `docker.sock`: Required to interact with containers via the Docker API.
      - ./docker-data/nginx-proxy/html/:/usr/share/nginx/html/
      - ./docker-data/nginx-proxy/vhost.d/:/etc/nginx/vhost.d/
      - ./docker-data/acme-companion/certs/:/etc/nginx/certs/:ro
      - /var/run/docker.sock:/tmp/docker.sock:ro

  acme-companion:
    image: nginxproxy/acme-companion
    container_name: nginx-proxy-acme
    restart: always
    environment:
      # When `volumes_from: [nginx-proxy]` is not supported,
      # reference the _reverse-proxy_ `container_name` here:
      - NGINX_PROXY_CONTAINER=nginx-proxy
    volumes:
      # `html/`:       Write ACME HTTP-01 challenge files that `nginx-proxy` will serve.
      # `vhost.d/`:    To enable web access via `nginx-proxy` to HTTP-01 challenge files.
      # `certs/`:      To store certificates and private keys.
      # `acme-state/`: To persist config and state for the ACME provisioner (`acme.sh`).
      # `docker.sock`: Required to interact with containers via the Docker API.
      - ./docker-data/nginx-proxy/html/:/usr/share/nginx/html/
      - ./docker-data/nginx-proxy/vhost.d/:/etc/nginx/vhost.d/
      - ./docker-data/acme-companion/certs/:/etc/nginx/certs/:rw
      - ./docker-data/acme-companion/acme-state/:/etc/acme.sh/
      - /var/run/docker.sock:/var/run/docker.sock:ro
```
///

/// tip | Optional ENV vars worth knowing about

[Per container ENV][acme-companion::env-container] that `acme-companion` will detect to override default provisioning settings:

- `LETSENCRYPT_TEST=true`: _Recommended during initial setup_. Otherwise the default production endpoint has a [rate limit of 5 duplicate certificates per week][letsencrypt::limits]. Overrides `ACME_CA_URI` to use the _Let's Encrypt_ staging endpoint.
- `LETSENCRYPT_EMAIL`: For when you don't use `DEFAULT_EMAIL` on `acme-companion`, or want to assign a different email contact for this container.
- `LETSENCRYPT_KEYSIZE`: Allows you to configure the type (RSA or ECDSA) and size of the private key for your certificate. Default is RSA 4096, but RSA 2048 is recommended.
- `LETSENCRYPT_RESTART_CONTAINER=true`: When the certificate is renewed, the entire container will be restarted to ensure the new certificate is used.

[`acme-companion` ENV for default settings][acme-companion::env-config] that apply to all containers using `LETSENCRYPT_HOST`:

- `DEFAULT_EMAIL`: An email address that the CA (_eg: Let's Encrypt_) can contact you about expiring certificates, failed renewals, or for account recovery. You may want to use an email address not handled by your mail server to ensure deliverability in the event your mail server breaks.
- `CERTS_UPDATE_INTERVAL`: If you need to adjust the frequency to check for renewals. 3600 seconds (1 hour) by default.
- `DEBUG=1`: Should be helpful when [troubleshooting provisioning issues][acme-companion::troubleshooting] from `acme-companion` logs.
- `ACME_CA_URI`: Useful in combination with `CA_BUNDLE` to use a private CA. To change the default _Let's Encrypt_ endpoint to the staging endpoint, use `https://acme-staging-v02.api.letsencrypt.org/directory`.
- `CA_BUNDLE`: If you want to use a private CA instead of _Let's Encrypt_.
///

/// tip | Alternative to required ENV on `mailserver` service

While you will still need both `nginx-proxy` and `acme-companion` containers, you can manage certificates without adding ENV vars to containers. Instead the ENV is moved into a file and uses the `acme-companion` feature [Standalone certificates][acme-companion::standalone].

This requires adding another shared volume between `nginx-proxy` and `acme-companion`:

```yaml
services:
  reverse-proxy:
    volumes:
      - ./docker-data/nginx-proxy/conf.d/:/etc/nginx/conf.d/

  acme-companion:
    volumes:
      - ./docker-data/nginx-proxy/conf.d/:/etc/nginx/conf.d/
      - ./docker-data/acme-companion/standalone.sh:/app/letsencrypt_user_data:ro
```

`acme-companion` mounts a shell script (`standalone.sh`), which defines variables to customize certificate provisioning:

```sh
# A list IDs for certificates to provision:
LETSENCRYPT_STANDALONE_CERTS=('mail')

# Each ID inserts itself into the standard `acme-companion` supported container ENV vars below.
# The LETSENCRYPT_<ID>_HOST var is a list of FQDNs to provision a certificate for as the SAN field:
LETSENCRYPT_mail_HOST=('mail.example.com')

# Optional variables:
LETSENCRYPT_mail_TEST=true
LETSENCRYPT_mail_EMAIL='admin@example.com'
# Supported values are `2048`, `3072` and `4096` for RSA keys, and `ec-256` or `ec-384` for elliptic curve keys.
LETSENCRYPT_mail_KEYSIZE=2048
```

Unlike with the equivalent ENV for containers, [changes to this file will **not** be detected automatically][acme-companion::standalone-changes]. You would need to wait until the next renewal check by `acme-companion` (_every hour by default_), restart `acme-companion`, or [manually invoke the _service loop_][acme-companion::service-loop]:

`#!bash docker exec nginx-proxy-acme /app/signal_le_service`
///

#### Example using _Let's Encrypt_ Certificates with a _Synology NAS_ { data-toc-label='Synology NAS' }

Version 6.2 and later of the Synology NAS DSM OS now come with an interface to generate and renew letencrypt certificates. Navigation into your DSM control panel and go to Security, then click on the tab Certificate to generate and manage letsencrypt certificates.

Amongst other things, you can use these to secure your mail server. DSM locates the generated certificates in a folder below `/usr/syno/etc/certificate/_archive/`.

Navigate to that folder and note the 6 character random folder name of the certificate you'd like to use. Then, add the following to your `compose.yaml` declaration file:

```yaml
volumes:
  - /usr/syno/etc/certificate/_archive/<your-folder>/:/tmp/dms/custom-certs/
environment:
  - DMS_SSL_TYPE=manual
  - DMS_SSL_CERT_PATH=/tmp/dms/custom-certs/fullchain.pem
  - DMS_SSL_KEY_PATH=/tmp/dms/custom-certs/privkey.pem
```

DSM-generated letsencrypt certificates get auto-renewed every three months.

### Caddy

[Caddy][web::caddy] is an open-source web server with built-in TLS certificate generation. You can use the [official Docker image][dockerhub::caddy] and write your own `Caddyfile`.

//// example

While DMS does not need a webserver to work, this workaround will provision a TLS certificate for DMS to use by adding a dummy site block to trigger cert provisioning.

```yaml title="compose.yaml"
services:
  # Basic Caddy service to provision certs:
  reverse-proxy:
    image: caddy:2.7
    ports:
      - 80:80
      - 443:443
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - ${CADDY_DATA_DIR}:/data

  # Share the Caddy data volume for certs and configure DMS_SSL_TYPE to `letsencrypt`
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    environment:
      DMS_FQDN: mail.example.com
      DMS_SSL_TYPE: letsencrypt
    # While you could use a named data volume instead of a bind mount volume, it would require the long-syntax to rename cert files:
    # https://docs.docker.com/reference/compose-file/container-spec/#volumes
    volumes:
      - ${CADDY_DATA_DIR}/certificates/acme-v02.api.letsencrypt.org-directory/mail.example.com/mail.example.com.crt:/etc/letsencrypt/live/mail.example.com/fullchain.pem
      - ${CADDY_DATA_DIR}/certificates/acme-v02.api.letsencrypt.org-directory/mail.example.com/mail.example.com.key:/etc/letsencrypt/live/mail.example.com/privkey.pem
```

An explicit entry in your `Caddyfile` config will have Caddy provision and renew a certificate for your DMS FQDN:

```ini title="Caddyfile"
mail.example.com {
  # Optionally provision RSA 2048-bit certificate instead of ECDSA P-256:
  tls {
    key_type rsa2048
  }

  # Optional, can be useful for troubleshooting
  # connection to Caddy with correct certificate:
  respond "Hello DMS"
}
```

/// info

An explicit `tls` directive affects only the site-address block it's used in:

- Use [`tls internal { ... }`][caddy-docs::tls-internal] if wanting to create a local self-signed cert, which may be useful for testing. This allows opt-in to use self-signed certs unlike the global `local_certs` option.
- [`key_type`][caddy-docs::key-type] can be used in the `tls` block if you need to enforce RSA as the key type for certificates provisioned. The default is currently ECDSA (P-256). This may improve compatibility with legacy clients.
///
////

/// details | With `caddy-docker-proxy`
    type: example

Using [`lucaslorentz/caddy-docker-proxy`][github::caddy-docker-proxy] allows you to generate a `Caddyfile` by adding labels to your services in `compose.yaml`:

```yaml title="compose.yaml"
services:
  reverse-proxy:
    image: lucaslorentz/caddy-docker-proxy:2.8
    ports:
      - 80:80
      - 443:443
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - ${CADDY_DATA_DIR}:/data
    labels:
      # Set global config here, this option has an empty value to enable self-signed certs for local testing:
      # NOTE: Remove this label when going to production.
      caddy.local_certs: ""

  # Use labels to configure Caddy to provision DMS certs
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    environment:
      DMS_FQDN: mail.example.com
      DMS_SSL_TYPE: letsencrypt
    volumes:
      - ${CADDY_DATA_DIR}/certificates/acme-v02.api.letsencrypt.org-directory/mail.example.com/mail.example.com.crt:/etc/letsencrypt/live/mail.example.com/fullchain.pem
      - ${CADDY_DATA_DIR}/certificates/acme-v02.api.letsencrypt.org-directory/mail.example.com/mail.example.com.key:/etc/letsencrypt/live/mail.example.com/privkey.pem
    labels:
      # Set your DMS FQDN here to add the site-address into the generated Caddyfile:
      caddy_0: mail.example.com
      # Adding a dummy directive is required:
      caddy_0.respond: "Hello DMS"
      # Uncomment to make a proxy for Rspamd:
      # caddy_1: rspamd.example.com
      # caddy_1.reverse_proxy: "{{upstreams 11334}}"
```
///

/// warning | Caddy certificate location varies

The path contains the certificate provisioner used. This path may be different from the example above for you and may change over time when [multiple ACME provisioner services are used][dms-pr-feedback::caddy-provisioning-gotcha].

This can make the volume mounting for DMS to find the certificates non-deterministic, but you can [restrict provisioning to single service via the `acme_ca` setting][caddy::restrict-acme-provisioner].

---

**NOTE:** Bind mounting a file directly instead of a directory will mount by inode. If the file is updated at renewal and this modifies the inode on the host system, then the container will still point to the old certificate.

If this happens, consider using our manual TLS type instead:

```yaml title="compose.yaml"
services:
  mailserver:
    environment:
      DMS_SSL_TYPE: manual
      DMS_SSL_CERT_PATH: /srv/tls/mail.example.com/mail.example.com.crt
      DMS_SSL_KEY_PATH: /srv/tls/mail.example.com/mail.example.com.key
    volumes:
      - ${CADDY_DATA_DIR}/certificates/acme-v02.api.letsencrypt.org-directory/mail.example.com/:/srv/tls/mail.example.com/:ro
```
///

### Traefik

[Traefik][traefik::github] is an open-source application proxy using the [ACME protocol][ietf::rfc::acme]. Traefik can request certificates for domains and subdomains, and it will take care of renewals, challenge negotiations, etc.

Traefik's storage format is natively supported if the `acme.json` store is mounted into the container at `/etc/letsencrypt/acme.json`. The file is also monitored for changes. When the certificate of DMS has changed, it will trigger a reload of the mail services (Postfix and Dovecot).

DMS will select it's certificate from `acme.json` prioritizing a match for the DMS FQDN (`DMS_FQDN`), while also checking one DNS level up (_eg: `mail.example.com` => `example.com`_). Wildcard certificates are supported, also when the certificate only lists `*.example.com`. If multiple entries match the same FQDN, the one that expires last is used. This includes entries of a Let's Encrypt staging resolver, whose certificates clients do not trust, so remove them from `acme.json` once you switch to the production resolver.

This setup only comes with one caveat - The domain has to be configured on another service for Traefik to actually request it from _Let's Encrypt_ (_i.e. Traefik will not issue a certificate without a service / router demanding it_).

/// details | Example Code
    type: example
    open: True

Here is an example setup for [`Docker Compose`](https://docs.docker.com/compose/):

```yaml
services:
  mailserver:
    image: ghcr.io/docker-mailserver/docker-mailserver:latest
    container_name: mailserver
    volumes:
      - ./docker-data/traefik/acme.json:/etc/letsencrypt/acme.json:ro
    environment:
      DMS_FQDN: mail.example.com
      DMS_SSL_TYPE: letsencrypt

  reverse-proxy:
    image: docker.io/traefik:latest #v2.5
    container_name: docker-traefik
    ports:
      - "80:80"
      - "443:443"
    command:
      - --providers.docker
      - --entrypoints.http.address=:80
      - --entrypoints.http.http.redirections.entryPoint.to=https
      - --entrypoints.http.http.redirections.entryPoint.scheme=https
      - --entrypoints.https.address=:443
      - --entrypoints.https.http.tls.certResolver=letsencrypt
      - --certificatesresolvers.letsencrypt.acme.email=admin@example.com
      - --certificatesresolvers.letsencrypt.acme.storage=/acme.json
      - --certificatesresolvers.letsencrypt.acme.httpchallenge.entrypoint=http
    volumes:
      - ./docker-data/traefik/acme.json:/acme.json
      - /var/run/docker.sock:/var/run/docker.sock:ro

  whoami:
    image: docker.io/traefik/whoami:latest
    labels:
      - "traefik.http.routers.whoami.rule=Host(`mail.example.com`)"
```
///

### Self-Signed Certificates

/// warning

Use self-signed certificates only for testing purposes!
///

This feature requires you to provide the following files into your [`docker-data/dms/config/ssl/` directory][docs::dms-volumes-config] (_internal location: `/tmp/docker-mailserver/ssl/`_):

- `<FQDN>-key.pem`
- `<FQDN>-cert.pem`
- `demoCA/cacert.pem`

Where `<FQDN>` is the FQDN you've configured for your DMS container.

Add `DMS_SSL_TYPE=self-signed` to your DMS environment variables. Postfix and Dovecot will be configured to use the provided certificate (_`.pem` files above_) during container startup.

#### Generating a self-signed certificate

One way to generate self-signed certificates is with [Smallstep's `step` CLI](https://smallstep.com/docs/step-cli/). This is exactly what [DMS does for creating test certificates][github-file::tls-readme].

For example with the FQDN `mail.example.test`, you can generate the required files by running:

```sh
#! /bin/sh
mkdir -p demoCA

step certificate create "Smallstep Root CA" "demoCA/cacert.pem" "demoCA/cakey.pem" \
  --no-password --insecure \
  --profile root-ca \
  --not-before "2021-01-01T00:00:00+00:00" \
  --not-after "2031-01-01T00:00:00+00:00" \
  --san "example.test" \
  --san "mail.example.test" \
  --kty RSA --size 2048

step certificate create "Smallstep Leaf" mail.example.test-cert.pem mail.example.test-key.pem \
  --no-password --insecure \
  --profile leaf \
  --ca "demoCA/cacert.pem" \
  --ca-key "demoCA/cakey.pem" \
  --not-before "2021-01-01T00:00:00+00:00" \
  --not-after "2031-01-01T00:00:00+00:00" \
  --san "example.test" \
  --san "mail.example.test" \
  --kty RSA --size 2048
```

If you'd rather not install the CLI tool locally to run the `step` commands above; you can save the script above to a file such as `generate-certs.sh` (_and make it executable `chmod +x generate-certs.sh`_) in a directory that you want the certs to be placed (eg: `docker-data/dms/custom-certs/`), then use docker to run that script in a container:

```sh
# '--user' is to keep ownership of the files written to
# the local volume to use your systems User and Group ID values.
docker run --rm -it \
  --user "$(id -u):$(id -g)" \
  --volume "${PWD}/docker-data/dms/custom-certs/:/tmp/step-ca/" \
  --workdir "/tmp/step-ca/" \
  --entrypoint "/tmp/step-ca/generate-certs.sh" \
  smallstep/step-ca
```

### Bring Your Own Certificates

You can also provide your own certificate files. Add these entries to your `compose.yaml`:

```yaml
volumes:
  - ./docker-data/dms/custom-certs/:/tmp/dms/custom-certs/:ro
environment:
  - DMS_SSL_TYPE=manual
  # Values should match the file paths inside the container:
  - DMS_SSL_CERT_PATH=/tmp/dms/custom-certs/public.crt
  - DMS_SSL_KEY_PATH=/tmp/dms/custom-certs/private.key
```

This will mount the path where your certificate files reside locally into the _read-only_ container folder: `/tmp/dms/custom-certs`.

The local and internal paths may be whatever you prefer, so long as both `DMS_SSL_CERT_PATH` and `DMS_SSL_KEY_PATH` point to the correct internal file paths. The certificate files may also be named to your preference, but should be PEM encoded.

`DMS_SSL_ALT_CERT_PATH` and `DMS_SSL_ALT_KEY_PATH` are additional ENV vars to support a 2nd certificate as a fallback. Commonly known as hybrid or dual certificate support. This is useful for using a modern ECDSA as your primary certificate, and RSA as your fallback for older connections. They work in the same manner as the non-`ALT` versions.

/// info

You may have to restart DMS once the certificates change.
///

## Testing a Certificate is Valid

/// example | Connect to DMS on port 25

```sh
docker exec mailserver openssl s_client \
  -connect 0.0.0.0:25 \
  -starttls smtp \
  -CApath /etc/ssl/certs/
```

The response should show the certificate chain with a line further down: `Verify return code: 0 (ok)`

---

This example runs within the DMS container itself to verify the cert is working locally.

- Adjust the `-connect` IP if testing externally from another system. Additionally testing for port 143 (Dovecot IMAP) is encouraged (_change the protocol for `-starttls` from `smtp` to `imap`_).
- `-CApath` will help verify the certificate chain, provided the location contains the root CA that signed your TLS cert for DMS.
///

/// details | Verify certificate dates
    type: example

```sh
docker exec mailserver openssl s_client \
  -connect 0.0.0.0:25 \
  -starttls smtp \
  -CApath /etc/ssl/certs/ \
  2>/dev/null | openssl x509 -noout -dates
```
///

/// tip | Testing and troubleshooting

If you need to test a connection without resolving DNS, `curl` can connect with `--resolve` option to map an FQDN + Port to an IP address, instead of the request address provided.

```bash
# NOTE: You may want to use `--insecure` if the cert was provisioned with a private CA not present on the curl client:
# Use `--verbose` for additional insights on the connection.
curl --resolve mail.example.com:443:127.0.0.1 https://mail.example.com
```

Similarly with `openssl` you can connect to an IP as shown previously, but provide an explicit SNI if necessary with `-servername mail.example.com`.

---

Both `curl` and `openssl` also support `-4` and `-6` for enforcing IPv4 or IPv6 lookup.

This can be useful, such as when [DNS resolves the IP to different servers leading to different certificates returned][dms-discussion::gotcha-fqdn-bad-dns]. As shown in that link, `step certificate inspect` is also handy for viewing details of the cert returned or on disk.
///

## Plain-Text Access

/// warning

Not recommended for purposes other than testing.
///

Add this to `docker-data/dms/config/dovecot.cf`:

```ini
ssl = yes
auth_allow_cleartext = yes
```

These options in conjunction mean:

- SSL/TLS is offered to the client, but the client isn't required to use it.
- The client is allowed to login with plaintext authentication even when SSL/TLS isn't enabled on the connection.
- **This is insecure**, because the plaintext password is exposed to the internet.

## Importing Certificates Obtained via Another Source

If you have another source for SSL/TLS certificates you can import them into the server via an external script. The external script can be found here: [external certificate import script][hanscees-renewcerts].

This is a community contributed script, and in most cases you will have better support via our _Change Detection_ service (_automatic for `DMS_SSL_TYPE` of `manual` and `letsencrypt`_).

/// warning | Script Compatibility

- Relies on private filepaths `/etc/dms/tls/cert` and `/etc/dms/tls/key` intended for internal use only.
- Only supports hard-coded `fullchain.key` + `privkey.pem` as your mounted file names. That may not align with your provisioning method.
- No support for `ALT` fallback certificates (_for supporting dual/hybrid, RSA + ECDSA_).
///

The steps to follow are these:

1. Transfer the new certificates to `./docker-data/dms/custom-certs/` (volume mounted to: `/tmp/ssl/`)
2. You should provide `fullchain.key` and `privkey.pem`
3. Place the script in `./docker-data/dms/config/` (volume mounted to: `/tmp/docker-mailserver/`)
4. Make the script executable (`chmod +x tomav-renew-certs.sh`)
5. Run the script: `docker exec mailserver /tmp/docker-mailserver/tomav-renew-certs.sh`

If an error occurs the script will inform you. If not you will see both postfix and dovecot restart.

After the certificates have been loaded you can check the certificate:

```sh
openssl s_client \
  -servername mail.example.com \
  -connect 192.168.0.72:465 \
  2>/dev/null | openssl x509

# or

openssl s_client \
  -servername mail.example.com \
  -connect mail.example.com:465 \
  2>/dev/null | openssl x509
```

Or you can check how long the new certificate is valid with commands like:

```sh
export SITE_URL="mail.example.com"
export SITE_IP_URL="192.168.0.72" # can also use `mail.example.com`
export SITE_SSL_PORT="993" # imap port dovecot

##works: check if certificate will expire in two weeks
#2 weeks is 1209600 seconds
#3 weeks is 1814400
#12 weeks is 7257600
#15 weeks is 9072000

certcheck_2weeks=`openssl s_client -connect ${SITE_IP_URL}:${SITE_SSL_PORT} \
  -servername ${SITE_URL} 2> /dev/null | openssl x509 -noout -checkend 1209600`

####################################
#notes: output could be either:
#Certificate will not expire
#Certificate will expire
####################
```

What does the script that imports the certificates do:

1. Check if there are new certs in the internal container folder: `/tmp/ssl`.
2. Check with the ssl cert fingerprint if they differ from the current certificates.
3. If so it will copy the certs to the right places.
4. And restart postfix and dovecot.

You can of course run the script by cron once a week or something. In that way you could automate cert renewal. If you do so it is probably wise to run an automated check on certificate expiry as well. Such a check could look something like this:

```sh
# This script is run inside docker-mailserver via 'docker exec ...', using the 'mail' command to send alerts.
## code below will alert if certificate expires in less than two weeks
## please adjust variables!
## make sure the 'mail -s' command works! Test!

export SITE_URL="mail.example.com"
export SITE_IP_URL="192.168.2.72" # can also use `mail.example.com`
export SITE_SSL_PORT="993" # imap port dovecot
# Below can be from a different domain; like your personal email, not handled by this docker-mailserver:
export ALERT_EMAIL_ADDR="external-account@gmail.com"

certcheck_2weeks=`openssl s_client -connect ${SITE_IP_URL}:${SITE_SSL_PORT} \
  -servername ${SITE_URL} 2> /dev/null | openssl x509 -noout -checkend 1209600`

####################################
#notes: output can be
#Certificate will not expire
#Certificate will expire
####################

#echo "certcheck 2 weeks gives $certcheck_2weeks"

##automated check you might run by cron or something
## does the certificate expire within two weeks?

if [ "$certcheck_2weeks" = "Certificate will not expire" ]; then
  echo "all is well, certwatch 2 weeks says $certcheck_2weeks"
  else
    echo "Cert seems to be expiring pretty soon, within two weeks: $certcheck_2weeks"
    echo "we will send an alert email and log as well"
    logger Certwatch: cert $SITE_URL will expire in two weeks
    echo "Certwatch: cert $SITE_URL will expire in two weeks" | mail -s "cert $SITE_URL expires in two weeks " $ALERT_EMAIL_ADDR
fi
```

## DMS - TLS (technical details)

### Cipher suite support by `DMS_TLS_LEVEL`

Both Postfix and Dovecot are configured with the following cipher lists depending on the [`DMS_TLS_LEVEL` ENV][docs-env::tls-level], which affects all ports (_**SMTP:** 25 + 587 + 465 / **POP3:** 110 + 995 / **IMAP:** 143 + 993_):

```sh
# DMS_TLS_LEVEL=modern
ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256

# DMS_TLS_LEVEL=intermediate
ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-AES128-SHA256:ECDHE-RSA-AES128-SHA256:ECDHE-RSA-AES256-SHA384:ECDHE-ECDSA-AES256-SHA384
```

For clarity, the permitted [cipher suites][tls::cipher-suites] are comprised of the components:

- **Key-Exchange:** ECDHE
- **Authentication:** RSA + ECDSA (_depending on the key type of your TLS certificate(s)_)
- **Encryption:** AES-GCM + CHACHA20-POLY1305 + AES-CBC

`DMS_TLS_LEVEL=intermediate` includes 4 additional cipher suites that leverage the AES-CBC encryption cipher. While the AES-CBC cipher in TLS 1.2 should be generally considered secure, it is [not AEAD][tls::cbc-not-aead] (_hence their exclusion from `DMS_TLS_LEVEL=modern`_).

These are the additional cipher suites supported via `DMS_TLS_LEVEL=intermediate`, they use the `ECDHE` key-exchange algorithm (_which provides [perfect forward secrecy][tls::pfs]_):

- **ECDSA:** `ECDHE-ECDSA-AES128-SHA256` + `ECDHE-ECDSA-AES256-SHA384`
- **RSA:** `ECDHE-RSA-AES128-SHA256` + `ECDHE-RSA-AES256-SHA384`

`DMS_TLS_LEVEL=hyper-modern` only allows TLS 1.3 (_for incoming and outgoing connections_), so the TLS 1.2 cipher lists above do not apply. TLS 1.3 cipher suites are not part of these lists. They are configured separately, with `Ciphersuites` in `/etc/postfix/openssl.cf` (_Postfix_) and `ssl_cipher_suites` (_Dovecot_):

```sh
# DMS_TLS_LEVEL=modern and DMS_TLS_LEVEL=intermediate (the OpenSSL default)
TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256

# DMS_TLS_LEVEL=hyper-modern (only the suites that NCSC-NL rates as "good")
TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256
```

/// details | Cipher suite negotiation is via server preference
    type: info

The client sends a list of cipher suites it can support negotiating, and the server will compare that with it's own to decide which one to use. Choosing the first compatible cipher suite from the two lists can be configured to prefer the server or the clients cipher list.

---

DMS defaults to server preference when negotiating TLS 1.2 (or lower when configured):

- **Postfix:** `tls_preempt_cipherlist = yes`
- **Dovecot:** `ssl_server_prefer_ciphers = server` (_Prior to DMS v16, the equivalent setting for Dovecot 2.3 was `ssl_prefer_server_ciphers = yes`_)

Server preference prioritizes cipher suites by these factors:

- Cipher: AEAD ciphers come first. `DMS_TLS_LEVEL=modern` lists the 256-bit AES-GCM and CHACHA20-POLY1305 suites (_rated "good" by [NCSC-NL][ncsc-nl::tls-guidelines]_) before the 128-bit AES-GCM suites. `DMS_TLS_LEVEL=intermediate` prefers the cipher suites that are most commonly supported, with their lower security level variant first (_128-bit symmetric security is incredibly secure already_). Non-AEAD cipher suites are appended to the list.

---

Client preference should be ok to enable with the cipher lists configured by DMS.

- `DMS_TLS_LEVEL=modern` only offers cipher suites that use AEAD ciphers.
- `DMS_TLS_LEVEL=intermediate` additionally includes AES-CBC ciphers (non-AEAD) that are known to be secure (_but have historically had related cipher suites with a variety of vulnerabilities_).

The main benefit from client preference is that the client can choose which cipher suite is most optimal / efficient for it to use (_Most commonly this would be for devices that would prefer a `CHACHA20-POLY1305` cipher_).
///

### Legacy TLS 1.0 and 1.1

/// warning | Use only on an isolated, private deployment

[RFC 8996][ietf::rfc::deprecated-tls] deprecates TLS 1.0 and 1.1. Upgrade the client if possible. This workaround lowers the OpenSSL security level to 0 and broadens the cipher lists on **all inbound SMTP and Dovecot TLS listeners**. Do not expose those listeners to the public Internet.
///

On DMS v18, neither `modern` nor `intermediate` enables TLS 1.0 or 1.1. If your device cannot use TLS 1.2, use the following [`user-patches.sh`][docs::dms-override-config::user-patches] on a fresh container. Do not combine it with `DMS_TLS_LEVEL=hyper-modern`. Postfix's outbound TLS policy and the system-wide OpenSSL configuration are unchanged.

```bash
#!/bin/bash
set -e

postconf \
  'smtpd_tls_protocols = >=TLSv1' \
  'smtpd_tls_mandatory_protocols = >=TLSv1' \
  'smtpd_tls_ciphers = medium' \
  'smtpd_tls_mandatory_ciphers = medium' \
  'smtpd_tls_exclude_ciphers = aNULL, SEED, CAMELLIA, RSA+AES'

LEGACY_TLS_CONFIG='/etc/postfix/openssl-legacy.cf'
cp /etc/postfix/openssl.cf "${LEGACY_TLS_CONFIG}"
sedfile --strict -i '/^\[baseline_postfix_settings\]$/a CipherString = DEFAULT@SECLEVEL=0' "${LEGACY_TLS_CONFIG}"

# Give postscreen on port 25 its own proxy so outbound SMTP cannot use the legacy settings.
postconf -M 'tlsproxy-legacy/unix=tlsproxy-legacy unix - - n - 0 tlsproxy'
postconf -P 'smtp/inet/tlsproxy_service_name=tlsproxy-legacy'
for SERVICE in tlsproxy-legacy/unix smtpd/pass submission/inet submissions/inet; do
  postconf -P "${SERVICE}/tls_config_file=${LEGACY_TLS_CONFIG}"
done

sedfile -i \
  -e 's/^ssl_min_protocol = .*/ssl_min_protocol = TLSv1/' \
  -e 's/^ssl_cipher_list = .*/ssl_cipher_list = DEFAULT@SECLEVEL=0/' \
  /etc/dovecot/dovecot.conf
```

### Key exchange groups (post-quantum)

TLS 1.3 negotiates the key exchange separately from the cipher suite. Both Postfix and Dovecot prefer the hybrid post-quantum group `X25519MLKEM768` (_X25519 combined with ML-KEM-768_) when the client supports it, followed by classical elliptic curves. This protects against ["store now, decrypt later"][tls::store-now-decrypt-later] attacks, and is rated "good" by [NCSC-NL][ncsc-nl::tls-guidelines].

- **Dovecot:** `ssl_curve_list` is unset, thus the defaults of OpenSSL apply.
- **Postfix:** The groups are configured in `/etc/postfix/openssl.cf` (_`tls_config_file`_), because the default groups of Postfix do not include `X25519MLKEM768`. For this to take effect, the Postfix parameters `tls_eecdh_auto_curves` and `tls_ffdhe_auto_groups` are empty. When delivering mail, Postfix only sends a key share for `X25519`, and uses `X25519MLKEM768` when the receiving server asks for it. This avoids the large TLS ClientHello that some servers and firewalls cannot handle.

The preference for `X25519MLKEM768` is the same for every `DMS_TLS_LEVEL`. Classical groups remain as a fallback, so clients without ML-KEM support can still connect, also with `DMS_TLS_LEVEL=hyper-modern`.

### Using custom DH parameters

DMS does not ship a DH parameters file. TLS 1.3 uses the RFC 7919 FFDHE groups built into the protocol. For TLS 1.2 DHE:

- **Postfix:** `smtpd_tls_dh1024_param_file` is unset. [Since Postfix 3.7 + OpenSSL 3.0][tls-dh-postfix-3p7], Postfix negotiates DHE cipher suites by sourcing RFC 7919 FFDHE parameters from OpenSSL. The `DMS_TLS_LEVEL` cipher lists (_which apply to all ports, including 25_) do not list DHE cipher suites, so this fallback does not apply.
- **Dovecot:** `ssl_server_dh_file` is unset. Dovecot has no equivalent fallback.

To restore DHE, re-add the DHE cipher suites to the `DMS_TLS_LEVEL` cipher lists (_Postfix `tls_high_cipherlist` and Dovecot `ssl_cipher_list`_) and, for Dovecot, also set a DH parameters file. To pin Postfix (including port 25) to a specific group, provide a PEM encoded file from [IETF RFC 7919][ietf::rfc::ffdhe] (eg [`ffdhe4096`][ffdhe4096-src] or `ffdhe2048`). It is [discouraged to generate your own DH parameters][dh-avoid-selfgenerated].

//// details | Custom DH params with `compose.yaml`
    type: example

1. Add your own PEM encoded DH parameters file via a volume into the DMS container at any path you prefer (eg: `/tmp/docker-mailserver/dh-params.pem`).
2. Update one or both service configs via our config override support ([Dovecot][docs::dms-override-config::dovecot], [Postfix][docs::dms-override-config::postfix]).

This example uses the Docker Compose `configs` feature, but you could also use standard `volumes` with separate files if you prefer.

```yaml
services:
  mailserver:
    image: mailserver/docker-mailserver:latest
    configs:
      # During the first run of the DMS container instance, these overrides will update the internal `/etc/postfix/main.cf` and copy to `/etc/dovecot/local.conf`:
      - source: postfix-overrides
        target: /tmp/docker-mailserver/postfix-main.cf
      - source: dovecot-overrides
        target: /tmp/docker-mailserver/dovecot.cf
      - source: dh-params-2048
        target: /tmp/docker-mailserver/dh-params.pem

configs:
  # NOTE: Postfix plans to remove support in future for setting custom DH parameters.
  postfix-overrides:
    content: |
      smtpd_tls_dh1024_param_file = /tmp/docker-mailserver/dh-params.pem

  # NOTE: The setting `ssl_server_dh_file` is for Dovecot 2.4 (DMS v16), it previously named `ssl_dh`.
  dovecot-overrides:
    content: |
      ssl_server_dh_file = /tmp/docker-mailserver/dh-params.pem

  # This would be your PEM encoded DH parameters file:
  # https://datatracker.ietf.org/doc/html/rfc7919#appendix-A.1
  # https://github.com/internetstandards/dhe_groups/blob/main/ffdhe2048.pem
  dh-params-2048:
    content: |-
      -----BEGIN DH PARAMETERS-----
      MIIBCAKCAQEA//////////+t+FRYortKmq/cViAnPTzx2LnFg84tNpWp4TZBFGQz
      +8yTnc4kmz75fS/jY2MMddj2gbICrsRhetPfHtXV/WVhJDP1H18GbtCFY2VVPe0a
      87VXE15/V8k1mE8McODmi3fipona8+/och3xWKE2rec1MKzKT0g6eXq8CrGCsyT7
      YdEIqUuyyOP7uWrat2DX9GgdT0Kj3jlN9K5W7edjcrsZCwenyO4KbXCeAvzhzffi
      7MA0BM0oNC9hkXL+nOmFg/+OTxIy7vKBg8P+OxtMb61zO7X8vC7CIAXFjvGDfRaD
      ssbzSibBsu/6iGtCOGEoXJf//////////wIBAg==
      -----END DH PARAMETERS-----
```

/// details | When using Docker Compose `configs` - YAML syntax importance of using `content: |-`
    type: tip

The `dh-params-2048` content above has YAML syntax of `|-` instead of `|`, this is not required but avoids adding a newline to the file content.

Thus avoiding an extra newline appended to the file content is important if you care to verify integrity:

```console
$ curl -fsSL https://ssl-config.mozilla.org/ffdhe2048.txt | sha512sum | awk '{print $1}'
a29b3c9cd89f6126c2647084fc613b024c18cc03f4eac7c24ad942b175b659b0fa9c14e6bc43a7d76a46cbd47c81e30d8c020e08881035c78c55ec30437dce25

$ sha512sum /tmp/docker-mailserver/dh-params.pem | awk '{print $1}'
a29b3c9cd89f6126c2647084fc613b024c18cc03f4eac7c24ad942b175b659b0fa9c14e6bc43a7d76a46cbd47c81e30d8c020e08881035c78c55ec30437dce25
```
///
////

### DHE cipher suite support without DH parameters

DMS leaves DH parameter files unset, and no port offers DHE cipher suites with the default cipher lists. This section only matters if you add them again.

/// details | Technical Details - Opt-out of DH parameters does not prevent offering DHE cipher suites
    type: abstract

The defaults for DH parameters since DMS v16 are:

- **Postfix:** `smtpd_tls_dh1024_param_file` is not set
    - [Since Postfix 3.7 + OpenSSL 3.0][tls-dh-postfix-3p7] (from DMS v14 onwards), Postfix will continue to support negotiating DHE cipher suites for TLS 1.2 (or below) by sourcing RFC 7919 FFDHE parameters from OpenSSL.
    - Prior to Postfix 3.7 if this setting were unset, Postfix would fallback to a 2048-bit FFDHE parameter file it shipped with internally.
- **Dovecot:** `ssl_server_dh_file` is not set (_Dovecot has no OpenSSL FFDHE fallback_)

When `ssl_server_dh_file` is unset, DHE cipher suites will still be offered to clients for negotiation if the Dovecot cipher list (`ssl_cipher_list`) includes any.
This misconfiguration [prevents affected clients from connecting over TLS][tls::dovecot-dhe-fail] and affects the accuracy of findings reported by tools like `testssl.sh`, as the connection failure does not provide adequate context to detect the issue properly.

To avoid this mishap with Dovecot configuration, ensure that the `ssl_cipher_list` setting value excludes DHE cipher suites (_the `DMS_TLS_LEVEL` lists do this by omitting them; if you re-add DHE suites, also set `ssl_server_dh_file`_).
///

[docs-env::ssl-type]: ../environment.md#dms_ssl_type
[docs-env::tls-level]: ../environment.md#dms_tls_level
[docs-faq-baredomain]: ../../faq.md#can-i-use-a-nakedbare-domain-ie-no-hostname
[docs::dms-volumes-config]: ../advanced/optional-config.md#volumes-config
[docs::dms-override-config::dovecot]: ../advanced/override-defaults/dovecot.md
[docs::dms-override-config::postfix]: ../advanced/override-defaults/postfix.md
[docs::dms-override-config::user-patches]: ../advanced/override-defaults/user-patches.md

[github-file-compose]: https://github.com/docker-mailserver/docker-mailserver/blob/master/compose.yaml
[github-file::tls-readme]: https://github.com/docker-mailserver/docker-mailserver/blob/3b8059f2daca80d967635e04d8d81e9abb755a4d/test/test-files/ssl/example.test/README.md
[hanscees-renewcerts]: https://github.com/hanscees/dockerscripts/blob/master/scripts/tomav-renew-certs

[traefik::github]: https://github.com/traefik/traefik
[ietf::rfc::acme]: https://datatracker.ietf.org/doc/html/rfc8555
[ietf::rfc::deprecated-tls]: https://datatracker.ietf.org/doc/html/rfc8996

[tls::cipher-suites]: https://en.wikipedia.org/wiki/Cipher_suite#Supported_algorithms
[tls::cbc-not-aead]: https://crypto.stackexchange.com/questions/52566/why-was-aes-cbc-removed-in-tls-1-3/52584#52584
[tls::pfs]: https://en.wikipedia.org/wiki/Forward_secrecy
[tls::store-now-decrypt-later]: https://en.wikipedia.org/wiki/Harvest_now,_decrypt_later
[ncsc-nl::tls-guidelines]: https://www.ncsc.nl/en/transport-layer-security/tls-security-guidelines
[tls::dovecot-dhe-fail]: https://github.com/testssl/testssl.sh/issues/2883#issuecomment-3273014938

[ietf::rfc::ffdhe]: https://datatracker.ietf.org/doc/html/rfc7919
[ffdhe4096-src]: https://github.com/internetstandards/dhe_groups
[dh-avoid-selfgenerated]: https://crypto.stackexchange.com/questions/29926/what-diffie-hellman-parameters-should-i-use
[tls-dh-postfix-3p7]: https://www.postfix.org/postconf.5.html#smtpd_tls_dh1024_param_file

[certificate-transparency]: https://certificate.transparency.dev/
[ct-search]: https://crt.sh/
[wildcard-cert]: https://en.wikipedia.org/wiki/Wildcard_certificate#Examples
[security::wildcard-cert]: https://gist.github.com/joepie91/7e5cad8c0726fd6a5e90360a754fc568
[letsencrypt::limits]: https://letsencrypt.org/docs/rate-limits/

[certbot::github]: https://github.com/certbot/certbot
[certbot::certs-storage]: https://eff-certbot.readthedocs.io/en/latest/using.html#where-are-my-certificates
[certbot::log-rotation]: https://eff-certbot.readthedocs.io/en/latest/using.html#log-rotation
[certbot::docker]: https://eff-certbot.readthedocs.io/en/latest/install.html#alternative-1-docker
[certbot::standalone]: https://eff-certbot.readthedocs.io/en/latest/using.html#standalone
[certbot::renew]: https://eff-certbot.readthedocs.io/en/latest/using.html#renewing-certificates
[certbot::automated-renewal]: https://eff-certbot.readthedocs.io/en/latest/using.html#automated-renewals
[certbot::automated-renewal::example-systemd-timer]: https://github.com/orgs/docker-mailserver/discussions/3917#discussioncomment-8661690
[certbot::custom-ca]: https://eff-certbot.readthedocs.io/en/latest/using.html#changing-the-acme-server
[certbot::webroot]: https://eff-certbot.readthedocs.io/en/latest/using.html#webroot

[nginx-proxy::github]: https://github.com/nginx-proxy/nginx-proxy
[acme-companion::github]: https://github.com/nginx-proxy/acme-companion
[acme-companion::docs]: https://github.com/nginx-proxy/acme-companion/tree/main/docs
[acme-companion::basic-setup]: https://github.com/nginx-proxy/acme-companion#basic-usage-with-the-nginx-proxy-container
[acme-companion::env-container]: https://github.com/nginx-proxy/acme-companion/blob/main/docs/Let's-Encrypt-and-ACME.md
[acme-companion::env-config]: https://github.com/nginx-proxy/acme-companion/blob/main/docs/Container-configuration.md
[acme-companion::troubleshooting]: https://github.com/nginx-proxy/acme-companion/blob/main/docs/Invalid-authorizations.md
[acme-companion::standalone]: https://github.com/nginx-proxy/acme-companion/blob/main/docs/Standalone-certificates.md
[acme-companion::standalone-changes]: https://github.com/nginx-proxy/acme-companion/blob/main/docs/Standalone-certificates.md#picking-up-changes-to-letsencrypt_user_data
[acme-companion::service-loop]: https://github.com/nginx-proxy/acme-companion/blob/main/docs/Container-utilities.md

[web::caddy]: https://caddyserver.com
[dockerhub::caddy]: https://hub.docker.com/_/caddy
[github::caddy-docker-proxy]: https://github.com/lucaslorentz/caddy-docker-proxy
[dms-pr-feedback::caddy-provisioning-gotcha]: https://github.com/docker-mailserver/docker-mailserver/pull/3485/files#r1297512818
[caddy-docs::tls-internal]: https://caddyserver.com/docs/caddyfile/directives/tls#syntax
[caddy-docs::key-type]: https://caddyserver.com/docs/caddyfile/options#key-type
[caddy::restrict-acme-provisioner]: https://caddy.community/t/is-there-a-way-on-a-caddyfile-to-force-a-specific-acme-ca/14506

[dms-discussion::gotcha-fqdn-bad-dns]: https://github.com/docker-mailserver/docker-mailserver/issues/3955#issuecomment-2027882633
