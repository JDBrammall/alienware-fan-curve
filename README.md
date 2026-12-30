# Alienware fan control and lighting for Bazzite

Fixes overheating on an Alienware m18 R2 running Bazzite, and sets up an app for
the lights. On the default **balanced** power profile the firmware left all four
fans at 0 RPM, even with the CPU at 73°C.

There are two setups. Use one or the other, not both, because they control the
same fans:

| Script | Fans | Lighting | What it installs |
|---|---|---|---|
| **`cryo-setup.sh`** (recommended) | Yes | Yes | The [Cryo](https://github.com/I4cTime/cryo) app, plus a small helper |
| `fanspeed-setup.sh` | Yes | No | One small background service, nothing to download |

## Install

```
git clone https://github.com/JDBrammall/alienware-fan-curve
cd alienware-fan-curve
bash cryo-setup.sh
```

It asks for your password. Cryo downloads about 300 MB. If the fans-only service
is installed, it is turned off once Cryo is running.

For fans only, run `bash fanspeed-setup.sh` instead. If Cryo is installed, run
`bash uninstall.sh` first.

## Uninstall

```
bash uninstall.sh
```

This removes whichever setup is installed. Use it instead of Cryo's own
uninstaller, which doesn't know about the helper. Cryo's settings are kept in
`/etc/cryo` and `/var/lib/cryo`.

## Lighting

Open **Cryo** from the app menu, or use a terminal:

```
cryoctl light static FF0000
cryoctl light rainbow
cryoctl light off
cryoctl brightness 60
```

Effects: static, breathe, spectrum, rainbow, wave, backforth, quantum, off. They
cover the keyboard, rear rings, lid logo and power button.

## Fans with Cryo

- **Balanced turns into custom.** Cryo only runs fan curves in the `custom`
  profile, but Bazzite selects balanced at boot. The `cryo-keep-curves` helper
  switches balanced to custom within about 5 seconds. Other profiles are left
  alone.
- **Setting a fan speed by hand turns the curves off** until you turn them back
  on in Cryo.
- **Games stay on the fan curve.** Cryo's default is to switch to G-Mode, which
  is very loud. This setup changes that; you can still select G-Mode yourself.
- Cryo's Thermal Guard still forces full fans at 88°C (CPU) or 85°C (GPU).

## The fan curve

Boost is added on top of the firmware's own fan speed. Cryo uses percent; the
fans-only service uses the kernel's 0-255 scale.

| CPU temp | Cryo | Fans-only |
|---|---|---|
| 50°C or less | 0% | 0 |
| 60°C | 8% | 20 |
| 65°C | 18% | 45 |
| 70°C | 29% | 75 |
| 75°C | 49% | 125 |
| 80°C | 71% | 180 |
| 88°C or more | 100% | 255 |

| GPU temp | Cryo | Fans-only |
|---|---|---|
| 50°C or less | 0% | 0 |
| 60°C | 27% | 70 |
| 70°C | 59% | 150 |
| 78°C | 86% | 220 |
| 83°C or more | 100% | 255 |

The fans-only service also ramps the CPU fans up gradually below 75°C, so short
temperature spikes don't make them surge. Cryo has no gradual ramp.

To change the curve:

- **Cryo:** use the app, or for example
  `cryoctl curve cpu 50:0 60:8 65:18 70:29 75:49 80:71 88:100`
- **Fans-only:** edit the `CPU_CURVE` and `GPU_CURVE` lines in
  `fanspeed-setup.sh`, then run it again.

## Check it

```
cryoctl status                          # Cryo; should say "custom"
systemctl status alienware-fan-curve    # fans-only
watch -n 2 'sensors alienware_wmi-*'    # live temperatures and fan speeds
```

## Troubleshooting

- **"No Alienware fan controls found"**: the kernel driver isn't offering fan
  control on this model or kernel. Run `lsmod | grep alienware_wmi`, and see the
  [driver docs](https://docs.kernel.org/admin-guide/laptops/alienware-wmi.html).
- **Fans at 0 with Cryo**: check that `cryoctl status` says `custom` and
  `systemctl is-active cryo-keep-curves` says `active`.
- **Cryo won't start**: see `journalctl -u cryod`. The setup script fixes the
  SELinux labels Cryo needs on Bazzite, so try running it again.
- **Need cooling right now**: choose the **Performance** power profile. It is
  loud, but it works without either setup.
- Don't control the fans with CoolerControl or similar at the same time.

## Tested on

Alienware m18 R2 (i9-14900HX, RTX 4090 Laptop), BIOS 1.25.0, Bazzite 44
(`bazzite-nvidia-open`), kernel 6.19.14, Cryo 0.7.0, December 2026.

- **Fans-only:** under a moderate 36-second load the CPU levelled off around
  80°C with no thermal throttling. That was with an earlier curve, which was a
  little stronger between 60 and 80°C.
- **Cryo:** all four fans follow the curve, tested up to 67°C.
- **Not yet tested:** a long gaming session, or a restart with Cryo installed.
