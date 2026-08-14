# CLAUDE.md — Project Instructions for AI Agent

## 1. Context & Goal

You are working on an automated, event-driven malware analysis pipeline.

* **Goal:** Collect ELF/PE malware from honeypots, analyze it in isolated environments (static/dynamic), and generate AI-driven CTI (Cyber Threat Intelligence) reports with MITRE ATT&CK mapping and IoCs.
* **Architecture:** Microservices / Modular approach. Decoupled via Beanstalkd queues.

---

## 2. Core Architectural Rules

1. **IaC-First:** All infrastructure must be defined using Ansible and Packer. No manual steps.
2. **Zero-Agent Honeypot:** Host-side observation only. Malware runs in QEMU/KVM ephemeral VMs. Artifacts are extracted from `overlay.qcow2` on the host via `qemu-nbd` without executing code inside the guest.
3. **No Binary to LLM:** Never send executable binaries to LLM. Only send sanitized text artifacts (C pseudocode from Ghidra, filtered JSON logs from CAPE Sandbox).
4. **Queue Strategy:** Use Beanstalkd (`greenstalk` Python library) for job management. Avoid RabbitMQ/Celery.
5. **No Emojis:** Do not use emojis in commit messages, docs, or code comments.
6. **Code Quality & Hooks:** All modules must use `pre-commit` hooks for automatic linting, formatting, and security checks before any commit is accepted.

---

## 3. Technology Stack

* **IaC & Automation:** Packer (HCL2), Ansible, Bash.
* **Honeypot & Virtualization:** QEMU/KVM, Alpine Linux (Golden Image), OverlayFS.
* **Queue / Messaging:** Beanstalkd.
* **Analysis Engine:** CAPE Sandbox (REST API), Ghidra Headless (Python decompilation scripts).
* **AI Engine:** Python, CrewAI / LangChain.
* **Storage & Web:** PostgreSQL, Qdrant (Vector DB), FastAPI, React/Next.js.
* **Code Quality:** pre-commit (ruff, ansible-lint, shellcheck).

---

## 4. Current Work Phase

Refer to `ROADMAP.md` for current tasks.

### Next Actionable Steps

1. Create project directory layout:
   * `/iac/packer/`
   * `/iac/ansible/`
   * `/services/honeypot/`
   * `/services/workers/`
   * `/services/api/`
2. Set up root `.pre-commit-config.yaml` with linting rules for Python, Ansible, Shell, and JSON/YAML.
3. Implement Packer HCL2 template to build the base Alpine `qcow2` image.
4. Write host-side QEMU rotation and artifact extraction scripts.

---

## 5. Pre-Commit Hooks Specification

Always configure `.pre-commit-config.yaml` at the root level covering all modules:

* **Python:** `ruff` (linter/formatter).
* **Ansible:** `ansible-lint`.
* **Shell Scripts:** `shellcheck`.
* **General:** `check-yaml`, `check-json`, `trailing-whitespace`, `end-of-file-fixer`.

---

## 6. Coding Standards

* **Python:** PEP8 compliant, type hinting required, explicit exception handling.
* **Ansible:** Use roles structure (`roles/role_name/{tasks,templates,vars}`).
* **Git Commit Format:** Use clear prefixes (`feat:`, `fix:`, `docs:`, `refactor:`).
