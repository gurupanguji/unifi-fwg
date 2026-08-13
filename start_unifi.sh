#!/usr/bin/env bash
set -u

sudo systemctl start docker
sudo systemctl start docker-compose@unifi

network_name="unifi_default"
network_cidr="172.16.1.0/24"

for attempt in $(seq 1 30); do
    network_id=$(sudo docker network inspect -f '{{.Id}}' "$network_name" 2>/dev/null || true)
    if [[ -n "$network_id" ]]; then
        bridge_name="br-${network_id:0:12}"
        if ip link show "$bridge_name" >/dev/null 2>&1; then
            sudo ip route replace "$network_cidr" dev "$bridge_name" table lan_routable
            sudo ip route replace "$network_cidr" dev "$bridge_name" table wan_routable
            exit 0
        fi
    fi
    sleep 2
done

echo "ERROR: Docker network ${network_name} was not ready; UniFi policy routes were not restored." >&2
exit 1
