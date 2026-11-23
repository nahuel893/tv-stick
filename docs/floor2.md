# Floor 2: running without the Android framework

The stick can run with the Android framework and almost every Android service stopped,
while Debian keeps Wi-Fi, SSH and its services up. Tried live on 2026-11-22: available
memory went from 560 MB to about 750 MB. Since 2026-11-22 it is the boot default: the
stick boots Android as before and the guard switches to floor 2 once Wi-Fi is up, about
two minutes after power-on. Nothing in it is persistent, so removing one marker file
returns the stick to plain Android at the next boot.

## Result

| State | Available memory | Android userland (PSS) | `free` used in Debian |
|---|---|---|---|
| Floor 1: stripped Android, framework running | 560 MB | not measured | about 410 MB |
| Framework and Android's Wi-Fi stack stopped | 668 MB | 186 MB | |
| Plus 39 native services stopped | 741 MB | 47 MB | 246 MB of 970 |

Verified in that state: `wpa_state=COMPLETED` (WPA2-PSK, CCMP), gateway ping at 2 ms, SSH
login, HTTPS from Debian, ADB still reachable. Listening ports: 22 and 5555 only; 14035
disappeared with the audio HAL. Temperature 56 C.

## What "the framework" is

Android has three layers above the kernel:

| Layer | Processes | Stopped in floor 2 |
|---|---|---|
| Framework | `zygote` and `system_server`, plus every app forked from `zygote` | Yes |
| Native daemons and hardware services (HALs) | `surfaceflinger`, `audioserver`, `mediaserver`, `netd`, `vendor.*` services | Yes, except a few |
| Base system | `init`, `ueventd`, `logd`, `adbd`, service managers, `vold` | No |

`system_server` is one Java process that hosts about a hundred system services: package
manager, activity manager, Wi-Fi service, settings, power. Apps and commands such as `pm`,
`settings`, `svc` and `dumpsys` are clients of it. A server does not need any of it; the one
thing it was doing for us was running Wi-Fi.

## How it works

Wi-Fi under Android is a chain: the vendor Wi-Fi HAL loads the driver (`ssv6x5x`), the
framework's Wi-Fi service drives `wpa_supplicant`, and the framework asks for an address and
sets the routes through `netd`. Floor 2 replaces the chain above the driver:

1. `stop` halts `zygote` (and with it `system_server` and all apps), `surfaceflinger` and
   `netd`.
2. `wificond`, Android's `wpa_supplicant` and the Wi-Fi HAL are stopped with
   `setprop ctl.stop`.
3. The driver stays loaded and, in this run, the association with the router survived.
4. Debian's `wpa_supplicant` starts on `wlan0` with
   `/etc/wpa_supplicant/wpa_supplicant.conf` and takes over the connection.
5. The address is set statically (`192.168.1.17/24`), with a default route in the main
   table and an `ip rule` at priority 50 that makes the main table win over the rules
   Android's `netd` left behind.
6. The remaining native services are stopped with `setprop ctl.stop`.

`setprop ctl.stop <service>` asks `init` to stop a service and not restart it. It lasts
until the next boot.

## How it is switched on

| File on the stick | Meaning |
|---|---|
| `/data/local/tvstick/floor2` | Enter floor 2 at every boot |
| `/data/local/tvstick/floor2-trial` | Enter once; if it works, create `floor2` |
| `/data/local/tvstick/floor2.sh` (`stick-files/floor2.sh`) | `enter`, `check`, `repair`, `status` |
| `/data/local/debian/etc/udhcpc-tvstick.script` (`stick-files/udhcpc-tvstick.script`) | Applies the DHCP lease |

Boot sequence: Android boots, the guard waits for Wi-Fi (`wifi ok`), then runs
`floor2.sh enter`, waits 60 s and checks the gateway. Android always brings Wi-Fi up first,
so the driver is never loaded by hand.

Failure handling, all in the guard:

| Situation | What happens |
|---|---|
| Entry fails, or the gateway is unreachable 60 s later | Markers removed, reboot: the next boot stays in Android |
| Gateway unreachable later on | `floor2.sh repair` (restart Wi-Fi and DHCP clients) every 40 s, four times |
| Still unreachable | Reboot; Android reconnects and floor 2 is entered again |
| Three such reboots in a row with no healthy check in between | Markers removed: stays in Android |
| Router down at boot | Android never reports Wi-Fi, so floor 2 is not entered; the guard keeps retrying Wi-Fi |

Turn it off (also done by `restaurar.sh`):

```bash
adb shell "rm -f /data/local/tvstick/floor2 /data/local/tvstick/floor2-trial" && adb reboot
```

Turn it on again: `adb shell ": > /data/local/tvstick/floor2-trial"`. The guard picks it up
within 5 minutes without a reboot.

`adb root` works in floor 2. Check the state with
`adb shell sh /data/local/tvstick/floor2.sh status`.

## Tests run on 2026-11-22

| Test | Result |
|---|---|
| First manual run with a static address | Worked; figures in "Result" |
| `repair` on the live stick (Wi-Fi client killed and restarted, DHCP started) | Reconnected, lease obtained for the same address |
| First automatic trial, right after a reboot | Failed: the gateway stopped answering during the handover. The guard removed the marker and rebooted into Android by itself. Cause not captured; the check was a single attempt with no diagnostics |
| Second trial, with a check that retries for up to 40 s and logs diagnostics, entered without a reboot | Passed; marker promoted to `floor2` |
| Cold boot (power cycle) with the permanent marker, then left running; checked 2026-11-23 | Entered floor 2 by itself; 20 h 24 min of uptime with no failure logged, 228 MB used, 50 C, SSH and HTTPS working |
| Reboot with the permanent marker | `wifi ok` 91 s after the guard started, floor 2 up 24 s later, 754 MB available, 234 MB used, 51 C |

## What keeps running

`init`, `ueventd`, `logd`, `adbd`, `servicemanager`, `hwservicemanager`,
`vndservicemanager`, `vold`, `lmkd`, `optee`, `system_suspend`, `gpio`, `qw`,
`health-hal-2-0`, `hidl_memory`, `ashmemd`, `apexd`, `tombstoned`, `crda.uevent`, `console`
and the guard. They were left alone because their role in keeping the hardware awake or the
storage mounted was not checked, not because they are known to be needed.

## Side effects

- No picture on the TV: the display services are stopped.
- `pm`, `settings`, `svc` and `dumpsys` do not work.
- The guard's Android repair path (`settings`, `svc`) is not used in this mode; it uses
  `floor2.sh check` and `repair` instead, and still applies the firewall.
- The Wi-Fi password is stored in clear text in
  `/data/local/debian/etc/wpa_supplicant/wpa_supplicant.conf` (mode 600, root). It was
  copied from Android's own store, where it was already in clear text.

## Open questions

| Question | Why it matters |
|---|---|
| Does it stay up for days? | 20 hours so far. A router restart has not happened yet under this mode |
| Why the first automatic trial failed | It may repeat on some boots; the guard would then fall back to Android and leave diagnostics in `guard.log` |
| Wi-Fi with the framework never started | Not needed by this design and not tested. It would save about 90 s of boot and needs the driver loaded by hand |
| Which of the remaining services can go | Not tested one by one |
