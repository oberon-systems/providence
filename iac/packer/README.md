# Packer Images

VM images for the Providence honeypot fleet, built with the QEMU builder into
`qcow2`. Every directory here that contains a `*.pkr.hcl` template is an image
and automatically gains its own make targets, so a new image only has to be
dropped in next to `base/`.

## Requirements

- KVM (`/dev/kvm` writable), `qemu-system-x86_64`
- packer, pinned to a single version by the repo root `Makefile`

The pin matters: if the system packer is not the pinned version, the root
`Makefile` downloads the right one into `.tools/` (git-ignored) and puts it in
front on `PATH`. Plugins land in `.tools/packer-plugins/` for the same reason,
so a build never depends on what happens to be installed globally.

## Usage

All targets are reached from the repo root through the `packer` subdivision:

```bash
make packer                 # list images and targets
make packer build-base      # build one image
make packer build-all       # build every image
make packer rebuild-base    # drop the artifact, refresh plugins, build again
make packer run-base        # boot a throwaway copy to look inside
make packer validate        # init plugins and validate every template
make packer clean           # remove build/
```

Working inside this directory directly also works (`make build-base`), but then
`PACKER` falls back to whatever is on `PATH` instead of the pinned binary.

Artifacts land in `build/<image>/` at the repo root, next to a `manifest.json`
written by the manifest post-processor. `build/` is git-ignored.

`rebuild-` differs from `build-` only in that it deletes the previous artifact
and runs `packer init -upgrade`. Packer has no build cache, so there is nothing
else for a rebuild to discard.

## Looking inside an image

```bash
make packer run-base
```

The guest boots with its console attached to the terminal and SSH forwarded to
`localhost:2222`. Quit QEMU with `Ctrl-a x`, or run `poweroff` in the guest.

The disk is attached with `snapshot=on`, so every write goes to a throwaway
overlay and the built artifact is never modified, no matter what is done inside.

Images that carry a service also forward its port, prefixed with a `1` to keep
it clear of anything already listening: PostgreSQL on `localhost:15432`, Redis on
`localhost:16379`. The exact list per image is `RUN_PORTS_<image>` in the
`Makefile`.

Note that `postgres` and `redis` close SSH, so on those the forwarded service
port and the serial console are the way in, not `ssh`.

Overridable: `RUN_MEMORY` (512), `RUN_CPUS` (2), `RUN_SSH_PORT` (2222). These
affect the inspection VM only and have nothing to do with the built image.

### Using virt-manager instead

Prefer the `qemu:///session` connection. Under `qemu:///system` libvirt runs as
its own user, which usually cannot traverse a home directory to reach the image.

Do not point virt-manager at the artifact directly, or it will write into it.
Give it an overlay instead:

```bash
qemu-img create -f qcow2 -b build/base/alpine-base.qcow2 -F qcow2 scratch.qcow2
```

## Images

### base

Plain Alpine Linux, the foundation every other image builds on. It is
deliberately clean: the intentionally vulnerable services described in
`DESIGN.md` belong in images derived from this one, so a careless service
definition can never leak into the base.

| | |
|---|---|
| Template | `base/alpine-base.pkr.hcl` |
| Artifact | `build/base/alpine-base.qcow2` |
| Alpine | 3.24.1 (`alpine-virt`, x86_64), ISO checksum pinned |
| Disk | 2G, `vda1` is `/boot` and `vda2` is `/`, no swap |
| Hostname | generated on every boot, see below |
| Installed | `openssh`, `python3` for the future Ansible roles |
| Console | kernel and a getty on `ttyS0` at 115200 |

Credentials:

| Account | Password | Notes |
|---|---|---|
| `root` | `providence` | SSH and console |
| `providence` | none | console only, in `wheel`, can `doas` |

`root` login over SSH is deliberate, so packer and derived builds can log in.
The password is the `root_password` variable and can be overridden per build.

The `providence` account has an empty password field, a side effect of `-u` in
`USEROPTS`: `setup-user` unlocks the account without ever setting a password.
Since `sshd` keeps `PermitEmptyPasswords no`, that account is reachable from the
console only. Give it a password or lock it if that is not what you want.

The serial console is not cosmetic. The image is headless, and syslinux writes
to VGA only, so a guest that fails to reach `sshd` would otherwise leave nothing
to look at.

#### Hostnames

Every image inherits a boot service from `base` that names the guest afresh on
each start, so no two boots share a name and nothing in the name betrays the
guest:

```text
$app-$provider-$location-$num.$domain      e.g. db-sv-nl-01.nordvale.net
```

`$provider` is two random letters and `$num` is a random 1..99; the rest come
from word lists in `/etc/conf.d/hostname-randomize`, so the scheme can be changed
on a running guest without rebuilding anything. The service is
`base/files/hostname-randomize`, runs in the `boot` runlevel before the
`hostname` service and the network, and rewrites `/etc/hosts` in full so the
short name, the FQDN and the file can never drift apart.

`$app` is picked at random and deliberately unrelated to what the guest actually
runs: a Redis trap calling itself `cache-...` confirms an intruder's guess, one
calling itself `web-...` does not.

The shipped domains are invented. Do not put a real organisation's domain there:
the hostname reaches SSH banners, service logs, whatever an intruder copies out,
and the CTI reports this pipeline produces, where a live company's domain reads
as evidence that *they* were breached. If you want a guarantee rather than a
guess, `.internal` was reserved by ICANN for private use in 2024 and is never
delegated.

### ssh

A deliberately weak SSH honeypot derived from `base`. It exists to be brute
forced, so its payload can be captured host-side. Do not expose it anywhere but
an isolated honeypot network.

| | |
|---|---|
| Template | `ssh/vuln-ssh.pkr.hcl` |
| Artifact | `build/ssh/vuln-ssh.qcow2` |
| Derives from | `build/base/alpine-base.qcow2` |

Deliberate weaknesses:

- `root` password reset to a guessable value (`root` by default), password root
  login left on;
- common bait accounts `admin:admin` and `test:test`.

Override the baked password with `-var weak_root_password=...`.

### postgres

A deliberately exposed PostgreSQL honeypot derived from `base`. Do not expose it
anywhere but an isolated honeypot network.

| | |
|---|---|
| Template | `postgres/vuln-postgres.pkr.hcl` |
| Artifact | `build/postgres/vuln-postgres.qcow2` |
| Derives from | `build/base/alpine-base.qcow2` |
| Service | PostgreSQL 18 on `0.0.0.0:5432` |

Deliberate weaknesses:

- `listen_addresses = '*'`, reachable from any interface;
- `postgres` superuser given a guessable password (`postgres` by default);
- a second superuser (`admin:admin` by default) whose password is stored as
  `md5`, so scanners that cannot speak SCRAM still get in;
- `pg_hba.conf` accepts `md5` from `0.0.0.0/0`, which the server serves as SCRAM
  or md5 depending on how each account's password is stored.

Unlike `ssh`, this image closes SSH: `PermitRootLogin` and
`PasswordAuthentication` are turned off so the database is the only way in. The
root password still works on the serial console for debugging.

Verify authentication from outside the guest, never from inside it. `initdb`
writes a `host all all 127.0.0.1/32 trust` line, and `pg_hba.conf` is matched
top to bottom, so a connection made from within the guest hits `trust` and
succeeds with *any* password — including a deliberately wrong one. That says
nothing about what an attacker over the network gets, which is the `md5` line
appended at the end. Connecting through the forwarded port from the host shows
the truth: `SCRAM-SHA-256` for `postgres`, `md5` for the md5 superuser.

Override the passwords with `-var postgres_password=...` and
`-var postgres_md5_password=...`.

### redis

A deliberately exposed Redis honeypot derived from `base`. This is the classic
unauthenticated Redis that lets an attacker rewrite keys and, through
`CONFIG SET`, write files to disk. Do not expose it anywhere but an isolated
honeypot network.

| | |
|---|---|
| Template | `redis/vuln-redis.pkr.hcl` |
| Artifact | `build/redis/vuln-redis.qcow2` |
| Derives from | `build/base/alpine-base.qcow2` |
| Service | Redis on `0.0.0.0:6379`, running as root |

Deliberate weaknesses:

- `bind 0.0.0.0`, reachable from any interface;
- `protected-mode no`;
- no `requirepass`, so access is unauthenticated;
- the daemon runs as root. The packaged `redis` user cannot write outside
  `/var/lib/redis`, which makes the `CONFIG SET` file-drop attack fail on
  permissions before it reveals what the attacker intended to plant.

Like `postgres`, this image closes SSH so Redis is the only way in. The root
password still works on the serial console for debugging.

## Adding a derived image

Create a directory next to `base/` holding a `*.pkr.hcl` template. It is picked
up automatically and gets `build-`, `rebuild-` and `run-` targets named after
the directory.

Two conventions are worth keeping:

- take an `output_directory` variable, since the make targets pass it in
- put the answer file, if any, in `http/`, which the builder serves to the guest

Run `make lint` from the repo root before committing. The `packer_fmt` and
`packer_validate` hooks run over every template with the pinned binary.
