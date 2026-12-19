#!/bin/sh
# Dat ngon ngu giao dien cua Balatro tren may: vi (tieng Viet, can mod VietnameseBalatro) hoac en-us (tra lai goc).
# settings.jkr cua Balatro = luong DEFLATE (khong co header) chua "return {...}"; chi sua khi game khong chay.
# Tu PC:  ssh root@<ip> 'sh -s' -- <vi|en-us> < balatro-vi-setlang.sh
set -u
NEW="${1:-vi}"
S=/storage/roms/steam/steamapps/compatdata/2379780/pfx/drive_c/users/steamuser/AppData/Roaming/Balatro/settings.jkr
if pgrep -f Balatro.exe >/dev/null 2>&1; then echo "DUNG: Balatro dang chay"; exit 1; fi
[ -f "$S" ] || { echo "LOI: khong thay $S"; exit 1; }
python3 -I - "$S" "$NEW" <<'PY'
import sys, zlib, re, shutil, os
p, lang = sys.argv[1], sys.argv[2]
d = open(p, "rb").read()
txt = zlib.decompress(d, -15).decode("utf-8")
m = re.search(r'\["language"\]="([^"]*)"', txt)
if not m:
    sys.exit("LOI: khong thay khoa language trong settings")
cur = m.group(1)
print("language hien tai:", cur)
if cur == lang:
    print("da la", lang); sys.exit(0)
bak = p + ".before-" + lang
if not os.path.exists(bak):
    shutil.copy2(p, bak)
    print("da luu ban truoc khi doi:", bak)
txt2 = txt[:m.start(1)] + lang + txt[m.end(1):]
c = zlib.compressobj(6, zlib.DEFLATED, -15)
data = c.compress(txt2.encode("utf-8")) + c.flush()
open(p, "wb").write(data)
chk = zlib.decompress(open(p, "rb").read(), -15).decode("utf-8")
print("da doi thanh:", re.search(r'\["language"\]="([^"]*)"', chk).group(1),
      "| kich thuoc", len(data), "bytes (truoc", len(d), ")")
PY
ls -la "$S"*
