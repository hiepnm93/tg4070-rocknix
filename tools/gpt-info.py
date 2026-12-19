#!/usr/bin/env python3
"""In bảng phân vùng GPT của một image đĩa (chỉ đọc).

Chạy:  python -I gpt-info.py <image.img>
"""
import struct
import sys
import uuid

LBA = 512
EFI_SYSTEM = uuid.UUID("c12a7328-f81f-11d2-ba4b-00a0c93ec93b")
LINUX_FS = uuid.UUID("0fc63daf-8483-4772-8e79-3d69d8477de4")


def read_at(f, off, size):
    f.seek(off)
    return f.read(size)


def main(path):
    with open(path, "rb") as f:
        mbr = read_at(f, 0, 512)
        print("MBR signature:", mbr[510:512].hex(), "(phai la 55aa)")
        print("Kiểu phân vùng GPT:", mbr[450] if len(mbr) > 450 else "?", "(0xee = protective GPT)")

        hdr = read_at(f, LBA, 92)
        sig, rev, hsize = struct.unpack_from("<8sII", hdr, 0)
        print("GPT header:", sig, "rev", hex(rev), "size", hsize)
        cur_lba, bak_lba, first_usable, last_usable = struct.unpack_from("<QQQQ", hdr, 24)
        disk_guid = uuid.UUID(bytes_le=hdr[56:72])
        # offset 72: entries start LBA (8) | 80: so entry (4) | 84: kich thuoc entry (4)
        entries_lba = struct.unpack_from("<Q", hdr, 72)[0]
        n_entries, entry_size = struct.unpack_from("<II", hdr, 80)
        print("DiskGUID:", disk_guid)
        print("Entries:", n_entries, "x", entry_size, "bytes tai LBA", entries_lba)
        print("Usable LBA:", first_usable, "-", last_usable)

        table = read_at(f, entries_lba * LBA, n_entries * entry_size)
        print()
        print("%-3s %-38s %-12s %-13s %-12s %s" % ("#", "Type GUID", "Start", "End", "Size(MB)", "Name"))
        for i in range(n_entries):
            e = table[i * entry_size:(i + 1) * entry_size]
            tguid = uuid.UUID(bytes_le=e[0:16])
            if tguid.int == 0:
                continue
            uguid = uuid.UUID(bytes_le=e[16:32])
            first, last, attrs = struct.unpack_from("<QQQ", e, 32)
            name = e[56:128].decode("utf-16-le").rstrip("\x00")
            size_mb = (last - first + 1) * LBA / 1e6
            kind = {EFI_SYSTEM: "EFI-ESP", LINUX_FS: "Linux-FS"}.get(tguid, "")
            print("%-3d %-38s %-12s %-13d %-12.1f %s %s" % (i + 1, tguid, first, last, size_mb, name, kind))
            print("     unique=%s offset=%d bytes (0x%x)" % (uguid, first * LBA, first * LBA))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
