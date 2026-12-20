#!/usr/bin/env python3
import argparse,base64,calendar,json,subprocess,time

parser = argparse.ArgumentParser(description='Traefik acme.json key and cert extractor utility.')
parser.add_argument('filepath', metavar='<filepath>', help='Path to acme.json')
parser.add_argument('fqdn',     metavar='<FQDN>',     help="FQDN to match in a certificates 'main' or 'sans' field")

# Only one of these options can be used at a time, `const` is the key value that will be queried:
key_or_cert = parser.add_mutually_exclusive_group(required=True)
key_or_cert.add_argument('--key',  dest='requested', action='store_const', const='key',         help='Output the key data to stdout')
key_or_cert.add_argument('--cert', dest='requested', action='store_const', const='certificate', help='Output the cert data to stdout')

args = parser.parse_args()

def has_fqdn(domains, fqdn):
    main = domains.get('main', '')
    sans = domains.get('sans', [])
    return main == fqdn or fqdn in sans

# Returns the certificate expiry (notAfter) as a Unix timestamp, or None if it can not be determined.
# Python has no public stdlib API for this, so the `openssl` CLI is used (the first PEM block is the leaf cert):
def not_after(certificate):
    try:
        pem = base64.b64decode(certificate)
        output = subprocess.run(['openssl', 'x509', '-noout', '-enddate'], input=pem, capture_output=True, check=True).stdout
        # Output: `notAfter=Jan  1 00:00:00 2030 GMT`
        return calendar.timegm(time.strptime(output.decode().strip().split('=', 1)[1], '%b %d %H:%M:%S %Y %Z'))
    except Exception:
        return None

# Searches the acme.json data for the target FQDN. Among all matches (of all resolvers)
# the one that expires last is chosen, so an expired cert is not preferred over its renewal.
# On equal expiry (or when no expiry can be read) the first match wins. `--key` and `--cert`
# are separate invocations, both must pick the same entry, so this must be deterministic.
# Returns the requested key or cert:
def retrieve_data():
    with open(args.filepath) as json_file:
        acme_data = json.load(json_file)
    matches = []
    for key, value in acme_data.items():
        try:
            certs = value['Certificates'] or []
            for cert in certs:
                try:
                    # Entries missing an expected key are skipped without affecting the others:
                    # Certificates: [{domain: [main, sans], key, certificate}]
                    if has_fqdn(cert['domain'], args.fqdn) and cert['key'] and cert['certificate']:
                        matches.append(cert)
                except (KeyError, TypeError, AttributeError):
                    continue
        except (KeyError, TypeError, AttributeError):
            continue

    best, best_expiry = None, None
    for cert in matches:
        expiry = not_after(cert['certificate'])
        if expiry is not None and (best_expiry is None or expiry > best_expiry):
            best, best_expiry = cert, expiry
    if best is None and matches:
        best = matches[0]
    return best[args.requested] if best else None

# No match == 'None', we convert to empty string for
# existing error handling:
result = retrieve_data() or ''
print(result)
