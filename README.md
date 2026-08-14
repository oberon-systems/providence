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
* `services/honeypot/`, `services/workers/`, `services/api/` — the Python services.

## Development Environment Setup

### Prerequisites

* Python 3.10+
* `make`
* KVM (`/dev/kvm` writable) and `qemu-system-x86_64`, to build and run VM images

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
```

`make shell` is the intended way to work: it activates the virtualenv, shows the
project name in the prompt, and puts the pinned packer ahead of any system
install. That last part matters, because the git pre-commit hook does not go
through `make lint` and would otherwise use whatever packer is on `PATH`.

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
