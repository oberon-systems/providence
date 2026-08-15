# Honeypot fleet operations for Providence.
#
# Normally reached from the repo root as `make honeypot <target>`. Standalone
# use works too.
#
# Everything here is the development path: the fleet runs out of the checkout,
# as the invoking user, with its state under var/ which git ignores. A real
# deployment does not go through this Makefile at all -- it installs the scripts
# and units with `make honeypot install` and drives them with systemctl.

BIN := $(CURDIR)/bin

REPO_ROOT := $(abspath $(CURDIR)/../..)

# Golden images come from where packer puts them, located by glob exactly as
# iac/packer/Makefile does it.
PROVIDENCE_IMAGE_ROOT ?= $(REPO_ROOT)/build
PROVIDENCE_STATE_ROOT ?= $(REPO_ROOT)/var/lib
PROVIDENCE_SPOOL_ROOT ?= $(REPO_ROOT)/var/spool
PROVIDENCE_USER ?= $(shell id -un)

# /dev/null rather than unset, so a development run never picks up a deployment
# config that happens to be installed on the same machine. It is readable and
# empty, which is what the scripts want from a config that is not there.
PROVIDENCE_CONFIG ?= /dev/null

# sudo drops the environment, so the settings above have to be handed across
# explicitly rather than exported. Set SUDO= to run without it, which is what
# the systemd path effectively does.
SUDO ?= sudo

ENV := PROVIDENCE_IMAGE_ROOT='$(PROVIDENCE_IMAGE_ROOT)' \
	PROVIDENCE_STATE_ROOT='$(PROVIDENCE_STATE_ROOT)' \
	PROVIDENCE_SPOOL_ROOT='$(PROVIDENCE_SPOOL_ROOT)' \
	PROVIDENCE_USER='$(PROVIDENCE_USER)' \
	PROVIDENCE_CONFIG='$(PROVIDENCE_CONFIG)'

# The fleet table is the source of truth for which images exist, so read it from
# the shipped config rather than keeping a second list here. This shows the
# shipped default; a deployment's own config is not consulted.
IMAGES := $(shell . $(CURDIR)/etc/honeypot.conf; \
	echo "$$PROVIDENCE_FLEET" | awk 'NF && $$1 !~ /^#/ { print $$2 }')

# Where `install` puts things. The units name these paths literally, so a change
# here means a change there.
PREFIX ?= /usr/local
LIBDIR ?= $(PREFIX)/lib/providence
UNITDIR ?= /etc/systemd/system
CONFDIR ?= /etc/providence

.DEFAULT_GOAL := help

.PHONY: help net-up net-down net-status ruleset status space prune \
	start-all stop-all rotate-all install uninstall clean

help:
	@echo "Fleet: $(IMAGES)"
	@echo
	@echo "Targets:"
	@echo "  net-up           Create the bridge, start DHCP, install the ruleset"
	@echo "  net-down         Remove all of it"
	@echo "  net-status       Show the bridge, taps, leases and rule counters"
	@echo "  ruleset          Print the nftables ruleset without applying it"
	@echo "  start-<image>    Start one guest, for example start-redis"
	@echo "  stop-<image>     Destroy it and spool its evidence"
	@echo "  rotate-<image>   Stop it, spool, and start a fresh one"
	@echo "  start-all        Start every guest in the fleet"
	@echo "  stop-all         Stop every guest"
	@echo "  rotate-all       Rotate every guest"
	@echo "  status           Report every instance, live and spooled"
	@echo "  space            Free space against the collection floor"
	@echo "  prune            Apply the retention policy to the spool"
	@echo "  install          Install scripts, config and units onto the system"
	@echo "  uninstall        Remove them"
	@echo "  clean            Remove the development state under var/"

net-up:
	@$(SUDO) $(ENV) $(BIN)/providence-net up

net-down:
	@$(SUDO) $(ENV) $(BIN)/providence-net down

net-status:
	@$(ENV) $(BIN)/providence-net status

ruleset:
	@$(ENV) $(BIN)/providence-net ruleset

# The scripts validate the image name against the fleet and say what they have,
# so a typo needs no separate guard here.
start-%:
	@$(SUDO) $(ENV) $(BIN)/providence-vm start $*

stop-%:
	@$(SUDO) $(ENV) $(BIN)/providence-vm stop $*

rotate-%:
	@$(SUDO) $(ENV) $(BIN)/providence-rotate rotate $*

start-all:
	@for image in $(IMAGES); do $(MAKE) --no-print-directory start-$$image || exit 1; done

stop-all:
	@for image in $(IMAGES); do $(MAKE) --no-print-directory stop-$$image || exit 1; done

rotate-all:
	@$(SUDO) $(ENV) $(BIN)/providence-rotate rotate-all

status:
	@$(ENV) $(BIN)/providence-vm status

space:
	@$(ENV) $(BIN)/providence-rotate space

prune:
	@$(ENV) $(BIN)/providence-rotate prune

# The config is installed only when it is not already there, since it is the one
# file a deployment is expected to have edited.
install:
	$(SUDO) install -d $(LIBDIR)/bin $(LIBDIR)/etc $(CONFDIR)
	$(SUDO) install -m 0755 bin/providence-net bin/providence-overlay \
		bin/providence-rotate bin/providence-vm $(LIBDIR)/bin/
	$(SUDO) install -m 0644 bin/providence-common.sh $(LIBDIR)/bin/
	$(SUDO) install -m 0644 etc/honeypot.conf $(LIBDIR)/etc/
	$(SUDO) install -m 0644 README.md $(LIBDIR)/
	@test -f $(CONFDIR)/honeypot.conf \
		|| $(SUDO) install -m 0644 etc/honeypot.conf $(CONFDIR)/honeypot.conf
	$(SUDO) install -m 0644 systemd/providence-net.service \
		systemd/providence-vm@.service systemd/providence-prune.service \
		systemd/providence-prune.timer $(UNITDIR)/
	$(SUDO) systemctl daemon-reload
	@echo "==> installed into $(LIBDIR), units in $(UNITDIR)"
	@echo "==> create the '$(PROVIDENCE_USER)' account, then:"
	@echo "    systemctl enable --now providence-net.service"
	@echo "    systemctl enable --now providence-vm@redis.service"
	@echo "    systemctl enable --now providence-prune.timer"

# Leaves $(CONFDIR) alone: it holds the deployment's own edits, and the spool
# holds evidence nobody asked to delete.
uninstall:
	$(SUDO) rm -f $(UNITDIR)/providence-net.service \
		$(UNITDIR)/providence-vm@.service \
		$(UNITDIR)/providence-prune.service \
		$(UNITDIR)/providence-prune.timer
	$(SUDO) rm -rf $(LIBDIR)
	$(SUDO) systemctl daemon-reload
	@echo "==> $(CONFDIR) and the spool were left in place"

# Overlays are created by root, so removing them needs it too.
clean:
	$(SUDO) rm -rf $(REPO_ROOT)/var
	@echo "==> removed $(REPO_ROOT)/var"
