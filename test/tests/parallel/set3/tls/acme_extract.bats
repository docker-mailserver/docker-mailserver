load "${REPOSITORY_ROOT}/test/helper/common"

BATS_TEST_NAME_PREFIX='[Security] (TLS) (acme_extract.py) '

# `acme_extract.py` is run in a throwaway container (`openssl` is used by the script to read the expiry).
# Test certificates are generated at runtime, with far-away dates so the tests do not depend on the current date.
# Each cert has its own key, so a mismatch between the selected `--key` and `--cert` output is detected.
# Names: `expired` (2001), `valid` (2098), `newest` (2099), `tie1` + `tie2` (both 2097).

function setup_file() {
  export ACME_DIR
  ACME_DIR=$(mktemp -d -p "${BATS_FILE_TMPDIR}" -t 'acme_XXX')

  # Run as the current user so the generated files can be read afterwards:
  run docker run --rm --user "$(id -u):$(id -g)" --volume "${ACME_DIR}:/data" --workdir /data --entrypoint bash "${IMAGE_NAME}" -c '
    function gen() {
      openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
        -keyout "${1}.key" -out "${1}.crt" -subj "/CN=Test" -not_before 20000101000000Z -not_after "${2}"
    }
    gen expired 20010101000000Z
    gen valid   20980101000000Z
    gen newest  20990101000000Z
    gen tie1    20970101000000Z
    gen tie2    20970101000000Z
  '
  assert_success
}

# Creates an `acme.json` from: <file> <resolver>=<name>[:<flag>],<name>... ...
# - Each <name> is a generated cert + key. All entries match `mail.example.test`.
# - Flags: `other` (entry is for `other.example.test`), `badcert` (garbage certificate), `nokey` (no key field).
function _create_acme_json() {
  local FILE=${1}
  shift

  run docker run --rm --user "$(id -u):$(id -g)" --volume "${ACME_DIR}:/data" --entrypoint python3 "${IMAGE_NAME}" -I -c '
import base64, json, sys
def b64(data): return base64.b64encode(data).decode()
acme = {}
for spec in sys.argv[2:]:
    resolver, entries = spec.split("=")
    certs = []
    for entry in entries.split(","):
        name, _, flag = entry.partition(":")
        cert = {
            "domain": {"main": "Test", "sans": ["other.example.test" if flag == "other" else "mail.example.test"]},
            "certificate": b64(b"not a certificate") if flag == "badcert" else b64(open(f"/data/{name}.crt", "rb").read()),
            "key": b64(open(f"/data/{name}.key", "rb").read()),
        }
        if flag == "nokey": del cert["key"]
        certs.append(cert)
    acme[resolver] = {"Account": {}, "Certificates": certs}
json.dump(acme, open(sys.argv[1], "w"))
' "/data/${FILE}" "$@"
  assert_success
}

function _extract() {
  docker run --rm --volume "${ACME_DIR}:/data:ro" --entrypoint acme_extract.py "${IMAGE_NAME}" "/data/${1}" 'mail.example.test' "--${2}"
}

# Both invocations (as used by DMS) must return the cert and key of the same entry, `name`:
function _should_select() {
  local FILE=${1}
  local NAME=${2}

  run _extract "${FILE}" 'cert'
  assert_success
  assert_output "$(base64 -w0 "${ACME_DIR}/${NAME}.crt")"

  run _extract "${FILE}" 'key'
  assert_success
  assert_output "$(base64 -w0 "${ACME_DIR}/${NAME}.key")"
}

@test "Should select the valid cert when an expired cert is listed first" {
  _create_acme_json 'a.json' 'le=expired,valid'
  _should_select 'a.json' 'valid'
}

@test "Should select the valid cert when an expired cert is listed last" {
  _create_acme_json 'a.json' 'le=valid,expired'
  _should_select 'a.json' 'valid'
}

@test "Should select the cert with the latest expiry, regardless of order" {
  _create_acme_json 'a.json' 'le=valid,newest,expired'
  _should_select 'a.json' 'newest'

  _create_acme_json 'b.json' 'le=newest,valid'
  _should_select 'b.json' 'newest'
}

@test "Should compare certs of all resolvers" {
  _create_acme_json 'a.json' 'first=expired' 'second=valid'
  _should_select 'a.json' 'valid'

  _create_acme_json 'b.json' 'first=newest' 'second=valid,expired'
  _should_select 'b.json' 'newest'

  _create_acme_json 'c.json' 'first=valid,expired' 'second=newest'
  _should_select 'c.json' 'newest'
}

@test "Should select the first of certs with the same expiry" {
  _create_acme_json 'a.json' 'le=tie1,tie2'
  _should_select 'a.json' 'tie1'

  _create_acme_json 'b.json' 'le=tie2,tie1'
  _should_select 'b.json' 'tie2'
}

@test "Should ignore a cert that can not be parsed" {
  _create_acme_json 'a.json' 'le=newest:badcert,expired,valid'
  _should_select 'a.json' 'valid'
}

@test "Should select the first match when no cert can be parsed" {
  _create_acme_json 'a.json' 'le=newest:badcert,valid:badcert'
  run _extract 'a.json' 'key'
  assert_success
  assert_output "$(base64 -w0 "${ACME_DIR}/newest.key")"
}

@test "Should skip an entry with a missing field instead of ending the search" {
  _create_acme_json 'a.json' 'le=newest:nokey,valid'
  _should_select 'a.json' 'valid'
}

@test "Should not select a cert for another FQDN" {
  _create_acme_json 'a.json' 'le=newest:other,valid'
  _should_select 'a.json' 'valid'

  _create_acme_json 'b.json' 'le=newest:other'
  run _extract 'b.json' 'cert'
  assert_success
  assert_output ''
}
