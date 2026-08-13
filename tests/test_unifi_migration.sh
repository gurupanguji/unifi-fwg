#!/usr/bin/env bash
set -u

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
compose_file="$repo_dir/docker-compose.yaml"
installer="$repo_dir/unifi_docker_install.sh"
uninstaller="$repo_dir/unifi-uninstall.sh"
startup_hook="$repo_dir/start_unifi.sh"

failures=0
assert_contains() {
    local file=$1
    local pattern=$2
    local description=$3
    if ! grep -Eq -- "$pattern" "$file"; then
        printf 'FAIL: %s\n' "$description"
        failures=$((failures + 1))
    fi
}

assert_not_contains() {
    local file=$1
    local pattern=$2
    local description=$3
    if grep -Eq -- "$pattern" "$file"; then
        printf 'FAIL: %s\n' "$description"
        failures=$((failures + 1))
    fi
}

assert_contains "$compose_file" 'unifi-db:' 'Compose defines MongoDB'
assert_contains "$compose_file" 'mongo:4\.4' 'Compose uses the Gold+ compatible MongoDB generation'
assert_not_contains "$compose_file" 'mongo:7\.0' 'Compose does not use AVX-requiring MongoDB 7 on Gold+'
assert_contains "$compose_file" 'unifi-network-application:' 'Compose defines the new controller'
assert_contains "$compose_file" 'version-10\.4\.57' 'Compose pins the verified controller version'
assert_contains "$compose_file" 'ipv4_address: 172\.16\.1\.2' 'controller keeps 172.16.1.2'
assert_contains "$compose_file" 'ipv4_address: 172\.16\.1\.3' 'MongoDB uses 172.16.1.3'
assert_contains "$compose_file" 'driver: bridge' 'Compose uses a Docker bridge network'
assert_not_contains "$compose_file" 'driver: macvlan' 'Compose does not require macvlan'
assert_contains "$compose_file" 'MONGO_AUTHSOURCE' 'controller declares Mongo auth source'
assert_contains "$compose_file" 'init-mongo\.sh' 'MongoDB mounts its initialization script'
assert_contains "$compose_file" 'mongo --quiet' 'MongoDB 4.4 health check uses the legacy mongo shell'
assert_not_contains "$compose_file" 'mongosh --quiet' 'MongoDB 4.4 health check does not require mongosh'

assert_contains "$installer" --remove-old 'installer has explicit old-container cleanup mode'
assert_contains "$installer" 'version-10' 'installer validates an explicit controller version'
assert_contains "$installer" 'update --restart=no' 'installer disables old restart policy'
assert_contains "$installer" 'network disconnect' 'installer detaches the old overlapping network'
assert_contains "$installer" 'unifi_default' 'installer identifies the old network'
assert_contains "$installer" 'lan_routable' 'installer restores the Firewalla LAN route'
assert_contains "$installer" 'wan_routable' 'installer restores the Firewalla WAN route'
assert_contains "$installer" 'network_id=\$\(sudo docker network inspect -f' 'boot hook discovers the Compose network after reboot'
assert_contains "$installer" 'for attempt in \$\(seq 1 30\)' 'boot hook retries Docker network discovery'
assert_contains "$installer" 'sudo ip route replace "\$network_cidr" dev "\$bridge_name" table lan_routable' 'boot hook restores the LAN policy route'
assert_contains "$installer" 'sudo ip route replace "\$network_cidr" dev "\$bridge_name" table wan_routable' 'boot hook restores the WAN policy route'
assert_not_contains "$installer" 'br0 does not exist' 'installer does not require br0'
assert_not_contains "$installer" 'docker system prune' 'installer does not broadly prune Docker'
assert_not_contains "$installer" 'rm -rf /data/unifi' 'installer does not delete old data'
assert_not_contains "$installer" 'network_backup' 'installer does not manipulate the backup file'

assert_contains "$startup_hook" 'docker-compose@unifi' 'startup hook starts the UniFi Compose service'
assert_contains "$startup_hook" 'docker network inspect' 'startup hook discovers the Compose network'
assert_contains "$startup_hook" 'ip route replace' 'startup hook restores policy routes'

assert_contains "$uninstaller" --purge 'uninstaller has explicit purge mode'
assert_not_contains "$uninstaller" 'docker system prune' 'uninstaller does not broadly prune Docker'
assert_contains "$uninstaller" 'unifi-network-application' 'uninstaller handles the new controller'
assert_contains "$uninstaller" 'unifi-db' 'uninstaller handles MongoDB'

if [[ $failures -gt 0 ]]; then
    printf '%d migration assertions failed\n' "$failures"
    exit 1
fi

printf 'All migration assertions passed\n'
