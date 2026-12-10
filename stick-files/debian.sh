#!/system/bin/sh
# Debian chroot control for the stick. Run as root on the stick.
#
#   debian.sh start    mount the chroot and run its /etc/rc.local once per boot (the guard does this)
#   debian.sh shell    root shell inside Debian
#   debian.sh run CMD  run one command inside Debian as root
#   debian.sh stop     kill everything running inside the chroot and unmount it
#   debian.sh status   show mounts and processes
#
# Installed at /data/local/tvstick/debian.sh. The root filesystem is /data/local/debian.

# The guard starts this script with a restrictive umask, and everything started here
# (sshd, and through it every login session) would inherit it: files created with sudo
# would be unreadable to service accounts such as _apt.
umask 022

R=/data/local/debian
DPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
STARTED=$R/run/tvstick-started

mounted() { grep -q " $1 " /proc/mounts; }

do_mount() {
    [ -x "$R/usr/bin/env" ] || { echo "no Debian root filesystem at $R" >&2; return 1; }
    # /data is mounted nosuid,nodev; sudo and device nodes need both lifted for the chroot.
    if ! mounted "$R"; then
        mount -o bind "$R" "$R" || return 1
        # /data is a shared mount, so without this every mount below shows up twice. The
        # Android mount tools cannot change propagation; Debian's own can.
        chroot "$R" /usr/bin/mount --make-private / || return 1
        mount -o remount,bind,suid,dev,exec "$R" || return 1
    fi
    mounted "$R/proc" || mount -t proc proc "$R/proc"
    mounted "$R/sys" || mount -t sysfs sysfs "$R/sys"
    if ! mounted "$R/dev"; then
        mount -t tmpfs -o mode=755,size=1m,nosuid tmpfs "$R/dev" || return 1
        mknod -m 666 "$R/dev/null" c 1 3
        mknod -m 666 "$R/dev/zero" c 1 5
        mknod -m 666 "$R/dev/full" c 1 7
        mknod -m 666 "$R/dev/random" c 1 8
        mknod -m 666 "$R/dev/urandom" c 1 9
        mknod -m 666 "$R/dev/tty" c 5 0
        ln -s /proc/self/fd "$R/dev/fd"
        ln -s /proc/self/fd/0 "$R/dev/stdin"
        ln -s /proc/self/fd/1 "$R/dev/stdout"
        ln -s /proc/self/fd/2 "$R/dev/stderr"
        ln -s pts/ptmx "$R/dev/ptmx"
        mkdir "$R/dev/pts" "$R/dev/shm"
    fi
    mounted "$R/dev/pts" || mount -t devpts -o gid=5,mode=620,ptmxmode=666 devpts "$R/dev/pts"
    mounted "$R/dev/shm" || mount -t tmpfs -o mode=1777,size=32m,nosuid,nodev tmpfs "$R/dev/shm"
    mounted "$R/run" || mount -t tmpfs -o mode=755,size=8m,nosuid,nodev tmpfs "$R/run"
}

# Android's tools are 32-bit, and a 64-bit program started from them still reports the
# machine as armv8l. linux64 resets that, so installers inside Debian see aarch64.
# Optional data disk: an ext4 partition labelled "tvdata" (the USB pendrive), mounted on
# /srv inside Debian. Found by label because the device name can change. Its absence is
# not an error: Debian runs from internal storage.
DATA_LABEL=tvdata

data_mount() {
    mounted "$R/srv" && return 0
    dev=$(blkid 2>/dev/null | grep "LABEL=\"$DATA_LABEL\"" | cut -d: -f1 | head -n 1)
    [ -n "$dev" ] || return 0
    mount -t ext4 -o noatime,nosuid,nodev "$dev" "$R/srv"
}

inside() {
    chroot "$R" /usr/bin/linux64 /usr/bin/env -i HOME=/root TERM="${TERM:-xterm}" PATH="$DPATH" LANG=C.UTF-8 "$@"
}

# The firmware reports a fake MemTotal (512 TB) in /proc/meminfo, which makes btop, htop and
# free show nonsense. This keeps a corrected copy, bind-mounted over /proc/meminfo inside the
# chroot only. The real total is the sum of managed pages in /proc/zoneinfo. Lines in
# /proc/meminfo have fixed width, so the copy is rewritten in place without truncating and a
# reader never sees an empty file.
MEMINFO=$R/run/meminfo
MEMPID=$R/run/meminfo.pid

meminfo_write() {
    sed "s/^MemTotal:.*/MemTotal:       $REAL_KB kB/" /proc/meminfo | dd of="$MEMINFO" conv=notrunc 2>/dev/null
}

meminfo_start() {
    [ -f "$MEMPID" ] && kill -0 "$(cat "$MEMPID")" 2>/dev/null && return 0
    REAL_KB=$(awk '/managed/{s+=$2} END{printf "%9d", s*4}' /proc/zoneinfo)
    meminfo_write
    # The guard runs with a restrictive umask; without this only root can read the file
    # and btop fails with "Could not get total memory size".
    chmod 644 "$MEMINFO"
    mounted "$R/proc/meminfo" || mount -o bind "$MEMINFO" "$R/proc/meminfo"
    # A separate process, not a subshell: a subshell keeps the caller's output open and
    # whoever started us (adb shell, the guard) would wait for it forever.
    setsid sh "$0" meminfo-loop "$REAL_KB" < /dev/null > /dev/null 2>&1 &
    echo $! > "$MEMPID"
}

meminfo_stop() {
    [ -f "$MEMPID" ] && kill "$(cat "$MEMPID")" 2>/dev/null
    mounted "$R/proc/meminfo" && umount "$R/proc/meminfo"
}

# Processes whose root directory is the chroot.
chroot_pids() {
    for p in /proc/[0-9]*; do
        [ "$(readlink "$p/root" 2>/dev/null)" = "$R" ] && echo "${p#/proc/}"
    done
}

case "$1" in
    start)
        do_mount || exit 1
        data_mount
        meminfo_start
        if [ ! -e "$STARTED" ]; then
            : > "$STARTED"
            [ -x "$R/etc/rc.local" ] && inside /etc/rc.local
        fi
        ;;
    shell)
        do_mount || exit 1
        inside /bin/bash -l
        ;;
    run)
        do_mount || exit 1
        shift
        inside "$@"
        ;;
    stop)
        pids=$(chroot_pids)
        [ -n "$pids" ] && kill $pids 2>/dev/null && sleep 2
        pids=$(chroot_pids)
        [ -n "$pids" ] && kill -9 $pids 2>/dev/null
        meminfo_stop
        for m in srv run dev/shm dev/pts dev sys proc; do
            mounted "$R/$m" && umount "$R/$m"
        done
        mounted "$R" && umount "$R"
        ;;
    meminfo-loop)
        REAL_KB=$2
        while true; do meminfo_write; sleep 2; done
        ;;
    status)
        grep " $R" /proc/mounts | cut -d' ' -f2,3
        for p in $(chroot_pids); do echo "$p $(tr '\0' ' ' < /proc/$p/cmdline)"; done
        ;;
    *)
        echo "usage: $0 start|shell|run CMD|stop|status" >&2
        exit 2
        ;;
esac
