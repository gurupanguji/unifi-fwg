# UniFi MongoDB Migration Design

## Goal

Replace the deprecated single-container UniFi deployment with the LinuxServer UniFi Network Application and an authenticated MongoDB deployment compatible with Firewalla Gold+ hardware while preserving the requested controller address `172.16.1.2` and retaining a reversible rollback path.

## Architecture

The Compose project will create an external-facing macvlan network on `br0` using `172.16.1.0/24`. The controller will use `172.16.1.2`; MongoDB will use `172.16.1.3`. MongoDB will remain reachable only through the macvlan network and will not publish host ports.

MongoDB 4.4 will initialize a root account and the UniFi application account through LinuxServer's documented init script. MongoDB 4.4 is selected because LinuxServer documents that newer MongoDB versions require AVX on x86-64, while UniFi Network Application 8.1+ supports MongoDB 3.6 through 7.0. The controller will use `MONGO_AUTHSOURCE=admin`, a persistent `/data/unifi-config` directory, and a persistent `/data/unifi-db` directory.

## Migration behavior

The installer will:

1. Validate it is running on the Firewalla host and that `br0` exists.
2. Validate the requested LAN gateway/subnet and reject an occupied `172.16.1.2` address.
3. Stop the old `unifi` container and disable its restart policy, but retain the container, image, old Compose project, and `/data/unifi` directory.
4. Create new directories without deleting old data.
5. Install the checked-in Compose file and MongoDB init script into the Firewalla runtime directory.
6. Start the new project, wait for MongoDB and the controller, and validate the controller endpoint.
7. Leave the old container available for rollback.

The installer will support an explicit cleanup mode, such as `--remove-old`, which can be run only after successful restoration and verification. Without that parameter, no old container or old data is removed.

## Persistence and credentials

The MongoDB and controller directories will be separate. The MongoDB application password will be generated or supplied through a protected runtime environment file rather than embedded in the repository Compose file. The backup file will not be copied, modified, or deleted by the installer.

## Rollback

Before cleanup, rollback consists of stopping the new Compose project, starting the retained old `unifi` container, restoring the old DNS and route configuration if needed, and opening the old controller at `172.16.1.2`. The README will provide exact commands and verification checks.

## Validation

Repository validation will include shell syntax checks, Compose configuration validation where Docker Compose is available, and static assertions for required MongoDB initialization, IP addresses, safety gates, and preservation of the old container. Firewalla-only checks will be documented separately because they cannot be performed in this development workspace.

## Scope

Files changed: `docker-compose.yaml`, `unifi_docker_install.sh`, `unifi-uninstall.sh`, and `README.md`. A small MongoDB initialization script and repository validation test may be added if needed. The existing backup file remains untracked and untouched.
