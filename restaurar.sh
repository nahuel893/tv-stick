#!/usr/bin/env bash
# Return the stick from headless-server mode to TV-stick mode.
#
# Re-enables every package that was disabled, except the ones flagged as malware or
# unwanted, and reinstalls the apps that were uninstalled (copies in apks-backup/).
# The boot guard is left in place: it is harmless in TV mode.
#
# Usage: ./restaurar.sh [ip[:port]]        (default 192.168.1.17:5555)
set -u
cd "$(dirname "$0")"
TARGET="${1:-192.168.1.17:5555}"

# Never re-enabled: firmware implant, vendor shell service, vendor remote updater.
KEEP_DISABLED="com.android.netservice com.define.shellservice com.softwinner.update"
# Never reinstalled: pirate IPTV apps. Delete this line to restore them too.
SKIP_APKS="com.unitvnet.tvod com.global.unitviptv com.world.youcinetv com.android.mgstv"

adb connect "$TARGET" >/dev/null
if [ "$(adb -s "$TARGET" shell echo up 2>/dev/null | tr -d '\r')" != "up" ]; then
    echo "Cannot reach the stick at $TARGET" >&2
    exit 1
fi

# Floor 2 (no Android framework) must be off: pm needs the framework, and TV mode needs it
# to stay up. Removing the markers keeps the guard from re-entering it.
adb -s "$TARGET" root >/dev/null 2>&1; sleep 3; adb connect "$TARGET" >/dev/null
adb -s "$TARGET" shell 'rm -f /data/local/tvstick/floor2 /data/local/tvstick/floor2-trial /data/local/tvstick/floor2-reboots; sync'
if [ "$(adb -s "$TARGET" shell getprop init.svc.zygote | tr -d '\r')" != "running" ]; then
    echo "== Leaving floor 2: rebooting into Android"
    adb -s "$TARGET" reboot
    sleep 60
    for _ in $(seq 1 24); do
        adb connect "$TARGET" >/dev/null 2>&1
        [ "$(adb -s "$TARGET" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
        sleep 10
    done
    sleep 20
    adb -s "$TARGET" root >/dev/null 2>&1; sleep 3; adb connect "$TARGET" >/dev/null
fi

echo "== Re-enabling packages"
for p in $(adb -s "$TARGET" shell pm list packages -d | tr -d '\r' | sed 's/^package://'); do
    case " $KEEP_DISABLED " in
        *" $p "*) echo "kept disabled: $p"; continue ;;
    esac
    echo -n "$p: "
    adb -s "$TARGET" shell pm enable "$p" 2>&1 | tr -d '\r' | tail -1
done

echo "== Reinstalling apps"
for apk in apks-backup/*.apk; do
    [ -e "$apk" ] || continue
    p=$(basename "$apk" .apk)
    case " $SKIP_APKS " in
        *" $p "*) echo "skipped: $p"; continue ;;
    esac
    echo -n "$p: "
    adb -s "$TARGET" install -r "$apk" 2>&1 | tr -d '\r' | tail -1
done

# Package state is written to storage with a delay; rebooting too early loses it.
echo "== Waiting for Android to save the package state"
sleep 40
adb -s "$TARGET" shell sync
adb -s "$TARGET" reboot
echo "Done. The stick is rebooting into TV mode."
