# Alienware fan control for Bazzite

Fixes overheating on an Alienware m18 R2 running Bazzite. On the default
**balanced** power profile the firmware left all four fans at 0 RPM, even with
the CPU at 73°C. This installs a small service that speeds the fans up as the
CPU and GPU get hotter.

## Install

```
bash fanspeed-setup.sh
```

It asks for your password, installs the service, starts it now and at every
boot, then prints temperatures and fan speeds. It is safe to run again.

## Uninstall

```
bash uninstall.sh
```

## How it works

The kernel's `alienware_wmi` driver has a "boost" setting (0-255) for each fan.
Boost is added on top of the firmware's own fan speed, so this can only add
cooling. Every 2 seconds the service reads the temperatures and sets the boost:

| CPU temp | CPU fan boost |
|---|---|
| 50°C or less | 0 |
| 60°C | 20 |
| 65°C | 45 |
| 70°C | 75 |
| 75°C | 125 |
| 80°C | 180 |
| 88°C or more | 255 |

| GPU temp | GPU fan boost |
|---|---|
| 50°C or less | 0 |
| 60°C | 70 |
| 70°C | 150 |
| 78°C | 220 |
| 83°C or more | 255 |

The CPU fans climb gradually below 75°C, so light use stays quieter and short
temperature spikes don't make them surge. From 75°C up they react at once.

The GPU fans always speed up at once. All fans slow down gradually. If a temperature can't be read,
the fans for that chip go to full boost. When the service is stopped, boost
returns to 0.

Installed files:

- `/usr/local/bin/alienware-fan-curve`
- `/etc/systemd/system/alienware-fan-curve.service`

## Change the fan curve

Edit the `CPU_CURVE` and `GPU_CURVE` lines in `fanspeed-setup.sh`, then run it
again. Each pair is `(temperature, boost)`. Lower boost is quieter but hotter.

## Check it

```
systemctl status alienware-fan-curve
watch -n 2 'sensors alienware_wmi-*'
```

## Troubleshooting

- **"No Alienware fan boost control found"**: the kernel driver isn't offering
  fan control on this model or kernel. Run `lsmod | grep alienware_wmi`, and see
  the [driver docs](https://docs.kernel.org/admin-guide/laptops/alienware-wmi.html).
- **Boost goes up but the fans don't**: the driver docs say some models only
  respond reliably on the `custom` platform profile.
- **Need cooling right now**: choose the **Performance** power profile. It is
  loud, but it works without this service.
- Don't control the fans with CoolerControl or similar at the same time.

## Tested on

Alienware m18 R2 (i9-14900HX, RTX 4090 Laptop), BIOS 1.25.0, Bazzite 44
(`bazzite-nvidia-open`), kernel 6.19.14, December 2026.

Under a moderate 36-second load the CPU levelled off around 80°C with no
thermal throttling. The GPU fans have not yet been tested under a gaming load.
