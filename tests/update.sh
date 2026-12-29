#!/usr/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/y900-bootimg"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
state=$tmp/state
config=$tmp/config
backup=$tmp/boot.img.bak
stock=$tmp/stock
kernel=$tmp/Image
device=$tmp/device
fixture_template=$device
fault=none
cp "$root/y900-bootimg.conf" "$config"

# Exercise main with isolated files, including the real lock and EXIT traps.
label=boot_b
check_board() {
    [[ $device == "$tmp/device" && -f $device ]]
    target=$label
}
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
data[128:129] = sys.argv[2].encode()
with open(sys.argv[1], "wb") as f:
    f.write(data)
PY
}

blockdev() {
    [[ $2 == "$device" ]] || return 1
    case $1 in
        --getsize64) stat -c %s "$2" ;;
        --getro) echo 0 ;;
        --flushbufs)
            case $fault in
                flush) return 1 ;;
                readback) printf X > "$device" ;;
            esac ;;
        *) return 1 ;;
    esac
}

dd() {
    if [[ $2 == "of=$device" ]]; then
        echo write >> "$tmp/writes"
        if [[ $fault == write ]]; then
            printf X > "$device"
            return 1
        fi
    fi
    command dd "$@"
}

cmp() {
    if [[ $1 == -s && $fault == compare ]]; then return 2; fi
    command cmp "$@"
}

sync() {
    command sync "$@"
    if [[ $fault == backup && $1 == "$backup".* ]]; then
        printf X > "$1"
    fi
}

# The shipped configuration must fail before board access, even with environment defaults.
reject 'set device' check
reject 'set device' flash
reject 'set device' backup
: > "$config"
reject 'set device' flash
printf 'device=%q\nbackup=%q\n' "$device" "$backup" > "$config"
reject 'set template' check
reject 'set template' flash
[[ ! -e $state && ! -e $backup && ! -e $tmp/writes ]]

cp "$config" "$tmp/backup-only"
printf 'kernel=%q\ntemplate=$fixture_template\n' "$kernel" >> "$config"
touch "$device"
fixture_template=$tmp/missing
reject 'missing template' check
fixture_template=$device
run check
[[ ! -e $kernel && ! -e $state && ! -e $backup && ! -e $tmp/writes ]]
cp "$tmp/backup-only" "$config"

make_kernel A
mkbootimg --header_version 4 --kernel "$kernel" --cmdline old_cmdline --output "$stock"
avbtool add_hash_footer --image "$stock" --partition_size "$size" --partition_name boot
cp "$stock" "$device"
avbtool extract_vbmeta_image --image "$stock" --output "$tmp/raw"
python3 "$root/tests/images.py" "$root/validate.py" "$stock"
run backup
cmp "$stock" "$backup"
printf 'kernel=%q\ntemplate=$fixture_template\n' "$kernel" >> "$config"
fixture_template=$tmp/wrong.vbmeta
reject 'boot hash descriptor' flash
fixture_template=$tmp/invalid.img
cp "$stock" "$fixture_template"
printf '\0\0\0\0\0\0\1\0' | command dd of="$fixture_template" bs=1 seek=$((size - 36)) conv=notrunc status=none
reject 'invalid VBMeta extent' flash
printf '\0\0\0\6' | command dd of="$fixture_template" bs=1 seek=8 conv=notrunc status=none
reject 'overlapping boot sections' flash
fixture_template=$device
run backup
cmp "$stock" "$backup"
cmp "$stock" "$device"
[[ ! -e $tmp/writes ]]

make_kernel B
fixture_template=$stock
run flash
cmp "$stock" "$backup"
python3 "$root/validate.py" boot "$device"
cp "$device" "$tmp/reference"
cmp -n 1536 -i 44:0 "$device" /dev/zero
fixture_template=$tmp/raw
run flash
fixture_template=$device
run flash
cmp "$stock" "$backup"
[[ $(wc -l < "$tmp/writes") == 1 ]]

printf AVB0 > "$tmp/broken"
fixture_template=$tmp/broken
reject 'invalid VBMeta length' flash
fixture_template=$device
make_kernel C
fault=compare
reject 'cannot compare' flash
fault=backup
reject 'backup checksum mismatch' flash
cmp "$stock" "$backup"
cmp "$tmp/reference" "$device"
[[ ! -e $state/pending ]]
fault=none
run backup
cmp "$tmp/reference" "$backup"

for fault in write flush readback; do
    : > "$tmp/writes"
    make_kernel C
    reject 'Downgrade linux-y900' flash
    grep -q 'DO NOT REBOOT' "$tmp/log"
    [[ $(wc -l < "$tmp/writes") == 1 && -s $state/pending ]]
    cmp "$tmp/reference" "$backup"
    digest=$(sha256sum < "$backup")
    printf 'device=%s\nsha256=%s\n' "$label" "${digest%% *}" | cmp - "$state/pending"
    label=boot_a
    reject 'pending target mismatch' check
    reject 'pending target mismatch' flash
    reject 'refusing to replace' backup
    label=boot_b
    reject 'refusing to replace' backup
    printf X > "$backup"
    reject 'recovery backup checksum mismatch' check
    reject 'recovery backup checksum mismatch' flash
    [[ $(wc -l < "$tmp/writes") == 1 && -s $state/pending ]]
    cp "$tmp/reference" "$backup"
    # A package downgrade replaces Image and invokes the same post hook.
    run check
    make_kernel B
    fault=none
    run flash
    [[ ! -e $state/pending ]]
    cmp "$tmp/reference" "$device"
    cmp "$tmp/reference" "$backup"
done

make_kernel C
run flash
cmp "$tmp/reference" "$backup"
cp "$device" "$tmp/third"
make_kernel A
run flash
cmp "$tmp/third" "$backup"


label=boot_a
fault=write
make_kernel B
reject 'Downgrade linux-y900' flash
grep -Fxq 'device=boot_a' "$state/pending"
[[ ! -e $state/boot_a ]]
label=boot_b
reject 'pending target mismatch' flash
label=boot_a
fault=none
run flash
[[ ! -e $state/pending ]]
mkdir "$state/legacy"
touch "$state/legacy/pending"
reject 'legacy pending marker' backup
reject 'legacy pending marker' flash
