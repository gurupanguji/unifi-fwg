#!/usr/bin/env bash
set -euo pipefail

version="3.0"
runtime_dir="/home/pi/.firewalla/run/docker/unifi"
dns_file="/home/pi/.firewalla/config/dnsmasq_local/unifi"
startup_file="/home/pi/.firewalla/config/post_main.d/start_unifi.sh"
old_container="unifi"
new_controller="unifi-network-application"
database_container="unifi-db"
legacy_network="unifi_default"
old_data="/data/unifi"
new_config="/data/unifi-config"
new_database="/data/unifi-db"
controller_ip="172.16.1.2"
database_ip="172.16.1.3"
network_cidr="172.16.1.0/24"

remove_old=false
if [[ "${1:-}" == "--remove-old" ]]; then
    remove_old=true
elif [[ $# -gt 0 ]]; then
    echo "Usage: $0 [--remove-old]" >&2
    exit 2
fi

die() {
    echo "ERROR: $*" >&2
    exit 1
}

docker_cmd() {
    sudo docker "$@"
}

container_exists() {
    docker_cmd container inspect "$1" >/dev/null 2>&1
}

container_running() {
    [[ "$(docker_cmd inspect -f '{{.State.Running}}' "$1" 2>/dev/null || true)" == "true" ]]
}

stop_old_container() {
    if container_exists "$old_container"; then
        echo "Stopping the existing UniFi container while retaining it for rollback..."
        docker_cmd update --restart=no "$old_container" >/dev/null
        if container_running "$old_container"; then
            docker_cmd stop --time 60 "$old_container"
        fi
        echo "The old container and /data/unifi have been retained."
    fi
}

prepare_legacy_network() {
    if ! docker_cmd network inspect "$legacy_network" >/dev/null 2>&1; then
        return 0
    fi

    local attached
    attached=$(docker_cmd network inspect -f '{{range .Containers}}{{.Name}} {{end}}' "$legacy_network" | xargs)
    if [[ -n "$attached" && "$attached" != "$old_container" ]]; then
        die "${legacy_network} has other attached containers (${attached}); refusing to alter it."
    fi

    if container_exists "$old_container"; then
        docker_cmd network disconnect -f "$legacy_network" "$old_container" >/dev/null 2>&1 || true
    fi
    echo "Detached the old ${legacy_network} network endpoint while retaining the network for the new bridge deployment."
    echo "The old ${old_container} container remains retained for rollback."
}

validate_host() {
    id pi >/dev/null 2>&1 || die "the Firewalla pi user was not found."
}

validate_ip_available() {
    if container_exists "$old_container" && container_running "$old_container"; then
        die "the old UniFi container is still running; it must be stopped before checking ${controller_ip}."
    fi

    if ping -c 1 -W 1 "$controller_ip" >/dev/null 2>&1; then
        die "${controller_ip} responds to ping; refusing to risk an IP conflict."
    fi
}

create_directories() {
    sudo mkdir -p "$runtime_dir" "$new_config" "$new_database" "$(dirname "$dns_file")" "$(dirname "$startup_file")"
    sudo chown -R "$(id -u pi):$(id -g pi)" "$runtime_dir" "$new_config" "$new_database"
    sudo chmod 750 "$runtime_dir" "$new_config" "$new_database"
}

create_environment() {
    local env_file="$runtime_dir/.env"
    if [[ ! -s "$env_file" ]]; then
        local password
        password=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
        sudo tee "$env_file" >/dev/null <<EOF
PUID=$(id -u pi)
PGID=$(id -g pi)
TZ=America/Los_Angeles
MONGO_ROOT_USER=unifi-root
MONGO_ROOT_PASSWORD=$password
MONGO_USER=unifi
MONGO_PASSWORD=$password
MONGO_DBNAME=unifi
MONGO_AUTHSOURCE=admin
EOF
        sudo chown pi:pi "$env_file"
        sudo chmod 600 "$env_file"
        echo "Created a protected MongoDB credentials file at ${env_file}."
    else
        sudo chmod 600 "$env_file"
        echo "Using the existing protected MongoDB credentials file."
    fi
}

install_compose_files() {
    local source_base="${UNIFI_INSTALLER_SOURCE:-https://raw.githubusercontent.com/gurupanguji/unifi-fwg/main}"
    local script_dir
    script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)
    if [[ -f "$script_dir/docker-compose.yaml" && -f "$script_dir/init-mongo.sh" ]]; then
        sudo cp "$script_dir/docker-compose.yaml" "$runtime_dir/docker-compose.yaml"
        sudo cp "$script_dir/init-mongo.sh" "$runtime_dir/init-mongo.sh"
    else
        sudo curl --fail --silent --show-error --location "$source_base/docker-compose.yaml" -o "$runtime_dir/docker-compose.yaml"
        sudo curl --fail --silent --show-error --location "$source_base/init-mongo.sh" -o "$runtime_dir/init-mongo.sh"
    fi
    sudo chown pi:pi "$runtime_dir/docker-compose.yaml" "$runtime_dir/init-mongo.sh"
    sudo chmod 640 "$runtime_dir/docker-compose.yaml" "$runtime_dir/init-mongo.sh"
    grep -Eq 'image: docker\.io/mongo:4\.4([[:space:]]|$)' "$runtime_dir/docker-compose.yaml" || die "the downloaded Compose file is not the Gold+ compatible MongoDB 4.4 configuration."
    grep -Eq 'image: lscr\.io/linuxserver/unifi-network-application:version-10\.4\.57([[:space:]]|$)' "$runtime_dir/docker-compose.yaml" || die "the downloaded Compose file is not pinned to the verified controller image."
}

start_new_project() {
    echo "Starting MongoDB and the new UniFi controller..."
    sudo systemctl start docker
    sudo systemctl start docker-compose@unifi

    local attempt
    for attempt in $(seq 1 60); do
        if container_running "$database_container" && container_running "$new_controller" && [[ "$(docker_cmd inspect -f '{{.State.Health.Status}}' "$database_container" 2>/dev/null || true)" == "healthy" ]]; then
            echo "Both new containers are running and MongoDB is healthy."
            return 0
        fi
        sleep 2
    done
    docker_cmd ps -a --filter "name=^/${database_container}$" --filter "name=^/${new_controller}$"
    die "the new UniFi deployment did not start within 120 seconds. Check: sudo docker logs ${database_container}; sudo docker logs ${new_controller}"
}

configure_routes() {
    local network_id
    network_id=$(docker_cmd network inspect -f '{{.Id}}' "$legacy_network")
    local bridge_name="br-${network_id:0:12}"
    sudo ip route replace "$network_cidr" dev "$bridge_name" table lan_routable
    sudo ip route replace "$network_cidr" dev "$bridge_name" table wan_routable
    echo "Configured Firewalla routes through ${bridge_name}."
}

configure_firewalla_integration() {
    sudo mkdir -p "$(dirname "$dns_file")" "$(dirname "$startup_file")"
    printf 'address=/unifi/%s\n' "$controller_ip" | sudo tee "$dns_file" >/dev/null
    sudo chown pi:pi "$dns_file"
    sudo chmod 644 "$dns_file"

    sudo tee "$startup_file" >/dev/null <<'EOF'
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
EOF
    sudo chown pi:pi "$startup_file"
    sudo chmod 755 "$startup_file"
    sudo systemctl restart firerouter_dns
}

remove_old_after_verification() {
    container_running "$database_container" || die "MongoDB is not running; refusing to remove the old controller."
    container_running "$new_controller" || die "the new controller is not running; refusing to remove the old controller."

    if container_exists "$old_container"; then
        echo "Removing the retained old UniFi container after verification..."
        docker_cmd update --restart=no "$old_container" >/dev/null || true
        docker_cmd container rm "$old_container"
    else
        echo "The retained old UniFi container is already absent."
    fi
    echo "The old container was removed. /data/unifi was preserved."
}

main() {
    echo "UniFi migration installer v${version}"
    validate_host

    if [[ "$remove_old" == true ]]; then
        remove_old_after_verification
        exit 0
    fi

    stop_old_container
    validate_ip_available
    prepare_legacy_network
    create_directories
    create_environment
    install_compose_files
    start_new_project
    configure_routes
    configure_firewalla_integration

    echo
    echo "Migration stage complete."
    echo "Open https://${controller_ip}:8443 and restore your full UniFi backup."
    echo "Do not run '$0 --remove-old' until the restored controller is verified."
    echo "Rollback instructions are in README.md; recreate unifi_default and reconnect the retained container before starting it."
}

main "$@"
