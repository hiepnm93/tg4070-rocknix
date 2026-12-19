#!/usr/bin/env python3
"""Chép game (ROM) từ Android sang ROCKNIX QUA PC, trên TrimUI TG4070.

Vì sao phải qua PC: partition dữ liệu Android bị mã hóa (ROCKNIX không đọc được), còn partition game của
ROCKNIX là ext4 (Android không thấy). Nên làm 2 bước, mỗi bước chạy khi máy đang ở hệ tương ứng:
  BƯỚC A (máy đang chạy Android, cắm cáp USB vào PC):   android -> D:\\roms-tg4070\\roms\\<hệ ROCKNIX>
  BƯỚC B (máy đang chạy ROCKNIX):                        D:\\roms-tg4070 -> /storage/roms/<hệ> trên máy

Tên thư mục hệ máy bên Android (/sdcard/Roms/MD, FC, ...) được đổi sang tên EmulationStation của ROCKNIX
(megadrive, nes, ...) theo bảng MAP ở dưới. Thư mục không biết map thì để vào staging/_unmapped/<tên>
và chỉ chép khi gọi pull với --all. Chạy `map ten=tên_thư_mục` để thêm map riêng (lưu ở map.json).

Chạy (trong cửa sổ thường, không cần admin):
  python -I -X utf8 roms-copy.py scan                      Android: liệt kê thư mục game, dung lượng, tên map
  python -I -X utf8 roms-copy.py pull [--only MD,FC] [--all] [--dry-run]
                                                          BƯỚC A: Android -> PC (chạy lại để tiếp tục nếu ngắt)
  python -I -X utf8 roms-copy.py status                   những gì đã nằm trên PC
  python -I -X utf8 roms-copy.py push [--target usb|lan] [--ip IP] [--only nes,gb] [--dry-run]
                                                          BƯỚC B: PC -> ROCKNIX (không ghi đè file đã có trên máy)
  python -I -X utf8 roms-copy.py verify [--target ...]    đối chiếu file/size giữa PC và máy
  python -I -X utf8 roms-copy.py map <tên Android>=<thư mục ROCKNIX>
  python -I -X utf8 roms-copy.py clean                    xoá D:\\roms-tg4070\\roms (phải gõ YES)

Sau bước B: trong EmulationStation chọn "Update Gamelists" (hoặc khởi động lại giao diện) để thấy game.
"""
import json
import os
import shutil
import subprocess
import sys
import time

# Duong dan cong cu + thu muc staging: ghi de bang bien moi truong TG4070_ADB, TG4070_SSH, TG4070_TAR, TG4070_STAGING.
ADB = os.environ.get("TG4070_ADB", os.path.join(os.path.expanduser("~"), "platform-tools", "adb.exe"))
SSH = os.environ.get("TG4070_SSH", r"C:\Windows\System32\OpenSSH\ssh.exe")
TAR = os.environ.get("TG4070_TAR", r"C:\Program Files\Git\usr\bin\tar.exe")
STAGING = os.environ.get("TG4070_STAGING", r"D:\roms-tg4070")
ANDROID_ROMS = "/sdcard/Roms"
USB_IP, USB_SRC = "169.254.170.2", "169.254.170.1"   # gadget NCM cua ROCKNIX (may, PC)
# IP LAN cua may game do DHCP cap, doi theo mang: truyen --ip <IP> hoac dat bien moi truong TG4070_IP.
LAN_IP = os.environ.get("TG4070_IP", "")
REMOTE_ROOT = "/storage/roms"
UNMAPPED = "_unmapped"

# tên thư mục Android (viết hoa) -> thư mục /storage/roms/... của ROCKNIX (tên hệ máy trong es_systems.cfg)
MAP = {
    "FC": "nes", "NES": "nes", "FAMICOM": "nes", "FDS": "fds",
    "SFC": "snes", "SNES": "snes", "SF": "snes", "BS": "satellaview", "SUFAMI": "sufami",
    "MD": "megadrive", "MEGADRIVE": "megadrive", "GEN": "genesis", "GENESIS": "genesis", "MEGADRIVE-JP": "megadrive-japan",
    "MCD": "megacd", "MEGACD": "megacd", "SEGACD": "segacd", "SCD": "segacd", "32X": "sega32x",
    "SMS": "mastersystem", "MASTERSYSTEM": "mastersystem", "MARK3": "mastersystem", "GG": "gamegear", "GAMEGEAR": "gamegear",
    "SG": "sg-1000", "SG1000": "sg-1000",
    "GB": "gb", "GBC": "gbc", "GBA": "gba",
    "N64": "n64", "N64DD": "n64dd", "NDS": "nds", "DSI": "ndsiware", "3DS": "3ds",
    "PS": "psx", "PS1": "psx", "PSX": "psx",
    "PSP": "psp", "PSPMINIS": "pspminis", "PS2": "ps2", "PS3": "ps3", "PSVITA": "psvita",
    "DC": "dreamcast", "DREAMCAST": "dreamcast", "SS": "saturn", "SATURN": "saturn", "STV": "st-v",
    "NAOMI": "naomi", "ATOMISWAVE": "atomiswave", "MODEL3": "segamodel3",
    "PCE": "pcengine", "PCENGINE": "pcengine", "PCECD": "pcenginecd", "TG16": "tg16", "TG16CD": "tg16cd",
    "SGX": "sgfx", "SUPERGRAFX": "sgfx",
    "NGP": "ngp", "NGPC": "ngpc", "WS": "wonderswan", "WSC": "wonderswancolor",
    "VB": "virtualboy", "3DO": "3do",
    "AT": "atari2600", "A2600": "atari2600", "A5200": "atari5200", "A7800": "atari7800",
    "LYNX": "atarilynx", "JAGUAR": "atarijaguar", "A800": "atari800",
    "CPS1": "cps1", "CPS2": "cps2", "CPS3": "cps3", "NEOGEO": "neogeo", "NEOCD": "neocd",
    "MAME": "mame", "FBA": "fbneo", "FB": "fbneo", "FBNEO": "fbneo",
    "MSX": "msx", "MSX2": "msx2", "C64": "c64", "AMIGA": "amiga", "ZXS": "zxspectrum", "ZX": "zxspectrum",
    "CPC": "amstradcpc", "BBC": "bbcmicro", "INTEL": "intellivision", "INT": "intellivision",
    "GC": "gamecube", "NGC": "gamecube", "WII": "wii", "WIIWARE": "wiiware",
    "SCUMMVM": "scummvm", "DOS": "pc", "PORTS": "ports", "PICO8": "pico-8", "PICO-8": "pico-8",
    "ODYSSEY": "odyssey", "G&W": "gameandwatch", "GW": "gameandwatch", "UZEBOX": "uzebox", "VECTREX": "vectrex",
}
# dự phòng: tên thư mục lạ thì đoán theo core trong /sdcard/Emus/<hệ>/config.json
CORE = {
    "gpsp": "gba", "vgba": "gba", "vbam": "gba", "vba_next": "gba", "mgba": "gba", "mGBA": "gba",
    "gambatte": "gb", "sameboy": "gb", "tgbdual": "gb",
    "nestopia": "nes", "mesen": "nes", "fceumm": "nes", "quicknes": "nes",
    "snes9x": "snes", "snes9x_next": "snes", "mesen-s": "snes", "bsnes": "snes",
    "genesis_plus_gx": "megadrive", "picodrive": "megadrive", "genesisplusgx": "megadrive",
    "pcsx_rearmed": "psx", "duckstation": "psx", "swanstation": "psx", "mednafen_psx": "psx",
    "ppsspp": "psp", "mupen64plus": "n64", "mupen64plus_next": "n64", "parallel_n64": "n64",
    "flycast": "dreamcast", "redream": "dreamcast", "melonds": "nds", "desmume": "nds", "citra": "3ds",
    "fbneo": "fbneo", "fbalpha": "fbneo", "fbalpha2012": "fbneo", "mame2003": "mame", "mame2010": "mame", "mame": "mame",
    "beetle_vb": "virtualboy", "mednafen_vb": "virtualboy", "beetle_pce": "pcengine", "beetle_supergrafx": "sgfx",
    "pcsx2": "ps2", "play": "ps2", "dolphin": "gamecube", "yabasanshiro": "saturn", "kronos": "saturn", "beetle_saturn": "saturn",
    "stella": "atari2600", "atari800": "atari800", "hatari": "atarist", "vice_x64": "c64", "cap32": "amstradcpc",
    "fmsx": "msx", "bluemsx": "msx", "pico8": "pico-8", "scummvm": "scummvm", "easyrpg": "easyrpg",
    "mednafen_ngp": "ngp", "mednafen_wswan": "wonderswan", "freechaf": "atari7800", "freeint": "intellivision",
    "gw": "gameandwatch", "o2em": "odyssey", "uzem": "uzebox", "vecx": "vectrex", "beetle_ngp": "ngpc",
    "smsplus": "mastersystem", "gearsystem": "mastersystem", "genesis_plus_gx_wide": "megadrive",
}
IGNORE_FILES = {"thumbs.db", "desktop.ini", ".nomedia", "gamelist.xml"}
IGNORE_EXT = (".db", ".db-journal")  # cơ sở dữ liệu của launcher Android lẫn trong thư mục game
# KHÔNG lọc đuôi khác: game CD (Sega CD, PC-Engine CD) thường gồm file ảnh + track nhạc .ogg/.mp3/.wav đi kèm.
# Nguồn ngoài /sdcard/Roms: (thư mục trên Android -> thư mục /storage/roms/... của ROCKNIX), giữ nguyên thư mục con.
EXTRA_SOURCES = {"/sdcard/Bios": "bios"}


def die(msg, code=1):
    print("DỪNG: " + msg)
    sys.exit(code)


def human(n):
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or unit == "TB":
            return "%d%s" % (round(n), unit) if unit == "B" else "%.1f%s" % (n, unit)
        n /= 1024.0


def run(cmd, inp=None, timeout=None):
    p = subprocess.run(cmd, input=inp, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    return p.returncode, p.stdout.decode("utf-8", "surrogateescape"), p.stderr.decode("utf-8", "surrogateescape")


# ---------------- Android (bước A) ----------------
def adb_device():
    """Serial để dùng: ưu tiên đường USB (nhanh hơn); máy có thể hiện đồng thời cả USB lẫn gỡ lỗi Wi‑Fi (serial kiểu ..._adb-tls-connect._tcp)."""
    rc, out, err = run([ADB, "devices"])
    devs = [l.split()[0] for l in out.splitlines()[1:] if len(l.split()) >= 2 and l.split()[1] == "device"]
    usb = [d for d in devs if "_adb-tls" not in d]
    if len(usb) == 1:
        return usb[0]
    if not usb and len(devs) == 1:
        print("Lưu ý: chỉ có đường adb Wi‑Fi (%s) — chậm hơn USB." % devs[0])
        return devs[0]
    die("adb thấy %d máy (cần đúng 1). Máy phải đang chạy Android và cắm cáp USB.\n%s" % (len(devs), out.strip()))


def adb(serial, *args, check=True, timeout=None):
    rc, out, err = run([ADB, "-s", serial] + list(args), timeout=timeout)
    if check and rc != 0:
        die("adb %s lỗi (%d): %s" % (" ".join(args[:2]), rc, (err or out).strip()[:400]))
    return out.replace("\r", "")


def load_overrides():
    p = os.path.join(STAGING, "map.json")
    return json.load(open(p, encoding="utf-8")) if os.path.isfile(p) else {}


def remote_list(serial, base):
    """{đường dẫn tương đối dưới base: size} cho mọi file (bỏ file ẩn/db/ảnh bìa theo IGNORE_*)."""
    out = adb(serial, "shell", "cd %s && find . -type f -exec stat -c '%%n|%%s' {} +" % base, timeout=900)
    files = {}
    for line in out.splitlines():
        if "|" not in line:
            continue
        name, size = line.rsplit("|", 1)
        name = name[2:] if name.startswith("./") else name
        parts = name.split("/")
        low = parts[-1].lower()
        if not size.isdigit() or not name or low in IGNORE_FILES or low.endswith(IGNORE_EXT) \
                or any(part.startswith(".") for part in parts):
            continue
        files[name] = int(size)
    return files


def android_sources(serial):
    """Trả (origin, files):  origin[nhãn] = (thư mục gốc trên Android, thư mục con) ; files[nhãn] = {rel: size}.

    Nhãn là tên thư mục dưới /sdcard/Roms (MD, FC, ...) hoặc đường dẫn của nguồn ngoài (/sdcard/Bios)."""
    base = None
    for cand in (ANDROID_ROMS, "/sdcard/roms", "/storage/emulated/0/Roms"):
        if adb(serial, "shell", "ls -d %s 2>/dev/null" % cand, check=False).strip():
            base = cand
            break
    if base is None:
        die("Không thấy thư mục game trên Android (%s). Trên máy, xem launcher Android để game đặt ở đâu." % ANDROID_ROMS)
    origin, files = {}, {}
    for name, size in remote_list(serial, base).items():
        if "/" not in name:
            continue
        top, rel = name.split("/", 1)
        origin.setdefault(top, (base, top))
        files.setdefault(top, {})[rel] = size
    for extra, _dest in EXTRA_SOURCES.items():
        if adb(serial, "shell", "ls -d %s 2>/dev/null" % extra, check=False).strip():
            got = remote_list(serial, extra)
            if got:
                origin[extra] = (extra, "")
                files[extra] = got
    return origin, files


def ext_stats(files):
    by = {}
    for rel in files:
        e = os.path.splitext(rel)[1].lower() or "(không đuôi)"
        by[e] = by.get(e, 0) + 1
    return ", ".join("%s×%d" % kv for kv in sorted(by.items(), key=lambda kv: -kv[1])[:5])


def resolve(serial, label, overrides):
    """Trả (thư mục ROCKNIX hoặc None, cách map)."""
    if label in overrides:
        return overrides[label], "map.json"
    if label.upper() in MAP:
        return MAP[label.upper()], "bảng"
    if label in EXTRA_SOURCES:
        return EXTRA_SOURCES[label], "nguồn ngoài (BIOS)"
    try:
        cfg = adb(serial, "shell", "cat '/sdcard/Emus/%s/config.json' 2>/dev/null" % label, check=False)
        for core, dest in CORE.items():
            if core in cfg:
                return dest, "đoán theo core %s (kiểm tra lại)" % core
    except SystemExit:
        pass
    return None, "KHÔNG biết map"


def remote_path(origin, label, rel=""):
    base, top = origin[label]
    return "/".join(p for p in (base, top, rel) if p)


def scan():
    serial = adb_device()
    boot = adb(serial, "shell", "getprop sys.boot_completed", check=False).strip()
    if boot != "1":
        print("Lưu ý: Android chưa báo boot xong (sys.boot_completed=%r)." % boot)
    origin, sources = android_sources(serial)
    overrides = load_overrides()
    print("Thư mục game trên Android: %s (%d thư mục) + %d nguồn ngoài (BIOS...)" % (
        ANDROID_ROMS, sum(1 for l in origin if origin[l][1]), sum(1 for l in origin if not origin[l][1])))
    print("%-16s %7s %10s  %-16s %s" % ("Android", "file", "dung lượng", "-> ROCKNIX", "kiểu file / ghi chú"))
    total = 0
    for label in sorted(sources, key=lambda t: -sum(sources[t].values())):
        files = sources[label]
        size = sum(files.values())
        total += size
        dest, how = resolve(serial, label, overrides)
        print("%-16s %7d %10s  %-16s %s  [%s]" % (label, len(files), human(size), dest or "(chưa map)", ext_stats(files), how))
    print("TỔNG: %s" % human(total))
    # gợi ý chỗ khác có thể chứa game/BIOS nhưng công cụ không tự lấy
    out = adb(serial, "shell", "ls -1 /sdcard 2>/dev/null", check=False)
    skip = {os.path.basename(origin[l][0]) for l in origin} | {e.rstrip("/").split("/")[-1] for e in EXTRA_SOURCES}
    cands = [n for n in out.split() if n not in skip and any(k in n.lower() for k in ("rom", "game", "psp", "iso", "bios"))]
    if cands:
        print("Thư mục khác trên /sdcard có vẻ chứa game/BIOS (KHÔNG được pull tự động): " + ", ".join(cands))
        print("  -> nếu cần: adb shell du -sk /sdcard/<tên> rồi thêm vào EXTRA_SOURCES (trong script) hoặc dùng `map`.")


def local_files(folder):
    out = {}
    for dirpath, _, names in os.walk(folder):
        for n in names:
            p = os.path.join(dirpath, n)
            try:
                out[os.path.relpath(p, folder).replace("\\", "/")] = os.path.getsize(p)
            except OSError:
                pass
    return out


def staging_dir(dest):
    return os.path.join(STAGING, UNMAPPED if dest is None else "roms", dest or "")


def pull(only=None, everything=False, dry_run=False):
    only = set(x.strip() for x in only.split(",")) if only else None
    serial = adb_device()
    os.makedirs(os.path.join(STAGING, "roms"), exist_ok=True)
    origin, sources = android_sources(serial)
    overrides = load_overrides()
    unknown = (only or set()) - set(sources)
    if unknown:
        print("Lưu ý: không có nguồn nào tên %s trên Android." % ", ".join(sorted(unknown)))
    plan = []
    for label in sorted(sources):
        if only and label not in only:
            continue
        dest, _how = resolve(serial, label, overrides)
        if dest is None and not everything:
            print("BỎ QUA %-14s (chưa biết map; dùng `map %s=<thư mục>` hoặc `pull --all`)" % (label, label))
            continue
        if dest is None:
            print("Lưu ý: %s chưa map -> đưa vào %s/%s" % (label, UNMAPPED, label))
        files = sources[label]
        d = staging_dir(dest) if dest is not None else os.path.join(STAGING, UNMAPPED, label)
        have = local_files(d) if os.path.isdir(d) else {}
        todo = sorted(rel for rel, size in files.items() if have.get(rel) != size)
        plan.append((label, dest, d, files, todo))
    need = sum(files[rel] for _, _, _, files, todo in plan for rel in todo)
    free = shutil.disk_usage(STAGING).free
    print("Cần kéo về: %d file, %s. Trống trên %s: %s" % (sum(len(t) for *_, t in plan), human(need), STAGING[:2], human(free)))
    if need > free - (2 << 30):
        die("không đủ chỗ trên PC")
    if dry_run:
        for label, dest, d, files, todo in plan:
            print("  %-14s -> %-55s %4d file %10s (mới kéo %d)" % (label, d, len(files), human(sum(files.values())), len(todo)))
        return
    t0 = time.time()
    for label, dest, d, files, todo in plan:
        if not todo:
            print("  %-14s đã đủ trên PC (%d file)" % (label, len(files)))
            continue
        t1 = time.time()
        print("  %-14s kéo %d file (%s) -> %s" % (label, len(todo), human(sum(files[r] for r in todo)), d), flush=True)
        if not os.path.isdir(d) or not any(os.scandir(d)):
            # lần đầu: kéo cả thư mục trong một lệnh (nhanh), rồi xoá file không cần (db, file ẩn) và kiểm tra
            os.makedirs(d, exist_ok=True)
            adb(serial, "pull", "-a", remote_path(origin, label) + "/.", d, check=False, timeout=None)
            for rel in [r for r in local_files(d) if r not in files]:
                try:
                    os.remove(os.path.join(d, rel.replace("/", os.sep)))
                except OSError:
                    pass
        for rel in todo:
            size = files[rel]
            if os.path.isdir(d) and local_size(d, rel) == size:
                continue
            local = os.path.join(d, rel.replace("/", os.sep))
            if len(local) > 240:
                print("     BỎ (đường dẫn dài quá 240 ký tự): %s" % rel)
                continue
            os.makedirs(os.path.dirname(local), exist_ok=True)
            adb(serial, "pull", "-a", remote_path(origin, label, rel), local, check=False, timeout=None)
        have = local_files(d)
        missing = [rel for rel, size in files.items() if have.get(rel) != size]
        got = sum(s for r, s in files.items() if have.get(r) == s)
        dt = max(time.time() - t1, 0.001)
        print("     xong: %d/%d file khớp (%s, %.1f MB/s)%s" % (len(files) - len(missing), len(files), human(got), got / dt / 1e6,
              ("; THIẾU %d: %s" % (len(missing), ", ".join(missing[:3]))) if missing else ""), flush=True)
    print("XONG BƯỚC A sau %.0f giây. Kiểm tra bằng: roms-copy.py status" % (time.time() - t0))


def local_size(d, rel):
    try:
        return os.path.getsize(os.path.join(d, rel.replace("/", os.sep)))
    except OSError:
        return None


def status():
    root = os.path.join(STAGING, "roms")
    if not os.path.isdir(root):
        print("Chưa có gì trong %s (chưa chạy bước A)." % root)
        return
    total = 0
    for name in sorted(os.listdir(root)):
        f = os.path.join(root, name)
        if not os.path.isdir(f):
            continue
        files = local_files(f)
        size = sum(files.values())
        total += size
        print("  %-18s %5d file  %10s" % (name, len(files), human(size)))
    unm = os.path.join(STAGING, UNMAPPED)
    if os.path.isdir(unm):
        print("  (chưa map) %s: %s" % (UNMAPPED, ", ".join(sorted(os.listdir(unm))) or "rỗng"))
    print("TỔNG trên PC: %s. Trống: %s" % (human(total), human(shutil.disk_usage(STAGING).free)))


# ---------------- ROCKNIX (bước B) ----------------
def ssh_cmd(target, ip=None):
    if target == "usb":
        return [SSH, "-b", USB_SRC, "root@%s" % USB_IP]
    ip = ip or LAN_IP
    if not ip:
        die("thiếu IP của máy qua LAN: truyền --ip <IP> hoặc đặt biến TG4070_IP (hoặc dùng --target usb)")
    return [SSH, "root@%s" % ip]


def ssh(target, remote, inp=None, ip=None, timeout=60, check=True):
    cmd = ssh_cmd(target, ip) + ["-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "StrictHostKeyChecking=accept-new",
                                 "-o", "ServerAliveInterval=30", remote]
    try:
        rc, out, err = run(cmd, inp=inp, timeout=timeout)
    except subprocess.TimeoutExpired:
        if check:
            die("ssh tới máy timeout. Máy đã bật ROCKNIX và kết nối chưa? (--target usb cần cáp + chế độ USB 'network')")
        return -1, "", ""
    if check and rc != 0:
        die("ssh tới máy lỗi (%d): %s" % (rc, (err or out).strip()[:400]))
    return rc, out.replace("\r", ""), err


def remote_files(target, folder, ip=None):
    """{rel: size} của các file dưới /storage/roms/folder trên máy (rỗng nếu thư mục chưa có)."""
    rc, out, _ = ssh(target, "cd %s/%s 2>/dev/null && find . -type f -exec stat -c '%%n|%%s' {} +" % (REMOTE_ROOT, folder),
                     ip=ip, check=False, timeout=300)
    res = {}
    for line in out.splitlines():
        if "|" not in line:
            continue
        name, size = line.rsplit("|", 1)
        if size.isdigit():
            res[name[2:] if name.startswith("./") else name] = int(size)
    return res


def push(only=None, target="usb", ip=None, dry_run=False):
    only = set(x.strip() for x in only.split(",")) if only else None
    for tool, path in (("tar", TAR), ("ssh", SSH)):
        if not os.path.isfile(path):
            die("không thấy %s tại %s" % (tool, path))
    root = os.path.join(STAGING, "roms")
    if not os.path.isdir(root):
        die("chưa có gì trong %s — chạy bước A (pull) trước." % root)
    out = ssh(target, "echo ok; df -k /storage | tail -n 1 | awk '{print $4}'", ip=ip)[1].split()
    if not out or out[0] != "ok":
        die("không kết nối được máy (target=%s)" % target)
    free = int(out[-1]) * 1024
    plan = []
    for name in sorted(os.listdir(root)):
        f = os.path.join(root, name)
        if not os.path.isdir(f) or (only and name not in only):
            continue
        files = local_files(f)
        have = remote_files(target, name, ip)
        todo = sorted(rel for rel, size in files.items() if rel not in have)
        conflict = sorted(rel for rel, size in files.items() if rel in have and have[rel] != size)
        plan.append((name, f, files, todo, conflict))
    need = sum(files[rel] for _, _, files, todo, _c in plan for rel in todo)
    print("Máy: %s. Trống trên máy: %s. Cần gửi: %d file, %s" % ("USB" if target == "usb" else ip or LAN_IP, human(free),
          sum(len(t) for *_, t, _c in plan), human(need)))
    if need > free - (1 << 30):
        die("không đủ chỗ trên máy")
    for name, f, files, todo, conflict in plan:
        print("  %-18s máy đã có %4d/%4d file khớp, gửi %4d (%s)%s" % (name, len(files) - len(todo) - len(conflict), len(files),
              len(todo), human(sum(files[r] for r in todo)),
              ("; KHÔNG ghi đè %d file khác size: %s" % (len(conflict), ", ".join(conflict[:3]))) if conflict else ""))
    if dry_run:
        return
    for name, f, files, todo, conflict in plan:
        if not todo:
            continue
        t0 = time.time()
        size = sum(files[r] for r in todo)
        lst = os.path.join(STAGING, "tar-list.txt")
        with open(lst, "wb") as fh:
            fh.write(b"\0".join(r.encode("utf-8", "surrogateescape") for r in todo) + b"\0")
        env = dict(os.environ, LC_ALL="C.UTF-8", LANG="C.UTF-8")  # để tar đọc/ghi đúng tên file có dấu
        tar = subprocess.Popen([TAR, "-C", f, "-cf", "-", "--format=gnu", "--null", "--verbatim-files-from", "-T", lst],
                               stdout=subprocess.PIPE, env=env)
        dest = "%s/%s" % (REMOTE_ROOT, name)
        remote = subprocess.Popen(ssh_cmd(target, ip) + ["-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "StrictHostKeyChecking=accept-new",
                                                         # -k: không ghi đè file đã có trên máy; file gửi đi là đường dẫn tương đối trong thư mục hệ máy
                                                         "mkdir -p %s && tar -C %s -xkf - && chown -R root:root %s && chmod -R u+rwX,go+rX %s"
                                                         % (dest, dest, dest, dest)],
                                 stdin=tar.stdout, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        tar.stdout.close()
        r_out, r_err = remote.communicate()
        tar.wait()
        if remote.returncode or tar.returncode:
            die("lỗi khi gửi %s (tar %d, ssh %d): %s" % (name, tar.returncode, remote.returncode, r_err.decode("utf-8", "replace")[:600]))
        have = remote_files(target, name, ip)
        missing = [r for r in todo if have.get(r) != files[r]]
        print("  %-18s gửi %s trong %.0fs (%.1f MB/s)%s" % (name, human(size), time.time() - t0, size / max(time.time() - t0, 0.1) / 1e6,
              ("; THIẾU %d: %s" % (len(missing), ", ".join(missing[:3]))) if missing else " — khớp hết"), flush=True)
        if name == "bios":
            # core PS2 của máy (aethersx2-sa) đọc BIOS từ thư mục con này (xem start_aethersx2.sh / inis/PCSX2.ini: Bios = ...)
            ssh(target, "mkdir -p %s/bios/aethersx2/bios && cp -n %s/bios/*.bin %s/bios/aethersx2/bios/ 2>/dev/null; true"
                % (REMOTE_ROOT, REMOTE_ROOT, REMOTE_ROOT), ip=ip)
            print("     (đã đặt BIOS thêm vào %s/bios/aethersx2/bios cho AetherSX2)" % REMOTE_ROOT)
    print("XONG BƯỚC B. Trong EmulationStation chọn Update Gamelists (hoặc khởi động lại giao diện) để thấy game.")


def verify(target="usb", ip=None):
    root = os.path.join(STAGING, "roms")
    if not os.path.isdir(root):
        die("chưa có gì trong %s" % root)
    bad = 0
    for name in sorted(os.listdir(root)):
        f = os.path.join(root, name)
        if not os.path.isdir(f):
            continue
        files = local_files(f)
        have = remote_files(target, name, ip)
        missing = [r for r, s in files.items() if r not in have]
        conflict = [r for r, s in files.items() if r in have and have[r] != s]
        bad += len(missing) + len(conflict)
        print("  %-18s %4d/%4d file khớp%s%s" % (name, len(files) - len(missing) - len(conflict), len(files),
              ("; THIẾU %d: %s" % (len(missing), ", ".join(missing[:3]))) if missing else "",
              ("; KHÁC SIZE %d (không ghi đè): %s" % (len(conflict), ", ".join(conflict[:3]))) if conflict else ""))
    print("KẾT QUẢ: khớp hết." if not bad else "KẾT QUẢ: còn %d file chưa khớp — chạy lại push cho file THIẾU; file KHÁC SIZE phải tự quyết." % bad)


def main():
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    cmd, rest = args[0], args[1:]

    def opt(name, default=None):
        if name in rest:
            i = rest.index(name)
            if i + 1 < len(rest):
                v = rest[i + 1]
                del rest[i:i + 2]
                return v
        return default

    target = opt("--target", "usb")
    ip = opt("--ip")
    only = opt("--only")
    dry = "--dry-run" in rest
    everything = "--all" in rest
    if cmd == "scan":
        scan()
    elif cmd == "pull":
        pull(only, everything, dry)
    elif cmd == "status":
        status()
    elif cmd == "push":
        push(only, target, ip, dry)
    elif cmd == "verify":
        verify(target, ip)
    elif cmd == "map":
        if len(rest) != 1 or "=" not in rest[0]:
            sys.exit(__doc__)
        src, dest = (x.strip() for x in rest[0].split("=", 1))
        if not dest.replace("-", "").replace("_", "").isalnum():
            die("tên thư mục ROCKNIX chỉ gồm chữ, số, '-', '_'")
        os.makedirs(STAGING, exist_ok=True)
        ov = load_overrides()
        ov[src] = dest
        json.dump(ov, open(os.path.join(STAGING, "map.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
        print("Đã lưu map %s -> %s (lưu ý: dùng `pull --all` để kéo cả thư mục chưa map)" % (src, dest))
    elif cmd == "clean":
        root = os.path.join(STAGING, "roms")
        if not os.path.isdir(root):
            die("không có %s" % root)
        if input("Xoá toàn bộ %s? Gõ YES: " % root).strip() != "YES":
            print("Đã hủy.")
        else:
            shutil.rmtree(root)
            print("Đã xoá.")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
