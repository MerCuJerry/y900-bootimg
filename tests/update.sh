#!/usr/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/y900-bootimg"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
state=$tmp/state
config=$tmp/config
modules=$tmp/modules
validator=$root/validate.py
stock=$tmp/stock
previous=$state/previous/boot.img
kernel=$tmp/Image
output=$tmp/output
device=$tmp/device
template=$device
fault=none
: > "$config"

# Exercise main with isolated files, including the real lock and EXIT traps.
check_board() { [[ $device == "$tmp/device" && -f $device ]]; }
run() (
    set -e
    main "$@"
)
reject() {
    local message=$1 status
    shift
    set +e
    run "$@" > "$tmp/log" 2>&1
    status=$?
    set -e
    if [[ $status == 0 ]] || ! grep -q "$message" "$tmp/log"; then
        cat "$tmp/log" >&2
        die "expected failure: $message"
    fi
}

make_kernel() {
    python3 - "$kernel" "$1" <<'PY'
import struct
import sys

data = bytearray(8192)
struct.pack_into("<8sQQQ24s4sI", data, 0, b"code", 0, 12288, 10, b"", b"ARMd", 0)
banner = f"Linux version {sys.argv[2]} (build@host)".encode()
data[128:128 + len(banner)] = banner
with open(sys.argv[1], "wb") as f:
    f.write(data)
PY
    mkdir -p "$modules/$1"
    echo "$1" > "$modules/$1/modules.order"
}

blockdev() {
    [[ $2 == "$tmp/device" ]] || return 1
    case $1 in
        --getsize64) stat -c %s "$2" ;;
        --flushbufs)
            case $fault in
                persistent) printf X > "$device" ;;
                flush|readback|checksum|mutate)
                    if [[ ! -e $tmp/injected ]]; then
                        touch "$tmp/injected"
                        case $fault in
                            flush) return 1 ;;
                            readback) printf X > "$device" ;;
                            checksum) printf X > "$previous.sha256"; return 1 ;;
                            mutate)
                                for file in "$output" "$device"; do
                                    printf Z | command dd of="$file" bs=1 seek=4096 conv=notrunc status=none
                                done ;;
                        esac
                    fi ;;
            esac ;;
        *) return 1 ;;
    esac
}

dd() {
    if [[ $1 == "if=$output" && $fault == write ]]; then
        printf X > "$device"
        return 1
    fi
    command dd "$@"
}

cmp() {
    if [[ $1 == -s && $fault == compare ]]; then return 2; fi
    command cmp "$@"
}

mv() {
    if [[ $fault == publish && ${3:-} == "$state/previous" ]]; then
        echo "publish error" >&2
        return 1
    fi
    command mv "$@"
}

sync() {
    command sync "$@"
    if [[ $fault == backup && -f $work/snapshot/boot.img ]]; then
        printf X | command dd of="$work/snapshot/boot.img" bs=1 seek=4096 conv=notrunc status=none
    fi
    if [[ $fault == candidate && $1 == "$output".* ]]; then
        printf X | command dd of="$1" bs=1 seek=4096 conv=notrunc status=none
    fi
}

make_kernel 6.1-A
mkbootimg --header_version 4 --kernel "$kernel" --cmdline old_cmdline --output "$stock"
avbtool add_hash_footer --image "$stock" --partition_size "$size" --partition_name boot
cp "$stock" "$device"
make_kernel 6.1-B
template=$stock
run build
cp "$output" "$tmp/reference"
template=$tmp/raw
avbtool extract_vbmeta_image --image "$stock" --output "$template"
python3 "$root/tests/images.py" "$validator" "$stock"
run build
cmp "$tmp/reference" "$output"
cmp "$stock" "$device"
[[ ! -e $previous ]]
reject 'snapshot checksum mismatch' rollback
[[ ! -e $state/pending ]]
cp "$stock" "$state/previous.img"
sha256sum < "$stock" > "$state/previous.img.sha256"
run rollback
cmp "$stock" "$device"

printf AVB0 > "$tmp/broken"
template=$tmp/broken
reject 'short VBMeta' build
cmp "$tmp/reference" "$output"
template=$device
fault=compare
reject 'cannot compare' update
fault=backup
reject 'snapshot checksum mismatch' update
fault=candidate
reject 'candidate checksum mismatch' update
cmp "$stock" "$device"
[[ ! -e $previous && ! -e $state/pending ]]

fault=none
run update
cmp "$tmp/reference" "$device"
cmp "$stock" "$previous"
cmp -n 1536 -i 44:0 "$device" /dev/zero
run update
cmp "$stock" "$previous"
run rollback
cmp "$stock" "$device"

# A failed switch must leave the active backup and its hash intact.
saved=$(readlink "$state/previous")
fault=publish
reject 'publish error' update
[[ $(readlink "$state/previous") == "$saved" ]]
sha256sum < "$previous" | cmp - "$previous.sha256"
cmp "$stock" "$device"

for fault in write flush readback mutate persistent checksum; do
    rm -f "$tmp/injected"
    reject 'Attempting rollback' update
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
            run rollback ;;
        *) grep -q 'Restored' "$tmp/log" ;;
    esac
    [[ ! -e $state/pending ]]
    cmp "$stock" "$device"
done

fault=persistent
reject 'CRITICAL' rollback
[[ -f $state/pending ]]
reject 'unfinished flash' update
reject 'unfinished flash' hook-pre
fault=none
run rollback
cmp "$stock" "$device"

# Two upgrades without reboot. Remove the old module tree like pacman does.
reject 'missing or stale preflight snapshot' hook-post
run hook-pre
mv "$modules/6.1-B" "$tmp/missing"
reject 'missing installed modules' hook-post
mv "$tmp/missing" "$modules/6.1-B"
cmp "$stock" "$device"
mv "$modules/6.1-A" "$tmp/old-A"
run hook-post
cmp "$tmp/old-A/modules.order" "$state/previous/modules/6.1-A/modules.order"
run hook-pre
mv "$modules/6.1-B" "$tmp/old-B"
make_kernel 6.1-C
run hook-post
cmp "$tmp/reference" "$previous"
cmp "$tmp/old-B/modules.order" "$state/previous/modules/6.1-B/modules.order"
run rollback
cmp "$tmp/reference" "$device"
