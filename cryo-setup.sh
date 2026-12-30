#!/bin/bash
# Installs Cryo (lighting + fan control app) with our fan curve on an Alienware
# m18 R2 running Bazzite. Replaces the fans-only service if it is installed.
# Usage: bash cryo-setup.sh       (asks for your password; safe to run again)
# Undo:  bash uninstall.sh
set -euo pipefail

# Pinned so a reinstall gets exactly the version that was tested here.
# To upgrade, change both lines (the SHA256 is in SHA256SUMS on the release).
CRYO_VERSION=0.7.0
CRYO_SHA256=119d38cea66642b02442107aa484b0add925df12dbb054c5d06af6f82d315c38
URL=https://github.com/I4cTime/cryo/releases/download/v$CRYO_VERSION/cryo-$CRYO_VERSION-linux-x86_64.tar.gz

if [ "$EUID" -ne 0 ]; then
    exec sudo -- bash "$(readlink -f "$0")" "$@"
fi
if [ -z "${SUDO_USER:-}" ] || [ "$SUDO_USER" = root ]; then
    echo "ERROR: run this from your normal account: bash cryo-setup.sh" >&2
    exit 1
fi
if ! grep -qx alienware_wmi /sys/class/hwmon/hwmon*/name; then
    echo "ERROR: no Alienware fan controls found, so nothing was installed." >&2
    exit 1
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# --- Settings: our fan curve, used on battery, on mains and in games ---
# Curve points are [temperature C, boost %]. An existing config is kept.
if [ -e /etc/cryo/config.json ]; then
    echo "Keeping your existing /etc/cryo/config.json"
else
    mkdir -p /etc/cryo
    cat > /etc/cryo/config.json <<JSON
{
  "socket_group": "$(id -gn "$SUDO_USER")",
  "fan_curves": {
    "cpu": [[50, 0], [60, 8], [65, 18], [70, 29], [75, 49], [80, 71], [88, 100]],
    "gpu": [[50, 0], [60, 27], [70, 59], [78, 86], [83, 100]]
  },
  "auto": {
    "on_battery": "custom",
    "on_ac": "custom",
    "on_game": "custom",
    "after_game": "custom"
  }
}
JSON
fi

# --- Download, verify and install Cryo ---
if [ "$(cat /opt/cryo/VERSION 2>/dev/null)" = "$CRYO_VERSION" ] && systemctl is-active --quiet cryod; then
    echo "Cryo $CRYO_VERSION is already installed and running."
else
    echo "Downloading Cryo $CRYO_VERSION..."
    curl -fsSL --retry 3 -o "$TMP/cryo.tar.gz" "$URL"
    echo "$CRYO_SHA256  $TMP/cryo.tar.gz" | sha256sum -c --quiet
    tar xzf "$TMP/cryo.tar.gz" -C "$TMP" --no-same-owner
    bash "$TMP/cryo-$CRYO_VERSION/install.sh"
fi
# Bazzite (SELinux) needs the right labels before the service may start.
restorecon -RF /var/opt/cryo /etc/cryo /etc/systemd/system/cryod.service /etc/systemd/system/cryod-resume.service
systemctl restart cryod.service

CRYOCTL=/usr/local/bin/cryoctl
for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 1
    if "$CRYOCTL" status >/dev/null 2>&1; then break; fi
done
if ! "$CRYOCTL" status >/dev/null 2>&1; then
    echo "ERROR: Cryo is not responding. Any existing fan service was left on." >&2
    journalctl -u cryod -n 20 --no-pager >&2
    exit 1
fi

# --- Helper: Cryo only runs fan curves in the "custom" profile ---
cat > "$TMP/helper" <<'HELPER'
#!/bin/bash
# Cryo only runs its fan curves in the "custom" profile. Bazzite selects
# "balanced" at boot, where the firmware leaves the fans off, so whenever the
# profile is balanced switch it to custom. Other profiles are left alone.
while sleep 5; do
    if [ "$(cat /sys/firmware/acpi/platform_profile)" = balanced ] &&
        systemctl is-active --quiet cryod.service; then
        /usr/local/bin/cryoctl profile custom || true
    fi
done
HELPER
cat > "$TMP/unit" <<'UNIT'
[Unit]
Description=Keep Cryo fan curves active instead of the balanced profile
After=cryod.service
PartOf=cryod.service

[Service]
ExecStart=/usr/local/bin/cryo-keep-curves
Restart=always
RestartSec=5

[Install]
WantedBy=cryod.service
UNIT
install -m 755 "$TMP/helper" /usr/local/bin/cryo-keep-curves
install -m 644 "$TMP/unit" /etc/systemd/system/cryo-keep-curves.service
restorecon /usr/local/bin/cryo-keep-curves /etc/systemd/system/cryo-keep-curves.service
systemctl daemon-reload

# --- Hand the fans over (the fans-only service must not run alongside Cryo) ---
OLD=alienware-fan-curve.service
HAD_OLD=no
if systemctl is-active --quiet "$OLD"; then HAD_OLD=yes; fi
systemctl disable --now "$OLD" 2>/dev/null || true
if ! "$CRYOCTL" profile custom >/dev/null; then
    if [ "$HAD_OLD" = yes ]; then systemctl enable --now "$OLD"; fi
    echo "ERROR: could not switch Cryo to the custom profile." >&2
    exit 1
fi
systemctl enable cryo-keep-curves.service
systemctl restart cryo-keep-curves.service

sleep 5
"$CRYOCTL" status
echo "Done. Open Cryo from the app menu to change the lights."
