#!/bin/sh
# Chay trong initramfs cua ROCKNIX: do /flash/post-flash.sh goi ngay sau khi /flash duoc mount.
# Viec:
#  1. dat /flash/autostart-sdcard.sh vao /storage/.config/autostart/ (phan vung ext4 cua ROCKNIX)
#     -> he thong thuc se chay /flash/boot-hook.sh (neu co) voi quyen root sau autostart.
#  2. them khoa SSH cong khai cua PC vao /storage/.ssh/authorized_keys (de PC ssh vao may).
# Ghi nhat ky ra /flash/diag-hook.log. Moi loi deu bi bo qua, khong anh huong boot.
# Luu y: initramfs rat gioi han, KHONG co lenh chmod (lan 1 loi o cho nay) -> chi dung
# mkdir/cp/grep/echo/mount/umount va umask. Go hook: xoa /flash/post-flash.sh tren the nho.
KEY='__SSH_PUBKEY__'

STO="$1"
[ -n "$STO" ] || STO=LABEL=STORAGE
SRC=/flash/autostart-sdcard.sh
LOGF=/flash/diag-hook.log
TL=/tmp/diag-hook.log
DSTDIR=/diag-sto/.config/autostart
DST=$DSTDIR/zz-sdcard-hook.sh

: >"$TL" 2>/dev/null
say() { echo "$(date '+%F %T') $*" >>"$TL" 2>/dev/null; }

flash_log() {
  mount -o remount,rw /flash 2>/dev/null || return 0
  if [ -f "$LOGF" ] && [ "$(wc -c <"$LOGF" 2>/dev/null)" -gt 8192 ]; then : >"$LOGF"; fi
  cat "$TL" >>"$LOGF" 2>/dev/null
  sync
  mount -o remount,ro /flash 2>/dev/null
}

say "=== hook initramfs chay (disk=$STO) ==="
if [ ! -f "$SRC" ]; then
  say "khong thay $SRC -> khong lam gi"
  flash_log
  exit 0
fi
if ! mkdir -p /diag-sto 2>>"$TL"; then
  say "LOI tao /diag-sto"
  flash_log
  exit 0
fi
# Luu y: goi thang lenh mount, KHONG dung mount_part cua init (cai do tat may neu mount loi).
if ! mount -o rw,noatime "$STO" /diag-sto 2>>"$TL"; then
  say "LOI mount $STO (xem dong phia tren neu co)"
  rmdir /diag-sto 2>/dev/null
  flash_log
  exit 0
fi
say "da mount $STO"
# cp giu nguyen quyen 0755 cua file tren FAT (fmask=0022) nen khong can chmod.
if mkdir -p "$DSTDIR" 2>>"$TL" && cp "$SRC" "$DST" 2>>"$TL"; then
  if [ -x "$DST" ]; then say "OK: da cai $DST (co quyen chay)"; else say "CANH BAO: da cai $DST nhung khong co quyen chay"; fi
else
  say "LOI: khong cai duoc $DST"
fi
if [ -n "$KEY" ]; then
  if [ -d /diag-sto/.ssh ] || mkdir -p /diag-sto/.ssh 2>>"$TL"; then
    AK=/diag-sto/.ssh/authorized_keys
    if grep -q -F -e "$KEY" "$AK" 2>/dev/null; then
      say "khoa SSH cua PC da co san trong authorized_keys"
    else
      # umask 077 -> file tao ra la 600, sshd khong tu choi
      ( umask 077; echo "$KEY" >>"$AK" ) 2>>"$TL" && say "OK: da them khoa SSH cua PC vao authorized_keys" || say "LOI: khong them duoc khoa SSH"
    fi
  else
    say "LOI: khong tao duoc /diag-sto/.ssh"
  fi
fi
sync
umount /diag-sto 2>>"$TL"
rmdir /diag-sto 2>/dev/null
say "xong hook"
flash_log
exit 0
