# Persist UniFi Docker Routes Across Firewalla Reboots

## Goal

Keep the UniFi Network Application reachable from Firewalla LAN and WAN policy tables after every reboot.

## Problem

The migration installer adds routes for `172.16.1.0/24` to `lan_routable` and `wan_routable` once during installation. The generated `post_main.d/start_unifi.sh` starts Docker and Compose after reboot but does not restore those routes. The containers therefore run and respond locally, while LAN clients cannot reach `172.16.1.2` through Firewalla policy routing.

## Design

Extend the generated startup hook to start Docker and `docker-compose@unifi`, then retry until `unifi_default` exists. On each attempt, derive the Docker bridge interface from the network ID and install the route with `ip route replace` in both Firewalla routing tables. The hook exits with an error if the bridge never becomes available, making a boot failure visible in Firewalla logs rather than silently leaving the controller unreachable.

The route logic remains in the generated startup hook. This preserves the existing runtime layout and handles Docker network identifiers safely if the network is recreated.

## Scope

- Modify `unifi_docker_install.sh` route/startup-hook generation.
- Add static regression assertions to `tests/test_unifi_migration.sh`.
- Document the reboot behavior and manual verification command in `README.md`.
- Update the deployed Firewalla hook after repository validation.

## Success Criteria

1. The generated hook starts Docker and Compose.
2. The generated hook waits for `unifi_default`, derives its `br-` interface, and restores both policy-table routes.
3. Existing tests and shell syntax checks pass.
4. After a Firewalla reboot, both containers are running and LAN access to `https://172.16.1.2:8443` works without manual route commands.

