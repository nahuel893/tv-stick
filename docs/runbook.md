# Runbook

Procedures for working on the stick. All commands run on the PC from `~/projects/tv-stick`
unless a step says "on the stick". The examples use `192.168.1.17`; the address comes from
DHCP and may change.

## Connect

```bash
adb connect 192.168.1.17:5555
adb devices                      # must show "device"
```

For root:

```bash
adb root
adb connect 192.168.1.17:5555    # adbd restarts, so reconnect
adb shell id                     # uid=0(root)
```

Root does not survive a reboot; run `adb root` again after each one.

The stick normally runs in floor 2 (no Android framework, see [floor2.md](floor2.md)), so
`pm`, `settings`, `svc` and `dumpsys` fail. For anything that needs them, including the
package procedures below, first return to Android:

```bash
adb shell "rm -f /data/local/tvstick/floor2" && adb reboot
```

and re-enable floor 2 afterwards with `adb shell ": > /data/local/tvstick/floor2-trial"`.
Day-to-day access is `ssh tvstick`.

## Find the stick's IP

```bash
ip -4 addr                                   # your own address and mask, e.g. 192.168.1.37/24
nmap -p 5555 --open 192.168.1.0/24           # the host with 5555 open is the stick
```

## Getting back in

Work down this list until one step succeeds.

| Symptom | Do this |
|---|---|
| `adb connect` times out | The IP changed or Wi-Fi is down. Scan with `nmap`. Wait 5 minutes: the guard retries Wi-Fi on its own |
| Still nothing | Power-cycle the stick and wait 3 minutes |
| `adb connect` times out from a different computer, or after changing the PC's network card | The firewall is dropping it. Plug a USB keyboard into the stick and wait up to 5 minutes: the guard opens the ports while one is connected (not tested). Then add the new MAC, see "Allow another device" |
| `Connection refused` on 5555 | Network ADB is closed. Use the Termux steps below |
| Stick shows a picture but has no network | Plug in a USB keyboard or use the remote, open Settings and enable Wi-Fi |
| Nothing works and it does not boot | See "Restore the firmware" |

**Reopening network ADB from the stick.** This needs a screen, and Termux installed on the
stick. It works without root because SELinux is permissive.

1. On the stick, in Termux: `/system/bin/setprop service.adb.tcp.port 5555`
2. On the stick: Settings, Developer options, turn "USB debugging" off and on.
3. On the PC: `adb connect <ip>:5555`. No prompt appears: this firmware does not authenticate ADB.
4. Make it permanent: `adb root`, reconnect, `adb shell setprop persist.adb.tcp.port 5555`.

In the current headless state there is no launcher or keyboard, so to use the screen first
return to TV mode (`restaurar.sh`) or enable those packages from a working ADB session.

## Allow another device

Only the MAC addresses in `/data/local/tvstick/allowed-macs` can reach ADB. To add one, from
a device that is already allowed:

```bash
adb root && adb connect 192.168.1.17:5555
adb shell "echo 'aa:bb:cc:dd:ee:ff  laptop wifi' >> /data/local/tvstick/allowed-macs"
```

It takes effect within 5 minutes. Use the MAC of the interface that is on the same network
as the stick. To turn the firewall off, empty the file. Check the result with
`adb shell iptables -S tvstick_in` and `adb shell tail /data/local/tvstick/guard.log`.

## Measure memory

Always measure the same way, or the numbers are not comparable: reboot, wait 2 minutes.

```bash
adb shell dumpsys meminfo > evidence/meminfo-N.txt
grep -E '^ *(Free RAM|Used RAM)' evidence/meminfo-N.txt
sed -n '/Total PSS by process/,/Total PSS by OOM/p' evidence/meminfo-N.txt | head -20
```

Compare "Used RAM". `MemAvailable` moves 20 to 30 MB between identical boots, and
"Total RAM" is fake.

## Disable or enable a package safely

Use this for any package whose absence could affect booting or networking.

```bash
adb root && adb connect 192.168.1.17:5555

# 1. Save the current state as known good
adb shell "cp /data/system/users/0/package-restrictions.xml /data/local/tvstick/package-restrictions.good.xml"

# 2. Make the change
adb shell pm disable-user --user 0 <package>     # or: pm enable <package>

# 3. Let Android write it, then arm the trial and reboot
sleep 40
adb shell "sync; echo 'what I changed' > /data/local/tvstick/trial; sync"
adb reboot
```

Then wait. Within about 2 minutes the stick is back and
`adb shell tail -3 /data/local/tvstick/guard.log` shows `trial passed`. If it gets no
network for 5 minutes, the guard restores the saved state and reboots; the log then shows
`trial failed`.

Rules that held up during this work:

- One change, or one small group, per reboot.
- Never reboot within 40 s of a `pm` change.
- Left alone on purpose, because Android is expected to need them to boot or to keep Wi-Fi
  working (not tested by removing them): `android`, `com.android.providers.settings`,
  `com.android.shell`, `com.android.packageinstaller`, `com.android.permissioncontroller`,
  `com.android.networkstack.inprocess`, `com.android.location.fused`, `com.android.phone`,
  and `com.android.tv.settings`, which is now the fallback home screen.

## Return to TV mode

```bash
./restaurar.sh                   # or: ./restaurar.sh <ip>:5555
```

It re-enables every disabled package except the implant, the vendor shell service and the
vendor updater, reinstalls the apps in `apks-backup/` except the four IPTV apps, waits for
the state to be saved, and reboots. The guard stays installed. The script has not been run
yet, so treat the first run as a test.

To go headless again, disable the packages listed in `disabled-packages.txt`, in rounds,
using the safe procedure above.

## Edit the guard

```bash
adb root && adb connect 192.168.1.17:5555
adb push stick-files/guard.sh /data/local/tvstick/guard.sh
adb shell "chmod 755 /data/local/tvstick/guard.sh; sh -n /data/local/tvstick/guard.sh && echo ok"
```

The init hook needs the system layer writable:

```bash
adb remount
adb push stick-files/tvstick-guard.rc /system/etc/init/tvstick-guard.rc
adb shell "chmod 644 /system/etc/init/tvstick-guard.rc; restorecon /system/etc/init/tvstick-guard.rc"
```

Both take effect at the next boot. To remove the guard, delete those two files.

Self-test of the rollback, safe to run at any time:

```bash
adb shell "cp /data/system/users/0/package-restrictions.xml /data/local/tvstick/package-restrictions.good.xml"
adb shell "echo 'force-fail self-test' > /data/local/tvstick/trial; sync"
adb reboot
```

The stick boots, rolls back to the state just saved, reboots again and comes back. The log
shows `trial failed (forced by test)` followed by `rollback written, rebooting`.

## Back up the firmware again

```bash
adb root && adb connect 192.168.1.17:5555
tools/backup-firmware.sh "$PWD/backup-firmware-$(date +%F)"
```

It takes about 10 minutes over Wi-Fi, needs about 1.1 GB, and prints `ALL_OK` when every
image matches the SHA-256 computed on the stick. It skips `UDISK` and `cache`.

## Restore the firmware

Two cases, very different in difficulty.

**The stick boots and root ADB works.** Any partition can be rewritten from its image. This
was not exercised; double-check the partition name before running it.

```bash
gunzip -c backup-firmware/<name>.img.gz | adb shell "dd of=/dev/block/by-name/<name> bs=1M"
adb shell "dd if=/dev/block/by-name/<name> bs=1M 2>/dev/null | sha256sum"   # compare with SHA256SUMS
```

Do not rewrite `super` while the system is running from it.

**The stick does not boot.** This path is untested on this model. It needs a USB-A to
USB-A cable on the stick's USB port and Allwinner's FEL tools (`sunxi-fel`). The images in
`backup-firmware/` plus `layout-by-name.txt` are the raw material; the procedure would have
to be worked out.

## Factory reset: what it does

It wipes `/data`. That brings back the factory apps from `/system/preinstall/`, re-enables
every disabled package including the implant, and deletes Termux and the guard script. The
overlay layer over `/system` lives in `super`, not in `/data`, so the guard's init hook
should remain and simply find no script; that was not verified. Network ADB would be closed
again; reopen it with the Termux steps.
