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

# Process substitution in the shell target needs bash, not sh.
SHELL := /bin/bash

.DEFAULT_GOAL := help

PACKER_DIR := iac/packer

# `make packer <target>` reads as a subcommand, but make sees two goals. Absorb
# everything after `packer` into do-nothing rules so only the delegation runs.
# Root target names are left alone, otherwise make warns about the override.
ROOT_GOALS := help init shell lint check packer
ifeq (packer,$(firstword $(MAKECMDGOALS)))
SUBARGS := $(wordlist 2,$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
$(eval $(filter-out $(ROOT_GOALS),$(SUBARGS)):;@:)
endif

.PHONY: help init shell lint check packer require-venv require-packer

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

init: require-packer  ## Create the virtualenv and install the pre-commit hooks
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

require-venv:
	@test -x $(PYTHON) || { \
		echo "$(VENV) is missing or broken, run 'make init' first" >&2; \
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
