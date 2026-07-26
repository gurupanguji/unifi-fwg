#!/usr/bin/env bash
set -u

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
compose_file="$repo_dir/docker-compose.yaml"
installer="$repo_dir/unifi_docker_install.sh"
uninstaller="$repo_dir/unifi-uninstall.sh"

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
assert_contains "$compose_file" 'ipv4_address: 172\.16\.1\.2' 'controller keeps 172.16.1.2'
assert_contains "$compose_file" 'ipv4_address: 172\.16\.1\.3' 'MongoDB uses 172.16.1.3'
assert_contains "$compose_file" 'parent: br0' 'Compose uses br0 macvlan'
assert_contains "$compose_file" 'MONGO_AUTHSOURCE' 'controller declares Mongo auth source'
assert_contains "$compose_file" 'init-mongo\.sh' 'MongoDB mounts its initialization script'

assert_contains "$installer" --remove-old 'installer has explicit old-container cleanup mode'
assert_contains "$installer" 'update --restart=no' 'installer disables old restart policy'
assert_contains "$installer" 'network disconnect' 'installer detaches the old overlapping network'
assert_contains "$installer" 'unifi_default' 'installer identifies the old network'
assert_not_contains "$installer" 'docker system prune' 'installer does not broadly prune Docker'
assert_not_contains "$installer" 'rm -rf /data/unifi' 'installer does not delete old data'
assert_not_contains "$installer" 'network_backup' 'installer does not manipulate the backup file'

assert_contains "$uninstaller" --purge 'uninstaller has explicit purge mode'
assert_not_contains "$uninstaller" 'docker system prune' 'uninstaller does not broadly prune Docker'
assert_contains "$uninstaller" 'unifi-network-application' 'uninstaller handles the new controller'
assert_contains "$uninstaller" 'unifi-db' 'uninstaller handles MongoDB'

if [[ $failures -gt 0 ]]; then
    printf '%d migration assertions failed\n' "$failures"
    exit 1
fi

printf 'All migration assertions passed\n'
