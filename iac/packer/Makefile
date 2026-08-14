# Image builds for Providence.
#
# Normally reached from the repo root, which passes the pinned packer binary
# down through $(MAKE) -C. Standalone use works too, in which case PACKER falls
# back to whatever is on PATH.

PACKER ?= packer

REPO_ROOT := $(abspath $(CURDIR)/../..)
OUTPUT_ROOT ?= $(REPO_ROOT)/build

# Every directory holding a template is an image, so a derived image only has
# to be dropped in next to base/ to gain its own build-/rebuild- targets.
IMAGES := $(sort $(notdir $(patsubst %/,%,$(dir $(wildcard */*.pkr.hcl)))))

.DEFAULT_GOAL := help

.PHONY: help build-all rebuild-all validate clean

help:
	@echo "Images: $(IMAGES)"
	@echo
	@echo "Targets:"
	@echo "  build-<image>    Build one image, for example build-base"
	@echo "  rebuild-<image>  Discard the artifact and plugins, then build"
	@echo "  build-all        Build every image"
	@echo "  rebuild-all      Rebuild every image from scratch"
	@echo "  validate         Initialise the plugins and validate every template"
	@echo "  clean            Remove $(OUTPUT_ROOT)"

build-all:
	@for image in $(IMAGES); do \
		echo "###  Building $$image  ###"; \
		$(MAKE) build-$$image || exit 1; \
		echo; \
	done

rebuild-all:
	@for image in $(IMAGES); do \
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

# -force replaces a previous artifact instead of refusing to start.
build-%:
	$(call check_image,$*)
	@echo "==> building $* into $(OUTPUT_ROOT)/$*"
	cd $* && $(PACKER) init .
	cd $* && $(PACKER) build -force \
		-var 'output_directory=$(OUTPUT_ROOT)/$*' .

# Packer has no build cache, so the only thing a rebuild can actually discard
# is the previous artifact and the pinned plugin versions.
rebuild-%:
	$(call check_image,$*)
	@echo "==> rebuilding $* from scratch"
	rm -rf $(OUTPUT_ROOT)/$*
	cd $* && $(PACKER) init -upgrade .
	cd $* && $(PACKER) build -force \
		-var 'output_directory=$(OUTPUT_ROOT)/$*' .

validate:
	@for image in $(IMAGES); do \
		echo "==> validating $$image"; \
		( cd $$image && $(PACKER) init . > /dev/null && $(PACKER) validate . ) \
			|| exit 1; \
	done

clean:
	rm -rf $(OUTPUT_ROOT)
