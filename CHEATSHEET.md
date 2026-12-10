# TVR3 stick cheatsheet

Commands run on the PC unless marked "on the stick". The stick is `192.168.1.17`.
Background and explanations are in [README.md](README.md) and `docs/`.

## Get in

| I want | Command |
|---|---|
| A normal shell (user `nahuel`) | `ssh tvstick` |
| Root inside Debian from that shell | `sudo -i` |
| Root over ADB (emergency door, only from the allowed PC) | `adb connect 192.168.1.17:5555 && adb root && adb connect 192.168.1.17:5555` |
| Root shell in Debian over ADB | `adb shell -t /data/local/tvstick/debian.sh shell` |
| Root shell in Android over ADB | `adb shell` |
| Set or reset the `sudo` password | `adb shell -t /data/local/tvstick/debian.sh run passwd nahuel` |

## Is it healthy?

```bash
ssh tvstick 'uptime; free -m; cat /sys/class/thermal/thermal_zone0/temp'
adb shell sh /data/local/tvstick/floor2.sh status
adb shell tail -20 /data/local/tvstick/guard.log
```

| Reading | Normal | Worry |
|---|---|---|
| Memory used (`free -m`) | about 230 MB of 970 | swap in use |
| Temperature (divide by 1000) | 50 to 57 C | above 75 C |
| `floor2.sh status` | `zygote=stopped wpa=up dhcp=up ... reachable` | `zygote=running`: it fell back to Android, read the log |
| Listening ports | 22 (SSH), 5555 (ADB), 8080 (FreshRSS); on loopback only, 42617 (ZeroClaw) | anything else you did not start |

Full process list: `sudo btop` (without `sudo` you only see your own processes).

## Debian, day to day

| I want | Command (on the stick) |
|---|---|
| Update | `sudo apt update && sudo apt upgrade` |
| Install something | `sudo apt install <package>` |
| Start a service at boot | Add its start command to `/etc/rc.local` (there is no `systemctl`) |
| Start it now | Run the same command with `sudo` |
| Create another user | `sudo useradd -m -s /bin/bash -G aid_inet <name>` |
| Let a service account use the network | `sudo usermod -aG aid_inet <account>` |

A program that cannot open network connections almost always lacks the `aid_inet` group.

## ZeroClaw (Telegram assistant)

Runs as the account `zeroclaw` (no `sudo`), started at boot from `/etc/rc.local`. It
listens on `127.0.0.1:42617` only and uses about 45 MB of memory when idle.

| I want | Command (on the stick) |
|---|---|
| Become the account | `sudo -iu zeroclaw` |
| See whether it runs | `pgrep -a zeroclaw` |
| Read its log | `sudo tail -50 /var/log/zeroclaw.log` |
| Stop it | `sudo pkill -x zeroclaw` |
| Start it by hand | `sudo sh -c "$(grep '# zeroclaw' /etc/rc.local)"` |
| Check the Telegram channel | as `zeroclaw`: `zeroclaw channel doctor` |
| Change the model | as `zeroclaw`: `zeroclaw models set <id>`, then restart |
| Change a setting | as `zeroclaw`: `zeroclaw config set <path> <value>`; secrets prompt with hidden input |

Channels are configured with `zeroclaw config set channels.telegram.<alias>.<field>`;
`zeroclaw channel add` from its own help does not work in 0.9.0. The agent's `channels`
list must name the same alias (`telegram.default`).

## FreshRSS (feed reader)

FreshRSS 1.31.0 at `http://192.168.1.17:8080`, served by `lighttpd` with `php-cgi`
(PHP 8.4), SQLite database, running as `www-data`. Started at boot from `/etc/rc.local`.
About 70 MB of memory.

| I want | Command (on the stick) |
|---|---|
| Create a user or reset a password | `sudo -u www-data php /var/www/FreshRSS/cli/create-user.php --user <name> --password '<password>'` (leading space keeps it out of history) |
| Refresh feeds now | `sudo -u www-data php /var/www/FreshRSS/app/actualize_script.php` |
| Restart the web server | `sudo pkill -x lighttpd; sudo sh -c "$(grep 'lighttpd -f' /etc/rc.local)"` |
| Web server log | `sudo tail /var/log/lighttpd/error.log` |

Code is in `/var/www/FreshRSS`, data in `/var/www/FreshRSS/data`. Feeds refresh hourly
through `/usr/local/bin/freshrss-refresh-loop` (there is no cron).

## Modes

| Mode | What runs | How to get there |
|---|---|---|
| Floor 2 (default) | Kernel, a few Android base services, Debian | Automatic, about 2 minutes after power-on |
| Android headless | Stripped Android plus Debian | `adb shell "rm -f /data/local/tvstick/floor2" && adb reboot` |
| Back to floor 2 | | `adb shell ": > /data/local/tvstick/floor2-trial"` (applies within 5 minutes) |
| TV stick | Android with launcher and apps | `./restaurar.sh` (never run yet: treat the first run as a test) |

`pm`, `settings`, `svc` and `dumpsys` only work in the two Android modes.

## Power and reboot

| I want | Command |
|---|---|
| Reboot | `adb reboot` |
| After any reboot | Wait 2 to 3 minutes; then `adb root` again if you need root over ADB |
| It does not answer | Wait 5 minutes (the guard retries), then unplug, wait, plug in |
| Find it if the IP changed | `nmap -p 22 --open 192.168.1.0/24` |

## Firewall and access

| I want | Command |
|---|---|
| See who may use ADB | `adb shell cat /data/local/tvstick/allowed-macs` |
| Allow another device | `adb shell "echo 'aa:bb:cc:dd:ee:ff  name' >> /data/local/tvstick/allowed-macs"` |
| See the rules | `adb shell iptables -S tvstick_in` |
| Locked out of ADB | SSH still works; or plug a USB keyboard into the stick and wait 5 minutes (untested) |

SSH uses the key `~/.ssh/tvstick_ed25519` on the PC. Back that file up: without it and
without the allowed PC, the keyboard trick is the only way in.

## Where things are

| Thing | Path |
|---|---|
| Debian root filesystem | on the stick: `/data/local/debian` |
| Guard, floor 2 and Debian control scripts | on the stick: `/data/local/tvstick/`; sources in `stick-files/` |
| Guard log | on the stick: `/data/local/tvstick/guard.log` |
| Wi-Fi client log | in Debian: `/var/log/wpa_supplicant.log` |
| Wi-Fi network and password | in Debian: `/etc/wpa_supplicant/wpa_supplicant.conf` (root only) |
| Data disk (58 GB pendrive) | in Debian: `/srv`, your folder is `/srv/nahuel` |
| Firmware backup | on the PC: `backup-firmware/` (not in git) |

## After editing a script in `stick-files/`

```bash
adb push stick-files/<name>.sh /data/local/tvstick/<name>.sh
adb shell "chmod 755 /data/local/tvstick/<name>.sh && sh -n /data/local/tvstick/<name>.sh && echo ok"
```

`adb push` resets the file mode, so the `chmod` is not optional.

## Do not

- Do not delete `/data/local/debian` while it is mounted: run `debian.sh stop` first.
- Do not reboot within 40 s of a `pm` change (Android modes only): the change is lost.
- Do not factory reset without reading "Factory reset" in `docs/runbook.md`: it brings the
  malware back.
- Do not sign in to a personal Google account on this firmware.
