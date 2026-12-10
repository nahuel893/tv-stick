# Work log, 2026-11-21

What was done, in order, with the result of each step. Mistakes are included because they
explain several rules in the runbook. Device clock times are local (UTC-3).

## Summary of results

| Measure | Start | End |
|---|---|---|
| Access | None | Root ADB over Wi-Fi, persistent |
| Suspicious apps running | 7 | 0 |
| Disabled packages | 0 | 44 |
| Available memory | about 350 MB | about 576 MB |
| Used RAM (fresh boot plus 2 min) | 601 MB after malware cleanup | 467 MB |

## 1. Getting in

| Step | Result |
|---|---|
| Stick connected to the PC by its power port with a known data cable | No USB event at all: the port has no data lines |
| `nmap -p 5555` on the LAN | Port closed. A full scan showed only TCP 14035 open |
| `adb connect` to 14035 | Not ADB (`failed to connect`, `offline`) |
| Termux installed on the stick, `su` | "not allowed": the `su` binary exists but only serves the ADB shell user |
| `/system/bin/setprop service.adb.tcp.port 5555` from Termux, then toggling USB debugging | Port opened. It worked without root because SELinux is permissive |
| `adb root` | `uid=0(root)` |
| `setprop persist.adb.tcp.port 5555` | Port survives reboots |

## 2. Finding out what the stick is

Real values read from the device: Android 10, kernel 4.9.170, 1 GB RAM, Allwinner H313
family. The firmware reports 512 TB of RAM and Android 14. Details in
[device.md](device.md).

Port 14035 was traced to the vendor audio HAL; its mapped libraries are all from system
partitions.

## 3. Malware

| Step | Result |
|---|---|
| Package list reviewed (`paquetes.txt`) | Nine packages in `/data/app` with system-like or unknown names, two suspicious system apps |
| First uninstall loop (run by the owner) | Removed them, but they came back with new install directories |
| USB debugging found off after every reboot | `dumpsys settings` showed `adb_enabled` changing early in boot, without naming the caller |
| Boot logcat captured right after re-enabling (`evidence/arranque.log`) | `adb_enabled` changes in the same millisecond `com.android.assistant.setting.iknew` is active, right after it starts on BOOT_COMPLETED |
| Second uninstall loop, with backups to `apks-sospechosos/` | Seven removed; two were already gone. `netservice` reappeared at once |
| `dumpsys package com.android.netservice` | It is a system app in `/system/app/netserevice-release`; only its update had been removed |
| `pm disable-user com.android.netservice`, reboot, wait 2 min | Nothing returned, no process, debugging still on |

Also on that boot Wi-Fi came up disabled. The log shows the driver failing
(`Failed to create STA iface`), not an app turning it off.

## 4. Slimming Android

Each row is one reboot and one measurement.

| Round | Change | Used RAM | Note |
|---|---|---|---|
| Baseline | After malware cleanup | 601 MB | `evidence/meminfo-1.txt` |
| Voice search | `katniss`, `com.android.se`, `com.android.nfc` disabled | 563 MB | `se` kept running: it is a persistent app |
| A | 13 user apps uninstalled (copies in `apks-backup/`), 21 system apps disabled | 565 MB | No RAM change expected: none of them was running |
| B | 12 Google packages disabled | 522 MB | First attempt was lost, see mistakes |
| C, steps 1 and 2 | Keyboard, launcher, app drawer, vendor widget disabled | 505 MB | Home screen falls back to Settings' `FallbackHome` |
| C, step 3 | System UI disabled | 467 MB | No crashes, `system_server` started once |

Rounds C ran under the guard's trial mode.

## 5. Safety net

| Step | Result |
|---|---|
| Firmware backup over ADB | 18 images, 1.1 GB compressed, every one matching the SHA-256 computed on the stick |
| `adb remount` | Works through overlayfs on a scratch partition; the original system image is not modified |
| Guard v1: Wi-Fi and ADB watchdog started on `sys.boot_completed` | Test: booted with Wi-Fi off, back online in 115 s |
| Guard v2: started by `late_start`, timeouts, trial mode with rollback | Forced-failure self-test restored the saved package state and rebooted by itself |
| Boot animation fix added to the guard | Verified in the next boot |
| `restaurar.sh` written | Syntax checked only; not run |

## 6. Firewall, 2026-11-22

| Step | Result |
|---|---|
| Checked ADB authentication | None: `ro.adb.secure` empty, no key file. Any LAN host could get root on port 5555 |
| MAC filter tested on port 14035 with a made-up address | Port became `filtered` from the PC, `open` again with the real address |
| Rules for 5555 and 14035 applied with a 4-minute self-removal timer | Existing and new ADB connections from the PC kept working |
| Firewall moved into the guard, list in `allowed-macs` | After a reboot the guard applied it 2 s after starting |

## 7. Debian chroot, 2026-11-22

| Step | Result |
|---|---|
| Root filesystem from `debian:trixie-slim` (`linux/arm/v7`), exported and extracted to `/data/local/debian` | 81 MB, binaries are ARM, setuid bits kept |
| `stick-files/debian.sh`: mounts and chroot entry | Debian 13.7 runs. Mounts appeared twice because `/data` is a shared mount; fixed by making the bind private with Debian's own `mount` |
| Network groups for the Android kernel, DNS, `apt-get update`, upgrade, SSH and sudo installed | 146 MB used |
| Guard starts Debian at boot | After a reboot: `debian started` 4 s after the guard, port 22 open, Used RAM 467 MB |

| Kernel found to be 64-bit; chroot rebuilt from the `linux/arm64` image, same setup | 175 MB; after a reboot `uname -m` inside is `aarch64` and `sshd` is a 64-bit process |

## Mistakes and what they changed

| Mistake | Effect | Rule that came out of it |
|---|---|---|
| Estimated 90 MB from disabling voice search | Real gain was 37 MB: one of its two processes was already counted as free, and `com.android.se` did not stop | Compare "Used RAM" after a reboot; do not add up process sizes |
| Rebooted seconds after the round B `pm disable-user` loop | All 12 changes were lost | Wait 40 s and `sync` before any reboot |
| Assumed a hidden reinstaller when `netservice` reappeared | It was a system app reverting to its factory copy | Check `dumpsys package` `codePath` before concluding |
| Disabled the launcher without checking what replaces it visually | Boot animation looped forever, 60% of a core, 73 C | Measure CPU, not only memory, after each round |
| Wrote in the runbook that the TV shows an authorization prompt on `adb connect` | It does not: ADB is unauthenticated on this firmware | Check `ro.adb.secure` instead of assuming stock Android behavior |
| Documented the kernel as 32-bit because `uname -m` printed `armv8l` | The kernel is 64-bit; the first Debian was installed as armhf and had to be redone | Read `CONFIG_ARM64` in `/proc/config.gz`; `uname -m` reflects the calling program, not the kernel |
| Started a background loop as a subshell from `debian.sh` | `adb shell` (and the guard, until its 60 s timeout) hung waiting on it, because the subshell kept the caller's output open | Launch long-running helpers as a separate process with `setsid` and all three streams redirected |
| `sshd` inherited the guard's restrictive umask (0007 in every login session) | A key file written with `sudo tee` was unreadable to `_apt`, and `apt update` rejected the Tailscale repository as unsigned | `debian.sh` sets `umask 022` before starting anything |
| The corrected `/proc/meminfo` copy was created with the guard's restrictive umask | Only root could read it; `btop` as a normal user failed with "Could not get total memory size" | `chmod 644` after creating a file meant for other users |
| The guard measured elapsed time with the wall clock | After a power loss the clock starts in 1969 and jumps to the real date; the guard saw "1795294897 s elapsed", gave up waiting for boot and never stopped the boot animation. The stick sat at 79 C | Measure intervals with `/proc/uptime`. Fixed 2026-11-22 and confirmed by the next cold boot (log: clock at 1969, then `stopped leftover boot animation`) |
| Created `/data/local/tvstick` world-writable | A root-run script sat in a directory any app could write to, for about 12 minutes | Set mode 700 on creation |

## 8. Outage, 2026-11-22 about 01:57 to 02:20

The stick dropped off the network a few minutes after the arm64 install and came back only
after the owner unplugged it, let it cool and plugged it back in. The guard log shows cold
boots (clock at 1969) and the boot animation left running by the clock bug above. What made
it drop in the first place is not established: the kernel log did not survive and the
critical thermal trip is 115 C, well above the 72 C measured before. It was idling at 72 C
and the case was hot to the touch.

## 9. Floor 2 experiment (no Android framework), 2026-11-22

Run with `stick-files/floor2.sh`, which stops the framework and Android's Wi-Fi stack and
starts Debian's `wpa_supplicant` with a static address, under a watchdog that reboots the
stick if the gateway is unreachable. Nothing is persistent: a reboot returns to Android.

| Step | Available memory | Android userland (PSS) | Note |
|---|---|---|---|
| Before | 560 MB | not measured | Framework running |
| `stop` plus `wificond`, `wpa_supplicant`, Wi-Fi HAL, `netd` stopped; Debian `wpa_supplicant` started | 668 MB | 186 MB | The driver stayed loaded and the link never dropped; `wpa_state=COMPLETED`; SSH and internet work |
| 39 more native services stopped (media, audio, camera, display, DRM, keystore, HALs) | 741 MB | 47 MB | `free` in Debian: 246 MB used of 970. Port 14035 is gone with the audio HAL |

Still running from Android: `init`, `ueventd`, `logd`, `adbd`, the three service managers,
`vold`, `lmkd`, `optee`, `system_suspend`, `gpio`, `qw`, `health-hal`, `tombstoned`, `crda`
and the guard.

Later the same day floor 2 became the boot default, driven by the guard, with DHCP instead
of the static address. The first automatic trial failed and the stick fell back to Android
by itself; the second passed, and so did a reboot. See [floor2.md](floor2.md).

Not established at the time of the first run: stability over hours (key renewal, reconnection after the router restarts),
what happens when the DHCP lease behind the static address expires, and Wi-Fi from a cold
boot without the framework ever starting (here Android had already loaded the driver and
associated). The Wi-Fi configuration with the network password is in
`/data/local/debian/etc/wpa_supplicant/wpa_supplicant.conf`, readable by root only.

## 10. Data disk, 2026-11-23

The owner's 59 GB USB pendrive (a Ventoy disk, exFAT, which this kernel cannot mount) was
wiped and formatted as one ext4 partition labelled `tvdata`, mounted on `/srv` in Debian.
Sequential write with `fsync` measured 2.4 and then 4.7 MB/s while ext4 was still
initialising in the background (`ext4lazyinit` running), so the settled figure may be
higher; read was 17 MB/s before formatting. Fine for backups and collected data, too slow
for anything write-heavy.

## 11. Agents, 2026-11-23

| Step | Result |
|---|---|
| Hermes Agent, official installer with `--skip-browser --no-playwright --skip-setup --non-interactive`, on internal storage as a dedicated user | Did not fit. 2.2 GB before finishing; `/data` reached 96% (165 MB free); the last step, a Node build of its web UI, used 639 MB of RAM. Stopped and removed. Its bundled Python 3.14 and Node (after installing `libatomic1`) do run on this kernel. Peak temperature 62 C |
| ZeroClaw 0.9.0, static `aarch64-unknown-linux-musl` release binary, checksum verified, in `/usr/local/bin` | Starts. `self-test` passes everything that does not need configuration. Runs as user `zeroclaw` (uid 70001, group `aid_inet`, no sudo). Provider and Telegram channel not configured yet |

Mistake: the Hermes trial was installed on internal storage without estimating its size
first, although the PC install was known to take 5.1 GB. Rule: check the size of an install
against free space before starting, and never let `/data` fill up, because Android needs it
to boot.

## Open items

- Debian: create the user account with an SSH key and `sudo`; nothing can log in over SSH yet.
- Cooling: about 70 C idle. A cardboard duct with a fan is planned.
- `netservice` still present in `/system`, disabled.
- Firewall not yet tested from a second device; the USB keyboard escape hatch is untested.
- `restaurar.sh` and the firmware restore paths are untested.
- Running without the Android framework ("floor 2") is an untried experiment.
