# UniFi Controller Migration

This procedure migrates the Firewalla Gold+ UniFi deployment to an authenticated MongoDB-backed LinuxServer UniFi Network Application.

The controller remains at `172.16.1.2`. MongoDB uses `172.16.1.3` on a macvlan network attached to `br0`.

The initial controller image is pinned to UniFi `10.0.162` to match the supplied backup. MongoDB is pinned to `4.4`. LinuxServer documents that MongoDB versions newer than 4.4 require AVX on x86-64, while UniFi Network Application 8.1+ supports MongoDB 3.6 through 7.0.

## Before migrating

1. Confirm the full backup exists:

   ```bash
   ls -lh network_backup_26.07.2026_14-51_v10.0.162.unf
   ```

2. Make a second copy of the backup outside this repository.
3. Record the current UniFi administrator credentials.
4. Confirm that `172.16.1.2` is the current controller address.
5. Confirm that the Firewalla LAN bridge is `br0` and its gateway is `172.16.1.1`.
6. Schedule a maintenance window. Existing routing should continue, but UniFi management will be temporarily unavailable.

## Run the migration

SSH to the Firewalla as `pi` and run the installer from the directory containing the updated repository files:

```bash
ip link show br0
ip -4 addr show br0
ping -c 1 172.16.1.2
sudo bash unifi_docker_install.sh
```

The ping must not show another device using `172.16.1.2`.

Normal installer mode:

- Stops the old `unifi` container.
- Does not remove the old container.
- Preserves `/data/unifi`.
- Detaches and removes the old overlapping `unifi_default` Docker network.
- Starts MongoDB at `172.16.1.3`.
- Starts UniFi at `172.16.1.2`.
- Creates protected credentials at `/home/pi/.firewalla/run/docker/unifi/.env`.

Check the new services:

```bash
sudo docker ps
sudo docker inspect -f '{{.State.Health.Status}}' unifi-db
sudo docker logs --tail=100 unifi-db
sudo docker logs --tail=100 unifi-network-application
```

## Restore the UniFi backup

From a LAN computer, open:

```text
https://172.16.1.2:8443
```

Accept the browser warning for the self-signed certificate. Use the first-run wizard and restore the full backup:

```text
network_backup_26.07.2026_14-51_v10.0.162.unf
```

## Verification checklist

Before removing the old container, confirm all of the following:

- UniFi administrator login works.
- Expected sites and networks are present.
- Access points and switches are present and adopted.
- The inform host is `172.16.1.2`.
- The controller can manage a test device.
- Client Internet access works.
- DHCP and DNS work normally.
- The controller remains available after a reboot, if you choose to test one.

## Remove the old container

Run this only after completing the verification checklist:

```bash
sudo bash unifi_docker_install.sh --remove-old
```

This removes the old `unifi` container but preserves `/data/unifi`.

## Rollback before cleanup

If the new deployment fails before running `--remove-old`:

```bash
sudo systemctl stop docker-compose@unifi
sudo docker network create --driver bridge --subnet 172.16.1.0/24 unifi_default
sudo docker network connect --ip 172.16.1.2 unifi_default unifi
legacy_id=$(sudo docker network inspect -f '{{.Id}}' unifi_default)
sudo ip route add 172.16.1.0/24 dev "br-${legacy_id:0:12}" table lan_routable
sudo ip route add 172.16.1.0/24 dev "br-${legacy_id:0:12}" table wan_routable
sudo docker start unifi
sudo systemctl restart firerouter_dns
```

Then open `https://172.16.1.2:8443` and verify the old controller.

Do not delete `/data/unifi` while troubleshooting.

## Uninstall

Default uninstall removes containers and integration files but preserves data:

```bash
sudo bash unifi-uninstall.sh
```

Permanent removal requires the explicit purge option:

```bash
sudo bash unifi-uninstall.sh --purge
```

Purge mode removes `/data/unifi`, `/data/unifi-db`, and `/data/unifi-config` after a countdown and cannot be undone.
