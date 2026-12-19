#!/bin/sh
# Chay thu Balatro tren may qua dung duong ES dung (start_steam_arm64.sh + file .desktop cua game),
# cho log Lovely xuat hien, in trang thai, roi stop (mac dinh) hoac keep de game tiep tuc chay.
# Tu PC:  ssh root@<ip> 'sh -s' -- <giay_cho_toi_da> <stop|keep> < balatro-vi-test.sh
set -u
WAIT="${1:-240}"
END="${2:-stop}"
export WAYLAND_DISPLAY=wayland-1 XDG_RUNTIME_DIR=/var/run/0-runtime-dir
D=/storage/.local/share/applications/Balatro.desktop
S=/storage/roms/steam
SAVE="$S/steamapps/compatdata/2379780/pfx/drive_c/users/steamuser/AppData/Roaming/Balatro"
LLOG="$SAVE/Mods/lovely/log"
PLOG=/storage/steam-2379780.log

if pgrep -x steam >/dev/null 2>&1 || pgrep -x gamescope >/dev/null 2>&1; then
  echo "DUNG: da co steam/gamescope dang chay"; exit 1
fi
echo "--- desktop file:"; cat "$D"; echo
echo "--- xoa log cu"; rm -rf "$LLOG" "$PLOG"
echo "--- khoi dong luc $(date +%T)"
systemd-run --unit=bvi-launch --collect -E HOME=/storage -E USER=root -E PROTON_LOG=1 \
  /bin/bash /usr/bin/start_steam_arm64.sh "$D" 2>&1

t=0; gstart=""
while [ $t -lt "$WAIT" ]; do
  sleep 5; t=$((t + 5))
  ng=$(ps -eo args | /usr/bin/grep -cE '[B]alatro.exe')
  ns=$(ps -eo args | /usr/bin/grep -cE '(^|/)steam ')
  gs=$(ps -eo args | /usr/bin/grep -cE '[g]amescope')
  nl=$(ls "$LLOG" 2>/dev/null | wc -l)
  if [ "$ng" -gt 0 ] && [ -z "$gstart" ]; then gstart=$t; echo "[${t}s] tien trinh Balatro.exe xuat hien"; fi
  if [ $((t % 20)) -eq 0 ]; then
    echo "[${t}s] balatro=$ng steam=$ns gamescope=$gs log_lovely=$nl essway=$(systemctl is-active essway 2>/dev/null)"
  fi
  # da co log + game chay du 75s thi du (game kip vao menu chinh)
  if [ -n "$gstart" ] && [ "$nl" -gt 0 ] && [ $((t - gstart)) -ge 75 ]; then break; fi
  # steam het ma chua thay game -> loi
  if [ "$ns" -eq 0 ] && [ "$t" -gt 30 ] && [ "$ng" -eq 0 ]; then echo "[${t}s] steam da thoat ma khong thay game"; break; fi
done
echo "--- ket thuc cho luc $(date +%T)"

echo; echo "===== tien trinh ====="
ps -eo pid,etimes,args | /usr/bin/grep -E '[B]alatro.exe|[g]amescope|(^|/)steam |[w]ineserver|[s]tart_steam' | cut -c1-150
echo "essway=$(systemctl is-active essway 2>/dev/null) sway=$(systemctl is-active sway 2>/dev/null)"

echo; echo "===== thu Mods/lovely ====="
ls -la "$SAVE/Mods/" "$LLOG" 2>&1 | head -n 30
echo "--- lovely/dump:"; ls -la "$SAVE/Mods/lovely/dump" 2>&1 | head -n 20

echo; echo "===== log Lovely (moi nhat) ====="
f=$(ls -t "$LLOG"/* 2>/dev/null | head -n 1)
[ -n "$f" ] && { wc -l "$f"; cat "$f" | cut -c1-260 | head -n 140; }

echo; echo "===== log Proton (loi/canh bao) ====="
[ -f "$PLOG" ] && { wc -l "$PLOG"; /usr/bin/grep -n -i -E 'lovely|error|err:|fail|warn|wine:|Unhandled|exception' "$PLOG" | cut -c1-220 | head -n 50; echo "--- cuoi log:"; tail -n 25 "$PLOG" | cut -c1-220; }

echo; echo "===== launcher log ====="
journalctl -u bvi-launch --no-pager -n 30 2>/dev/null | cut -c1-200

if [ "$END" = "keep" ]; then echo "KEEP: game van chay"; exit 0; fi

echo; echo "===== STOP ====="
pkill -f Balatro.exe 2>/dev/null && echo "da tat Balatro"
sleep 12
if pgrep -x steam >/dev/null 2>&1; then echo "steam van chay -> TERM"; pkill -x steam; fi
i=0
while [ $i -lt 12 ]; do
  sleep 5; i=$((i + 1))
  if [ "$(systemctl is-active essway 2>/dev/null)" = "active" ] && ! pgrep -x gamescope >/dev/null 2>&1; then break; fi
done
echo "sau stop: essway=$(systemctl is-active essway 2>/dev/null) sway=$(systemctl is-active sway 2>/dev/null) steam=$(pgrep -x steam >/dev/null 2>&1 && echo chay || echo tat) gamescope=$(pgrep -x gamescope >/dev/null 2>&1 && echo chay || echo tat)"
ps -eo pid,args | /usr/bin/grep -E '[B]alatro.exe|[g]amescope|(^|/)steam |[s]tart_steam' | cut -c1-120
