#!/usr/bin/env python3
"""Kiểm tra một image ABL (ELF) theo đúng logic OpenABL dùng trước khi cập nhật firmware.

Lý do: XBL không quay về slot kia nếu ABL trong slot đang chạy bị hỏng, nên image mới phải
có cấu trúc giống hệt image đang chạy. Cài lại theo Core/AblImage.c (AblImageRead,
AblImageMismatch) của OpenABL v1.3.

Chạy:  python -I -X utf8 abl-check.py <image-dang-chay.elf> <image-moi.elf> [gioi-han-byte]
exit 0 = mọi kiểm tra qua; khác 0 = DỪNG, đừng ghi.
"""
import hashlib
import struct
import sys

MAX_SEGMENTS = 64
PT_NULL = 0
TAG_MAGIC = b"OABLIMG1"
TAG_SIZE = 40
TEXT_MAX = 16
SHA256_SIZE, SHA384_SIZE = 32, 48
MBN_HASH_SHA384 = 3


class Fail(Exception):
    pass


def le16(b, o):
    return struct.unpack_from("<H", b, o)[0]


def le32(b, o):
    return struct.unpack_from("<I", b, o)[0]


def le64(b, o):
    return struct.unpack_from("<Q", b, o)[0]


def read_elf(data):
    size = len(data)
    if size < 52 or data[:4] != b"\x7fELF" or data[5] != 1 or data[4] not in (1, 2):
        raise Fail("not an ELF image")
    is64 = data[4] == 2
    img = {"class": data[4], "machine": le16(data, 18)}
    if is64:
        if size < 64:
            raise Fail("ELF64 quá ngắn")
        img["entry"] = le64(data, 24)
        ph_off, ph_entsize, ph_num = le64(data, 32), le16(data, 54), le16(data, 56)
    else:
        img["entry"] = le32(data, 24)
        ph_off, ph_entsize, ph_num = le32(data, 28), le16(data, 42), le16(data, 44)
    if ph_entsize < (56 if is64 else 32) or ph_num == 0 or ph_num > MAX_SEGMENTS \
            or ph_off > size or ph_entsize * ph_num > size - ph_off:
        raise Fail("program header hỏng")
    end = ph_off + ph_entsize * ph_num
    segs = []
    for i in range(ph_num):
        p = data[ph_off + i * ph_entsize: ph_off + (i + 1) * ph_entsize]
        s_type = le32(p, 0)
        if is64:
            s_flags, s_off, s_size = le32(p, 4), le64(p, 8), le64(p, 32)
        else:
            s_off, s_size, s_flags = le32(p, 4), le32(p, 16), le32(p, 24)
        if s_off > size or s_size > size - s_off:
            raise Fail("segment %d nằm ngoài file" % i)
        end = max(end, s_off + s_size)
        segs.append((s_type, s_flags, s_off, s_size))
    img["size"] = end
    return img, segs


def read_mbn(seg, count):
    length = len(seg)
    if length < 48:
        raise Fail("hash segment quá ngắn")
    out = {"software_id": 0}
    out["mbn_version"] = ver = le32(seg, 4)
    if ver in (3, 5):
        out["digest_size"], at = SHA256_SIZE, 40
    elif ver == 6:
        out["digest_size"], at = SHA384_SIZE, 48 + le32(seg, 40) + le32(seg, 44)
    elif ver == 7:
        if le32(seg, 8) < 24 or length < 64 or le32(seg, 56) != MBN_HASH_SHA384:
            raise Fail("hash segment XBL không đọc được (v7)")
        out["digest_size"] = SHA384_SIZE
        out["software_id"] = le32(seg, 48)
        at = 40 + le32(seg, 8) + le32(seg, 12) + le32(seg, 16)
    else:
        raise Fail("MBN version lạ: %d" % ver)
    if ver == 7:
        out["qcom_sig"], out["qcom_chain"], out["sig"] = le32(seg, 24), le32(seg, 28), le32(seg, 32)
    else:
        if ver != 3:
            out["qcom_sig"], out["qcom_chain"] = le32(seg, 8), le32(seg, 12)
        else:
            out["qcom_sig"] = out["qcom_chain"] = 0
        out["sig"] = le32(seg, 28)
    out["chain"] = le32(seg, 36)
    if le32(seg, 20) != count * out["digest_size"] or at + count * out["digest_size"] > length:
        raise Fail("hash segment XBL không đọc được (bang hash)")
    return out, at


def tag_text(field):
    n = 0
    while n < TEXT_MAX and field[n]:
        if field[n] < 0x21 or field[n] > 0x7E:
            raise Fail("tag hỏng")
        n += 1
    if n == 0 or any(field[n:TEXT_MAX]):
        raise Fail("tag hỏng")
    return field[:n].decode("ascii")


def read_tag(data, size):
    found = None
    for at in range(0, size - len(TAG_MAGIC) + 1):
        if data[at:at + len(TAG_MAGIC)] == TAG_MAGIC:
            if found is not None or at + TAG_SIZE > size:
                raise Fail("tag hỏng")
            found = at
    if found is None:
        return "", ""
    base = found + len(TAG_MAGIC)
    return tag_text(data[base:base + TEXT_MAX]), tag_text(data[base + TEXT_MAX:base + 2 * TEXT_MAX])


def abl_image_read(data):
    img, segs = read_elf(data)
    hash_idx = None
    for i, (s_type, s_flags, _, _) in enumerate(segs):
        if s_type == PT_NULL and ((s_flags >> 24) & 7) == 2:
            if hash_idx is not None:
                raise Fail("nhiều hơn một hash segment")
            hash_idx = i
    if hash_idx is None:
        raise Fail("không có hash segment")
    seg = data[segs[hash_idx][2]: segs[hash_idx][2] + segs[hash_idx][3]]
    mbn, table_at = read_mbn(seg, len(segs))
    img.update(mbn)
    table = seg[table_at:]
    dsz = mbn["digest_size"]
    for i, (_, _, s_off, s_size) in enumerate(segs):
        want = table[i * dsz:(i + 1) * dsz]
        if i == hash_idx or s_size == 0:
            good = not any(want)
        else:
            h = hashlib.sha384() if dsz == SHA384_SIZE else hashlib.sha256()
            h.update(data[s_off:s_off + s_size])
            good = (h.digest() == want)
        if not good:
            raise Fail("digest segment %d KHÔNG khớp" % i)
    img["tag_chipset"], img["tag_version"] = read_tag(data, img["size"])
    return img, segs


def mismatch(cur, new):
    if new["class"] != cur["class"] or new["machine"] != cur["machine"]:
        return "ELF class or machine"
    if new["mbn_version"] != cur["mbn_version"] or new["digest_size"] != cur["digest_size"]:
        return "MBN version"
    if new["software_id"] != cur["software_id"]:
        return "software id"
    if (new["qcom_sig"] != 0) != (cur["qcom_sig"] != 0) or (new["qcom_chain"] != 0) != (cur["qcom_chain"] != 0):
        return "Qualcomm signature"
    if new["sig"] != cur["sig"] or (new["chain"] != 0) != (cur["chain"] != 0):
        return "signature"
    return None


def show(name, img, segs):
    print("  %-8s class=%d machine=%d entry=0x%x size=%d MBN=v%d digest=%dB sw_id=0x%x "
          "qcom_sig=%d qcom_chain=%d sig=%d chain=%d tag=%s/%s segments=%d"
          % (name, img["class"], img["machine"], img["entry"], img["size"], img["mbn_version"],
             img["digest_size"], img["software_id"], img["qcom_sig"], img["qcom_chain"],
             img["sig"], img["chain"], img["tag_chipset"] or "-", img["tag_version"] or "-",
             len(segs)))


def main(cur_path, new_path, limit=None):
    ok = True
    cur = open(cur_path, "rb").read()
    new = open(new_path, "rb").read()
    print("Đang chạy : %s (%d byte) sha256=%s" % (cur_path, len(cur), hashlib.sha256(cur).hexdigest()))
    print("Mới       : %s (%d byte) sha256=%s" % (new_path, len(new), hashlib.sha256(new).hexdigest()))
    try:
        ic, sc = abl_image_read(cur)
        print("- image đang chạy: đọc OK, digest các segment khớp")
        show("current", ic, sc)
    except Fail as e:
        print("- image đang chạy KHÔNG đọc được: %s" % e)
        return 2
    try:
        inw, sn = abl_image_read(new)
        print("- image mới: đọc OK, digest các segment khớp")
        show("new", inw, sn)
    except Fail as e:
        print("- image mới KHÔNG qua kiểm tra: %s" % e)
        return 3
    why = mismatch(ic, inw)
    if why:
        print("- KHÔNG KHỚP với image đang chạy: %s -> XBL sẽ không nạp nó cùng cách. DỪNG." % why)
        return 4
    print("- Khớp image đang chạy về mọi trường XBL quan tâm (class/machine, MBN, software id, chữ ký)")
    if limit is not None and inw["size"] > limit:
        print("- Image mới (%d byte) VƯỢT quá partition abl (%d byte). DỪNG." % (inw["size"], limit))
        return 5
    if limit is not None:
        print("- Vừa partition abl: %d / %d byte" % (inw["size"], limit))
    print("KẾT QUẢ: image mới qua hết kiểm tra mà OpenABL tự cập nhật cũng đòi.")
    return 0 if ok else 1


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) == 4 else None))
