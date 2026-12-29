#!/usr/bin/bash
set -euo pipefail
source "$(dirname "$0")/../y900-bootimg"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
state=$tmp
work=$tmp
stock=$tmp/stock
previous=$tmp/previous
kernel=$tmp/Image
output=$tmp/output
device=$tmp/device
blockdev() {
    [[ $2 == "$tmp/device" ]] || return 1
    case $1 in
        --getsize64) stat -c %s "$2" ;;
        --flushbufs) return 0 ;;
        *) return 1 ;;
    esac
}

truncate -s 4160 "$kernel"
printf ARMd | dd of="$kernel" bs=1 seek=56 conv=notrunc status=none
mkbootimg --header_version 4 --kernel "$kernel" --cmdline old_cmdline --output "$stock"
avbtool add_hash_footer --image "$stock" --partition_size "$size" --partition_name boot
truncate -s 8193 "$kernel"
cp "$stock" "$device"
template=$stock
build_image
cp "$output" "$tmp/reference"
template=$tmp/raw
avbtool extract_vbmeta_image --image "$stock" --output "$template"
build_image
cmp "$tmp/reference" "$output"
cmp "$stock" "$device"
[[ ! -e $previous ]]

printf AVB0 > "$tmp/broken"
set +e
(set -e; template=$tmp/broken; build_image) 2>"$tmp/error"
status=$?
set -e
[[ $status != 0 ]]
cmp "$tmp/reference" "$output"

template=$device
update
cmp "$tmp/reference" "$output"
cmp "$output" "$device"
cmp "$stock" "$previous"
check_snapshot "$previous"
cmp -n 1536 -i 44:0 "$device" /dev/zero
update
cmp "$stock" "$previous"
check_snapshot "$previous"
flash "$previous"
cmp "$stock" "$device"
blockdev() {
    case $1 in
        --getsize64) stat -c %s "$2" ;;
        --flushbufs) printf X > "$device" ;;
    esac
}
set +e
(set -e; update)
status=$?
set -e
[[ $status != 0 && -f $state/pending ]]
cmp "$stock" "$previous"
check_snapshot "$previous"
