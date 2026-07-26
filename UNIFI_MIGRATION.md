# UniFi Controller Migration

This procedure migrates the Firewalla Gold+ UniFi deployment to an authenticated MongoDB-backed LinuxServer UniFi Network Application.

The controller remains at `172.16.1.2`. MongoDB uses `172.16.1.3` on a Docker bridge network routed by Firewalla. The Firewalla LAN can remain `10.10.0.0/24`.

The controller image is pinned to the verified UniFi `10.4.57` release. The supplied backup was created on UniFi `10.0.162` and was successfully restored before upgrading. MongoDB is pinned to `4.4`. LinuxServer documents that MongoDB versions newer than 4.4 require AVX on x86-64, while UniFi Network Application 8.1+ supports MongoDB 3.6 through 7.0.

## Get the repository

SSH into the Firewalla as the `pi` user. Clone the repository into `/home/pi/unifi-fwg`:

```bash
cd /home/pi
git clone https://github.com/gurupanguji/unifi-fwg.git
cd /home/pi/unifi-fwg
```

If the repository already exists, update it instead:

```bash
cd /home/pi/unifi-fwg
git pull --ff-only origin main
```

Confirm that you are in the correct directory and that the required files are present:

```bash
pwd
ls -l unifi_docker_install.sh docker-compose.yaml init-mongo.sh UNIFI_MIGRATION.md
```

The `pwd` command must output:

```text
/home/pi/unifi-fwg
```

Run the installer from `/home/pi/unifi-fwg`. This allows it to use the local `docker-compose.yaml` and `init-mongo.sh` files that match the installer.

The `.unf` backup is not stored in GitHub. Copy it separately if needed, for example from your Mac or another computer:

```bash
scp network_backup_26.07.2026_14-51_v10.0.162.unf pi@FIREWALLA_IP:/home/pi/unifi-fwg/
```

## Before migrating

1. Confirm the full backup exists:

   ```bash
   ls -lh network_backup_26.07.2026_14-51_v10.0.162.unf
   ```

2. Make a second copy of the backup outside this repository.
3. Record the current UniFi administrator credentials.
4. Confirm that `172.16.1.2` is the current controller address.
5. Confirm that no other device uses `172.16.1.2`.
6. Schedule a maintenance window. Existing routing should continue, but UniFi management will be temporarily unavailable.

## Run the migration

SSH to the Firewalla as `pi` and run the installer from the directory containing the updated repository files:

```bash
ping -c 1 172.16.1.2
sudo bash unifi_docker_install.sh
```

The ping must not show another device using `172.16.1.2`.

Normal installer mode:

- Stops the old `unifi` container.
- Does not remove the old container.
- Preserves `/data/unifi`.
- Detaches the old `unifi` container from the existing `unifi_default` Docker bridge network.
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

If `unifi-db` remains in `health: starting` or the installer times out, check the health details:

```bash
sudo docker inspect --format '{{json .State.Health}}' unifi-db
sudo docker exec unifi-db sh -c 'command -v mongo; command -v mongosh || true'
```

MongoDB 4.4 must report a `mongo` executable. The Compose health check uses that legacy shell.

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
sudo docker rm -f unifi-network-application unifi-db 2>/dev/null || true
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
