#!/usr/bin/env python3
"""Bọc một image đĩa thô (.img) thành VHD fixed để Windows mount được bằng Mount-DiskImage.

Không sửa file gốc: copy sang file mới rồi nối thêm 512 byte footer VHD.
Lưu ý: mọi trường trong footer VHD là BIG-ENDIAN.
Chạy:  python -I make-vhd.py <image.img> <output.vhd>
"""
import os
import shutil
import struct
import sys
import time
import uuid


def vhd_footer(size: int) -> bytes:
    f = bytearray(512)
    # cookie, features, version, data offset (0xFFFF... voi VHD fixed)
    struct.pack_into(">8sIIQ", f, 0, b"conectix", 2, 0x00010000, 0xFFFFFFFFFFFFFFFF)
    struct.pack_into(">I4sI4s", f, 24, int(time.time()), b"pyth", 1, b"Wi2k")  # time, app, ver, host OS
    struct.pack_into(">QQ", f, 40, size, size)  # original size, current size
    struct.pack_into(">HBB", f, 56, 0xFFFF, 0x10, 0x3F)  # geometry C/H/S 65535/16/63
    struct.pack_into(">I", f, 60, 2)  # disk type = fixed
    f[68:84] = uuid.uuid4().bytes
    f[84] = 0  # saved state
    csum = (~sum(f)) & 0xFFFFFFFF  # bu 1 cua tong cac byte (checksum = 0 khi tinh)
    struct.pack_into(">I", f, 64, csum)
    return bytes(f)


def main(src, dst):
    size = os.path.getsize(src)
    if size % 512:
        sys.exit("Image co kich thuoc khong chia het cho 512 byte")
    if os.path.exists(dst):
        sys.exit("File dich da ton tai: %s" % dst)
    shutil.copyfile(src, dst)
    with open(dst, "ab") as out:
        out.write(vhd_footer(size))
    print("OK %s (%d byte + 512 footer)" % (dst, size))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
