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
* **Quality**: pre-commit (`ruff`, `ansible-lint`, `shellcheck`).

## Development Environment Setup

### Prerequisites

* Python 3.10+
* `make`

### Initialization

To set up the development environment, including the virtual environment and pre-commit hooks, run:

```bash
make init
```

### Committing Changes

This project uses the `wyld-cz` commit convention. To commit changes, use:

```bash
source .venv/bin/activate
cz commit
```

## Guidelines

* **No Emojis**: Do not use emojis in commit messages, documentation, or code comments.
* **IaC-First**: All infrastructure changes must be defined via Ansible or Packer.
* **Agentless**: No agents should be installed inside the honeypot VMs.
* **Binary Safety**: Never upload raw binaries to LLMs. Only send sanitized text artifacts.
