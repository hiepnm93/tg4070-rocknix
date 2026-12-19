#!/usr/bin/env python3
"""Cắt một partition FULL khỏi gói OTA A/B (payload.bin) mà KHÔNG tải cả gói: dùng HTTP Range.

Hỗ trợ op REPLACE (0), REPLACE_BZ (1) và REPLACE_XZ (8). Kiểm tra SHA-256 với new_partition_info.hash
trong manifest trước khi ghi ra file.

Chạy:  python -I ota-extract-part.py <url-to-ota.zip> <partition> <out-file>
Ví dụ: python -I ota-extract-part.py https://.../trimui_tg4070_full_20261207.105831.zip abl abl_stock.elf
"""
import bz2
import hashlib
import lzma
import struct
import sys
import urllib.request

HDR = 24  # magic(4) + version(8) + manifest_size(8) + sig_size(4)


def http_get(url, first=None, last=None, head=False):
    headers = {"User-Agent": "curl/8"}
    if head:
        req = urllib.request.Request(url, method="HEAD", headers=headers)
    else:
        if first is not None:
            headers["Range"] = "bytes=%d-%d" % (first, last)
        req = urllib.request.Request(url, headers=headers)
    return urllib.request.urlopen(req, timeout=120)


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
            raise ValueError("wire type %d" % wt)
        out.append((fnum, wt, val))
    return out


def zip_entries(final, size):
    tail = http_get(final, size - 65536, size - 1).read()
    i = tail.rfind(b"PK\x05\x06")
    if i < 0:
        raise SystemExit("Khong thay EOCD")
    _, _, _, _, _, cd_size, cd_off, _ = struct.unpack("<IHHHHIIH", tail[i:i + 22])
    cd = http_get(final, cd_off, cd_off + cd_size - 1).read()
    entries = {}
    p = 0
    while p < len(cd) and cd[p:p + 4] == b"PK\x01\x02":
        (_, _, _, _, meth, _, _, _, csz, usz, nlen, elen, clen, _, _, _, off) = struct.unpack_from(
            "<IHHHHHHIIIHHHHHII", cd, p)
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
        p += 46 + nlen + elen + clen
    return entries


def main(url, part, out):
    r = http_get(url, head=True)
    final = r.geturl()
    size = int(r.headers["Content-Length"])
    entries = zip_entries(final, size)
    meth, csz, usz, off = entries["payload.bin"]
    hdr = http_get(final, off, off + 29).read()
    nlen, elen = struct.unpack_from("<HH", hdr, 26)
    payload_start = off + 30 + nlen + elen
    head = http_get(final, payload_start, payload_start + HDR + 262144 - 1).read()
    magic, version, manifest_size, sig_size = struct.unpack_from(">4sQQI", head, 0)
    assert magic == b"CrAU", magic
    manifest = head[HDR:HDR + manifest_size]
    data_base = payload_start + HDR + manifest_size + sig_size

    block = None
    target = None
    for fnum, wt, val in parse_pb(manifest):
        if fnum == 15 and wt == 0:
            block = val
        if fnum == 13 and wt == 2:
            for f, w, v in parse_pb(val):
                if f == 1 and w == 2 and v.decode() == part:
                    target = val
    if target is None:
        raise SystemExit("Khong co partition '%s' trong payload" % part)
    if block is None:
        block = 4096
    print("payload.bin @%d | manifest %d bytes | sig %d | block_size %d" % (payload_start, manifest_size, sig_size, block))

    name = None
    new_size = new_hash = None
    ops = []
    for f, w, v in parse_pb(target):
        if f == 1 and w == 2:
            name = v.decode()
        elif f == 7 and w == 2:
            for f2, w2, v2 in parse_pb(v):
                if f2 == 1:
                    new_size = v2
                elif f2 == 2:
                    new_hash = v2
        elif f == 8 and w == 2:  # repeated InstallOperation operations = 8
            ops.append(v)
    print("partition:", name, "| new size:", new_size, "| sha256:", new_hash.hex(), "| ops:", len(ops))

    out_buf = bytearray()
    max_fetch = 8 * 1024 * 1024
    for idx, op in enumerate(ops):
        otype = data_off = data_len = None
        for f, w, v in parse_pb(op):
            if f == 1 and w == 0:
                otype = v
            elif f == 2 and w == 0:
                data_off = v
            elif f == 3 and w == 0:
                data_len = v
        if otype not in (0, 1, 8):
            raise SystemExit("Op #%d la kieu %d (ho tro: 0=REPLACE, 1=REPLACE_BZ, 8=REPLACE_XZ)" % (idx, otype))
        if data_len > max_fetch:
            raise SystemExit("Op #%d dai %d byte (> %d) - dung payload-dumper cho partition lon" % (idx, data_len, max_fetch))
        a = data_base + data_off
        chunk = http_get(final, a, a + data_len - 1).read()
        if len(chunk) != data_len:
            raise SystemExit("Doc thieu data op #%d" % idx)
        if otype == 1:
            chunk = bz2.decompress(chunk)
        elif otype == 8:
            chunk = lzma.decompress(chunk, format=lzma.FORMAT_XZ)
        out_buf += chunk
        print("  op #%d type=%d data_off=%d len=%d -> tong %d byte" % (idx, otype, data_off, data_len, len(out_buf)))

    got = hashlib.sha256(out_buf).hexdigest()
    ok = (got == new_hash.hex()) and (len(out_buf) == new_size)
    print("Ket qua: size %d (ky vong %d) | sha256 %s | %s" % (len(out_buf), new_size, got, "KHOP" if ok else "KHONG KHOP"))
    if not ok:
        raise SystemExit("Bo qua, khong ghi file vi hash/size khong khop")
    with open(out, "wb") as fh:
        fh.write(out_buf)
    print("Da ghi:", out)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2], sys.argv[3])
