# Persist UniFi Docker Routes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restore UniFi Docker bridge routes automatically after every Firewalla reboot.

**Architecture:** Keep route restoration in the generated `post_main.d/start_unifi.sh` hook. The hook starts Docker and the Compose service, retries network discovery, derives the bridge name from `unifi_default`, and replaces the route in both Firewalla policy tables. Static shell-script assertions prevent regression.

**Tech Stack:** Bash, Docker, Docker Compose, Linux `ip route`, shell assertions.

## Global Constraints

- Preserve the controller address `172.16.1.2` and network `172.16.1.0/24`.
- Preserve the MongoDB address `172.16.1.3` and existing persistent data.
- Use `ip route replace`, not additive commands that fail when a route already exists.
- Do not use broad Docker cleanup commands or modify UniFi data.
- Do not change the runtime network architecture.

---

### Task 1: Add regression assertions

**Files:**
- Modify: `tests/test_unifi_migration.sh`

- [ ] **Step 1: Add assertions for generated route restoration**

Assert that the installer contains `docker network inspect`, `lan_routable`, `wan_routable`, `ip route replace`, and a retry loop for the generated startup hook.

- [ ] **Step 2: Run the test and verify it fails**

Run:

```bash
bash tests/test_unifi_migration.sh
```

Expected: FAIL because the current generated startup hook only starts Docker and Compose.

### Task 2: Implement the boot-time route restoration

**Files:**
- Modify: `unifi_docker_install.sh:161-175`

- [ ] **Step 1: Generate a startup hook with retrying route restoration**

After starting Docker and `docker-compose@unifi`, have the hook retry `docker network inspect -f '{{.Id}}' unifi_default`, derive `br-${network_id:0:12}`, verify the bridge exists, and run:

```bash
sudo ip route replace 172.16.1.0/24 dev "$bridge_name" table lan_routable
sudo ip route replace 172.16.1.0/24 dev "$bridge_name" table wan_routable
```

Use a bounded loop and exit nonzero with a diagnostic if the network does not become available.

- [ ] **Step 2: Run the focused regression test**

Run:

```bash
bash tests/test_unifi_migration.sh
```

Expected: PASS.

### Task 3: Document deployment and verification

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Document that the boot hook restores policy routes**

Add the generated hook behavior to the operational deployment and reboot verification sections, including commands to inspect both policy tables.

- [ ] **Step 2: Run all repository validation**

Run:

```bash
bash -n unifi_docker_install.sh unifi-uninstall.sh init-mongo.sh
bash tests/test_unifi_migration.sh
git diff --check
```

Expected: all commands exit zero.

### Task 4: Deploy and verify on Firewalla

**Files:**
- Modify on host: `/home/pi/.firewalla/config/post_main.d/start_unifi.sh`

- [ ] **Step 1: Install the generated hook on Firewalla**

Copy the validated hook contents to the runtime path, preserve executable permissions, and do not touch `/data/unifi-config` or `/data/unifi-db`.

- [ ] **Step 2: Run the hook manually**

Verify both routes appear in `lan_routable` and `wan_routable`, then verify the controller endpoint.

- [ ] **Step 3: Reboot and verify persistence**

After reboot, verify both containers are running, MongoDB is healthy, both policy routes exist, and LAN access to `https://172.16.1.2:8443` succeeds.

