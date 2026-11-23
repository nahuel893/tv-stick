#!/system/bin/sh
# Floor 2: run without the Android framework, with Wi-Fi managed from Debian.
#
#   floor2.sh enter    stop the framework and Android services, hand Wi-Fi to Debian
#   floor2.sh check    exit 0 if the default gateway answers
#   floor2.sh repair   restart Debian's Wi-Fi client and DHCP client
#   floor2.sh status   one-line summary
#
# Nothing here is persistent: a reboot always starts normal Android. The guard decides
# whether to enter floor 2 after boot (marker files, see guard.sh). Run as root.
# Installed at /data/local/tvstick/floor2.sh.

DIR=/data/local/tvstick
LOG=$DIR/guard.log
D=$DIR/debian.sh
R=/data/local/debian
IF=wlan0
WPA_PID=$R/run/wpa_supplicant.pid
DHCP_PID=$R/run/udhcpc.pid

# Android's own Wi-Fi stack; it must be down before Debian's client takes the interface.
WIFI_SERVICES="wificond wpa_supplicant vendor.wifi_hal_legacy netd"
# Native services a headless server does not use. The rest of init's services are left
# alone (see docs/floor2.md).
EXTRA_SERVICES="DisplayDaemonService audioserver cameraserver displayservice dom2reg drm
gatekeeperd gpu idmap2d incidentd installd isomountservice keystore mdnsd media
media.swcodec mediadrm mediaextractor mediametrics multi_ir preinstall statsd storaged
systemmix vendor.audio-hal-2-0 vendor.bluetooth-1-0 vendor.camera-provider-2-4
vendor.cas-hal-1-1 vendor.cec-hal-1-0 vendor.configstore-hal vendor.gatekeeper-1-0
vendor.gralloc-2-0 vendor.hwcomposer-2-2 vendor.keymaster-3-0 vendor.media.omx
vendor.memtrack-hal-1-0 vendor.power-hal-1-0 vendor.sensors-hal-2-0 vendor.usb-hal-1-0"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') floor2: $*" >> "$LOG"; }

alive() { [ -f "$1" ] && kill -0 "$(cat "$1")" 2>/dev/null; }

gateway() { ip -4 route show default dev "$IF" 2>/dev/null | cut -d' ' -f3 | head -n 1; }

check() {
    gw=$(gateway)
    [ -n "$gw" ] && ping -c 2 -W 2 "$gw" > /dev/null 2>&1
}

net_start() {
    ip link set "$IF" up
    if ! alive "$WPA_PID"; then
        "$D" run wpa_supplicant -B -t -i "$IF" -D nl80211 -P /run/wpa_supplicant.pid \
            -f /var/log/wpa_supplicant.log \
            -c /etc/wpa_supplicant/wpa_supplicant.conf > /dev/null 2>&1
    fi
    # Android's netd leaves policy rules that ignore the main routing table.
    ip rule | grep -q '^50:' || ip rule add pref 50 lookup main
    if ! alive "$DHCP_PID"; then
        cur=$(ip -4 -o addr show dev "$IF" | tr -s ' ' | cut -d' ' -f4 | cut -d/ -f1 | head -n 1)
        "$D" run busybox udhcpc -i "$IF" -b -t 6 -p /run/udhcpc.pid \
            -s /etc/udhcpc-tvstick.script ${cur:+-r $cur} > /dev/null 2>&1
    fi
}

# Check several times: right after the handover the link can drop for a few seconds while
# Debian's client re-authenticates.
check_patient() {
    n=0
    while [ $n -lt "$1" ]; do
        check && return 0
        n=$((n + 1))
        sleep 2
    done
    return 1
}

diag() {
    log "diag: wpa=$(alive "$WPA_PID" && echo up || echo down) dhcp=$(alive "$DHCP_PID" && echo up || echo down) addr=$(ip -4 -o addr show dev "$IF" | tr -s ' ' | cut -d' ' -f4) default=[$(ip -4 route show default)] link=[$("$D" run iw dev "$IF" link 2>&1 | head -n 1 | cut -c1-40)]"
    log "diag: rules=[$(ip rule | head -n 3 | tr '\n' ';')] wpa_log=[$(tail -n 4 "$R/var/log/wpa_supplicant.log" 2>/dev/null | cut -c1-90 | tr '\n' ';')]"
}

net_stop() {
    alive "$DHCP_PID" && kill "$(cat "$DHCP_PID")"
    alive "$WPA_PID" && kill "$(cat "$WPA_PID")"
    sleep 2
}

case "$1" in
    enter)
        log "entering (available $(grep MemAvailable /proc/meminfo | tr -s ' ' | cut -d' ' -f2) kB)"
        "$D" start > /dev/null 2>&1
        stop
        for s in $WIFI_SERVICES; do setprop ctl.stop "$s"; done
        sleep 5
        net_start
        if ! check_patient 20; then
            log "no gateway after starting Debian's Wi-Fi client"
            diag
            exit 1
        fi
        for s in $EXTRA_SERVICES; do setprop ctl.stop "$s"; done
        sleep 5
        if check_patient 15; then
            log "up, gateway $(gateway), available $(grep MemAvailable /proc/meminfo | tr -s ' ' | cut -d' ' -f2) kB"
        else
            log "gateway stopped answering after the extra services were stopped"
            diag
            exit 1
        fi
        ;;
    check)
        check
        ;;
    repair)
        net_stop
        net_start
        ;;
    status)
        echo "zygote=$(getprop init.svc.zygote) wpa=$(alive "$WPA_PID" && echo up || echo down) dhcp=$(alive "$DHCP_PID" && echo up || echo down) addr=$(ip -4 -o addr show dev "$IF" | tr -s ' ' | cut -d' ' -f4) gw=$(gateway) $(check && echo reachable || echo unreachable)"
        ;;
    *)
        echo "usage: $0 enter|check|repair|status" >&2
        exit 2
        ;;
esac
