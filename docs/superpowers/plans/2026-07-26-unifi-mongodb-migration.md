# UniFi MongoDB Migration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Safely migrate the Firewalla UniFi deployment to an authenticated MongoDB-backed LinuxServer controller at `172.16.1.2`, retaining the old deployment until explicit cleanup.

**Architecture:** Compose runs MongoDB at `172.16.1.3` and LinuxServer UniFi Network Application at `172.16.1.2` on a macvlan attached to `br0`. The installer writes a protected runtime `.env`, stops but does not remove the old `unifi` container, starts the new project, and validates the controller endpoint. A `--remove-old` mode removes the retained old container only after the new deployment is healthy.

**Tech Stack:** Bash, Docker Compose, MongoDB 4.4, LinuxServer UniFi Network Application 10.0.162, macvlan networking, shell-based static tests.

## Global Constraints

- Controller address must remain `172.16.1.2`.
- MongoDB address must be `172.16.1.3`.
- Parent interface must be `br0`.
- Normal installation must stop the old container but not remove it or `/data/unifi`.
- Old deployment cleanup requires the explicit `--remove-old` parameter and a healthy new controller.
- The backup file must not be modified or deleted.
- MongoDB must use authenticated access and LinuxServer's required application-user initialization.
- MongoDB must remain at 4.4 on Firewalla Gold+ hardware because newer MongoDB versions require AVX on x86-64.
- Do not publish MongoDB port `27017`.

---

### Task 1: Add failing repository safety tests

**Files:**
- Create: `tests/test_unifi_migration.sh`

- [ ] **Step 1: Write the failing test**

Create a shell test that checks the Compose file, installer, and uninstaller for the required service names, fixed IPs, Mongo authentication setup, safety flag, and backup preservation. The test must initially fail against the current repository.

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash tests/test_unifi_migration.sh`

Expected: FAIL because the current Compose file lacks MongoDB initialization and the scripts still target only the old `unifi` container.

### Task 2: Implement authenticated Compose deployment

**Files:**
- Modify: `docker-compose.yaml`
- Create: `init-mongo.sh`

- [ ] **Step 1: Add the macvlan network and services**

Define `unifi_macvlan` on parent `br0`, subnet `172.16.1.0/24`, gateway `172.16.1.1`, MongoDB at `172.16.1.3`, and the controller at `172.16.1.2`.

- [ ] **Step 2: Add authenticated MongoDB initialization**

Mount `init-mongo.sh` read-only, set matching `MONGO_USER`, `MONGO_PASS`, `MONGO_DBNAME`, and `MONGO_AUTHSOURCE=admin` values, and persist MongoDB at `/data/unifi-db`.

- [ ] **Step 3: Add the controller configuration**

Use the LinuxServer image, persist `/data/unifi-config:/config`, set `PUID` and `PGID` from the generated runtime environment, and include the required controller ports in the Compose service definition where macvlan clients need them.

- [ ] **Step 4: Run the safety test**

Run: `bash tests/test_unifi_migration.sh`

Expected: Compose-related assertions pass; installer and uninstaller assertions remain red until the next tasks.

### Task 3: Implement safe installer and explicit cleanup mode

**Files:**
- Modify: `unifi_docker_install.sh`

- [ ] **Step 1: Add argument parsing and safety helpers**

Support normal migration mode and `--remove-old`. Fail if `br0` is absent, if the configured LAN gateway is not `172.16.1.1`, or if `172.16.1.2` is already occupied by a non-UniFi device.

- [ ] **Step 2: Preserve and stop the old deployment**

Disable restart on `unifi`, stop it, and retain the container, old image, old Compose files, and `/data/unifi`. Do not call `docker rm`, `docker system prune`, or `rm -rf /data/unifi` in normal mode.

- [ ] **Step 3: Create protected runtime files**

Create `/data/unifi-db`, `/data/unifi-config`, and the Firewalla runtime directory. Generate a random MongoDB password, write it to a mode-600 `.env`, and render the Compose file plus init script into the runtime directory.

- [ ] **Step 4: Start and validate the new project**

Run the systemd Compose unit, wait for both container names, inspect MongoDB health/logs, verify the controller responds on `https://172.16.1.2:8443`, and configure DNS/startup integration only after the containers are running.

- [ ] **Step 5: Implement post-verification cleanup**

When invoked as `--remove-old`, require the new controller and MongoDB containers to be running, then stop and remove only the old `unifi` container and old project network. Retain `/data/unifi` unless a separate explicit purge operation is requested.

- [ ] **Step 6: Run syntax and safety tests**

Run: `bash -n unifi_docker_install.sh && bash tests/test_unifi_migration.sh`

Expected: PASS.

### Task 4: Update uninstall behavior

**Files:**
- Modify: `unifi-uninstall.sh`

- [ ] **Step 1: Add explicit modes**

Support a default removal of containers and runtime integration while preserving data, and `--purge` for deleting `/data/unifi-db`, `/data/unifi-config`, `/data/unifi`, runtime files, and DNS/startup files after a confirmation countdown.

- [ ] **Step 2: Handle both old and new container names**

Stop/remove `unifi`, `unifi-network-application`, and `unifi-db` when present, without using broad `docker system prune`.

- [ ] **Step 3: Validate uninstall safety**

Run: `bash -n unifi-uninstall.sh && bash tests/test_unifi_migration.sh`

Expected: PASS with no broad prune and with explicit purge gating.

### Task 5: Document migration, restore, validation, and rollback

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Document preparation**

Explain backup verification, controller credentials, IP conflict checks, and the fact that Firewalla routing continues while the controller is offline.

- [ ] **Step 2: Document the staged commands**

Give exact commands for normal installation, opening the controller, restoring the `.unf` backup, checking devices and inform host, and invoking `--remove-old` only after verification.

- [ ] **Step 3: Document rollback**

Give exact commands to stop the new Compose project and start the retained old `unifi` container before cleanup.

- [ ] **Step 4: Perform final checks**

Run: `bash -n unifi_docker_install.sh unifi-uninstall.sh && bash tests/test_unifi_migration.sh && git diff --check`

Expected: exit code 0 and no whitespace errors.
