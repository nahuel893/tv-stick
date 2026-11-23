#!/usr/bin/env bash
# Dump every firmware partition of the stick over ADB, gzip it locally and
# verify each dump against a SHA-256 computed on the device.
# Skips UDISK (userdata) and cache: a factory reset regenerates both.
set -u
OUT="$1"
mkdir -p "$OUT"
cd "$OUT" || exit 1

adb shell 'cat /proc/partitions' | tr -d '\r' > layout-proc-partitions.txt
adb shell 'for l in /dev/block/by-name/*; do n=$(basename $l); d=$(basename $(readlink $l)); s=/sys/block/mmcblk0/$d; [ -f $s/start ] && echo "$n $d start=$(cat $s/start) sectors=$(cat $s/size)"; done' | tr -d '\r' > layout-by-name.txt

fail=0
dump() { # name, remote dd command
  local name="$1" cmd="$2" local_sha remote_sha
  adb exec-out "$cmd 2>/dev/null" | tee >(sha256sum | cut -d' ' -f1 > "$name.sha256.local") | gzip -1 > "$name.img.gz"
  sleep 1
  local_sha=$(cat "$name.sha256.local")
  remote_sha=$(adb shell "$cmd 2>/dev/null | sha256sum" | tr -d '\r' | cut -d' ' -f1)
  if [ -n "$local_sha" ] && [ "$local_sha" = "$remote_sha" ]; then
    echo "OK    $name  $(stat -c %s "$name.img.gz") bytes gz  $local_sha"
    echo "$local_sha  $name.img" >> SHA256SUMS
    rm -f "$name.sha256.local"
  else
    echo "FAIL  $name  local=$local_sha remote=$remote_sha"
    fail=1
  fi
}

# Area before the first partition: partition table plus Allwinner boot code.
first=$(adb shell 'cat /sys/block/mmcblk0/mmcblk0p1/start' | tr -d '\r')
echo "first partition starts at sector $first"
dump "00-head-before-p1" "dd if=/dev/block/mmcblk0 bs=512 count=$first"
dump "mmcblk0boot0" "dd if=/dev/block/mmcblk0boot0 bs=1M"
dump "mmcblk0boot1" "dd if=/dev/block/mmcblk0boot1 bs=1M"

for name in bootloader env boot misc recovery vbmeta vbmeta_system vbmeta_vendor metadata private frp empty media_data Reserve0 super; do
  dump "$name" "dd if=/dev/block/by-name/$name bs=1M"
done

echo "--- total ---"
du -sh . | cut -f1
[ $fail -eq 0 ] && echo "ALL_OK" || echo "SOME_FAILED"
exit $fail
