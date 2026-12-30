#!/bin/bash
# Removes whichever setup is installed (Cryo and/or the fans-only service) and
# returns the fans to firmware control.
# Cryo's settings in /etc/cryo and /var/lib/cryo are kept for next time.
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    exec sudo -- bash "$(readlink -f "$0")" "$@"
fi

# The helper goes first, or it would switch the profile back to custom.
systemctl disable --now cryo-keep-curves.service 2>/dev/null || true
rm -f /usr/local/bin/cryo-keep-curves /etc/systemd/system/cryo-keep-curves.service
if [ -x /opt/cryo/uninstall.sh ]; then
    /opt/cryo/uninstall.sh
fi

# Stopping this service also resets every fan boost to 0.
systemctl disable --now alienware-fan-curve.service 2>/dev/null || true
rm -f /usr/local/bin/alienware-fan-curve /etc/systemd/system/alienware-fan-curve.service
systemctl daemon-reload

# "custom" leaves cooling to an app, so never stay on it without one.
PROFILE=/sys/firmware/acpi/platform_profile
if [ "$(cat "$PROFILE" 2>/dev/null)" = custom ]; then
    echo balanced > "$PROFILE"
fi
echo "Removed. The fans are back under firmware control."
echo "Note: on balanced that means they may stay off until the laptop is hot."
