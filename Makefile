# Developer entry points for Providence. Run `make` for the target list.

PROJECT := providence
VENV ?= .venv
PYTHON := $(VENV)/bin/python3
PIP := $(VENV)/bin/pip

VERSION := $(shell sed -n 's/^  version: \(.*\)/\1/p' .cz.yaml)

# Pinned so every machine and CI run lints the templates with the same binary.
PACKER_VERSION ?= 1.16.0
TOOLS := .tools
PACKER_HOME := $(TOOLS)/packer/$(PACKER_VERSION)
PACKER_ARCH := $(shell uname -m | sed -e 's/x86_64/amd64/' -e 's/aarch64/arm64/')
PACKER_ZIP := packer_$(PACKER_VERSION)_linux_$(PACKER_ARCH).zip
PACKER_URL := https://releases.hashicorp.com/packer/$(PACKER_VERSION)

# Use the system packer only when it already is the pinned version, otherwise
# fall back to a repo-local install under $(TOOLS)/, which git ignores.
SYSTEM_PACKER_VERSION := \
	$(shell packer version 2> /dev/null | sed -n 's/^Packer v\([0-9.]*\).*/\1/p')
ifeq ($(SYSTEM_PACKER_VERSION),$(PACKER_VERSION))
PACKER := $(shell command -v packer)
else
PACKER := $(CURDIR)/$(PACKER_HOME)/packer
endif
PACKER_BIN_DIR := $(patsubst %/,%,$(dir $(PACKER)))

# Keep the downloaded packer plugins inside the repo as well.
export PACKER_PLUGIN_PATH := $(CURDIR)/$(TOOLS)/packer-plugins

# Context cache: a GraphRAG service that indexes this repository and serves it
# to Claude Code over MCP. Vendored by tag into an ignored directory rather than
# committed, so the pin is a one-line change here.
CONTEXT_REPO ?= https://github.com/oberon-systems/claude-context-mcp
CONTEXT_VERSION ?= v0.2.1
CACHE := .cache
CONTEXT_DIR := $(CACHE)/claude-context-mcp
CACHE_ENV := $(CACHE)/env
CACHE_PORT ?= 3000
DOCKER ?= docker

# Process substitution in the shell target needs bash, not sh.
SHELL := /bin/bash

.DEFAULT_GOAL := help

PACKER_DIR := iac/packer

# `make packer <target>` reads as a subcommand, but make sees two goals. Absorb
# everything after the subdivision name into do-nothing rules so only the
# delegation runs. Root target names are left alone, otherwise make warns about
# the override.
SUBS := packer cache
ROOT_GOALS := help init shell lint check $(SUBS)
ifneq (,$(filter $(firstword $(MAKECMDGOALS)),$(SUBS)))
SUBARGS := $(wordlist 2,$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
$(eval $(filter-out $(ROOT_GOALS),$(SUBARGS)):;@:)
endif

.PHONY: help init shell lint check packer cache cache-status require-venv \
	require-packer require-docker

help:  ## Show the current version and the available targets
	@echo "$(PROJECT) $(VERSION)"
	@echo
	@echo "Targets:"
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  %-8s %s\n", $$1, $$2}' \
		$(MAKEFILE_LIST)
	@echo
	@echo "  packer <target>"
	@echo
	@$(MAKE) --no-print-directory -C $(PACKER_DIR) help | sed 's/^\(.\)/      \1/'
	@echo
	@echo "  cache <target>"
	@echo
	@echo "      status    Show whether the cache runs and whether it is used"
	@echo "      fetch     Clone $(CONTEXT_VERSION) into $(CONTEXT_DIR)"
	@echo "      env       Regenerate $(CACHE_ENV) with a new password"
	@echo "      clean     Remove $(CACHE) entirely, database included"
	@if [ -f $(CONTEXT_DIR)/Makefile ]; then \
		$(MAKE) --no-print-directory -C $(CONTEXT_DIR) help \
			| sed 's/^\(.\)/      \1/'; \
	else \
		echo "      not fetched yet, run 'make cache fetch' for the rest"; \
	fi
	@echo

init: require-packer $(CONTEXT_DIR)/.env  ## Create the virtualenv and install the pre-commit hooks
	python3 -m venv --prompt $(PROJECT) $(VENV)
	$(PIP) install --upgrade pip
	$(PIP) install pre-commit commitizen 'wyld-cz>=0.2.1'
	$(VENV)/bin/pre-commit install
	@echo "Initialization complete. Run 'make shell' to get an activated shell."

# The PATH export matters: the git pre-commit hook does not go through `make
# lint`, so a shell started here is what puts the pinned packer in front of any
# system install for `cz commit`.
shell: require-venv require-packer  ## Open an interactive subshell with the virtualenv activated
	@$(SHELL) --rcfile <(cat ~/.bashrc 2> /dev/null; \
		echo 'export PATH="$(PACKER_BIN_DIR):$$PATH"'; \
		echo 'source $(CURDIR)/$(VENV)/bin/activate') -i

lint: require-venv require-packer  ## Run the pre-commit hooks over every file
	PATH="$(PACKER_BIN_DIR):$$PATH" $(VENV)/bin/pre-commit run --all-files

check: lint  ## Alias for lint

# iac/packer/Makefile owns the image list, so everything image-shaped is passed
# straight through: `make packer build-all`, `make packer clean`, `make packer`.
packer: require-packer
	@$(MAKE) --no-print-directory -C $(PACKER_DIR) PACKER='$(PACKER)' $(SUBARGS)

# The vendored repository owns build, up, down, index, psql and the rest, so
# those are passed straight through: `make cache up`, `make cache build`.
# Only status, fetch, env and clean are ours: they concern the checkout itself,
# or this repository's view of it.
cache:
	@case "$(firstword $(SUBARGS))" in \
	clean) \
		test -n "$(FORCE)" || { \
			echo "This removes $(CACHE) entirely: the database, the generated"; \
			echo "env and the checkout. Everything is rebuilt by 'make cache up'."; \
			read -r -p "Continue? [y/N] " reply; \
			case "$$reply" in [yY]*) ;; *) echo "aborted"; exit 1 ;; esac; \
		}; \
		: 'Upstream clean stops the stack and empties the data directory from'; \
		: 'inside the postgres service, which is the only place with rights to'; \
		: 'its files. Once empty, the directory itself goes with a plain rm:'; \
		: 'removing an entry needs write permission on $(CACHE), which is ours,'; \
		: 'not ownership of the entry.'; \
		test ! -d $(CONTEXT_DIR) || $(MAKE) --no-print-directory \
			-C $(CONTEXT_DIR) clean FORCE=1; \
		rm -rf $(CACHE); \
		test ! -e $(CACHE) || { \
			echo "could not remove $(CACHE), is the stack still running?" >&2; \
			exit 1; \
		}; \
		echo "removed $(CACHE)" ;; \
	fetch) \
		rm -rf $(CONTEXT_DIR); \
		$(MAKE) --no-print-directory $(CONTEXT_DIR)/.env ;; \
	env) \
		rm -f $(CACHE_ENV); \
		$(MAKE) --no-print-directory $(CONTEXT_DIR)/.env; \
		echo "a new password only reaches the database after 'make cache clean'" ;; \
	status) \
		$(MAKE) --no-print-directory cache-status ;; \
	*) \
		$(MAKE) --no-print-directory require-docker; \
		test -e $(CONTEXT_DIR)/.env \
			|| $(MAKE) --no-print-directory $(CONTEXT_DIR)/.env; \
		$(MAKE) --no-print-directory -C $(CONTEXT_DIR) $(SUBARGS) ;; \
	esac

# git reports a missing tag as a missing *branch*, which sends people looking
# for the wrong thing. Say which tag was asked for and where it was looked for.
$(CONTEXT_DIR)/Makefile:
	@mkdir -p $(CACHE)
	@git clone --depth 1 --branch $(CONTEXT_VERSION) \
		$(CONTEXT_REPO) $(CONTEXT_DIR) 2>&1 || { \
		echo; \
		echo "could not check out $(CONTEXT_VERSION) from $(CONTEXT_REPO)." >&2; \
		echo "the tag may not be pushed yet; 'git ls-remote --tags' lists what is." >&2; \
		rm -rf $(CONTEXT_DIR); \
		exit 1; \
	}

# Kept outside the checkout on purpose. `cache fetch` deletes the checkout to
# honour a changed tag, and a generated password that vanished with it would
# leave the surviving pgdata unreachable.
#
# The prerequisite is order-only: the checkout has to exist first, but a
# re-clone makes it newer than this file, and a plain prerequisite would then
# regenerate the password behind a database that still holds the old one.
$(CACHE_ENV): | $(CONTEXT_DIR)/Makefile
	@sed -e 's|^PROJECT_PATH=.*|PROJECT_PATH=$(CURDIR)|' \
		-e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$$(python3 -c \
			'import secrets; print(secrets.token_hex(16))')|" \
		-e 's|^DATA_DIR=.*|DATA_DIR=$(CURDIR)/$(CACHE)/pgdata|' \
		$(CONTEXT_DIR)/.env.example > $@
	@echo "wrote $@ from the upstream template, with a generated password"

$(CONTEXT_DIR)/.env: $(CACHE_ENV)
	@ln -sfn ../env $@

# Answers two questions at once: is the cache working, and is anything actually
# using it. `sessions` is the count of connected MCP clients, so zero there
# means Claude Code has not attached, however healthy the stack looks.
cache-status:
	@test -d $(CONTEXT_DIR) || { \
		echo "not fetched, run 'make cache fetch'"; exit 0; \
	}; \
	running=$$($(DOCKER) compose -f $(CONTEXT_DIR)/docker-compose.yaml \
		--env-file $(CACHE_ENV) ps --services --filter status=running 2>/dev/null \
		| tr '\n' ' '); \
	echo "containers: $${running:-none running}"; \
	health=$$(curl -fsS localhost:$(CACHE_PORT)/health 2>/dev/null \
		|| curl -sS localhost:$(CACHE_PORT)/health 2>/dev/null); \
	if [ -z "$$health" ]; then \
		echo "health:     unreachable on localhost:$(CACHE_PORT)"; \
	else \
		echo "health:     $$health"; \
	fi; \
	nodes=$$($(DOCKER) compose -f $(CONTEXT_DIR)/docker-compose.yaml \
		--env-file $(CACHE_ENV) exec -T postgres psql -U "$${POSTGRES_USER:-user}" \
		-d "$${POSTGRES_DB:-context}" -tAc 'select count(*) from graph_nodes' \
		2>/dev/null | tr -d '\r'); \
	echo "graph:      $${nodes:-unavailable} nodes"

require-venv:
	@test -x $(PYTHON) || { \
		echo "$(VENV) is missing or broken, run 'make init' first" >&2; \
		exit 1; \
	}

require-docker:
	@$(DOCKER) compose version > /dev/null 2>&1 || { \
		echo "$(DOCKER) with the compose plugin is required by the cache:" >&2; \
		echo "  https://docs.docker.com/engine/install/" >&2; \
		exit 1; \
	}

require-packer: $(PACKER)

# Only reachable when the system packer is absent or is the wrong version.
$(CURDIR)/$(PACKER_HOME)/packer:
	@echo "packer $(PACKER_VERSION) not on PATH, installing into $(PACKER_HOME)"
	@mkdir -p $(PACKER_HOME)
	curl -fsSL -o $(PACKER_HOME)/$(PACKER_ZIP) $(PACKER_URL)/$(PACKER_ZIP)
	curl -fsSL -o $(PACKER_HOME)/SHA256SUMS \
		$(PACKER_URL)/packer_$(PACKER_VERSION)_SHA256SUMS
	cd $(PACKER_HOME) && grep ' $(PACKER_ZIP)$$' SHA256SUMS | sha256sum -c -
	cd $(PACKER_HOME) && unzip -o -q $(PACKER_ZIP) packer && rm -f $(PACKER_ZIP)
	@$@ version
