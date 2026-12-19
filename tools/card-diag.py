#!/usr/bin/env python3
"""Cài / gỡ bộ hook chẩn đoán ROCKNIX trên thẻ SD, qua phân vùng FAT32 mà Windows nhìn thấy.

Lần trước dùng `systemd.run=` trên dòng lệnh kernel KHÔNG chạy được: gói systemd của ROCKNIX xoá
systemd-run-generator, và `/flash` được mount chỉ đọc. Bộ hook mới dùng chính móc nối của initramfs
ROCKNIX (xem `mount_flash()` trong projects/ROCKNIX/packages/sysutils/busybox/scripts/init):
  post-flash.sh        initramfs nạp file này ngay sau khi mount /flash
   └ diag-hook.sh      mount tạm phần vùng ext4 "STORAGE", cài autostart-sdcard.sh thành
                       /storage/.config/autostart/zz-sdcard-hook.sh, thêm khóa SSH công khai của PC
                       vào /storage/.ssh/authorized_keys; ghi nhật ký ra diag-hook.log
  autostart-sdcard.sh  ROCKNIX chạy với quyền root sau autostart: chạy /flash/boot-hook.sh (nếu có) ở nền
  boot-hook.sh         lần này: chạy diag.sh
  diag.sh              thu thập + thử phục hồi USB/Wi-Fi (chỉ trong bộ nhớ), ghi rocknix-diag.txt

Ngoài ra thêm vào dòng options của loader/entries/rocknix.conf:
  firmware_class.path=/flash/fw   kernel tìm firmware ở thư mục `fw` trên thẻ (FAT32 = /flash) TRƯỚC các
                                  đường dẫn mặc định -> bổ sung file firmware mà image ROCKNIX thiếu
                                  (Wi-Fi WCN3990: ath10k/WCN3990/hw1.0/board-2.bin + firmware-5.bin).
  ssh                             sshd của ROCKNIX chỉ start khi có từ này trên dòng lệnh kernel
                                  (ConditionKernelCommandLine=|ssh).

Chạy:
  python -I -X utf8 card-diag.py install <ổ:>
  python -I -X utf8 card-diag.py pull   <ổ:>    kéo rocknix-diag.txt + diag-hook.log về card-backup, in tóm tắt
  python -I -X utf8 card-diag.py clean  <ổ:>    gỡ hook chẩn đoán, GIỮ fw/ + 2 tham số mục boot (Wi-Fi + ssh vẫn chạy)
  python -I -X utf8 card-diag.py remove <ổ:>    gỡ tất cả (hook, fw/, trả rocknix.conf gốc: Wi-Fi hết chạy, sshd không start)
"""
import hashlib
import os
import re
import shutil
import subprocess
import sys
import time

CONF = r"loader\entries\rocknix.conf"
TOOLS = os.path.dirname(os.path.abspath(__file__))
BACKUP_DIR = os.environ.get("TG4070_BACKUP_DIR", r"D:\Downloads\rocknix-tg4070\card-backup")
CONF_BAK = os.path.join(BACKUP_DIR, "rocknix.conf.orig")
PUBKEY = os.environ.get("TG4070_PUBKEY", os.path.join(os.path.expanduser("~"), ".ssh", "id_ed25519.pub"))

# tên trên thẻ -> file nguồn cạnh công cụ này
CARD_FILES = {
    "post-flash.sh": os.path.join(TOOLS, "card", "post-flash.sh"),
    "diag-hook.sh": os.path.join(TOOLS, "card", "diag-hook.sh"),
    "autostart-sdcard.sh": os.path.join(TOOLS, "card", "autostart-sdcard.sh"),
    "boot-hook.sh": os.path.join(TOOLS, "card", "boot-hook.sh"),
    "diag.sh": os.path.join(TOOLS, "rocknix-diag.sh"),
}
OUTPUTS = ("rocknix-diag.txt", "diag-hook.log")
# tham so cu da bo: "systemd.run=" (khong chay tren ROCKNIX); "firmware_class.path=" duoc ghi lai tu moi lan
OLD_TOKENS = ("systemd.run=", "firmware_class.path=")
# tham so them vao dong options cua muc boot:
#   firmware_class.path=/flash/fw  -> kernel tim firmware o thu muc fw tren the SD truoc tien (phan vung FAT32 = /flash).
#                                     Dung de bo sung file firmware ROCKNIX thieu (Wi-Fi WCN3990 board-2.bin), vi / la squashfs chi doc.
#   ssh                             -> sshd cua ROCKNIX chi start khi co tu nay tren dong lenh kernel.
EXTRA_TOKENS = ("firmware_class.path=/flash/fw", "ssh")

# firmware Wi-Fi cho WCN3990 lay tu linux-firmware (ath10k/WCN3990/hw1.0), chep vao the o thu muc "fw".
# Chi can fix Wi-Fi (khong can chan doan) thi dung wifi-fix/apply.py hoac wifi-fix/on-device.sh.
# firmware nam trong repo: wifi-fix/fw (cung goc voi thu muc tools/)
FW_SRC = os.path.join(TOOLS, "..", "wifi-fix", "fw")
FW_DST = "fw"
FW_SHA256 = {
    # linux-firmware (gitlab.com/kernel-firmware/linux-firmware, main), tai ngay 2026-12-19
    "board-2.bin": "c49d2f1894de6edc0ab0c8c9a17ca0328703747c49b6e9428f1de501c2c02c1d",
    "firmware-5.bin": "fef6539e0127579536bc977be57a90d018b83f2931fedc3a8870fbe38d6c4127",
}


def die(msg):
    print("DỪNG: " + msg)
    sys.exit(1)


def read_lf(path):
    """Đọc file nguồn của công cụ; bắt buộc chỉ dùng LF (script chạy trên Linux)."""
    data = open(path, "rb").read()
    if b"\r" in data:
        die("%s có ký tự CR — sửa file nguồn về LF rồi chạy lại" % path)
    return data


def write_lf(path, data):
    with open(path, "wb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())


def flush_volume(root):
    # Windows cache ghi của ổ USB: đẩy hẳn ra thẻ để rút thẻ không mất dữ liệu.
    subprocess.run(["powershell.exe", "-NoProfile", "-Command",
                    "Write-VolumeCache -DriveLetter %s" % root[0]], capture_output=True)


def check_card(root):
    if not os.path.isdir(os.path.join(root, "loader", "entries")):
        die("%s không có thư mục loader\\entries — không phải phân vùng boot của ROCKNIX" % root)
    if not os.path.isfile(os.path.join(root, CONF)):
        die("không thấy %s trên thẻ" % CONF)


def options_line(tokens):
    return "options    " + " ".join(tokens)


def conf_tokens(data):
    """Trả (các dòng, token của dòng options). Chỉ nhận đúng một dòng options."""
    lines = data.decode("utf-8").replace("\r\n", "\n").split("\n")
    found = [i for i, line in enumerate(lines) if line.startswith("options")]
    if len(found) != 1:
        die("mong đúng 1 dòng options trong rocknix.conf, thấy %d" % len(found))
    return lines, found[0], lines[found[0]][len("options"):].split()


def read_pubkey():
    if not os.path.isfile(PUBKEY):
        die("không thấy khóa công khai %s" % PUBKEY)
    key = open(PUBKEY, encoding="utf-8").read().strip()
    if "\n" in key or "'" in key or not re.fullmatch(
            r"(ssh|ecdsa|sk)-[A-Za-z0-9@.\-]+ [A-Za-z0-9+/=]+( [^\x00-\x1f]*)?", key):
        die("khóa công khai có dạng lạ — kiểm tra tay %s" % PUBKEY)
    return key


def pull_outputs(root, verbose=True):
    got = []
    for name in OUTPUTS:
        p = os.path.join(root, name)
        if not os.path.isfile(p):
            continue
        os.makedirs(BACKUP_DIR, exist_ok=True)
        dst = os.path.join(BACKUP_DIR, "%s-%s" % (name.replace(".txt", "").replace(".log", ""),
                                                  time.strftime("%Y%m%d-%H%M%S")))
        shutil.copyfile(p, dst + os.path.splitext(name)[1])
        got.append(dst + os.path.splitext(name)[1])
        if verbose:
            summarize(dst + os.path.splitext(name)[1])
    return got


def summarize(path):
    data = open(path, "rb").read().decode("utf-8", "replace")
    print("\n===== %s (%d dòng) =====" % (path, data.count("\n")))
    name = os.path.basename(path)
    if "diag-hook" in name:
        print(data.rstrip()[-6000:])
        return
    keep = re.compile(r"^(\[MARK|\[flush|=====|################|NODE |UDC=|\s+gadget |\s+role |\s+wlan|--- \$|rc=|rc |so AP|state moi|da |LOI|ERROR|Error|error|fail|Fail|loi:)")
    shown = 0
    for line in data.splitlines():
        if keep.search(line):
            print(line[:200])
            shown += 1
            if shown >= 160:
                print("... (còn nữa, xem toàn bộ trong file)")
                break


def copy_firmware(root):
    """Chep firmware Wi-Fi (FW_SRC/ath10k/...) vao thu muc `fw` tren the, kiem tra sha256 tung file."""
    base = os.path.join(FW_SRC, "ath10k")
    if not os.path.isdir(base):
        die("khong thay %s — dung con khong?" % base)
    n = 0
    for dirpath, _, files in os.walk(base):
        rel = os.path.relpath(dirpath, FW_SRC)
        os.makedirs(os.path.join(root, FW_DST, rel), exist_ok=True)
        for name in files:
            src = os.path.join(dirpath, name)
            data = open(src, "rb").read()
            want = FW_SHA256.get(name)
            if want and hashlib.sha256(data).hexdigest() != want:
                die("%s khac sha256 da kiem tra (%s)" % (src, want[:12]))
            if not want:
                die("%s chua co sha256 danh dau — kiem tra tay truoc khi dua len the" % name)
            write_lf(os.path.join(root, FW_DST, rel, name), data)
            print("Đã ghi %-44s %7d byte (sha256 khớp)" % (os.path.join(FW_DST, rel, name), len(data)))
            n += 1
    if n != len(FW_SHA256):
        die("mong %d file firmware, đã ghi %d" % (len(FW_SHA256), n))


def do_install(root):
    check_card(root)
    key = read_pubkey()
    os.makedirs(BACKUP_DIR, exist_ok=True)
    if not os.path.exists(CONF_BAK):
        lines, idx, toks = conf_tokens(open(os.path.join(root, CONF), "rb").read())
        if any(t.startswith(OLD_TOKENS) for t in toks):
            die("conf trên thẻ có tham số cũ %s mà chưa có bản sao lưu gốc trên PC — kiểm tra tay" % (OLD_TOKENS,))
        shutil.copyfile(os.path.join(root, CONF), CONF_BAK)
        print("Đã sao lưu rocknix.conf gốc về", CONF_BAK)
    lines, idx, toks = conf_tokens(open(CONF_BAK, "rb").read())
    toks = [t for t in toks if not t.startswith(OLD_TOKENS) and t not in EXTRA_TOKENS] + list(EXTRA_TOKENS)
    lines[idx] = options_line(toks)

    hook = read_lf(CARD_FILES["diag-hook.sh"])
    if hook.count(b"__SSH_PUBKEY__") != 1:
        die("diag-hook.sh phải đúng có 1 chỗ __SSH_PUBKEY__")
    for name, src in CARD_FILES.items():
        data = hook.replace(b"__SSH_PUBKEY__", key.encode("utf-8")) if name == "diag-hook.sh" else read_lf(src)
        if name != "post-flash.sh" and not data.startswith(b"#!/bin/sh"):
            die("%s thiếu shebang" % name)
        write_lf(os.path.join(root, name), data)
        print("Đã ghi %-20s %5d byte" % (name, len(data)))
    copy_firmware(root)
    write_lf(os.path.join(root, CONF), "\n".join(lines).encode("utf-8"))
    for name in OUTPUTS:  # ket qua cu da keo ve PC roi (card-backup) -> xoá de khong nham lan
        p = os.path.join(root, name)
        if os.path.exists(p):
            os.remove(p)
            print("Đã xoá kết quả cũ trên thẻ:", name)
    flush_volume(root)
    print("--- %s bây giờ ---" % CONF)
    print("\n".join(lines))
    missing = [n for n in list(CARD_FILES) + [CONF, FW_DST] if not os.path.exists(os.path.join(root, n))]
    if missing:
        die("thiếu file trên thẻ sau khi ghi: %s" % missing)
    print("XONG. Thẻ đã có bộ hook, firmware Wi-Fi ở thư mục %s, và tham số 'ssh'." % FW_DST)


def do_pull(root):
    check_card(root)
    got = pull_outputs(root)
    if not got:
        print("Chưa có kết quả nào trên thẻ (thiếu cả %s): máy chưa boot với thẻ này," % ", ".join(OUTPUTS))
        print("hoặc initramfs đã không chạy hook.")


def do_clean(root):
    """Go bo hook chan doan nhung GIU firmware Wi-Fi (fw/) va tham so muc boot -> Wi-Fi + ssh van chay."""
    check_card(root)
    got = pull_outputs(root, verbose=False)
    print("Đã kéo kết quả về PC:" if got else "Không có kết quả nào trên thẻ để kéo.", *got, sep="\n  " if got else " ")
    for name in list(CARD_FILES) + list(OUTPUTS):
        p = os.path.join(root, name)
        if os.path.exists(p):
            os.remove(p)
            print("Đã xoá", name)
    flush_volume(root)
    print("GIỮ LẠI: thư mục %s (firmware Wi-Fi) và 2 tham số trong rocknix.conf: %s" % (FW_DST, ", ".join(EXTRA_TOKENS)))
    print("(bỏ 2 tham số này + fw/ thì Wi-Fi hết hoạt động, sshd không start)")
    print("Trên ext4 của máy: rm -f /storage/.config/autostart/zz-sdcard-hook.sh (vô hại nếu để lại)")


def do_remove(root):
    check_card(root)
    got = pull_outputs(root, verbose=False)
    print("Đã kéo kết quả về PC:" if got else "Không có kết quả nào trên thẻ để kéo.", *got, sep="\n  " if got else " ")
    if os.path.exists(CONF_BAK):
        write_lf(os.path.join(root, CONF), open(CONF_BAK, "rb").read().replace(b"\r\n", b"\n"))
        print("Đã trả rocknix.conf gốc (bỏ từ khóa 'ssh')")
    else:
        die("không có bản sao lưu %s — không tự sửa conf" % CONF_BAK)
    for name in list(CARD_FILES) + list(OUTPUTS):
        p = os.path.join(root, name)
        if os.path.exists(p):
            os.remove(p)
            print("Đã xoá", name)
    fw = os.path.join(root, FW_DST)
    if os.path.isdir(fw):
        shutil.rmtree(fw)
        print("Đã xoá thư mục", FW_DST)
    flush_volume(root)
    print("Trên ext4 của máy còn /storage/.config/autostart/zz-sdcard-hook.sh: vô hại khi thẻ không có")
    print("boot-hook.sh; muốn xoá hẳn thì qua SSH: rm -f /storage/.config/autostart/zz-sdcard-hook.sh")


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    cmd, root = sys.argv[1], sys.argv[2].rstrip("\\/")
    if cmd not in ("install", "pull", "clean", "remove"):
        sys.exit(__doc__)
    {"install": do_install, "pull": do_pull, "clean": do_clean, "remove": do_remove}[cmd](root)


if __name__ == "__main__":
    main()
