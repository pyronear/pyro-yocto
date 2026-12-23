#!/bin/bash
# Qualifies a development image at boot. /data, the /etc overlay, NetworkManager
# and Docker are already checked by pyronear-health-check: only what it does
# not cover is checked here.
# Results: journalctl -u pyronear-validation
set -euo pipefail

pass() {
    echo "[OK]   $1"
}

fail() {
    echo "[FAIL] $1" >&2
    exit 1
}

# 1. sudo rights of the pi user. Listed by root: pi needs a password to use
#    sudo, so its access cannot be tried from here.
id pi >/dev/null 2>&1 || fail "user pi does not exist"
SUDO_RULES=$(LC_ALL=C sudo -n -l -U pi) || fail "cannot read the sudo rights of pi"
grep -qF '(ALL : ALL) ALL' <<< "$SUDO_RULES" || fail "pi cannot run all commands with sudo"
pass "pi can use sudo"

# 2. Home directories: mounted from /data, and writable by their owner (root
#    could write even with wrong permissions).
for OWNER in pi engine; do
    HOME_DIR="/home/$OWNER"
    grep -q " $HOME_DIR " /proc/mounts || fail "$HOME_DIR is not mounted from /data"
    # shellcheck disable=SC2016  # $1 is expanded by the inner shell
    sudo -n -u "$OWNER" sh -c 'f=$(mktemp "$1/.validation.XXXXXX") && rm -f "$f"' sh "$HOME_DIR" \
        || fail "$HOME_DIR is not writable by $OWNER"
    pass "$HOME_DIR is persistent and writable by $OWNER"
done

# 3. Failed systemd units
FAILED_UNITS=$(systemctl --failed --no-legend --plain | awk '{print $1}')
[ -z "$FAILED_UNITS" ] || fail "failed systemd units: $FAILED_UNITS"
pass "no failed systemd unit"

# 4. RAUC knows which slot is booted
RAUC_STATUS=$(rauc status --output-format=shell) || fail "rauc status failed"
BOOTED_SLOT=$(sed -n 's/^RAUC_SYSTEM_BOOTED_BOOTNAME=//p' <<< "$RAUC_STATUS" | tr -d "'\"")
case "$BOOTED_SLOT" in
    A|B) pass "RAUC works, booted from slot $BOOTED_SLOT" ;;
    *) fail "RAUC does not know the booted slot (got '$BOOTED_SLOT')" ;;
esac

echo "All validation checks passed"
