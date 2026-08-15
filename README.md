# Providence

Providence is an automated, event-driven malware analysis pipeline designed to collect, isolate, and analyze malware (ELF/PE binaries) using AI agents. It generates Cyber Threat Intelligence (CTI) reports with MITRE ATT&CK mapping and Indicators of Compromise (IoCs).

## Core Architecture

Providence follows a modular, microservices-based approach decoupled via Beanstalkd queues:

1. **Honeypot Layer**: Ephemeral QEMU/KVM VMs running Alpine Linux. Host-side artifact extraction via OverlayFS and `qemu-nbd` ensures zero-agent host-side observation.
2. **Dispatcher & Queue Layer**: Beanstalkd manages asynchronous jobs across different analysis tubes.
3. **Hybrid Analysis Layer**:
    * **CAPE Sandbox**: Dynamic analysis and behavioral logging.
    * **Ghidra Headless**: Static analysis and decompilation to C pseudocode.
4. **AI Agent Layer**: CrewAI/LangChain agents sanitize artifacts and perform high-level threat intelligence analysis without ever seeing raw binaries.
5. **Knowledge Base & Web UI**: FastAPI backend, PostgreSQL, Qdrant Vector DB for semantic search, and a React/Next.js dashboard.

## Technology Stack

* **IaC & Automation**: Packer (HCL2), Ansible, Bash.
* **Virtualization**: QEMU/KVM, Alpine Linux, OverlayFS.
* **Messaging**: Beanstalkd (`greenstalk`).
* **Analysis**: CAPE Sandbox, Ghidra Headless.
* **AI Engine**: Python, CrewAI, LangChain.
* **Storage**: PostgreSQL, Qdrant.
* **Web**: FastAPI, React, Next.js.
* **Quality**: pre-commit (`ruff`, `ansible-lint`, `shellcheck`, `markdownlint`, `packer`).

## Repository Layout

* `iac/packer/` — VM image templates, see [iac/packer/README.md](iac/packer/README.md).
* `iac/ansible/` — roles that deploy the pipeline onto a host.
* `services/honeypot/` — the running fleet: overlays, networking, capture and
  rotation, see [services/honeypot/README.md](services/honeypot/README.md).
* `services/workers/`, `services/api/` — the Python services.

## Development Environment Setup

### Prerequisites

* Python 3.10+
* `make`
* KVM (`/dev/kvm` writable) and `qemu-system-x86_64`, to build and run VM images
* `nftables`, `iproute2`, `dnsmasq` and `tcpdump`, to run the honeypot fleet
* Docker with the Compose plugin, for the context cache

Packer is not a prerequisite. It is pinned to one version, and `make` installs
that version into `.tools/` when the system one differs, so every machine lints
and builds with the same binary.

### Initialization

To set up the virtual environment and install the pre-commit hooks, run:

```bash
make init
```

Run `make` with no target at any point to list everything available.

### Everyday Targets

```bash
make shell         # subshell with the virtualenv and the pinned packer active
make lint          # run every pre-commit hook over every file
make packer        # VM image builds, see iac/packer/README.md
make honeypot      # run the fleet, see services/honeypot/README.md
make cache         # context cache for Claude Code, see below
```

`make shell` is the intended way to work: it activates the virtualenv, shows the
project name in the prompt, and puts the pinned packer ahead of any system
install. That last part matters, because the git pre-commit hook does not go
through `make lint` and would otherwise use whatever packer is on `PATH`.

## Context Cache

[claude-context-mcp](https://github.com/oberon-systems/claude-context-mcp) indexes
this repository into a graph of files and imports and serves it to Claude Code
over MCP. It runs as a small Docker stack: PostgreSQL with `pgvector`, a one-shot
indexer, and an MCP server on port 3000.

It is not vendored into the repository. `make init` clones the pinned tag into
`.cache/`, which git ignores, so updating it is a one-line change to
`CONTEXT_VERSION` in the `Makefile` followed by `make cache fetch`.

```bash
make cache build   # build the indexer and MCP server images
make cache up      # start postgres and the MCP server
make cache index   # index this repository into the graph
make cache down    # stop the stack, keeping the database
```

`make cache` on its own lists these plus everything the vendored Makefile offers
(`status`, `logs`, `ps`, `psql`, `restart`, `clean`). Three targets are ours
rather than upstream's, because they manage the checkout itself:

| Target | Effect |
|---|---|
| `make cache fetch` | Re-clone at the pinned `CONTEXT_VERSION` |
| `make cache env` | Regenerate `.cache/env`, including a new password |
| `make cache clean` | Delete `.cache` entirely, database included |

### Connecting Claude Code

`.mcp.json` in the repository root points at `http://localhost:3000/sse` and is
tracked, so nothing has to be registered by hand. It is read **at startup**,
which is the part that catches people out: a session already running when the
file appeared does not see the server. Quit and start `claude` again in this
directory, and confirm the project server when asked.

Changing `MCP_PORT` in `.cache/env` means editing `.mcp.json` to match, since it
is tracked rather than generated.

### Is it actually being used

Three independent signals, worth checking in this order:

| Question | Where to look |
|---|---|
| Is the stack healthy? | `make cache status` shows `"status":"ok"` |
| Is a client connected? | `sessions` in the same output, `0` means nobody |
| Is the assistant using it? | `context` tool calls appear in the transcript |

A healthy stack with `sessions: 0` is the normal picture when Claude Code was
started before `.mcp.json` existed. `/mcp` inside Claude Code lists the servers
it did connect to.

If `status` reports `password authentication failed`, the database was created
with a different password than the one now in `.cache/env`. Run
`make cache clean` to rebuild it around the current one, then `up` and `index`.
The index is lost and takes seconds to rebuild.

### Configuration

`.cache/env` is generated on `make init` from the upstream `.env.example`, so any
setting upstream adds is inherited. Three values are overridden for this project:
`PROJECT_PATH` points at the repository root, `DATA_DIR` puts the database in
`.cache/pgdata`, and `POSTGRES_PASSWORD` is randomly generated.

The password is why `.cache/env` sits beside the checkout instead of inside it:
`make cache fetch` deletes the checkout to honour a changed tag, and a password
that disappeared with it would leave the surviving database unreachable. Running
`make cache env` deliberately issues a new one, which then needs
`make cache clean` for the database to be rebuilt around it.

### What gets indexed

Two files at the repository root decide this, both in gitignore syntax:
`.ctxignore` lists paths the indexer skips, `.ctxkeep` lists the files it turns
into nodes. They are read from the mount on every `make cache index`, so
changing them needs no rebuild and no new `CONTEXT_VERSION`.

`.ctxkeep` is what makes this repository worth indexing at all: the built-in
default covers source code, while most of Providence is packer templates,
Makefiles and documentation. `.ctxignore` earns its place through `.cache/` —
that is where the indexer's own checkout lives, and without the entry the
service indexes itself instead of this repository.

Both files replace the indexer's built-in lists rather than adding to them,
which is why `.git/` appears in `.ctxignore` explicitly.

### Committing Changes

This project uses the `wyld-cz` commit convention, which is
`[type][scope]: subject` with a four-space-indented body:

```bash
make shell
cz commit
```

## Guidelines

* **No Emojis**: Do not use emojis in commit messages, documentation, or code comments.
* **IaC-First**: All infrastructure changes must be defined via Ansible or Packer.
* **Agentless**: No agents should be installed inside the honeypot VMs.
* **Binary Safety**: Never upload raw binaries to LLMs. Only send sanitized text artifacts.
