"""Reject malformed fixtures derived from the synthetic boot partition."""

import struct
import subprocess
import sys
from pathlib import Path

validator = sys.argv[1]
stock = Path(sys.argv[2])
tmp = stock.parent


def reject(kind, path, reason):
    result = subprocess.run(
        [sys.executable, validator, kind, path], capture_output=True, text=True
    )
    if result.returncode == 0 or reason not in result.stderr:
        raise AssertionError((kind, path, reason, result.stderr))


image = tmp / "invalid.img"
size = stock.stat().st_size
with stock.open("rb") as source, image.open("w+b", buffering=0) as dest:
    # All non-zero bytes in the fixture are in the first pages and footer.
    dest.write(source.read(16384))
    source.seek(size - 64)
    dest.seek(size - 64)
    dest.write(source.read())
    for offset, fmt, value, reason in [
        (8, "<I", size, "overlapping"),
        (12, "<I", 4096, "ramdisk"),
        (20, "<I", 0, "boot v4"),
        (40, "<I", 3, "boot v4"),
        (1580, "<I", size, "overlapping"),
        (4096 + 16, "<Q", 0, "memory size"),
        (4096 + 56, "<I", 0, "ARM64 Image"),
        (4096 + 60, "<I", 9000, "PE offset"),
        (size - 64, ">I", 0, "footer"),
        (size - 44, ">Q", 4096, "overlapping"),
        (size - 36, ">Q", size, "overlapping"),
        (size - 36, ">Q", 256, "VBMeta extent"),
    ]:
        dest.seek(offset)
        before = dest.read(struct.calcsize(fmt))
        dest.seek(offset)
        dest.write(struct.pack(fmt, value))
        reject("boot", image, reason)
        dest.seek(offset)
        dest.write(before)

short = tmp / "short"
short.write_bytes(bytes(56) + b"ARMd" + bytes(4))
reject("kernel", short, "kernel length")
wrong = tmp / "wrong.vbmeta"
wrong.write_bytes((tmp / "raw").read_bytes().replace(b"boot", b"init", 1))
reject("vbmeta", wrong, "boot hash descriptor")
