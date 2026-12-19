#!/usr/bin/env python3
"""Soi gói OTA A/B (.zip chứa payload.bin) mà KHÔNG tải cả file: dùng HTTP Range.

In ra: danh sách file trong zip, nội dung META-INF/com/android/metadata, và
danh sách partition trong manifest của payload.bin (kèm size + hash).

Chạy:  python -I ota-peek.py <url-to-ota.zip>
"""
import struct
import sys
import urllib.request


def http_get(url, first=None, last=None, head=False):
    headers = {"User-Agent": "curl/8"}
    if head:
        req = urllib.request.Request(url, method="HEAD", headers=headers)
    else:
        if first is not None:
            headers["Range"] = "bytes=%d-%d" % (first, last)
        req = urllib.request.Request(url, headers=headers)
    return urllib.request.urlopen(req, timeout=90)


def read_varint(buf, i):
    shift = 0
    val = 0
    while True:
        b = buf[i]
        i += 1
        val |= (b & 0x7F) << shift
        if not b & 0x80:
            return val, i
        shift += 7


def parse_pb(buf):
    """Trả về list (field_number, wire_type, value). value: int (varint) hoặc bytes."""
    out = []
    i = 0
    n = len(buf)
    while i < n:
        key, i = read_varint(buf, i)
        fnum, wt = key >> 3, key & 7
        if wt == 0:
            val, i = read_varint(buf, i)
        elif wt == 2:
            ln, i = read_varint(buf, i)
            val = buf[i:i + ln]
            i += ln
        elif wt == 5:
            val = buf[i:i + 4]
            i += 4
        elif wt == 1:
            val = buf[i:i + 8]
            i += 8
        else:
            raise ValueError("wire type %d tai %d" % (wt, i))
        out.append((fnum, wt, val))
    return out


def main(url):
    r = http_get(url, head=True)
    final = r.geturl()
    size = int(r.headers["Content-Length"])
    print("Host:", final.split("/")[2], "| size:", size)

    tail = http_get(final, size - 65536, size - 1).read()
    i = tail.rfind(b"PK\x05\x06")
    if i < 0:
        sys.exit("Khong thay EOCD (zip co the dung zip64 o dau khac)")
    _, _, _, _, n_total, cd_size, cd_off, _ = struct.unpack("<IHHHHIIH", tail[i:i + 22])
    if cd_off == 0xFFFFFFFF:
        j = tail.rfind(b"PK\x06\x06")
        cd_size, cd_off = struct.unpack_from("<QQ", tail, j + 40)
        print("zip64")
    cd = http_get(final, cd_off, cd_off + cd_size - 1).read()
    print("Entries:", n_total)
    entries = {}
    p = 0
    while p < len(cd) and cd[p:p + 4] == b"PK\x01\x02":
        (_, _, _, _, meth, _, _, _, csz, usz, nlen, elen, clen, _, _, _, off) = struct.unpack_from("<IHHHHHHIIIHHHHHII", cd, p)
        name = cd[p + 46:p + 46 + nlen].decode("utf-8", "replace")
        extra = cd[p + 46 + nlen:p + 46 + nlen + elen]
        q = 0
        while q + 4 <= len(extra):
            hid, hsz = struct.unpack_from("<HH", extra, q)
            if hid == 1:
                vals = struct.unpack_from("<" + "Q" * (hsz // 8), extra, q + 4)
                k = 0
                if usz == 0xFFFFFFFF:
                    usz = vals[k]
                    k += 1
                if csz == 0xFFFFFFFF:
                    csz = vals[k]
                    k += 1
                if off == 0xFFFFFFFF:
                    off = vals[k]
            q += 4 + hsz
        entries[name] = (meth, csz, usz, off)
        print("  %-50s %12d bytes  method=%d" % (name, usz, meth))
        p += 46 + nlen + elen + clen

    # doc file nho luu khong nen (method 0) hoac deflate (method 8)
    def read_entry(name):
        meth, csz, usz, off = entries[name]
        hdr = http_get(final, off, off + 29).read()
        nlen, elen = struct.unpack_from("<HH", hdr, 26)
        start = off + 30 + nlen + elen
        data = http_get(final, start, start + csz - 1).read()
        if meth == 8:
            import zlib
            data = zlib.decompress(data, -15)
        return data

    if "META-INF/com/android/metadata" in entries:
        print("\n--- META-INF/com/android/metadata ---")
        print(read_entry("META-INF/com/android/metadata").decode("utf-8", "replace"))

    if "payload_properties.txt" in entries:
        print("--- payload_properties.txt ---")
        print(read_entry("payload_properties.txt").decode("utf-8", "replace"))

    if "payload.bin" in entries:
        meth, csz, usz, off = entries["payload.bin"]
        hdr = http_get(final, off, off + 29).read()
        nlen, elen = struct.unpack_from("<HH", hdr, 26)
        start = off + 30 + nlen + elen
        head = http_get(final, start, start + 24 + 262144 - 1).read()
        magic, version, manifest_size, sig_size = struct.unpack_from(">4sQQI", head, 0)
        print("\n--- payload.bin ---")
        print("magic", magic, "| version", version, "| manifest_size", manifest_size, "| sig_size", sig_size)
        manifest = head[24:24 + manifest_size]
        block = 4096
        for fnum, wt, val in parse_pb(manifest):
            if fnum == 14 and wt == 0:  # block_size (optional)
                block = val
        print("block_size:", block)
        data_off = 24 + manifest_size + sig_size
        print("%-28s %-10s %-34s %s" % ("partition", "size(MB)", "sha256(new)", "offset in payload.bin"))
        for fnum, wt, val in parse_pb(manifest):
            if fnum != 13:
                continue
            name = ""
            psize = phash = ""
            poff = 0
            dop = dops = 0
            for f, w, v in parse_pb(val):
                if f == 1 and w == 2:
                    name = v.decode()
                elif f == 7 and w == 2:
                    for f2, w2, v2 in parse_pb(v):
                        if f2 == 1:
                            psize = v2
                        elif f2 == 2:
                            phash = v2.hex()
                        elif f2 == 3:
                            poff = v2
                elif f == 8 and w == 0:
                    dop = v
                elif f == 9 and w == 0:
                    dops = v
            kind = "FULL" if psize else "DELTA"
            print("%-28s %-10s %-34s data_off=%d ops=%d  (delta ops=%d)" % (
                name, ("%.1f" % (psize / 1e6)) if psize else "-", phash, poff, dops, dop))
        print("\nGhi chu: data_off la offset (theo block %d) tinh tu dau phan data cua payload.bin (sau manifest+signature)." % block)
        print("Partition FULL co the cat thang ra khoi payload.bin; DELTA thi khong.")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
