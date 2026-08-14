# Image builds for Providence.
#
# Normally reached from the repo root, which passes the pinned packer binary
# down through $(MAKE) -C. Standalone use works too, in which case PACKER falls
# back to whatever is on PATH.

PACKER ?= packer
QEMU ?= qemu-system-x86_64

REPO_ROOT := $(abspath $(CURDIR)/../..)
OUTPUT_ROOT ?= $(REPO_ROOT)/build

# Settings for `run-<image>` only; they have nothing to do with the built image.
RUN_MEMORY ?= 512
RUN_CPUS ?= 2
RUN_SSH_PORT ?= 2222

# Guest ports each image should expose to the host under `run-<image>`, so its
# service can actually be probed. Port 22 is always forwarded.
RUN_PORTS_postgres ?= 5432
RUN_PORTS_redis ?= 6379

# Every directory holding a template is an image, so a derived image only has
# to be dropped in next to base/ to gain its own build-/rebuild- targets.
IMAGES := $(sort $(notdir $(patsubst %/,%,$(dir $(wildcard */*.pkr.hcl)))))

# base is what every other image is cut from, so it has to be built first. The
# alphabetical order of $(IMAGES) happens to agree today, but a future image
# sorting before "base" would otherwise build against a missing artifact.
BASE_IMAGE := base
DERIVED_IMAGES := $(filter-out $(BASE_IMAGE),$(IMAGES))
ORDERED_IMAGES := $(BASE_IMAGE) $(DERIVED_IMAGES)

.DEFAULT_GOAL := help

.PHONY: help build-all rebuild-all validate clean

help:
	@echo "Images: $(IMAGES)"
	@echo
	@echo "Targets:"
	@echo "  build-<image>    Build one image, for example build-base"
	@echo "  rebuild-<image>  Discard the artifact and plugins, then build"
	@echo "  run-<image>      Boot a throwaway copy to look inside it"
	@echo "  build-all        Build every image"
	@echo "  rebuild-all      Rebuild every image from scratch"
	@echo "  validate         Initialise the plugins and validate every template"
	@echo "  clean            Remove $(OUTPUT_ROOT)"

build-all:
	@for image in $(ORDERED_IMAGES); do \
		echo "###  Building $$image  ###"; \
		$(MAKE) build-$$image || exit 1; \
		echo; \
	done

rebuild-all:
	@for image in $(ORDERED_IMAGES); do \
		echo "###  Rebuilding $$image  ###"; \
		$(MAKE) rebuild-$$image || exit 1; \
		echo; \
	done

# Turns a typo into a clear error instead of a confusing packer failure. Kept
# inline rather than as a prerequisite, which make would treat as an
# intermediate file and then try to delete.
define check_image
	@case " $(IMAGES) " in \
		*" $(1) "*) ;; \
		*) echo "unknown image '$(1)', have: $(IMAGES)" >&2; exit 1 ;; \
	esac
endef

# Derived images boot the base artifact instead of an ISO, so its path is handed
# to them here rather than guessed relative to the template. Guessing would read
# from the repo tree even when OUTPUT_ROOT points somewhere else.
# -force replaces a previous artifact instead of refusing to start.
define packer_build
	@if [ "$(1)" != "$(BASE_IMAGE)" ]; then \
		base=$$(ls $(OUTPUT_ROOT)/$(BASE_IMAGE)/*.qcow2 2> /dev/null | head -1); \
		if [ -z "$$base" ]; then \
			echo "$(1) derives from $(BASE_IMAGE), which is not built yet." >&2; \
			echo "run 'make build-$(BASE_IMAGE)' first" >&2; \
			exit 1; \
		fi; \
		echo "==> deriving from $$base"; \
		base_var="-var base_image=$$base"; \
	fi; \
	cd $(1) && $(PACKER) init $(2) . && \
	$(PACKER) build -force $$base_var \
		-var 'output_directory=$(OUTPUT_ROOT)/$(1)' .
endef

build-%:
	$(call check_image,$*)
	@echo "==> building $* into $(OUTPUT_ROOT)/$*"
	$(call packer_build,$*,)

# Packer has no build cache, so the only thing a rebuild can actually discard
# is the previous artifact and the pinned plugin versions.
rebuild-%:
	$(call check_image,$*)
	@echo "==> rebuilding $* from scratch"
	rm -rf $(OUTPUT_ROOT)/$*
	$(call packer_build,$*,-upgrade)

# snapshot=on keeps every write in a throwaway overlay, so poking around inside
# a guest can never modify the artifact that was just built.
run-%:
	$(call check_image,$*)
	@image=$$(ls $(OUTPUT_ROOT)/$*/*.qcow2 2> /dev/null | head -1); \
	if [ -z "$$image" ]; then \
		echo "no image in $(OUTPUT_ROOT)/$*, run 'make build-$*' first" >&2; \
		exit 1; \
	fi; \
	fwd="hostfwd=tcp::$(RUN_SSH_PORT)-:22"; \
	for port in $(RUN_PORTS_$*); do \
		fwd="$$fwd,hostfwd=tcp::1$$port-:$$port"; \
		echo "==> guest port $$port on localhost:1$$port"; \
	done; \
	echo "==> $$image"; \
	echo "==> console on this terminal, quit with Ctrl-a x"; \
	echo "==> ssh root@localhost -p $(RUN_SSH_PORT)"; \
	$(QEMU) -enable-kvm -m $(RUN_MEMORY) -smp $(RUN_CPUS) \
		-drive file="$$image",if=virtio,snapshot=on \
		-netdev user,id=net0,$$fwd \
		-device virtio-net,netdev=net0 \
		-nographic

validate:
	@for image in $(IMAGES); do \
		echo "==> validating $$image"; \
		( cd $$image && $(PACKER) init . > /dev/null && $(PACKER) validate . ) \
			|| exit 1; \
	done

clean:
	rm -rf $(OUTPUT_ROOT)
