#!/usr/bin/env python3
"""Fix Wi-Fi cho ROCKNIX trên TrimUI Brick Hammer Pro U (TG4070, SM6450) — chạy trên PC, với thẻ SD cắm qua đầu đọc.

Image ROCKNIX 20261202 cho SM6450 không có file firmware ath10k/WCN3990/hw1.0/board-2.bin nên driver
ath10k_snoc không khởi động được, máy không có wlan0 (chi tiết: README.md, mục "Fix Wi-Fi").

Cách sửa (không đụng vào image, không cần build lại):
  1. chép 2 file firmware (từ thư mục `fw/` cạnh script này) vào thư mục `fw/` ở gốc thẻ
     = phân vùng FAT32 mà Windows nhìn thấy = `/flash` trên máy;
  2. thêm `firmware_class.path=/flash/fw` vào dòng `options` của `loader/entries/rocknix.conf`
     để kernel tìm firmware ở `/flash/fw` TRƯỚC các đường dẫn mặc định.

Chạy:
  python -I -X utf8 apply.py apply  <ổ_thẻ> [--ssh]    áp dụng; --ssh = thêm luôn `ssh` để bật sshd của ROCKNIX
  python -I -X utf8 apply.py status <ổ_thẻ>            xem tình trạng, không ghi gì
  python -I -X utf8 apply.py remove <ổ_thẻ> [--ssh]    gỡ fix (Wi-Fi sẽ hết chạy); --ssh = gỡ luôn `ssh`

Chạy nhiều lần vẫn an toàn (idempotent). Bản gốc của rocknix.conf được giữ ở rocknix.conf.bak.
"""
import hashlib
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
FW_SRC = os.path.join(HERE, "fw")
CONF = os.path.join("loader", "entries", "rocknix.conf")
FW_TOKEN = "firmware_class.path=/flash/fw"
SSH_TOKEN = "ssh"

# đường dẫn (tính từ thư mục fw/) -> (kích thước, sha256). File lấy từ linux-firmware, xem fw/PROVENANCE.md
FILES = {
    os.path.join("ath10k", "WCN3990", "hw1.0", "board-2.bin"): (
        893528, "c49d2f1894de6edc0ab0c8c9a17ca0328703747c49b6e9428f1de501c2c02c1d"),
    os.path.join("ath10k", "WCN3990", "hw1.0", "firmware-5.bin"): (
        60, "fef6539e0127579536bc977be57a90d018b83f2931fedc3a8870fbe38d6c4127"),
}


def die(msg):
    sys.exit("DỪNG: " + msg)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def fw_ok(path, want):
    """None = không có file; True = đúng file; False = có file nhưng khác (size/hash)."""
    if not os.path.isfile(path):
        return None
    return os.path.getsize(path) == want[0] and sha256(path) == want[1]


def flush_volume(root):
    # Windows giữ cache ghi của ổ USB: đẩy hẳn ra thẻ để rút thẻ không mất dữ liệu.
    if os.name == "nt":
        subprocess.run(["powershell.exe", "-NoProfile", "-Command",
                        "Write-VolumeCache -DriveLetter %s" % root[0]], capture_output=True)
    else:
        sync = shutil.which("sync")
        if sync:
            subprocess.run([sync], capture_output=True)


def check_card(root):
    conf = os.path.join(root, CONF)
    if not os.path.isfile(conf):
        die("%s không có %s — không phải phân vùng boot của ROCKNIX (cần gốc của thẻ SD)" % (root, CONF))
    sysdrive = os.environ.get("SystemDrive")
    if os.name == "nt" and sysdrive and os.path.normcase(os.path.abspath(root)) == os.path.normcase(sysdrive + os.sep):
        die("từ chối chạy trên ổ hệ thống")
    return conf


def read_conf(conf):
    """Trả (các dòng, chỉ số dòng options, danh sách token của dòng options)."""
    raw = open(conf, "rb").read().replace(b"\r\n", b"\n")
    lines = raw.decode("utf-8").split("\n")
    found = [i for i, line in enumerate(lines) if line.startswith("options") or line == "options"]
    if len(found) != 1:
        die("mong đúng 1 dòng options trong %s, thấy %d" % (conf, len(found)))
    return lines, found[0], lines[found[0]][len("options"):].split()


def write_conf(conf, lines):
    data = "\n".join(lines)
    if not data.endswith("\n"):
        data += "\n"
    tmp = conf + ".tmp"
    with open(tmp, "wb") as f:
        f.write(data.encode("utf-8"))
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, conf)


def options_line(tokens):
    return "options    " + " ".join(tokens)


def report(root, conf, tokens):
    print("%s:" % conf)
    print("  " + options_line(tokens))
    for tok in (FW_TOKEN, SSH_TOKEN):
        print("  %-2s %s" % ("[x]" if tok in tokens else "[ ]", tok))
    ok_all = True
    for rel, want in FILES.items():
        state = fw_ok(os.path.join(root, "fw", rel), want)
        ok_all = ok_all and state is True
        print("  %-2s fw/%s (%s)" % ("[x]" if state is True else "[ ]", rel.replace(os.sep, "/"),
                                    "đúng" if state is True else "không có" if state is None else "KHÁC hash — không đụng vào"))
    return FW_TOKEN in tokens and ok_all


def do_status(root):
    conf = check_card(root)
    lines, _idx, tokens = read_conf(conf)
    done = report(root, conf, tokens)
    print("=> " + ("Đã fix Wi-Fi." if done else "Chưa fix Wi-Fi."))
    print("   (có hiệu lực với lần boot sau; kiểm trên máy: cat /proc/cmdline; ls /sys/class/net/wlan0)")


def do_apply(root, with_ssh):
    conf = check_card(root)
    for rel, want in FILES.items():  # kiểm tra nguồn trước khi ghi gì
        src = os.path.join(FW_SRC, *rel.split(os.sep))
        if fw_ok(src, want) is not True:
            die("file nguồn %s thiếu hoặc sai hash" % src)

    lines, idx, tokens = read_conf(conf)
    new_tokens = list(tokens)
    for tok in ((FW_TOKEN, SSH_TOKEN) if with_ssh else (FW_TOKEN,)):
        if tok not in new_tokens:
            new_tokens.append(tok)
    conf_changed = new_tokens != tokens

    todo = [rel for rel, want in FILES.items() if fw_ok(os.path.join(root, "fw", rel), want) is not True]
    if not conf_changed and not todo:
        print("Đã có sẵn, không cần sửa gì.")
        report(root, conf, tokens)
        return

    if conf_changed:
        bak = conf + ".bak"
        if not os.path.exists(bak):  # bản .bak đầu tiên luôn là bản gốc của image
            shutil.copyfile(conf, bak)
            print("Đã sao lưu bản gốc ->", bak)
        lines[idx] = options_line(new_tokens)

    for rel in todo:
        dst = os.path.join(root, "fw", rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copyfile(os.path.join(FW_SRC, rel), dst)
        print("Đã ghi fw/%s (%d byte)" % (rel.replace(os.sep, "/"), os.path.getsize(dst)))
    if conf_changed:
        write_conf(conf, lines)
        print("Đã sửa %s:" % CONF)
        print("  cũ: " + options_line(tokens))
        print("  mới: " + options_line(new_tokens))
    flush_volume(root)

    lines, _idx, tokens = read_conf(conf)
    if not report(root, conf, tokens):
        die("kiểm tra lại sau khi ghi thấy chưa đủ — xem các dòng [ ] ở trên")
    print("XONG. Rút thẻ an toàn, cắm vào máy rồi bật nguồn." + (" Đã bật cả sshd." if with_ssh else ""))


def do_remove(root, with_ssh):
    conf = check_card(root)
    lines, idx, tokens = read_conf(conf)
    drop = (FW_TOKEN, SSH_TOKEN) if with_ssh else (FW_TOKEN,)
    new_tokens = [t for t in tokens if t not in drop]
    if new_tokens != tokens:
        lines[idx] = options_line(new_tokens)
        write_conf(conf, lines)
        print("Đã bỏ khỏi %s: %s" % (CONF, " ".join(t for t in tokens if t not in new_tokens)))
    for rel, want in FILES.items():
        path = os.path.join(root, "fw", rel)
        state = fw_ok(path, want)
        if state is None:
            continue
        if state is False:
            print("GIỮ LẠI fw/%s: khác với file của công cụ này" % rel.replace(os.sep, "/"))
            continue
        os.remove(path)
        print("Đã xoá fw/%s" % rel.replace(os.sep, "/"))
    d = os.path.join(root, "fw")
    while os.path.isdir(d):  # dọn các thư mục rỗng còn lại
        try:
            os.rmdir(d)
        except OSError:
            break
        d = os.path.dirname(d)
    flush_volume(root)
    report(root, conf, new_tokens)
    print("Đã gỡ fix. Wi-Fi sẽ hết chạy sau lần boot tới (trừ khi bản ROCKNIX mới hơn đã tự có firmware).")


def main():
    args = [a for a in sys.argv[1:] if a != "--ssh"]
    with_ssh = "--ssh" in sys.argv[1:]
    if len(args) != 2 or args[0] not in ("apply", "status", "remove"):
        sys.exit(__doc__)
    cmd, root = args[0], os.path.normpath(os.path.abspath(args[1]))
    if not os.path.isdir(root):
        die("không thấy thư mục %s" % root)
    {"apply": lambda r: do_apply(r, with_ssh), "status": do_status,
     "remove": lambda r: do_remove(r, with_ssh)}[cmd](root)


if __name__ == "__main__":
    main()
