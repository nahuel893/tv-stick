# Debian chroot

Debian 13 "trixie" (arm64) runs inside the stick next to the stripped Android, as a chroot
on internal storage. Android still provides the kernel, Wi-Fi and the boot sequence; Debian
provides the userland for server work. There is no systemd: services start from one script.

## Quick path

```bash
adb root && adb connect 192.168.1.17:5555
adb shell /data/local/tvstick/debian.sh shell      # root shell inside Debian
```

Normal access is SSH, as user `nahuel`, with the key `~/.ssh/tvstick_ed25519` on the PC
(`~/.ssh/config` has a `tvstick` host entry):

```bash
ssh tvstick
```

SSH listens on port 22 and starts at boot. Login is by key only; root login is disabled.

## Pieces

| On the stick | Source | Role |
|---|---|---|
| `/data/local/debian` | Docker image `debian:trixie-slim`, `linux/arm64`, exported with `docker export` | Root filesystem |
| `/data/local/tvstick/debian.sh` | `stick-files/debian.sh` | Mounts the chroot; `start`, `shell`, `run CMD`, `stop`, `status` |
| Pendrive partition labelled `tvdata` (ext4, 58 GB) | | Data disk, mounted on `/srv` by `debian.sh start` when present; `/srv/nahuel` belongs to the user. Found by label, so it works whatever device name it gets. Debian does not need it to boot |
| `/data/local/debian/etc/rc.local` | | Run once per boot inside Debian; starts `sshd`. Add other services here |

The guard runs `debian.sh start` about 4 s after it starts, before Android finishes booting.

## Things that differ from a normal Debian

| Difference | Reason | Handling |
|---|---|---|
| No systemd, no `systemctl` | A chroot has no init of its own | Start daemons from `/etc/rc.local` |
| A user needs group `aid_inet` (gid 3003) to open network sockets | The Android kernel restricts networking by group (`CONFIG_ANDROID_PARANOID_NETWORK`) | Group created; `_apt` has it as primary group. Add it to every new user and service account |
| `/data` is mounted `nosuid,nodev` | Android default | `debian.sh` bind-mounts the chroot on itself with `suid,dev`, so `sudo` works |
| `/dev` is a small tmpfs with basic nodes | Isolation from Android's `/dev` | Hardware devices are not visible inside; bind them in `debian.sh` if ever needed |
| `/etc/resolv.conf` is static (`192.168.1.1`, `1.1.1.1`) | Android manages DNS through its own daemon | Edit the file if the network changes |
| Programs started from Android see the machine as `armv8l` | Android's userland is 32-bit although the kernel is 64-bit | `debian.sh` enters through `linux64`, so inside Debian `uname -m` is `aarch64` |
| The kernel uses a 39-bit address space (`CONFIG_ARM64_VA_BITS=39`) | Vendor kernel configuration | Most software does not care; programs built assuming 48 bits can crash at startup |
| `/proc/meminfo` inside Debian is a corrected copy | The firmware reports a fake `MemTotal` of 512 TB, which breaks `btop`, `htop` and `free` | `debian.sh` keeps a copy with the real total (993488 kB, from `/proc/zoneinfo`) refreshed every 2 s and bind-mounts it over `/proc/meminfo` in the chroot only. Android still sees the fake value |
| Android's processes show up in `ps` and `btop` | Process list and user IDs are shared with Android. Android uses uids 0 to 59999 and 90000 to 99999 | Debian users live in 70000 to 79999 (`UID_MIN` in `/etc/login.defs`), so they match no Android user. `nahuel` is uid 70000; it was 1000 at first, the same number as Android's `system`, which let it signal system processes |
| Kernel is 4.9 | Vendor kernel | Fine so far; software needing newer kernel features (recent container runtimes, for example) will not run |

## State on 2026-11-22

- Installed: `openssh-server`, `sudo`, `procps`, `iproute2`, `ca-certificates`, `less`,
  `nano`, `curl`. Root filesystem uses 175 MB; `/data` has 3.0 GB free.
- Verified: `apt-get update` and installs work; after a reboot the guard log shows
  `debian started`, port 22 is open and the running `sshd` is a 64-bit binary. Used RAM
  470 MB, the same as before Debian within measurement noise.
- History: first installed as armhf, then replaced by arm64 the same day after confirming
  the kernel is 64-bit (`CONFIG_ARM64=y`) and runs aarch64 binaries. The armhf copy was deleted.
- User `nahuel` (uid 70000, groups `sudo` and `aid_inet`): SSH login with the key works and
  it has network access. Its password is locked, so `sudo` asks for a password that does
  not exist yet; the owner sets it with `passwd nahuel` from the root shell.
- `root` has a locked password and cannot log in over SSH (tested: `Permission denied`).
  Root is reached with `sudo`, or through ADB with `debian.sh shell`.
- Port 22 is not behind the MAC firewall: SSH authenticates by key, and it is the way in
  that does not depend on the PC's network card.

## Remove it

```bash
adb shell "/data/local/tvstick/debian.sh stop && rm -rf /data/local/debian"
```

Run `stop` first and check `debian.sh status` prints nothing: deleting while `/proc` and
`/sys` are still mounted inside would act on the live system.
