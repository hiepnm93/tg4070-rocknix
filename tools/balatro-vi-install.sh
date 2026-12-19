#!/bin/sh
# Cai Lovely Injector + mod VietnameseBalatro cho Balatro (Steam, chay qua Proton ARM64 + FEX).
# Chay tu PC:  ssh root@<ip> 'sh -s' < balatro-vi-install.sh
# Giai doan: goi "install" de cai, "uninstall" de goi (giu nguyen save).
# Goc: Lovely https://github.com/ethangreen-dev/lovely-injector (winmm.dll vao thu muc game,
# Proton can winmm=native,builtin), mod https://github.com/HuyTheKiller/VietnameseBalatro
# (vao %AppData%/Balatro/Mods). Cac buoc khong ghi de file goc cua game.
set -u
MODE="${1:-install}"
T=/storage/.cache/bvi
S=/storage/roms/steam
G="$S/steamapps/common/Balatro"
P="$S/steamapps/compatdata/2379780/pfx"
SAVE="$P/drive_c/users/steamuser/AppData/Roaming/Balatro"
B=/storage/.cache/balatro-vi-backup
LOVELY_SHA=6f707d32ff022f155584340bfb19cd93205cb47234e8bec80ccfc747222dfea2
ZIP_SHA=b539f200efa0e7f0e2854b10d8946c521784fbf7738a6482fad360027f9ca388

busy() {
  pgrep -x steam >/dev/null 2>&1 && return 0
  pgrep -f Balatro.exe >/dev/null 2>&1 && return 0
  pgrep -x gamescope >/dev/null 2>&1 && return 0
  return 1
}

if [ "$MODE" = "uninstall" ]; then
  if busy; then echo "DUNG: Steam/game dang chay, thu lai sau"; exit 1; fi
  rm -f "$G/winmm.dll" && echo "da go winmm.dll"
  rm -rf "$SAVE/Mods/VietnameseBalatro" && echo "da go mods/VietnameseBalatro"
  python3 -I - "$P/user.reg" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, "rb").read().split(b"\n")
hdr = b"[Software\\\\Wine\\\\DllOverrides]"
idx = [i for i, l in enumerate(lines) if l.startswith(hdr)]
if len(idx) != 1:
    sys.exit("LOI: thay %d header DllOverrides" % len(idx))
start = idx[0]
end = next((j for j in range(start + 1, len(lines)) if lines[j].startswith(b"[")), len(lines))
keep = [l for l in lines[start:end] if not l.lower().startswith(b'"winmm"')]
if len(keep) != end - start:
    lines[start:end] = keep
    open(p, "wb").write(b"\n".join(lines))
    print("da bo winmm override khoi user.reg")
else:
    print("user.reg khong co winmm override")
PY
  echo "GOI XONG. Neu da dat language=vi thi phai tra lai en-us (xem backup $B/settings.jkr.orig)"
  exit 0
fi

if busy; then echo "DUNG: Steam/game dang chay, thu lai sau"; exit 1; fi
[ -f "$G/Balatro.exe" ] || { echo "LOI: khong thay $G/Balatro.exe"; exit 1; }
[ -d "$SAVE" ] || { echo "LOI: khong thay thu muc save $SAVE"; exit 1; }

echo "[1] goi Lovely -> winmm.dll, kiem hash"
mkdir -p "$T/lovely"
unzip -q -o "$T/lovely-x86_64-pc-windows-msvc.zip" winmm.dll -d "$T/lovely" || exit 1
echo "$LOVELY_SHA  $T/lovely/winmm.dll" | sha256sum -c - || exit 1

echo "[2] kiem hash zip mod"
echo "$ZIP_SHA  $T/vietnamese-1.4.3.zip" | sha256sum -c - || exit 1

echo "[3] backup user.reg + settings.jkr -> $B"
mkdir -p "$B"
[ -f "$B/user.reg.orig" ] || cp -p "$P/user.reg" "$B/user.reg.orig"
[ -f "$B/settings.jkr.orig" ] || cp -p "$SAVE/settings.jkr" "$B/settings.jkr.orig"
ls -la "$B"

echo "[4] winmm.dll -> thu muc game"
cp "$T/lovely/winmm.dll" "$G/winmm.dll" && chmod 0755 "$G/winmm.dll" || exit 1
ls -la "$G/winmm.dll"

echo "[5] mod -> Mods/VietnameseBalatro"
M="$SAVE/Mods/VietnameseBalatro"
mkdir -p "$M" || exit 1
unzip -q -o "$T/vietnamese-1.4.3.zip" -d "$M" -x '*.DS_Store' || exit 1
echo "so file mod: $(find "$M" -type f | wc -l)"
ls "$M"

echo "[6] winmm=native,builtin trong user.reg cua prefix"
python3 -I - "$P/user.reg" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, "rb").read().split(b"\n")
hdr = b"[Software\\\\Wine\\\\DllOverrides]"
idx = [i for i, l in enumerate(lines) if l.startswith(hdr)]
if len(idx) != 1:
    sys.exit("LOI: thay %d header DllOverrides" % len(idx))
start = idx[0]
end = next((j for j in range(start + 1, len(lines)) if lines[j].startswith(b"[")), len(lines))
if any(l.lower().startswith(b'"winmm"') for l in lines[start:end]):
    print("user.reg da co winmm override")
else:
    ins = start + 1
    if ins < end and lines[ins].startswith(b"#time="):
        ins += 1
    lines.insert(ins, b'"winmm"="native,builtin"')
    open(p, "wb").write(b"\n".join(lines))
    print("da them winmm=native,builtin vao user.reg (dong %d)" % (ins + 1))
PY
grep -n -A3 '^\[Software..Wine..DllOverrides\]' "$P/user.reg" | head -n 8
echo "CAI XONG"
