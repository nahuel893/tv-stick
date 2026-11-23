# Boot guard

A small root script that keeps remote access alive and undoes a package change that leaves
the stick without network. It exists because the only way into the stick is ADB over Wi-Fi,
and there is no cable or stock firmware download to fall back on.

## Files

| On the stick | Source | Role |
|---|---|---|
| `/system/etc/init/tvstick-guard.rc` | `stick-files/tvstick-guard.rc` | Tells `init` to start the script |
| `/data/local/tvstick/guard.sh` | `stick-files/guard.sh` | The guard |
| `/data/local/tvstick/guard.log` | | Log, trimmed to the last 200 lines past 64 KB |
| `/data/local/tvstick/trial` | | Marker: a risky change is being tried |
| `/data/local/tvstick/package-restrictions.good.xml` | | Last known good package state |
| `/data/local/tvstick/allowed-macs` | | MAC addresses allowed to reach ADB, one per line; text after the address is a comment |

The `.rc` file lives in the overlay layer over `/system`, not in the original image. The
script and its data live in `/data`, so a factory reset removes them; the hook then finds
no script, exits, and stays down.

## What it does

**Always**

1. Starts with `init`'s `late_start` class, as root, as soon as `/data` is mounted. It does
   not depend on Android finishing its boot.
2. Applies the firewall (see below), about 2 s after starting, and again on every pass.
   Then starts the Debian chroot if it is installed ([debian.md](debian.md)).
3. Waits up to 180 s for `sys.boot_completed=1`.
4. Ten seconds later, stops the boot animation if it is still running.
5. Thirty-five seconds later, and then every 5 minutes:
   - sets `adb_enabled` back to 1 if something turned it off;
   - if `wlan0` has no IPv4 address, enables Wi-Fi, or toggles it if it was already on,
     and checks again every 40 s until it has one.

**Firewall**

ADB on this firmware has no authentication (`ro.adb.secure` is empty and there is no key
file), so any host on the LAN could connect to port 5555 and get root. The guard closes that
with `iptables` and `ip6tables`, in its own chain `tvstick_in` at the top of `INPUT`:

- TCP 5555 (ADB) and 14035 (vendor audio port) accept packets only from the MAC addresses
  in `allowed-macs`; everything else to those ports is dropped. Loopback is not filtered.
- It fails open. No file, no valid address in it, or a USB keyboard or mouse plugged in
  means the chain is removed and the ports are reachable by everyone.
- The rules are rebuilt on every pass (every 5 minutes), so an edit to `allowed-macs` or a
  plugged-in keyboard takes effect within one cycle, without a reboot.

A MAC address can be forged by someone on the same network who knows which one to use, so
this stops casual and automated access, not a determined attacker on the LAN.

**Floor 2**

If `floor2` or `floor2-trial` exists in `/data/local/tvstick`, the guard stops the Android
framework once Wi-Fi is up and hands the network to Debian. From then on it watches the
gateway instead of asking Android. Details and failure handling in [floor2.md](floor2.md).

**When the trial marker exists**

| Outcome | What the guard does |
|---|---|
| `wlan0` gets an address | Deletes the marker, logs `trial passed` |
| No address 300 s after start | Rolls back |
| Marker contains `force-fail` | Rolls back right after boot (self-test) |

**Rollback, in this order**

1. Delete the marker.
2. `stop` (shuts down the Android framework so it cannot rewrite the file).
3. Copy `package-restrictions.good.xml` over
   `/data/system/users/0/package-restrictions.xml`, fix owner, mode and SELinux label.
4. `sync` and `reboot`.

The marker goes first on purpose: if the restore fails halfway, the next boot finds no
marker and cannot loop.

## Design choices

| Choice | Reason |
|---|---|
| Started by `init`, not by an app | It must run even when Android does not boot |
| Network check is `ip addr`, not an Android command | It asks the kernel, so it works with the framework down |
| Android commands run under `timeout 25` | `settings` and `svc` hang when `system_server` is down |
| Rollback restores one file | Enabled and disabled packages are all it protects; that is the only kind of change made so far |
| `seclabel u:r:su:s0` | `init` needs an explicit domain to run a shell script; SELinux is permissive anyway |
| Directory mode 700 | The script runs as root, so nothing else may write next to it |

## What it does not protect

- Changes outside package state: kernel, boot partitions, init scripts, the guard itself.
- A change that keeps Wi-Fi working but breaks something else.
- A stick with no Wi-Fi for reasons unrelated to the change (router down). In trial mode
  that causes a rollback of a change that was fine; repeat the change later.

For anything beyond package state, the fallback is the firmware image in `backup-firmware/`.

## Tests run on 2026-11-21

| Test | Result |
|---|---|
| Normal boot | Service `running`, log shows `wifi ok` 45 s after start |
| Boot with Wi-Fi turned off | Guard enabled it; ADB reachable 115 s after Wi-Fi was switched off |
| Forced rollback (`force-fail`, one harmless package re-enabled) | Disabled count went 38 back to 39, marker gone, stick back online by itself |
| Two real trials (keyboard and launcher, then system UI) | `trial passed` after 63 s and 93 s |
| Boot animation without launcher | Log shows `stopped leftover boot animation` |
| Firewall mechanism, on port 14035 with a made-up allowed MAC (2026-11-22) | Port went from `open` to `filtered` from the PC; back to `open` with the PC's real MAC |
| Firewall across a reboot (2026-11-22) | Log shows `firewall closed to all but: ...` 2 s after `guard started`; the PC reconnects |

Not tested: a real rollback caused by the 300 s deadline, a boot where the Android
framework never comes up, a connection attempt to port 5555 from a second device, and the
USB keyboard escape hatch.
