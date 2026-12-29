"""Check Y900 image layout before passing it to the Android tools."""

import mmap
import os
import re
import struct
import subprocess
import sys

PAGE = 4096
PARTITION = 96 * 1024 * 1024
BANNER = re.compile(rb"Linux version ([0-9][A-Za-z0-9._+-]{0,63}) \(")


def require(condition, message):
    if not condition:
        raise SystemExit(f"y900-bootimg: {message}")


def aligned(size):
    return (size + PAGE - 1) // PAGE * PAGE


def check_pe(data, start, size, pe):
    require(64 <= pe <= size - 24, "invalid PE offset")
    magic, machine, count, optional = struct.unpack_from("<4sHH12xH", data, start + pe)
    require(magic == b"PE\0\0" and machine == 0xAA64, "invalid ARM64 PE signature")
    table = pe + 24 + optional
    require(count and table + count * 40 <= size, "invalid PE section table")
    for index in range(count):
        length, offset = struct.unpack_from("<II", data, start + table + index * 40 + 16)
        require(offset + length <= size, "truncated kernel section")


def kernel_release(data, start, size):
    require(PAGE <= size <= PARTITION - 3 * PAGE, "invalid kernel length")
    code, offset, memory, flags, reserved, magic, pe = struct.unpack_from(
        "<8sQQQ24s4sI", data, start
    )
    # Linux reports the in-memory footprint including BSS, not the file length.
    require(magic == b"ARMd" and code != bytes(8), "expected ARM64 Image")
    require(memory >= size and memory % PAGE == 0, "invalid kernel memory size")
    require(offset % PAGE == 0 and flags & ~0xE == 0, "invalid ARM64 offset or flags")
    require(reserved == bytes(24), "invalid ARM64 reserved fields")
    if pe or code.startswith(b"MZ"):
        check_pe(data, start, size, pe)
    releases = set(BANNER.findall(data, start, start + size))
    require(len(releases) == 1, "missing or ambiguous Linux release")
    return releases.pop().decode("ascii")


def check_vbmeta(data, offset, size):
    require(size >= 256, "short VBMeta header")
    magic, auth, aux = struct.unpack_from(">4s8xQQ", data, offset)
    require(magic == b"AVB0" and auth % 64 == aux % 64 == 0 and
            size == 256 + auth + aux, "invalid VBMeta extent")


def check_boot(data):
    require(len(data) == PARTITION, "unexpected boot partition size")
    magic, kernel, ramdisk, header, version = struct.unpack_from("<8sII4xI16xI", data)
    require((magic, version, header) == (b"ANDROID!", 4, 1584), "invalid boot v4 header")
    require(ramdisk == 0, "expected empty ramdisk")
    signature, = struct.unpack_from("<I", data, 1580)
    end = PAGE + aligned(kernel) + aligned(signature)
    magic, major, minor, original, offset, size = struct.unpack_from(
        ">4sIIQQQ", data, PARTITION - 64
    )
    require((magic, major, minor) == (b"AVBf", 1, 0), "invalid AVB footer")
    # Stock images can have extra data between the kernel and outer VBMeta.
    require(end <= original <= offset and offset % PAGE == 0 and
            offset + aligned(size) <= PARTITION - PAGE, "overlapping boot sections")
    check_vbmeta(data, offset, size)
    return kernel_release(data, PAGE, kernel)


def validate(kind, path):
    with open(path, "rb") as file:
        require(0 < os.fstat(file.fileno()).st_size <= PARTITION, "invalid input size")
        with mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as data:
            if kind == "kernel":
                return kernel_release(data, 0, len(data))
            if kind == "boot":
                release = check_boot(data)
            elif kind == "vbmeta":
                check_vbmeta(data, 0, len(data))
                release = ""
            else:
                raise SystemExit("unknown image type")

    # The original descriptor identifies the partition. It cannot sign the new Image.
    info = subprocess.check_output(["avbtool", "info_image", "--image", path])
    names = re.findall(
        rb"^    Hash descriptor:\n(?:      [^\n]*\n)*?      Partition Name:[ \t]+(\S+)$",
        info, re.MULTILINE,
    )
    require(names == [b"boot"], "expected a single boot hash descriptor")
    return release


if __name__ == "__main__":
    try:
        print(validate(*sys.argv[1:]))
    except (OSError, subprocess.CalledProcessError, struct.error) as error:
        sys.exit(f"y900-bootimg: {error}")
