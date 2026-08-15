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

---

## Extend: Collection Gaps

Found while building the honeypot fleet. None of these block the phases above.
Each closes something the guests currently cannot see, and each costs something
in return -- usually either host-side complexity or a tell that gives the trap
away, which is why none of them was folded into Phase 1 quietly.

- [ ] **Memory capture**
  - The overlay holds only what was written to disk. A payload that stays in
    RAM and never touches the filesystem leaves nothing behind but its traffic.
    Redis `MODULE LOAD` and the various in-memory ELF loaders are the obvious
    misses.
  - [ ] Dump guest memory over the QMP socket before the kill. The socket
    already exists and `dump-guest-memory` tells the guest nothing, so it fits
    the existing "freeze the disk mid-crime" semantics without giving
    anti-forensic hooks anything to react to.
  - [ ] Decide what is kept. A full dump is the guest's whole RAM per rotation
    per guest, which the spool cannot absorb at the current retention. The
    compressed form is the cheap answer; dumping only on suspicion is the
    better one, once there is something that can form a suspicion.
  - [ ] Reduce a dump to what is not ours. The golden image is a known-good
    baseline, the same property the overlay already exploits for disk, so the
    interesting part of a dump is what has no counterpart in a clean boot.
    Doing that needs introspection tooling and a kernel profile for the Alpine
    image, so scope it as its own piece of work rather than a flag.

- [ ] **Sequence of actions** (needs design before it needs code)
  - The overlay says what the filesystem ended up as, never how it got there.
    Order, parentage and what was tried and failed are all invisible, and they
    are most of what a CTI report wants to say. Phase 2's CAPE run covers the
    *sample*, detonated later in a sandbox; it says nothing about what the
    intruder did live on the honeypot.
  - Options, none obviously right:
    - **Reconstruct from the overlay.** Shell history, auth logs, file mtimes,
      package manager state. Free, already collected, and partial -- and every
      one of those is something an intruder may have edited.
    - **Reconstruct from the capture.** The Redis and unencrypted sessions are
      fully readable in the pcap already. SSH is not, which is where this meets
      the TLS item below: a honeypot may legitimately ship an sshd that logs
      plaintext, at the cost of a modified binary in the image.
    - **Hypervisor introspection.** DRAKVUF is the tool built for exactly this
      and gets agentless syscall tracing from outside the guest -- but it wants
      Xen altp2m, not KVM, so adopting it is a hypervisor decision, not a
      feature.
    - **QEMU-level tracing.** TCG plugins can trace execution, but only with
      TCG rather than KVM, which costs roughly an order of magnitude in speed
      and changes the timing profile enough to be a tell on its own.
    - **An agent in the guest** is what everyone else does and is ruled out by
      the project's second architectural rule. Worth restating so it is a
      decision on the record rather than an oversight.
  - [ ] Pick one and write down why, before writing any of it.

- [ ] **TLS visibility**
  - Guests egress through the host, so anything they fetch over HTTPS is
    currently an address and an SNI name. The payload itself is opaque.
  - [ ] Fingerprint without decrypting first. SNI, JA3/JA4 and certificate
    metadata are extractable from the existing capture, cost nothing, and are
    invisible to the guest. This is the part with no downside, so it comes
    first.
  - [ ] Then decide about interception. A transparent proxy on the bridge is
    straightforward to route to with the ruleset that already exists, and most
    commodity malware does not validate certificates. But decryption needs a CA
    trusted inside the guest, which means modifying the golden image, which is
    a fingerprint an intruder can look for. Weigh that against how much traffic
    is actually opaque once fingerprinting is in place -- it may turn out to be
    little enough not to be worth the tell.
