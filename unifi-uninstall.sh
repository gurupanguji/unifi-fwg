#!/usr/bin/env bash
set -euo pipefail

version="3.0"
purge=false
if [[ "${1:-}" == "--purge" ]]; then
    purge=true
elif [[ $# -gt 0 ]]; then
    echo "Usage: $0 [--purge]" >&2
    exit 2
fi

runtime_dir="/home/pi/.firewalla/run/docker/unifi"
dns_file="/home/pi/.firewalla/config/dnsmasq_local/unifi"
startup_file="/home/pi/.firewalla/config/post_main.d/start_unifi.sh"

countdown() {
    local seconds=$1
    while [[ $seconds -gt 0 ]]; do
        echo -ne "Press Ctrl+C to cancel. Continuing in ${seconds} seconds...\r"
        sleep 1
        seconds=$((seconds - 1))
    done
    echo
}

container_exists() {
    sudo docker container inspect "$1" >/dev/null 2>&1
}

stop_and_remove() {
    local name=$1
    if container_exists "$name"; then
        sudo docker update --restart=no "$name" >/dev/null || true
        sudo docker container rm -f "$name"
        echo "Removed container ${name}."
    fi
}

echo "UniFi uninstall v${version}"
if [[ "$purge" == true ]]; then
    echo "PURGE mode removes controller and database data, including /data/unifi if present."
    countdown 10
else
    echo "Default mode removes containers and integration files but preserves all data directories."
fi

sudo systemctl stop docker-compose@unifi >/dev/null 2>&1 || true
stop_and_remove unifi-network-application
stop_and_remove unifi-db
stop_and_remove unifi

sudo rm -f "$runtime_dir/docker-compose.yaml" "$runtime_dir/init-mongo.sh" "$runtime_dir/.env"
sudo rmdir "$runtime_dir" >/dev/null 2>&1 || true
sudo rm -f "$dns_file" "$startup_file"
sudo systemctl restart firerouter_dns >/dev/null 2>&1 || true

if [[ "$purge" == true ]]; then
    sudo rm -rf /data/unifi-db /data/unifi-config /data/unifi
    echo "Purged UniFi data directories."
else
    echo "Preserved /data/unifi, /data/unifi-db, and /data/unifi-config."
fi

echo "UniFi uninstall complete."
