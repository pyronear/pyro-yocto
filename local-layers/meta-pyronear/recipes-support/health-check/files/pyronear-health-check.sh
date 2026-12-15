#!/bin/sh
# Decides whether the booted slot is healthy enough to be marked good by RAUC.
#
# Only OS-level checks: a broken pyro-engine container is an application
# problem (deployed by Ansible, independent of the OS slot) and must not make
# U-Boot switch slots. Network reachability and NTP sync are not checked
# either: a field station may legitimately be offline.
#
# On failure, the station reboots so that U-Boot decrements BOOT_x_LEFT and
# eventually falls back to the other slot. Reboots are capped by a counter on
# /data so that a fault affecting both slots cannot cause an endless loop.

HEALTH_TIMEOUT=300
RETRY_DELAY=10
MAX_REBOOTS=6
REBOOT_COUNTER=/data/rauc/health-check-reboots

log() {
    echo "pyronear-health-check: $*"
}

check_data() {
    grep -q ' /data ' /proc/mounts || { log "/data is not mounted"; return 1; }
    touch /data/.health-check 2>/dev/null && rm -f /data/.health-check \
        || { log "/data is not writable"; return 1; }
}

check_etc_overlay() {
    awk '$2 == "/etc" && $3 == "overlay" { found = 1 } END { exit !found }' /proc/mounts \
        || { log "/etc overlay is not mounted"; return 1; }
}

check_networkmanager() {
    systemctl is-active --quiet NetworkManager.service \
        || { log "NetworkManager is not active"; return 1; }
}

check_docker() {
    # Bounded: a daemon that accepts the connection but never answers must
    # not block the script past the retry deadline.
    timeout 20 docker info >/dev/null 2>&1 || { log "Docker daemon is not responding"; return 1; }
}

run_checks() {
    rc=0
    check_data || rc=1
    check_etc_overlay || rc=1
    check_networkmanager || rc=1
    check_docker || rc=1
    return $rc
}

elapsed=0
while ! run_checks; do
    if [ "$elapsed" -ge "$HEALTH_TIMEOUT" ]; then
        log "checks still failing after ${HEALTH_TIMEOUT}s, slot will not be marked good"

        reboots=$(cat "$REBOOT_COUNTER" 2>/dev/null || echo 0)
        if [ "$reboots" -lt "$MAX_REBOOTS" ] && mkdir -p "$(dirname "$REBOOT_COUNTER")" \
            && echo $((reboots + 1)) > "$REBOOT_COUNTER"; then
            log "rebooting to let U-Boot fall back (reboot $((reboots + 1))/${MAX_REBOOTS})"
            systemctl reboot --no-block
        else
            log "not rebooting (counter ${reboots}/${MAX_REBOOTS} or /data unavailable), manual intervention needed"
        fi
        exit 1
    fi
    sleep "$RETRY_DELAY"
    elapsed=$((elapsed + RETRY_DELAY))
done

rm -f "$REBOOT_COUNTER"
log "all checks passed"
exit 0
