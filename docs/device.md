# Device facts

What the stick really is. Everything here was read from the device on 2026-11-21 unless
marked as an inference. The firmware lies about several of these values, so the source of
each fact is listed.

## Hardware

| Item | Value | How it was verified |
|---|---|---|
| SoC | Allwinner H313 family (H616 platform) | `ro.board.platform=cupid`, init scripts named `sun50iw9p1`, launcher APK named `StarMaxH313Launcher` |
| CPU | 4 cores, 480 to 1296 MHz | `/sys/devices/system/cpu` |
| RAM | 1 GB | `/proc/iomem`: `40000000-7fffffff : System RAM` |
| Storage | 7.1 GB eMMC | `/proc/partitions`: `mmcblk0` 7471104 blocks |
| Wi-Fi | SSV6x5x chip, SDIO | kernel module `ssv6x5x` |
| GPU | Mali | kernel module `mali_kbase` |
| Ports | HDMI, one USB-A (host), power port without data lines | A data cable on the power port produced no USB event on the PC |
| SD slot | None | Physical inspection by the owner |
| Sensors | Temperature only, no power sensor | `/sys/class/thermal`, empty `/sys/class/power_supply` |

## Firmware

| Item | Value | Note |
|---|---|---|
| Android | 10 (SDK 29) | The UI and `ro.build.version.release` claim "14.0" |
| Kernel | 4.9.170, 64-bit (`CONFIG_ARM64=y`, 39-bit address space) | Android's userland is 32-bit, so `uname -m` from Android prints `armv8l`; the kernel runs aarch64 binaries (verified) |
| Build | `userdebug`, `test-keys`, built 2025-05-04 | Fingerprint `google/walley/titan-p1:14.0/QP1A.191105.004/...` |
| Model strings | `ro.product.model=R3`, brand "google" | Brand and manufacturer are spoofed |
| SELinux | Permissive | `getenforce` |
| Root | `adb root` works; `su` binary only accepts the ADB shell user | `su` from an app prints "not allowed" |
| Partitions | Dynamic (`super`), `/system` `/vendor` `/product` under overlayfs | `adb remount` writes to a scratch partition, not to the original image |
| Encryption | None | `ro.crypto.state=unsupported` |

## Things the firmware fakes

- **RAM size.** `/proc/meminfo` reports `MemTotal: 536870912 kB` (512 TB). `MemAvailable`,
  `MemFree` and `dumpsys meminfo` "Used RAM" are real. Ignore "Total RAM" and "Lost RAM".
- **Android version.** Reported as 14.0; the SDK level and kernel show Android 10.
- **Brand.** Reports itself as a Google device.

## Partition layout

Sector size 512 bytes. Source: `backup-firmware/layout-by-name.txt`.

| Name | Device | Size | Backed up |
|---|---|---|---|
| (area before p1) | `mmcblk0` sectors 0 to 73727 | 36 MB | yes |
| `mmcblk0boot0`, `mmcblk0boot1` | eMMC boot areas | 4 MB each | yes |
| `bootloader` | p1 | 32 MB | yes |
| `env` | p2 | 16 MB | yes |
| `boot` | p3 | 32 MB | yes |
| `super` | p4 | 2 GB | yes |
| `misc` | p5 | 16 MB | yes |
| `recovery` | p6 | 32 MB | yes |
| `cache` | p7 | 890 MB | no |
| `vbmeta`, `vbmeta_system`, `vbmeta_vendor` | p8 to p10 | 16 MB each | yes |
| `metadata`, `private` | p11, p12 | 16 MB each | yes |
| `frp` | p13 | 0.5 MB | yes |
| `empty`, `media_data`, `Reserve0` | p14 to p16 | about 16 MB each | yes |
| `UDISK` (userdata, `/data`) | p17 | 4 GB | no |

`cache` and `UDISK` are left out because a factory reset regenerates them.

## Quirks worth knowing

| Quirk | Consequence |
|---|---|
| Wi-Fi driver can fail on the first attempt at boot (`Failed to create STA iface`) | Wi-Fi stays off until re-enabled. The boot guard handles it |
| `adb reboot` right after `pm disable-user` loses the change | Package state is written with a delay. Wait about 40 s and run `adb shell sync` first |
| Persistent apps run even when disabled | `com.android.se` and `com.android.systemui` keep a process (about 12 and 19 MB) |
| Without a launcher the boot animation never ends | It burns about 60% of one core. The boot guard stops it |
| TCP port 14035 listens on all interfaces | Opened by the vendor audio HAL; see [malware.md](malware.md) |
| `/system/preinstall/` holds factory APKs | A factory reset reinstalls them (Netflix, Kodi, Chrome and others) |
| Idle temperature about 70 C | Unchanged by removing software; needs airflow |

## Power (estimate, not measured)

Typical figures for sticks with this SoC: 1 to 1.5 W idle with Wi-Fi, about 2 W under
moderate load, up to 3.5 W with all cores busy. A USB power meter would give the real value.
