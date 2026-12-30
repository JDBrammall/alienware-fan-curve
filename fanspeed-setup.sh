#!/bin/bash
# Fans-only setup: temperature-based fan control on an Alienware laptop running
# Bazzite. For lighting as well, use cryo-setup.sh instead (not both).
# Usage: ./fanspeed-setup.sh      (asks for your password; safe to run again)
# Undo:  ./uninstall.sh
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    exec sudo -- bash "$(readlink -f "$0")" "$@"
fi

BIN=/usr/local/bin/alienware-fan-curve
UNIT=/etc/systemd/system/alienware-fan-curve.service

# --- Cryo controls the same fans, so only one may be installed ---
if systemctl is-active --quiet cryod.service; then
    echo "ERROR: Cryo is already controlling the fans, so nothing was changed." >&2
    echo "To use this instead of Cryo, run 'bash uninstall.sh' first." >&2
    exit 1
fi

# --- Check this machine has the controls we need ---
HW=""
for n in /sys/class/hwmon/hwmon*/name; do
    if [ "$(cat "$n")" = alienware_wmi ]; then HW=$(dirname "$n"); fi
done
if [ -z "$HW" ] || [ ! -e "$HW/fan1_boost" ]; then
    echo "ERROR: no Alienware fan boost control found, so nothing was installed." >&2
    echo "Model: $(cat /sys/class/dmi/id/product_name), kernel: $(uname -r)" >&2
    echo "See 'Troubleshooting' in README.md." >&2
    exit 1
fi

# --- Install the fan curve program (edit the two CURVE lines to taste) ---
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/fan-curve" <<'PYTHON'
#!/usr/bin/python3 -I
"""Temperature-based fan boost for Alienware laptops (kernel alienware_wmi driver).

Boost (0-255) is added on top of the firmware's own fan speed, so this can only
increase cooling. It is reset to 0 (firmware control) when the service stops.
"""
import argparse, glob, os, signal, sys, time

# (temperature C, boost 0-255); values in between are interpolated.
CPU_CURVE = [(50, 0), (60, 20), (65, 45), (70, 75), (75, 125), (80, 180), (88, 255)]
GPU_CURVE = [(50, 0), (60, 70), (70, 150), (78, 220), (83, 255)]
FALL_STEP = 8      # max boost decrease per tick
CPU_RISE_STEP = 4  # max CPU boost increase per tick, so short spikes stay quiet...
CPU_HOT = 75       # ...but from this temperature up, CPU fans speed up at once
REWRITE = 15       # rewrite at least every N ticks (sleep/profile change may reset it)

def interp(curve, t):
    if t <= curve[0][0]:
        return curve[0][1]
    for (t0, b0), (t1, b1) in zip(curve, curve[1:]):
        if t <= t1:
            return round(b0 + (b1 - b0) * (t - t0) / (t1 - t0))
    return curve[-1][1]

def read(path):
    with open(path) as f:
        return f.read().strip()

def find_hwmon(root):
    for d in glob.glob(os.path.join(root, "hwmon*")):
        try:
            if read(os.path.join(d, "name")) == "alienware_wmi":
                return d
        except OSError:
            pass
    return None

def labels(d, kind):
    return {os.path.basename(p).split("_")[0]: read(p).upper()
            for p in sorted(glob.glob(os.path.join(d, kind + "*_label")))}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default="/sys/class/hwmon")
    ap.add_argument("--interval", type=float, default=2.0)
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()

    d = find_hwmon(a.root)
    if not d:
        sys.exit("alienware_wmi hwmon device not found")
    temps, fans = labels(d, "temp"), labels(d, "fan")
    fans = {f: ("GPU" if "GPU" in l else "CPU") for f, l in fans.items()}
    sensors = {("GPU" if "GPU" in l else "CPU"): t for t, l in temps.items()}
    if not fans or set(sensors) != {"CPU", "GPU"}:
        sys.exit(f"unexpected sensor layout: {temps} {fans}")

    def write(fan, value):
        if a.dry_run:
            print(f"would set {fan}_boost={value}", flush=True)
            return
        with open(os.path.join(d, fan + "_boost"), "w") as f:
            f.write(str(value))

    def stop(*_):
        raise SystemExit(0)
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    level, tick = {"CPU": 0, "GPU": 0}, 0
    try:
        while True:
            changed = False
            for zone, curve in (("CPU", CPU_CURVE), ("GPU", GPU_CURVE)):
                try:
                    temp = int(read(os.path.join(d, sensors[zone] + "_input"))) / 1000
                    want = interp(curve, temp)
                except (OSError, ValueError):
                    temp, want = 999, 255   # cannot see the temperature: cool fully
                new = max(want, level[zone] - FALL_STEP)
                if zone == "CPU" and temp < CPU_HOT:
                    new = min(new, level[zone] + CPU_RISE_STEP)
                changed |= new != level[zone]
                level[zone] = new
            if changed or tick % REWRITE == 0:
                for fan, zone in fans.items():
                    write(fan, level[zone])
            tick += 1
            time.sleep(a.interval)
    finally:
        for fan in fans:
            try:
                write(fan, 0)
            except OSError as e:
                print(f"could not reset {fan}: {e}", file=sys.stderr)

if __name__ == "__main__":
    main()
PYTHON
cat > "$TMP/unit" <<'UNIT'
[Unit]
Description=Alienware temperature-based fan boost
After=multi-user.target

[Service]
ExecStart=/usr/local/bin/alienware-fan-curve
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
mkdir -p /usr/local/bin
install -m 755 "$TMP/fan-curve" "$BIN"
install -m 644 "$TMP/unit" "$UNIT"
if command -v restorecon >/dev/null; then restorecon "$BIN" "$UNIT"; fi

systemctl daemon-reload
systemctl enable alienware-fan-curve.service
systemctl restart alienware-fan-curve.service

# --- Show that it is working ---
echo "Installed. Checking for 12 seconds..."
for _ in 1 2 3 4; do
    sleep 3
    echo "CPU $(($(cat "$HW/temp1_input") / 1000))C  GPU $(($(cat "$HW/temp2_input") / 1000))C " \
         " boost: $(cat "$HW"/fan[1-4]_boost | xargs)  RPM: $(cat "$HW"/fan[1-4]_input | xargs)"
done
if ! systemctl is-active --quiet alienware-fan-curve.service; then
    echo "ERROR: the service is not running. Details:" >&2
    journalctl -u alienware-fan-curve -n 15 --no-pager >&2
    exit 1
fi
echo "Done: running now and at every boot. (Boost 0 is normal below 50C.)"
