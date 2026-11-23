# TVR3 TV stick: session handoff

Short context for starting a new assistant session. The full documentation is in
[README.md](README.md) and `docs/`; read those before acting on the stick.

## Where things stand (2026-11-21)

- Generic Chinese "TVR3" Android TV stick: Allwinner H313, 1 GB RAM, Android 10 `userdebug`
  with SELinux permissive. The firmware fakes its RAM size and Android version.
- Root ADB over Wi-Fi works and survives reboots: `adb connect 192.168.1.17:5555`, then
  `adb root` and reconnect. The IP is DHCP.
- Preinstalled malware removed; the firmware implant `com.android.netservice` is disabled,
  not deleted.
- Android stripped to a headless minimum: 44 packages disabled (`disabled-packages.txt`),
  467 MB used RAM, about 576 MB available.
- A boot guard keeps Wi-Fi and ADB up and rolls back a bad package change by itself.
- ADB has no authentication, so the guard firewalls ports 5555 and 14035 to the MAC
  addresses in `/data/local/tvstick/allowed-macs` (currently only the main PC, wired).
- Verified firmware image in `backup-firmware/`; `restaurar.sh` returns to TV mode (untested).

- Floor 2 is the boot default: Android boots, then the guard stops the framework and Debian
  runs Wi-Fi (`docs/floor2.md`). About 750 MB available, 234 MB used. `pm`, `settings` and
  `dumpsys` do not work in this mode; remove `/data/local/tvstick/floor2` and reboot to get
  Android back.

## Owner's goals and decisions

- Final goal: a headless server. It must stay restorable to TV-stick mode.
- Linux by Debian chroot under root, not by flashing: no stock firmware download exists and
  there is no SD slot.
- The owner runs commands themselves when they want to learn the step, and has let the
  assistant run ADB directly for the cleanup rounds, the backup and the guard.

## Next steps

1. Debian 13 arm64 chroot is installed on internal storage and starts at boot with SSH on
   port 22 (`docs/debian.md`). User `nahuel` logs in with `ssh tvstick`; its sudo password
   is still to be set by the owner.
2. Cooling: the stick idles at about 70 C. The owner is gathering materials for a cardboard
   duct with a fan; fan size and power source are not decided.
3. Optional: delete `netservice` from `/system`, test `restaurar.sh`,
   try running without the Android framework.

## Rules learned the hard way

- Wait 40 s and `adb shell sync` before rebooting after any `pm` change.
- Risky package changes go through the guard's trial mode (see `docs/runbook.md`).
- Compare "Used RAM" from `dumpsys meminfo` after a reboot plus 2 minutes; "Total RAM" is fake.
- One change per reboot, and check CPU as well as memory afterwards.
