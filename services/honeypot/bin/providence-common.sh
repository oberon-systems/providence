# shellcheck shell=bash
#
# Shared helpers for the Providence honeypot scripts.
#
# Sourced, never executed. Callers set their own `set -euo pipefail`: a library
# that sets shell options changes the behaviour of whatever sourced it, which is
# rude when that caller is an interactive shell debugging a problem.
#
# Everything here is prefixed to keep the namespace of a sourcing script clean,
# except log/warn/die, which are used often enough that the prefix would only
# add noise.

# Repository or install root: the directory holding bin/ and etc/. Derived from
# this file rather than passed in, so the scripts work the same whether they run
# from a checkout or from /usr/local/lib/providence.
PROVIDENCE_SHARE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

log() {
	echo "==> $*"
}

warn() {
	echo "warning: $*" >&2
}

die() {
	echo "$*" >&2
	exit 1
}

# Fail with an actionable message rather than "command not found" from three
# frames deep. $2 names the package, since the binary rarely does.
require_cmd() {
	command -v "$1" > /dev/null 2>&1 \
		|| die "$1 is required but not installed${2:+, try installing $2}"
}

# $* describes the operation, so the message says what needed the privilege
# rather than just that something did.
require_root() {
	[ "$(id -u)" -eq 0 ] || die "$* needs root, re-run under sudo"
}

# Load the site config first and the shipped defaults second. The defaults use
# `: "${NAME:=...}"`, so whatever the site config or the environment already set
# survives; see etc/honeypot.conf.
providence_load_config() {
	local site="${PROVIDENCE_CONFIG:-/etc/providence/honeypot.conf}"

	# Deployment-supplied and absent from the repository, so there is nothing
	# for shellcheck to follow.
	if [ -r "$site" ]; then
		# shellcheck source=/dev/null
		. "$site"
	fi

	# Resolved from PROVIDENCE_SHARE at runtime, which shellcheck cannot do.
	# shellcheck source=/dev/null
	. "$PROVIDENCE_SHARE/etc/honeypot.conf"
}

# Print the PROVIDENCE_FLEET line for an image, or nothing. The fleet is a
# whitespace table, so the parsing is a read loop rather than anything clever.
providence_fleet_line() {
	local want="$1" slot image ip ports

	while read -r slot image ip ports; do
		[ -n "$slot" ] || continue
		case "$slot" in \#*) continue ;; esac
		if [ "$image" = "$want" ]; then
			echo "$slot $image $ip $ports"
			return 0
		fi
	done <<< "$PROVIDENCE_FLEET"

	return 1
}

# Every image named in the fleet, in slot order.
providence_fleet_images() {
	local slot image ip ports

	while read -r slot image ip ports; do
		[ -n "$slot" ] || continue
		case "$slot" in \#*) continue ;; esac
		echo "$image"
	done <<< "$PROVIDENCE_FLEET"
}

# Turn a typo into a clear error instead of a confusing failure further in,
# matching how iac/packer/Makefile guards its image names.
providence_check_image() {
	providence_fleet_line "$1" > /dev/null \
		|| die "unknown image '$1', fleet has: $(providence_fleet_images | tr '\n' ' ')"
}

# The tap for a slot. Interface names are capped at 15 characters by the kernel
# (IFNAMSIZ is 16 including the terminator), which is why this is built from the
# slot and not from the image name: "hptap-postgres-a1b2" would be silently
# rejected at creation time.
providence_tap() {
	echo "hptap$1"
}

# Locally administered MAC in QEMU's own 52:54:00 range, with the slot in the
# last octet so a captured frame identifies its guest with nothing else to hand.
providence_mac() {
	printf '52:54:00:66:00:%02x\n' "$1"
}

# Sortable, unique and self-describing: the image says what it was, the UTC
# stamp orders the spool by eye, and the suffix keeps two rotations within the
# same second apart.
providence_instance_id() {
	local image="$1" stamp suffix

	stamp="$(date -u +%Y%m%dT%H%M%SZ)"
	suffix="$(od -An -N2 -tx1 < /dev/urandom | tr -d ' \n')"

	echo "$image-$stamp-$suffix"
}

# The golden image for a name, located by glob exactly as iac/packer/Makefile
# does it, so an image renamed in its packer template needs no change here.
#
# The glob runs in a subshell so nullglob, which makes a pattern that matches
# nothing expand to nothing instead of to itself, is not left set for whatever
# sourced this.
providence_image_path() {
	local image="$1" found

	found="$(shopt -s nullglob; printf '%s\n' "$PROVIDENCE_IMAGE_ROOT/$image"/*.qcow2 | head -1)"
	[ -n "$found" ] \
		|| die "no qcow2 in $PROVIDENCE_IMAGE_ROOT/$image, run 'make packer build-$image' first"

	echo "$found"
}

providence_run_dir() {
	echo "$PROVIDENCE_STATE_ROOT/run/$1"
}

# The live instance for an image, or nothing. Instance directories carry the
# image in their name, and only one instance per image runs at a time.
#
# Instance ids embed a fixed-width UTC stamp, so the glob's own lexical order is
# chronological and the last match is the newest.
providence_current_instance() {
	local image="$1" dirs=()

	# shellcheck disable=SC2207  # the glob is ours, not user input, and cannot split
	dirs=($(shopt -s nullglob; printf '%s\n' "$PROVIDENCE_STATE_ROOT/run/$image-"*/))
	[ ${#dirs[@]} -gt 0 ] || return 1

	basename "${dirs[-1]}"
}

# Serialise everything that touches one image's instance. Rotation under systemd
# and a hand-run `make honeypot stop-redis` are otherwise free to interleave,
# which is how an overlay ends up handed off twice or not at all.
#
# The lock is held for as long as the caller's shell lives, since the descriptor
# stays open; callers do not release it explicitly.
providence_lock() {
	local image="$1" lock="$PROVIDENCE_STATE_ROOT/lock/$1.lock"

	mkdir -p "$(dirname "$lock")"
	exec 9> "$lock"
	flock -w 30 9 || die "another operation on '$image' is still running"
}
