#!/system/bin/sh
# Boot guard for the headless stick.
#
# 1. Keeps the two things remote access depends on: Wi-Fi up and network ADB enabled.
# 2. Trial mode: when $DIR/trial exists, a risky package change was just applied. If the
#    stick does not get a network address within TRIAL_DEADLINE seconds, the guard restores
#    the last known good package state and reboots. The trial file is removed before acting,
#    so a failed rollback can never loop.
#
# 3. Firewall: ADB (5555) and the vendor audio port (14035) accept connections only from the
#    MAC addresses listed in $DIR/allowed-macs. ADB on this firmware has no authentication,
#    so without this any host on the LAN gets root. It fails open: no file, no valid MAC, or
#    a USB keyboard plugged in (the escape hatch) means no filtering.
#
# 4. Starts the Debian chroot ($DIR/debian.sh start), if it is installed.
#
# 5. Floor 2: if $DIR/floor2 (or the one-shot $DIR/floor2-trial) exists, once Android has
#    Wi-Fi the guard runs floor2.sh enter, which stops the framework and hands Wi-Fi to
#    Debian. A failed entry removes the markers and reboots, so the next boot is plain
#    Android. While in floor 2 the guard checks the gateway and repairs or reboots.
#
# Installed at /data/local/tvstick/guard.sh, started by /system/etc/init/tvstick-guard.rc
# as a late_start service, so it runs even if the Android framework never finishes booting.

DIR=/data/local/tvstick
LOG=$DIR/guard.log
TRIAL=$DIR/trial
GOOD=$DIR/package-restrictions.good.xml
LIVE=/data/system/users/0/package-restrictions.xml
TRIAL_DEADLINE=300
FW_MACS=$DIR/allowed-macs
FW_PORTS="5555 14035"
FW_CHAIN=tvstick_in
fw_state=unknown
F2=$DIR/floor2
F2_TRIAL=$DIR/floor2-trial
F2_REBOOTS=$DIR/floor2-reboots
f2_fail=0
# Time since boot, not wall-clock time: after a power loss the clock starts in 1969 and
# jumps to the real date once the network is up, which would look like years elapsed.
uptime_s() { cut -d. -f1 /proc/uptime; }
START=$(uptime_s)

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }
elapsed() { echo $(( $(uptime_s) - START )); }
booted() { [ "$(getprop sys.boot_completed)" = "1" ]; }
has_ip() { ip -4 addr show wlan0 2>/dev/null | grep -q 'inet '; }

# Framework commands hang when system_server is down, so they always run under timeout.
fw() { timeout 25 "$@"; }

ensure_adb() {
    booted || return 0
    if [ "$(fw settings get global adb_enabled)" = "0" ]; then
        log "adb_enabled was off, turning it on"
        fw settings put global adb_enabled 1
    fi
}

# Returns 0 when wlan0 has an address; otherwise tries to bring Wi-Fi up and returns 1.
ensure_wifi() {
    has_ip && return 0
    booted || return 1
    if [ "$(fw settings get global wifi_on)" = "0" ]; then
        log "wifi is off, enabling"
        fw svc wifi enable
    else
        log "wifi on but no address, toggling"
        fw svc wifi disable
        sleep 5
        fw svc wifi enable
    fi
    return 1
}

rollback() {
    log "trial failed ($1): restoring last good package state"
    rm -f "$TRIAL"
    sync
    if [ ! -s "$GOOD" ]; then
        log "no good state saved, nothing to restore"
        return 1
    fi
    stop
    sleep 5
    cp "$GOOD" "$LIVE"
    chown system:system "$LIVE"
    chmod 660 "$LIVE"
    restorecon "$LIVE"
    rm -f /data/system/users/0/package-restrictions-backup.xml
    sync
    log "rollback written, rebooting"
    sync
    reboot
    sleep 60
}

in_floor2() { [ "$(getprop init.svc.zygote)" = "stopped" ]; }

f2_disarm() {
    rm -f "$F2" "$F2_TRIAL" "$F2_REBOOTS"
    sync
}

# Called once Android has Wi-Fi. Entering is treated as a trial every time: the result
# decides whether the marker stays.
f2_enter() {
    [ -x "$DIR/floor2.sh" ] || return 0
    was_trial=0
    [ -f "$F2_TRIAL" ] && was_trial=1
    rm -f "$F2_TRIAL"
    sync
    if "$DIR/floor2.sh" enter && sleep 60 && "$DIR/floor2.sh" check; then
        if [ "$was_trial" = "1" ]; then
            : > "$F2"
            sync
            log "floor2 trial passed, it is now the boot default"
        fi
    else
        log "floor2 entry failed, disarming and rebooting into Android"
        f2_disarm
        reboot
        sleep 60
    fi
}

# One pass of the loop while in floor 2. The framework is down, so nothing here may call
# settings, svc or pm.
f2_watch() {
    if "$DIR/floor2.sh" check; then
        [ "$f2_fail" != "0" ] && log "floor2 network back"
        f2_fail=0
        rm -f "$F2_REBOOTS"
        sleep 120
        return
    fi
    f2_fail=$((f2_fail + 1))
    log "floor2 gateway unreachable ($f2_fail)"
    if [ "$f2_fail" -ge 4 ]; then
        # Android reconnects Wi-Fi by itself on boot. Three such reboots in a row without a
        # healthy pass in between means floor 2 is what breaks it: stop using it.
        n=$(( $(cat "$F2_REBOOTS" 2>/dev/null || echo 0) + 1 ))
        if [ "$n" -ge 3 ]; then
            log "floor2 failed $n times in a row, disarming"
            f2_disarm
        else
            echo "$n" > "$F2_REBOOTS"
        fi
        log "floor2 could not recover Wi-Fi, rebooting"
        sync
        reboot
        sleep 60
    fi
    "$DIR/floor2.sh" repair
    sleep 40
}

fw_open() {
    for t in iptables ip6tables; do
        while $t -w 5 -D INPUT -j $FW_CHAIN 2>/dev/null; do :; done
        $t -w 5 -F $FW_CHAIN 2>/dev/null
        $t -w 5 -X $FW_CHAIN 2>/dev/null
    done
}

fw_close() {
    for t in iptables ip6tables; do
        $t -w 5 -N $FW_CHAIN 2>/dev/null
        $t -w 5 -F $FW_CHAIN
        $t -w 5 -A $FW_CHAIN -i lo -j RETURN
        for port in $FW_PORTS; do
            for mac in $1; do
                $t -w 5 -A $FW_CHAIN -p tcp --dport "$port" -m mac --mac-source "$mac" -j RETURN
            done
            $t -w 5 -A $FW_CHAIN -p tcp --dport "$port" -j DROP
        done
        $t -w 5 -C INPUT -j $FW_CHAIN 2>/dev/null || $t -w 5 -I INPUT 1 -j $FW_CHAIN
    done
}

# Rebuilt on every pass, so it survives netd rewriting its tables and picks up edits to the
# MAC list within one cycle.
ensure_firewall() {
    macs=$(grep -Eo '^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}' "$FW_MACS" 2>/dev/null | tr '\n' ' ')
    if [ -z "$macs" ]; then
        want="open (no MAC in $FW_MACS)"
    elif grep -q 'Phys=usb' /proc/bus/input/devices 2>/dev/null; then
        want="open (USB input device plugged in)"
    else
        want="closed to all but: $macs"
    fi
    case "$want" in
        open*) fw_open ;;
        *) fw_close "$macs" ;;
    esac
    [ "$want" != "$fw_state" ] && log "firewall $want"
    fw_state=$want
}

if [ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 65536 ]; then
    tail -n 200 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
fi

trial=0
if [ -f "$TRIAL" ]; then
    trial=1
    log "guard started (trial: $(cat "$TRIAL"))"
else
    log "guard started"
fi

# iptables does not need the framework, so close the ports before anything else.
ensure_firewall

# The Debian chroot and its services (SSH) do not need the framework either.
if [ -x "$DIR/debian.sh" ]; then
    if timeout 60 "$DIR/debian.sh" start >> "$LOG" 2>&1; then
        log "debian started"
    else
        log "debian start failed"
    fi
fi

# Wait for Android to finish booting, but never forever.
while ! booted && [ "$(elapsed)" -lt 180 ]; do sleep 5; done
booted || log "framework did not finish booting after $(elapsed) s"

if [ "$trial" = "1" ] && grep -q 'force-fail' "$TRIAL"; then
    rollback "forced by test"
fi

# Without a launcher nothing dismisses the boot animation: it keeps playing forever and
# burns about half a CPU core. Once Android has booted it is safe to stop it.
if booted; then
    sleep 10
    if [ "$(getprop init.svc.bootanim)" = "running" ]; then
        stop bootanim
        log "stopped leftover boot animation"
    fi
fi

# Give Android time to bring Wi-Fi up on its own before interfering.
booted && sleep 35

state=unknown
while true; do
    ensure_firewall
    if in_floor2; then
        f2_watch
        continue
    fi
    ensure_adb
    if ensure_wifi; then
        if [ "$trial" = "1" ]; then
            rm -f "$TRIAL"
            trial=0
            log "trial passed after $(elapsed) s"
        fi
        [ "$state" != "ok" ] && log "wifi ok"
        state=ok
        if [ -f "$F2" ] || [ -f "$F2_TRIAL" ]; then
            f2_enter
            continue
        fi
        sleep 300
    else
        state=down
        if [ "$trial" = "1" ] && [ "$(elapsed)" -ge "$TRIAL_DEADLINE" ]; then
            rollback "no network after $(elapsed) s"
        fi
        sleep 40
    fi
done
