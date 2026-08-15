# Honeypot Fleet

Runs the images `iac/packer/` builds as ephemeral guests, captures what happens
to them, and hands the evidence to the artifact extractor. A guest is reachable
from the internet, gets broken into, lives a few hours, and is destroyed; what
it wrote and what crossed its wire outlive it.

Nothing is installed inside a guest. The overlay it wrote to and the capture of
its traffic are both taken from the host side, which is why the pipeline can
call itself agentless.

## Requirements

- KVM (`/dev/kvm` writable), `qemu-system-x86_64`, `qemu-img`
- `nftables`, `iproute2`, `dnsmasq`, `tcpdump`
- root, for the network and for the two privileged phases of a guest's life
- images built by `make packer build-all`

## Usage

All targets are reached from the repo root through the `honeypot` subdivision:

```bash
make honeypot                  # list the fleet and the targets
make honeypot net-up           # bridge, DHCP and the ruleset
make honeypot net-down         # remove all of it
make honeypot net-status       # bridge, taps, leases and rule counters
make honeypot ruleset          # print the ruleset without applying it
make honeypot start-redis      # start one guest
make honeypot stop-redis       # destroy it and spool its evidence
make honeypot rotate-redis     # destroy it, spool, and start fresh
make honeypot start-all        # the whole fleet
make honeypot stop-all
make honeypot rotate-all
make honeypot status           # every instance, live and spooled
make honeypot space            # free space against the collection floor
make honeypot prune            # apply the retention policy
make honeypot install          # scripts, config and units onto the system
make honeypot uninstall
make honeypot clean            # remove the development state under var/
```

The scripts under `bin/` are the real interface and can be called directly,
which is what the units do and what is worth reaching for when debugging. Each
takes a subcommand and explains itself with `--help`:

| | |
|---|---|
| `providence-net` | `up`, `down`, `status`, `ruleset`, `tap-add`, `tap-del` |
| `providence-overlay` | `create`, `verify`, `seal` |
| `providence-vm` | `prepare`, `run`, `teardown`, `start`, `stop`, `status` |
| `providence-rotate` | `rotate`, `rotate-all`, `prune`, `space` |

This Makefile is the development path. It runs the fleet out of the checkout as
the invoking user, with state under `var/`, and it never reads
`/etc/providence/honeypot.conf`. A real deployment installs the scripts and
units instead and drives them with `systemctl`; see below.

Most targets call `sudo`, because creating a tap and loading a ruleset need
root. `make honeypot SUDO= ...` turns that off.

## Where everything goes

A live instance owns a directory under the state root, and that same directory
is what rotation renames into the spool. Nothing is copied and nothing is
rebuilt on the way, which is why the handoff is atomic and why the extractor
finds the evidence laid out exactly as the running guest left it.

```text
/var/lib/providence/
    run/<instance-id>/
        overlay.qcow2      everything the guest writes
        session.pcap       everything crossing its tap
        console.log        the serial console
        instance.env       image, slot, address, MAC, tap, node id, start time
        qemu.pid           the emulator
        tcpdump.pid        the capture
        qmp.sock           QEMU's control socket, for poking at a live guest
        tcpdump.log        why the capture died, when it does
    lock/<image>.lock      flock target, one per image
    net/
        dnsmasq.pid
        dnsmasq.leases     which guest holds which address
        dnsmasq.log        --log-dhcp output

/var/spool/providence/
    pending/<instance-id>/ retired, awaiting extraction
    done/<instance-id>/    extracted; the retention pass deletes from here only
```

Golden images are read, never written, from `/var/lib/providence/images/<image>/`
and located by glob rather than by name.

Under `make honeypot` all of this moves into the checkout, where git already
ignores it:

| | |
|---|---|
| Images | `build/` — where `make packer build-all` puts them |
| State | `var/lib/` |
| Spool | `var/spool/` |
| Config | none; `/etc/providence/honeypot.conf` is deliberately not read |

Keep the state root and the spool root on one filesystem. The handoff is a
rename, which is atomic within a filesystem and a copy across one, and the
script refuses rather than risking a truncated overlay that looks whole.

## Configuration

`etc/honeypot.conf` is shell, sourced by every script. It uses the
`: "${NAME:=value}"` form throughout, so precedence falls out with no logic to
enforce it: environment, then `/etc/providence/honeypot.conf`, then the shipped
defaults, each filling only what is still unset.

| | |
|---|---|
| `PROVIDENCE_IMAGE_ROOT` | where the golden images live |
| `PROVIDENCE_STATE_ROOT` | live instances, locks, DHCP state |
| `PROVIDENCE_SPOOL_ROOT` | handoff to the extractor |
| `PROVIDENCE_USER` | account the guests and captures run as |
| `PROVIDENCE_NODE_ID` | identifies this collector in the job spec |
| `PROVIDENCE_BRIDGE` | bridge name, default `hpbr0` |
| `PROVIDENCE_SUBNET` | default `10.66.0.0/24` |
| `PROVIDENCE_GATEWAY` | default `10.66.0.1` |
| `PROVIDENCE_PREFIX` | netmask length for the gateway address, default `24` |
| `PROVIDENCE_UPLINK` | empty autodetects from the default route |
| `PROVIDENCE_DNS` | resolver handed to guests, never the host |
| `PROVIDENCE_ROTATE_INTERVAL` | guest lifetime, default `4h` |
| `PROVIDENCE_ROTATE_JITTER` | spread on top of it, default `20m` |
| `PROVIDENCE_RETENTION_DAYS` | how long `done/` is kept |
| `PROVIDENCE_MIN_FREE_MB` | collection stops below this |
| `PROVIDENCE_VM_MEMORY` | per-guest RAM in MB |
| `PROVIDENCE_VM_CPUS` | per-guest CPUs |
| `PROVIDENCE_FLEET` | the fleet table: slot, image, address, port forwards |

One setting is not in the file, because it decides which file is read:
`PROVIDENCE_CONFIG` points at the site config and defaults to
`/etc/providence/honeypot.conf`. `make honeypot` sets it to `/dev/null`, so a
development run can never pick up a deployment config that happens to be
installed on the same machine.

Pin `PROVIDENCE_UPLINK` on any host with more than one route. Autodetection
takes the default route, which is right on a single-homed collector and a guess
anywhere else.

## How a guest lives

A guest's life is three phases, split that way because they need different
privileges:

| | |
|---|---|
| `prepare` | root: cut the overlay, attach the tap, start the capture |
| `run` | unprivileged: exec QEMU on what prepare laid out |
| `teardown` | root: stop the capture, drop the tap, spool the evidence |

QEMU itself therefore never holds a privilege. Under systemd the two privileged
phases carry a `+` prefix, which runs them as root regardless of `User=`.

The guest boots an overlay whose backing file is the golden image, so the image
stays byte-identical no matter what happens above it. Two details matter enough
to state:

- the backing path is stored **absolute**, because qcow2 records the string
  verbatim and resolves a relative one against the overlay's own directory —
  which would break the moment rotation moved the overlay into the spool;
- the disk is attached `cache=writethrough`, so a guest write reaches the
  overlay before it is acknowledged. That is what makes killing the VM outright
  lossless, and a dropped payload is on disk the instant it is written.

### Stopping is deliberately violent

A guest is killed, never asked to shut down. `SIGTERM` makes QEMU exit at its
own level, flushing the image and telling the guest nothing at all.

An ACPI powerdown would be the polite alternative and is the wrong thing here:
it hands the guest a shutdown hook, which is exactly where anti-forensic cleanup
runs. The disk is more useful frozen mid-crime than tidied up. Guest filesystem
consistency is not a goal, and qcow2-level consistency is QEMU's job regardless.

systemd's default `KillSignal` is already `SIGTERM`, so `providence-vm@.service`
needs no `ExecStop`. A unit that helpfully added an ACPI powerdown would
silently defeat all of this.

### Rotation

Rotation is a hard reset: destroy the guest, hand its overlay and capture to the
spool, start a fresh guest from the same golden image. Nothing an intruder
installed survives into the next one.

Under systemd there is no rotation timer. `RuntimeMaxSec` plus `Restart=always`
on `providence-vm@.service` does it, which means a scheduled rotation and a
crash follow the identical path — both are just "the unit stopped, hand off,
start again" — and no timer can fire at a guest that is already gone.
`RuntimeRandomizedExtraSec` keeps a fleet started in one go from rotating in
lockstep, which would be both a visible tell and a gap in collection.

Rotation never deletes. An overlay that was not extracted is the only copy of
whatever that guest collected.

## Network layout

```text
attacker
   |
[ uplink ]  nftables: dnat to the guest, masquerade on the way back
   |
[ hpbr0 ]  10.66.0.1/24, dnsmasq hands out pinned leases
   |
[ hptap<slot> ]  port-isolated, one per guest
   |
guest 10.66.0.1x
```

The guests are on a bridge with a tap each, not on QEMU's built-in user
networking. That is the single most consequential choice here. User networking
NATs inside the QEMU process, so the guest and any capture would only ever see
`10.0.2.2` where the attacker should be, and `source_metadata.attacker_ip` in
the `DESIGN.md` job spec could not be filled honestly. A tap keeps the real
source address intact all the way in.

### Egress is filtered, not just masqueraded

A guest that is merely NATed inherits **every route the host has**. On a host
attached to a VPN or sitting on an office LAN, that turns the honeypot into a
route into the internal network — the exact opposite of its purpose.

The `forward` chain therefore drops traffic from the bridge to `10.0.0.0/8`,
`172.16.0.0/12`, `192.168.0.0/16`, `169.254.0.0/16`, `127.0.0.0/8` and
`100.64.0.0/10`, ordered ahead of the general egress accept. Malware still
reaches the public internet, which is what makes it interesting; it reaches
nothing of yours.

This is a correctness requirement, not hardening. Do not start the fleet with
this rule removed.

Check it is doing its job with the rule counter:

```bash
make honeypot net-status
```

### Guests cannot see each other, or the host

Guest-to-guest isolation is `bridge link set dev <tap> isolated on`, not a
firewall rule. Bridged frames do not reach nftables unless `br_netfilter` is
loaded, and loading it changes filtering for every other bridge on the host —
docker's and libvirt's included. Port isolation is confined to this bridge and
has no effect anywhere else.

The `input` chain lets a guest ask for a DHCP lease and drops everything else
from the bridge, so nothing in a guest can reach a service on the host. Its
policy stays `accept`, so a mistake here cannot lock an operator out.

### DHCP, and why there is no local resolver

The images run `iface eth0 inet dhcp`, so the bridge has to serve addresses.
dnsmasq does that with a `--dhcp-host=` line per slot pinning MAC to address,
which is what keeps the DNAT rules pointing at the right guest across reboots.
MACs are derived from the slot (`52:54:00:66:00:<slot>`), so a captured frame
identifies its guest with nothing else to hand.

dnsmasq runs with `--port=0`: leases only, no DNS. Guests are pointed at an
upstream resolver instead, so every domain a sample looks up crosses the tap and
lands in the capture rather than being answered invisibly on the host.

`--bind-interfaces` is what stops it fighting libvirt's own dnsmasq over port
67.

## The fleet

Which guests exist, what they expose and where they sit is the
`PROVIDENCE_FLEET` table in `etc/honeypot.conf`. The slot is the stable
identity: it names the tap and it is the last octet of the MAC.

Interface names are capped at 15 characters by the kernel, which is why taps are
`hptap<slot>` and not named after the image — `hptap-postgres-a1b2` would be
rejected at creation.

### ssh

| | |
|---|---|
| Image | `build/ssh/vuln-ssh.qcow2` |
| Forward | host 22 to guest 22 |
| Address | 10.66.0.10, tap `hptap0` |

Forwarding host port 22 requires the host's own sshd to have moved off it first.
Change `Port` in `/etc/ssh/sshd_config` before `net-up`, or change the fleet
table to forward something else.

### redis

| | |
|---|---|
| Image | `build/redis/vuln-redis.qcow2` |
| Forward | host 6379 to guest 6379 |
| Address | 10.66.0.11, tap `hptap1` |

Unauthenticated Redis running as root. The classic `CONFIG SET` file-drop works
against it, which makes it the easiest guest to prove the whole pipeline with.

### postgres

| | |
|---|---|
| Image | `build/postgres/vuln-postgres.qcow2` |
| Forward | host 5432 to guest 5432 |
| Address | 10.66.0.12, tap `hptap2` |

`redis` and `postgres` both close SSH in their images, so the forwarded service
is the only way in and the serial console is the only way to debug.

## The spool contract

This is the interface the artifact extractor depends on, and the reason the
handoff is careful. The layout is above; what follows is what may be relied on.

A retired instance directory is exactly the directory the guest ran in,
renamed. An instance id is `<image>-<UTC>-<random>`, so the spool sorts
chronologically by eye and two rotations in the same second stay apart.

The four files an extractor should expect are `overlay.qcow2`, `session.pcap`,
`console.log` and `instance.env`. The pidfiles and the QMP socket are also
carried across, since nothing filters them out on the way; they are meaningless
once the guest is gone and are not part of the contract.

`instance.env` travels with the evidence precisely so the extractor can fill in
a job spec without consulting any live state — by the time it looks, the guest,
its tap and its lease are all gone.

The extractor moves a directory to `done/` when it has taken what it needs. The
retention pass deletes from `done/` on age and **never** from `pending/`: still
pending means the extractor is not keeping up, which is a fault to report rather
than evidence to discard. Collection stops entirely below the free-space floor,
because a honeypot that fills the disk takes the host down and loses the
overlays it already has.

## Running under systemd

```bash
make honeypot install
systemctl enable --now providence-net.service
systemctl enable --now providence-vm@redis.service
systemctl enable --now providence-prune.timer
```

`install` puts the scripts in `/usr/local/lib/providence/`, the units in
`/etc/systemd/system/`, and a config in `/etc/providence/honeypot.conf` — the
last only if it is not already there, since it is the one file a deployment is
expected to have edited. Create the `providence` account first.

One thing does not carry across automatically: `RuntimeMaxSec` and
`RuntimeRandomizedExtraSec` in the unit duplicate `PROVIDENCE_ROTATE_INTERVAL`
and `PROVIDENCE_ROTATE_JITTER` in the config, because a unit file cannot read
shell. The Ansible role templates both from one source; a hand-installed fleet
has to keep them in step.

There is no `EnvironmentFile` anywhere. `honeypot.conf` is shell, using the
`: "${NAME:=value}"` form so that the environment wins over it, and systemd
parses only plain `KEY=value`. The scripts source it themselves.

## Troubleshooting

**tcpdump exits immediately with a permission error.** The stock AppArmor
profile grants writes by filename suffix. The savefile has to end in `.pcap`,
`.pcapng` or `.cap`; anything else is refused with a plain permission error that
looks nothing like a policy denial. Check with
`journalctl -k | grep apparmor`.

**QEMU cannot open the tap.** The tap is created ahead of time by `prepare` and
handed to QEMU by name, because `qemu-bridge-helper` is not installed setuid on
a stock Debian or Ubuntu and an unprivileged QEMU cannot make one itself. If
`run` is invoked without `prepare` having run as root, this is what it looks
like.

**dnsmasq will not start, port 67 in use.** libvirt runs its own on `virbr0`.
Ours passes `--bind-interfaces` so the two coexist; if it still collides,
something else is bound to the wildcard address.

**A guest never gets an address.** Check `make honeypot net-status` for the
lease, and that the guest's MAC matches its slot. A guest that boots before
`net-up` has run will have given up on DHCP.

**Everything looks up but nothing reaches the guest.** DNAT happens in
`prerouting`, which traffic originating on the host itself does not traverse.
Test from another machine, not from the host.

## Known gaps

The guests do nothing to hide that they are virtual machines. SMBIOS strings,
CPUID and the virtio device names are all stock, and a sample that checks will
know. This is a deliberate omission rather than an oversight: anti-detection is
an arms race worth entering only with evidence that it is costing us samples.

Early rotation on payload detection, which `DESIGN.md` section 5 asks for, needs
a detector that does not exist yet. `make honeypot rotate-<image>` is the entry
point it will call.
