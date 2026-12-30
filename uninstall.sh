#!/bin/bash
# Removes the fan curve service and returns the fans to firmware control.
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    exec sudo -- bash "$(readlink -f "$0")" "$@"
fi

# Stopping the service also resets every fan boost to 0.
systemctl disable --now alienware-fan-curve.service 2>/dev/null || true
rm -f /usr/local/bin/alienware-fan-curve /etc/systemd/system/alienware-fan-curve.service
systemctl daemon-reload
echo "Removed. The fans are back under firmware control."
