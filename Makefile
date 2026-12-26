SHELL       := /bin/bash
.SHELLFLAGS += -e -u -o pipefail

export REPOSITORY_ROOT := $(CURDIR)
export IMAGE_NAME      ?= mailserver-testing:ci
export NAME            ?= $(IMAGE_NAME)

MAKEFLAGS              += --no-print-directory
BATS_FLAGS             ?= --timing
BATS_PARALLEL_JOBS     ?= 2

.PHONY: ALWAYS_RUN

# -----------------------------------------------
# --- Generic Targets ---------------------------
# -----------------------------------------------

all: lint build generate-accounts tests clean

build: ALWAYS_RUN
	@ docker build --file Containerfile --tag $(IMAGE_NAME) .

# `docker ps`:  Remove any lingering test containers
# `.gitignore`: Remove `test/duplicate_configs` and files copied via `make generate-accounts`
clean: ALWAYS_RUN
	-@ while read -r LINE; do CONTAINERS+=("$${LINE}"); done < <(docker ps -qaf name='^(dms-test|mail)_.*') ; \
		for CONTAINER in "$${CONTAINERS[@]}"; do docker rm -f "$${CONTAINER}"; done
	-@ while read -r LINE; do [[ $${LINE} =~ test/.+ ]] && FILES+=("/mnt$${LINE#test}"); done < .gitignore ; \
		docker run --rm -v "$(REPOSITORY_ROOT)/test/:/mnt" alpine ash -c "rm -rf $${FILES[@]}"

run-local-instance: ALWAYS_RUN
	bash -c 'sleep 8s ; ./setup.sh email add postmaster@example.test 123' &
	docker run --rm --interactive --tty --name dms-test_example \
		--env DMS_FQDN=mail.example.test \
		--env DMS_POSTFIX_INET_PROTOCOLS=ipv4 \
		--env DMS_DOVECOT_INET_PROTOCOLS=ipv4 \
		--env DMS_ENABLE_CLAMAV=0 \
		--env DMS_ENABLE_AMAVIS=0 \
		--env DMS_ENABLE_RSPAMD=0 \
		--env DMS_ENABLE_OPENDKIM=0 \
		--env DMS_ENABLE_OPENDMARC=0 \
		--env DMS_ENABLE_POLICYD_SPF=0 \
		--env DMS_ENABLE_SPAMASSASSIN=0 \
		--env DMS_SSL_TYPE=none \
		--env DMS_LOG_LEVEL=trace \
		$(IMAGE_NAME)

# -----------------------------------------------
# --- Tests  ------------------------------------
# -----------------------------------------------

generate-accounts: ALWAYS_RUN
	@ cp test/config/templates/postfix-accounts.cf test/config/postfix-accounts.cf
	@ cp test/config/templates/dovecot-masters.cf test/config/dovecot-masters.cf

tests: ALWAYS_RUN
# See https://github.com/docker-mailserver/docker-mailserver/pull/2857#issuecomment-1312724303
# on why `generate-accounts` is run before each set (TODO/FIXME)
	@ for DIR in tests/{serial,parallel/set{1,2,3,4}} ; do $(MAKE) generate-accounts "$${DIR}" ; done

tests/serial: ALWAYS_RUN
	@ shopt -s globstar ; ./test/bats/bin/bats $(BATS_FLAGS) test/$@/*.bats

tests/parallel/set%: ALWAYS_RUN
	@ shopt -s globstar ; $(REPOSITORY_ROOT)/test/bats/bin/bats $(BATS_FLAGS) \
		--no-parallelize-within-files \
		--jobs $(BATS_PARALLEL_JOBS) \
		test/$@/**/*.bats

test/%: ALWAYS_RUN
	@ shopt -s globstar nullglob ; ./test/bats/bin/bats $(BATS_FLAGS) test/tests/**/{$*,}.bats

# -----------------------------------------------
# --- Lints -------------------------------------
# -----------------------------------------------

lint: ALWAYS_RUN
	@ docker run --rm \
		--volume "$${REPOSITORY_ROOT}:/tmp:ro" \
		--tmpfs /tmp/docs/site \
		--tmpfs /tmp/.git \
		--tmpfs /tmp/test/bats \
		--tmpfs /tmp/test/duplicate_configs \
		--tmpfs /tmp/test/helper/bats-assert \
		--tmpfs /tmp/test/helper/bats-support \
		--env "CONFIG_FILE_HADOLINT=/tmp/.github/linter/hadolint.yaml" \
		--env "CONFIG_FILE_ZIZMOR=/tmp/.github/linter/zizmor.yaml" \
		--env "FIND_COMMAND_SHELLCHECK=( -name *.sh -or -name *.bash -or -name *.bats -or -path ./rootfs/usr/local/bin/* -not -name *.py )" \
		ghcr.io/georglauterbach/linter:0.6.4
