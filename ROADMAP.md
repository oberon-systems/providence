# ROADMAP.md — AI Malware Pipeline Implementation Checklist

## Phase 1: Infrastructure & Honeypot Core (IaC)

- [x] **Packer & Base Image**
  - [x] Write HCL2 script for Alpine Linux base image (`golden_image.qcow2`).
  - [x] Configure vulnerable SSH, Redis, and PostgreSQL instances.
  - [x] Verify automated image build pipeline.
- [x] **QEMU & OverlayFS Orchestration**
  - [x] Write overlay creation bash script (`qemu-img create -f qcow2 -b ...`).
  - [x] Implement QEMU launcher with port forwarding and `tcpdump` sniffer.
  - [x] Add timer-based VM hard rotation and cleanup logic.
- [ ] **Artifact Extraction & Queue Pipeline**
  - [ ] Deploy Beanstalkd daemon on the host.
  - [ ] Write Python artifact extractor using `qemu-nbd` for offline inspection.
  - [ ] Implement event publisher to push ELF/PE samples and PCAPs into tube `raw_samples`.
- [ ] **Code Quality & Ansible**
  - [x] Configure root `.pre-commit-config.yaml` (`ruff`, `ansible-lint`, `shellcheck`).
  - [ ] Write Ansible roles to automate Phase 1 deployment on a clean Linux host.

---

## Phase 2: Hybrid Analysis Layer (Workers)

- [ ] **Ghidra Headless Worker**
  - [ ] Setup Ghidra Headless environment.
  - [ ] Write Python script for Ghidra to extract C pseudocode, imports, and string tables.
  - [ ] Write Beanstalkd consumer worker to process static analysis jobs.
- [ ] **CAPE Sandbox Integration**
  - [ ] Integrate REST API client for CAPE Sandbox.
  - [ ] Write Beanstalkd worker to dispatch samples to CAPE.
  - [ ] Implement status polling and dynamic `report.json` downloader.

---

## Phase 3: AI Agent Layer (CrewAI / LangChain)

- [ ] **Data Sanitization Engine**
  - [ ] Write CAPE log filter (strip standard system noise and API clutter).
  - [ ] Write Ghidra pseudocode cleaner (strip C-runtime boilerplate).
- [ ] **Agent Workflows**
  - [ ] **Agent 1 (Decompiler Code Analyzer):** Reconstruct binary execution logic.
  - [ ] **Agent 2 (Behavioral Specialist):** Correlate dynamic logs with network traffic.
  - [ ] **Agent 3 (CTI Specialist):** Map behavior to MITRE ATT&CK techniques and extract IoCs.
- [ ] **Report Generation**
  - [ ] Build end-to-end agent orchestration chain.
  - [ ] Export structured Markdown CTI report.

---

## Phase 4: Knowledge Base & Web UI

- [ ] **Backend API (FastAPI)**
  - [ ] Design PostgreSQL schema (`samples`, `analyses`, `iocs`, `reports`).
  - [ ] Implement REST endpoints for UI consumption.
- [ ] **Vector Search Engine (Qdrant)**
  - [ ] Deploy Qdrant in Docker.
  - [ ] Generate report embeddings and index into Qdrant.
  - [ ] Implement semantic search for similar threat campaigns.
- [ ] **Frontend (React / Next.js)**
  - [ ] Build main dashboard (infection feed, queue metrics).
  - [ ] Build detailed sample analysis view (C code, IoC list, MITRE matrix).

---

## Phase 5: CI/CD & Production Testing

- [ ] Setup GitHub Actions pipeline for linting and unit testing.
- [ ] Run end-to-end integration test (Infection -> Extraction -> Analysis -> AI Report -> UI Display).
