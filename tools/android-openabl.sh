#!/usr/bin/env bash
# OpenABL cho TrimUI TG4070 (Brick Hammer Pro U) - lam TU TRONG ANDROID bang quyen root (adb root + dd).
# Day la cach huong dan chinh thuc cua ROCKNIX (backup_abl.sh / flash_abl.sh / restore_backup_abl.sh),
# dung khi bootloader goc khong cho "fastboot flash abl_*" (may nay tra "unknown command").
#
# Lenh chi doc / sao luu:
#   android-openabl.sh root-status   -> adb root, in uid hien tai (0 = root)
#   android-openabl.sh backup        -> copy abl_a, abl_b, misc, devinfo ra /data/local/tmp roi keo ve PC
# Lenh GHI VAO MAY (can chuoi xac nhan lam tham so thu 2):
#   android-openabl.sh flash YES-DD-OPENABL        -> ghi OpenABL vao abl_a roi abl_b, doc lai doi chieu sau moi lan
#   android-openabl.sh restore YES-RESTORE-ABL <file.elf>  -> ghi lai mot file ABL (vi du ban sao luu) vao ca 2 slot
set -u
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

ADB="${TG4070_ADB:-/c/Users/Admin/platform-tools/adb.exe}"
# OpenABL cap serial adb khac bootloader goc -> tu lay may dau tien adb thay (hoac dat SERIAL=...)
SER="${SERIAL:-$("$ADB" devices | awk 'NR>1 && NF>=2 {print $1; exit}')}"
DIR_WIN="${TG4070_WORK_WIN:-D:/Downloads/rocknix-tg4070}"   # thu muc chua image-esp/ (OpenABL) + backup-abl/
DIR="${TG4070_WORK:-/d/Downloads/rocknix-tg4070}"
OPENABL="$DIR_WIN/image-esp/openabl/abl_signed-SM6450.elf"
OPENABL_SHA='b4431158f594f5b529f6c689c868b30c8cb8c56299034836151243c877c3d77f'
DEV=/data/local/tmp/openabl-work

asroot() {  # dam bao adb dang chay voi root, roi chay lenh
  if [ "$("$ADB" -s "$SER" shell id -u 2>/dev/null | tr -d '\r')" != "0" ]; then
    "$ADB" -s "$SER" root >/dev/null 2>&1
    "$ADB" -s "$SER" wait-for-device
    sleep 2
  fi
  "$ADB" -s "$SER" shell "$@"
}

need_root() {
  local u
  u=$(asroot id -u | tr -d '\r')
  if [ "$u" != "0" ]; then echo "KHONG CO ROOT (uid=$u) -> DUNG, khong ghi gi." >&2; exit 1; fi
}

case "${1:-}" in
  root-status)
    "$ADB" -s "$SER" root
    echo "uid hien tai: $(asroot id | cut -c1-40)"
    ;;
  backup)
    need_root
    asroot "mkdir -p $DEV && cd $DEV && for p in abl_a abl_b misc devinfo; do dd if=/dev/block/by-name/\$p of=\$p.img bs=4096 2>/dev/null; done; sync; ls -la $DEV; sha256sum $DEV/*.img"
    stamp=$(date +%Y%m%d-%H%M)
    out="$DIR/backup-abl/from-device-$stamp"          # duong dan cho Git Bash
    out_win="$DIR_WIN/backup-abl/from-device-$stamp"  # duong dan cho adb.exe
    mkdir -p "$out"
    "$ADB" -s "$SER" pull "$DEV/." "$out_win/" | tail -1
    echo "--- tren PC: $out ---"
    ls -la "$out"
    (cd "$out" && sha256sum *.img)
    ;;
  flash)
    [ "${2:-}" = "YES-DD-OPENABL" ] || { echo "Lenh nay GHI VAO BOOTLOADER cua may. Chay lai voi: flash YES-DD-OPENABL" >&2; exit 1; }
    [ -f "$DIR/image-esp/openabl/abl_signed-SM6450.elf" ] || { echo "Thieu $OPENABL" >&2; exit 1; }
    need_root
    "$ADB" -s "$SER" shell dumpsys battery | grep -E 'level' | sed 's/^/Pin: /'
    asroot "mkdir -p $DEV"
    "$ADB" -s "$SER" push "$OPENABL" "$DEV/openabl.elf" | tail -1
    dev_sha=$(asroot "sha256sum $DEV/openabl.elf" | cut -d' ' -f1 | tr -d '\r')
    if [ "$dev_sha" != "$OPENABL_SHA" ]; then echo "Hash tren may KHONG KHOP ($dev_sha) -> DUNG." >&2; exit 1; fi
    echo "Hash OpenABL tren may KHOP."
    size=$(asroot "stat -c %s $DEV/openabl.elf" | tr -d '\r')
    blocks=$(( (size + 4095) / 4096 ))
    for slot in abl_a abl_b; do
      echo "=== ghi $slot ($size byte) ==="
      asroot "dd if=$DEV/openabl.elf of=/dev/block/by-name/$slot bs=4096 conv=fsync,notrunc 2>&1 | tail -1; sync"
      got=$(asroot "dd if=/dev/block/by-name/$slot bs=4096 count=$blocks 2>/dev/null | sha256sum" | cut -d' ' -f1 | tr -d '\r')
      if [ "$got" = "$OPENABL_SHA" ]; then echo "  $slot: doc lai KHOP."; else echo "  $slot: doc lai KHONG KHOP ($got)" >&2; exit 1; fi
    done
    asroot "rm -f $DEV/openabl.elf"
    echo "Da ghi OpenABL vao abl_a + abl_b. Khoi dong lai de OpenABL nay quyen."
    ;;
  restore)
    [ "${2:-}" = "YES-RESTORE-ABL" ] || { echo "Lenh nay GHI VAO BOOTLOADER cua may. Chay lai voi: restore YES-RESTORE-ABL <file>" >&2; exit 1; }
    f="${3:-}"
    [ -f "$f" ] || { echo "Thieu file ABL de ghi." >&2; exit 1; }
    need_root
    want=$(sha256sum "$f" | cut -d' ' -f1)
    "$ADB" -s "$SER" push "$f" "$DEV/restore.elf" | tail -1
    size=$(asroot "stat -c %s $DEV/restore.elf" | tr -d '\r')
    blocks=$(( (size + 4095) / 4096 ))
    for slot in abl_a abl_b; do
      asroot "dd if=$DEV/restore.elf of=/dev/block/by-name/$slot bs=4096 conv=fsync,notrunc 2>&1 | tail -1; sync"
      got=$(asroot "dd if=/dev/block/by-name/$slot bs=4096 count=$blocks 2>/dev/null | sha256sum" | cut -d' ' -f1 | tr -d '\r')
      if [ "$got" = "$want" ]; then echo "$slot: doc lai KHOP."; else echo "$slot: doc lai KHONG KHOP" >&2; exit 1; fi
    done
    echo "Da ghi lai ABL vao abl_a + abl_b."
    ;;
  *)
    sed -n '2,13p' "$0"
    exit 1
    ;;
esac
