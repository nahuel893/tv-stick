# TVR3 TV stick as a headless server

A generic "TVR3" Android TV stick, cleaned of preinstalled malware and stripped down to a
minimal Android that keeps Wi-Fi and root ADB alive, ready to host a Debian chroot.
It can be returned to TV mode with one script. Work done on 2026-11-21.

## Current state

| Item | State |
|---|---|
| Access | Root ADB over Wi-Fi, survives reboots |
| Malware | 8 apps removed, firmware implant disabled, none returned after 10+ reboots |
| Android | No Google services, launcher, keyboard or system UI; 44 packages disabled |
| Memory | 467 MB used, about 576 MB available (was about 350 MB available at the start) |
| Safety net | Verified firmware image, boot guard with automatic rollback, restore script |
| Linux | Not installed yet (next step) |
| Temperature | About 70 C idle; needs airflow before 24/7 use |

## Quick path

```bash
cd ~/projects/tv-stick
adb connect 192.168.1.17:5555          # the IP comes from DHCP and may change
adb root && adb connect 192.168.1.17:5555
adb shell tail /data/local/tvstick/guard.log
```

The last command should end with `wifi ok`. If the stick does not answer, see
"Getting back in" in [docs/runbook.md](docs/runbook.md).

## Documents

| Read this | To learn |
|---|---|
| [CHEATSHEET.md](CHEATSHEET.md) | One page of everyday commands |
| [docs/device.md](docs/device.md) | What the hardware and firmware really are, and their quirks |
| [docs/malware.md](docs/malware.md) | What was found, the evidence, and what was done about it |
| [docs/guard.md](docs/guard.md) | How the boot guard and its automatic rollback work |
| [docs/debian.md](docs/debian.md) | The Debian chroot: how to enter it, what differs from a normal Debian |
| [docs/floor2.md](docs/floor2.md) | Running without the Android framework: result, how it works, open questions |
| [docs/runbook.md](docs/runbook.md) | Step-by-step procedures: connect, change packages safely, restore |
| [docs/log.md](docs/log.md) | What was done, in order, with results and mistakes |
| [CONTEXTO.md](CONTEXTO.md) | Short handoff for starting a new assistant session |

## Files in this folder

| Path | What it is |
|---|---|
| `restaurar.sh` | Returns the stick to TV mode. Never run so far |
| `stick-files/` | Source of the two files installed on the stick (guard script and init hook) |
| `tools/backup-firmware.sh` | Script that produced the firmware backup |
| `backup-firmware/` | 18 verified partition images (1.1 GB), `SHA256SUMS`, partition layout |
| `apks-backup/` | The 13 user apps that were uninstalled, for reinstalling |
| `apks-sospechosos/` | The 9 removed suspicious APKs, kept for analysis. Do not install |
| `disabled-packages.txt` | The 44 packages currently disabled |
| `paquetes.txt` | Package list as the stick came, before any change |
| `evidence/` | Raw logcat dumps and memory measurements behind the findings |

## Next steps

1. Install Debian armhf in a chroot and start its services from the guard's init hook.
2. Decide where it lives: internal storage (3.1 GB free) or an ext4 pendrive.
3. Build a duct with a fan: the stick idles at about 70 C.
4. Optional: remove the firmware implant from `/system`, drop the pirate IPTV backups,
   try running without the Android framework ("floor 2").

## Not in this repository

Kept on the owner's machine only, and listed in `.gitignore`:

| Path | Why it is left out |
|---|---|
| `backup-firmware/` | 1.1 GB of vendor firmware images |
| `apks-backup/` | Third-party app packages |
| `apks-sospechosos/` | Samples of the preinstalled malware |
| `evidence/*.log` | Raw device logs with network names, hardware addresses and serials; the documents quote the relevant lines |
