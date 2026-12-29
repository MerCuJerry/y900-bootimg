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
restore_previous
cmp "$stock" "$device"

# Inject faults only in partition writes, never in snapshot reads.
dd() {
    if [[ $1 == "if=$output" && $fault == write ]]; then
        printf X > "$device"
        return 1
    fi
    command dd "$@"
}

blockdev() {
    [[ $2 == "$tmp/device" ]] || return 1
    case $1 in
        --getsize64) stat -c %s "$2" ;;
        --flushbufs)
            if [[ $fault == persistent ]]; then
                printf X > "$device"
            elif [[ ! -e $tmp/injected ]]; then
                touch "$tmp/injected"
                case $fault in
                    flush) return 1 ;;
                    readback) printf X > "$device" ;;
                    checksum) printf X > "$previous.sha256"; return 1 ;;
                esac
            fi ;;
    esac
}

for fault in write flush readback persistent checksum; do
    rm -f "$tmp/injected"
    set +e
    (set -e; update) > "$tmp/log" 2>&1
    status=$?
    set -e
    [[ $status != 0 ]]
    [[ $(grep -c 'Attempting rollback' "$tmp/log") == 1 ]]
    cmp "$stock" "$previous"
    case $fault in
        persistent|checksum)
            grep -q 'CRITICAL' "$tmp/log"
            [[ -f $state/pending ]]
            if [[ $fault == checksum ]]; then
                grep -q 'snapshot checksum mismatch' "$tmp/log"
                cmp "$output" "$device"
                sha256sum < "$previous" > "$previous.sha256"
            fi
            fault=none
            restore_previous ;;
        *) grep -q 'restored' "$tmp/log" ;;
    esac
    [[ ! -e $state/pending ]]
    cmp "$stock" "$device"
done
