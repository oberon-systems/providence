# DESIGN.md — AI-Driven Honeypot & Malware Analysis Pipeline

## 1. System Overview

An automated, event-driven framework for collecting, isolating, dynamically/statically analyzing, and classifying malware (ELF/PE binaries) using AI agents.

### Key Architectural Principles

* IaC-First: Entire infrastructure is declared via Packer (HCL2) and Ansible. No manual host configuration.
* Agentless Honeypot: Artifact extraction occurs host-side (OverlayFS / qemu-nbd) without installing internal guest agents.
* Event-Driven Architecture: Components are decoupled using Beanstalkd queues and communicate asynchronously.
* Air-Gapped LLM Context: Raw binaries are never sent to the LLM. Only sanitized text artifacts (C pseudocode, filtered JSON logs) are passed to AI agents.
* Code Quality & Verification: Strict pre-commit hooks enforcement across all modules (Python, Ansible, Shell, YAML).

---

## 2. High-Level Architecture

  [ EXTERNAL INTERNET / ATTACKS ]
                 │
                 ▼ (Port Forwarding: SSH, Redis, Postgres)
+---------------------------------------------------------+
| 1. HONEYPOT LAYER (Host Node)                           |
|   ├── QEMU Ephemeral VMs (Alpine Base Read-Only)        |
|   ├── OverlayFS / qemu-nbd Artifact Extractor           |
|   └── Network Sniffer (tcpdump -> PCAP)                 |
+--------------------------┬------------------------------+
                           │ (Artifact Payload)
                           ▼
+---------------------------------------------------------+
| 2. DISPATCHER & QUEUE LAYER                             |
|   └── Beanstalkd (Tubes: raw_samples, cape_jobs, etc.) |
+--------------------------┬------------------------------+
                           │ (Reserve Job)
                           ▼
+---------------------------------------------------------+
| 3. HYBRID ANALYSIS LAYER                                |
|   ├── CAPE Sandbox Worker (Dynamic Analysis -> JSON)     |
|   └── Ghidra Headless Worker (Static Analysis -> C Code)|
+--------------------------┬------------------------------+
                           │ (Raw JSON Logs + C Pseudocode)
                           ▼
+---------------------------------------------------------+
| 4. AI AGENT LAYER (CrewAI / LangChain Engine)           |
|   ├── Sanitizer Agent (Noise Reduction)                 |
|   ├── Reverse Engineering Agent (Decompiled Code Logic) |
|   └── Threat Intel Agent (MITRE ATT&CK & IoC Extractor) |
+--------------------------┬------------------------------+
                           │ (Markdown Report + JSON Metadata)
                           ▼
+---------------------------------------------------------+
| 5. KNOWLEDGE BASE & WEB UI                              |
|   ├── FastAPI Engine + PostgreSQL (Relational Data)     |
|   ├── Qdrant Vector DB (Semantic Similarity Search)     |
|   └── React / Next.js Dashboard                         |
+---------------------------------------------------------+

---

## 3. Data Contracts Specification

### Beanstalkd Job Spec (tube: raw_samples)

{
  "job_id": "uuid-v4-string",
  "sample_hash": "sha256_hash_value",
  "sample_path": "/var/spool/providence/samples/2026-08-13/sample.elf",
  "pcap_path": "/var/spool/providence/pcaps/2026-08-13/session.pcap",
  "timestamp": "2026-08-13T22:00:00Z",
  "source_metadata": {
    "node_id": "vps-node-01",
    "attacker_ip": "192.0.2.45",
    "target_service": "redis"
  }
}

---

## 4. Deployment & Infrastructure Strategy (IaC)

1. Packer (/iac/packer/): Builds a lightweight golden_image.qcow2 based on Alpine Linux with deliberately vulnerable service configurations (OpenSSH, Redis, PostgreSQL).
2. Ansible (/iac/ansible/):
   * role_honeypot: Configures QEMU, network interfaces, rotation systemd timers, and NBD overlay inspection scripts.
   * role_queue: Deploys and tunes the Beanstalkd message broker.
   * role_workers: Installs Ghidra Headless, Python runtimes, and CAPE Sandbox API connectors.
   * role_web_kb: Spins up PostgreSQL, Qdrant, FastAPI, and React Web UI containers via Docker Compose.

---

## 5. Quality & Security Requirements

* Full network isolation for guest VMs (only incoming target ports forwarded via host NAT).
* Ephemeral execution: Hard reset of VM overlays every N hours or upon execution payload detection.
* Pre-Commit Enforcement: All commits must pass ruff (Python), ansible-lint (Ansible), and shellcheck (Bash).
* Resource limits (cgroups) imposed on Ghidra Headless processes to prevent host resource exhaustion.
* No emojis permitted in docs, code comments, or git commit messages.
