# UniFi Network Application on Firewalla Gold+

This project installs the LinuxServer UniFi Network Application with a separate authenticated MongoDB container on a Firewalla Gold-series device.

The controller is assigned `172.16.1.2` and MongoDB is assigned `172.16.1.3` on a Docker bridge network. Firewalla routes `172.16.1.0/24` through that Docker bridge. The Firewalla LAN may use a different subnet, such as `10.10.0.0/24`.

The controller manages UniFi devices, but it is not the Firewalla routing dataplane. Existing routing and firewall forwarding should continue while the controller is stopped. Management, adoption, statistics, and controller-based changes will be unavailable until the new controller is restored. The Compose file pins the controller image to the verified `version-10.4.57` release. The supplied backup was created on `10.0.162` and was successfully restored before this upgrade.

The Compose file uses MongoDB `4.4`, not MongoDB `7.0`. LinuxServer documents that MongoDB versions newer than 4.4 require AVX on x86-64; the Firewalla Gold Plus uses J4125-class hardware without AVX. LinuxServer also documents that UniFi Network Application 8.1+ supports MongoDB 3.6 through 7.0, so MongoDB 4.4 is within the supported range for the pinned UniFi 10.4.57 controller. Do not change the MongoDB tag without confirming CPU instruction support and UniFi compatibility.

## Before migrating

Do these checks while the existing controller is still running:

1. Confirm that the full UniFi backup exists on the Firewalla or your computer. The example backup is `network_backup_26.07.2026_14-51_v10.0.162.unf`.
2. Make a second copy of the backup outside this repository.
3. Record the current controller administrator credentials.
4. Confirm the current controller uses `172.16.1.2` and that no other device uses that address.
5. Confirm that no other device uses `172.16.1.2`.
6. Plan a maintenance window. UniFi devices should continue forwarding traffic, but controller management will be temporarily unavailable.

Do not run the migration while changing Firewalla LAN/VLAN settings.

## Migration procedure

SSH to the Firewalla as `pi`. Run the following commands from the repository checkout, or download the matching scripts from the repository’s trusted branch.

Check that the controller address is not in use:

```bash
ping -c 1 172.16.1.2
```

The ping should fail or show only the existing UniFi controller before migration. If another device answers, stop and resolve the IP conflict.

Run the installer in its normal, stop-only mode:

```bash
sudo bash unifi_docker_install.sh
```

Normal mode does all of the following:

- Stops the old `unifi` container.
- Disables its restart policy.
- Retains the old container, old image, old Compose files, and `/data/unifi`.
- Creates `/data/unifi-config` and `/data/unifi-db`.
- Creates protected MongoDB credentials in `/home/pi/.firewalla/run/docker/unifi/.env`.
- Starts `unifi-db` at `172.16.1.3`.
- Starts `unifi-network-application` at `172.16.1.2`.

Because the old Compose deployment already owns a Docker bridge network using `172.16.1.0/24`, normal migration detaches the old `unifi` container from `unifi_default` and reuses that bridge network for the new containers. It does not remove the old container, image, network, or `/data/unifi`.

The installer does not remove the old container or the old data in normal mode.

Check the containers:

```bash
sudo docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Networks}}'
sudo docker logs --tail=100 unifi-db
sudo docker logs --tail=100 unifi-network-application
```

If `unifi-db` remains in `health: starting` or the installer times out, check the health details:

```bash
sudo docker inspect --format '{{json .State.Health}}' unifi-db
sudo docker exec unifi-db sh -c 'command -v mongo; command -v mongosh || true'
```

MongoDB 4.4 must report a `mongo` executable. The Compose health check uses that legacy shell.

Open the new controller:

```text
https://172.16.1.2:8443
```

Accept the browser warning for the default self-signed certificate. Use the first-run wizard and choose the option to restore an existing backup. Upload the full `.unf` backup, not a partial settings export.

## Post-restore verification

Before removing the old container, verify all of these items:

1. The UniFi administrator can sign in.
2. The expected sites and networks are present.
3. All expected access points and switches appear.
4. Devices show connected/adopted status.
5. The controller’s inform host is `172.16.1.2` and override is enabled where required.
6. The controller can reach and manage a test device.
7. Client traffic, DHCP, DNS, and Internet access still work through Firewalla.
8. The controller remains available after a Firewalla reboot if you choose to test one.

The installer also creates `/home/pi/.firewalla/config/post_main.d/start_unifi.sh`. On boot, that hook starts Docker and Compose, waits for the `unifi_default` bridge to become available, and restores the `172.16.1.0/24` route in both Firewalla policy tables. The route restoration is required because Docker bridge routes are not retained in `lan_routable` and `wan_routable` across a Firewalla reboot.

To inspect the routes after a reboot:

```bash
sudo ip route show table lan_routable | grep 172.16.1
sudo ip route show table wan_routable | grep 172.16.1
```

The image is pinned to LinuxServer’s `version-10.4.57` tag. Keep the controller pinned to an explicit version and create a fresh backup before each upgrade. The supplied `10.0.162` backup was restored and then upgraded to `10.4.57` successfully.

## Removing the old container after verification

Only after completing the verification checklist, run:

```bash
sudo bash unifi_docker_install.sh --remove-old
```

This mode refuses to remove the old container unless both `unifi-db` and `unifi-network-application` are running. It removes the old `unifi` container but preserves `/data/unifi`.

The old container is not removed by the normal installer.

## Rollback before cleanup

If the new deployment fails before you run `--remove-old`:

```bash
sudo systemctl stop docker-compose@unifi
sudo docker rm -f unifi-network-application unifi-db 2>/dev/null || true
```

Then reconnect the retained container, restore the policy routes, and start it:

```bash
sudo docker network connect --ip 172.16.1.2 unifi_default unifi
legacy_id=$(sudo docker network inspect -f '{{.Id}}' unifi_default)
sudo ip route add 172.16.1.0/24 dev "br-${legacy_id:0:12}" table lan_routable
sudo ip route add 172.16.1.0/24 dev "br-${legacy_id:0:12}" table wan_routable
sudo docker start unifi
sudo systemctl restart firerouter_dns
```

Then open `https://172.16.1.2:8443` and confirm the old controller is available. The old `/data/unifi` directory is retained for this rollback.

If `172.16.1.2` is not reachable after starting the old container, inspect the old container and network:

```bash
sudo docker ps -a --filter name=^/unifi$
sudo docker logs --tail=100 unifi
sudo docker network ls
```

Do not delete the old data while troubleshooting.

## Uninstalling

Default uninstall removes the new and old containers and integration files but preserves all data directories:

```bash
sudo bash unifi-uninstall.sh
```

To permanently remove the containers and all UniFi data, including `/data/unifi`, use the explicit purge mode after confirming that the backup is stored elsewhere:

```bash
sudo bash unifi-uninstall.sh --purge
```

Purge mode has a countdown and cannot be undone.

## Updating

The LinuxServer image is updated by recreating the container. Before updating:

1. Export a fresh full UniFi backup.
2. Review the LinuxServer release notes and MongoDB compatibility.
3. Stop automatic updates.
4. Pull and recreate only after confirming the chosen application and MongoDB versions are compatible.
5. Verify the controller and devices after the update.

MongoDB major versions must not be upgraded by changing the image tag against an existing database directory. The Compose file intentionally uses MongoDB `4.4`, not `latest`, because of Gold+ CPU compatibility.

## Local validation

From the repository checkout:

```bash
bash -n unifi_docker_install.sh unifi-uninstall.sh init-mongo.sh
bash tests/test_unifi_migration.sh
git diff --check
```
