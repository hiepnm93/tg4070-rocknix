#!/usr/bin/env bash
# Nang cap / thay OpenABL tren TrimUI TG4070 TU TRONG ANDROID (adb root + dd), lam theo dung thu tu
# cua trinh tu cap nhat cua OpenABL (README: "Firmware updates"):
#   1. kiem tra image moi so voi image dang chay (abl-check.py - logic AblImageRead/AblImageMismatch)
#   2. ghi slot KHONG hoat dong truoc, doc lai (toi da 3 lan)
#   3. roi moi ghi slot DANG CHAY, doc lai (toi da 3 lan)
#   4. slot nao van loi thi ghi tra image cu vao slot do
#
# Chi doc / kiem tra:
#   android-openabl-upgrade.sh check <file-moi.elf> <sha256-mong-doi> <file-dang-chay.elf>
# GHI VAO BOOTLOADER (can chuoi xac nhan):
#   android-openabl-upgrade.sh upgrade YES-UPGRADE-OPENABL <file-moi.elf> <sha256-mong-doi> <file-dang-chay.elf>
#
# <file-dang-chay.elf> phai trung khop byte voi abl_a va abl_b dang nam tren may (script tu doi chieu).
set -u
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

ADB="${TG4070_ADB:-/c/Users/Admin/platform-tools/adb.exe}"
# OpenABL cap serial adb khac bootloader goc -> tu lay may dau tien adb thay (hoac dat SERIAL=...)
SER="${SERIAL:-$("$ADB" devices | awk 'NR>1 && NF>=2 {print $1; exit}')}"
DEV=/data/local/tmp/openabl-work
ABL_SIZE=1048576
HERE="$(cd "$(dirname "$0")" && pwd)"

die() { echo "DUNG: $*" >&2; exit 1; }
asroot() {
  if [ "$("$ADB" -s "$SER" shell id -u 2>/dev/null | tr -d '\r')" != "0" ]; then
    "$ADB" -s "$SER" root >/dev/null 2>&1
    "$ADB" -s "$SER" wait-for-device
    sleep 2
  fi
  "$ADB" -s "$SER" shell "$@"
}
sha_of() { sha256sum "$1" | cut -d' ' -f1; }

# ---------- kiem tra (khong ghi) ----------
do_check() {
  local new="$1" want="$2" cur="$3"
  [ -f "$new" ] || die "không thấy file mới $new"
  [ -f "$cur" ] || die "không thấy file đang chạy $cur"
  [ "$(sha_of "$new")" = "$want" ] || die "hash file mới KHÔNG khớp sha256 truyền vào"
  echo "1. Hash file mới khớp: $want"
  python -I -X utf8 "$(cygpath -m "$HERE/abl-check.py")" "$(cygpath -m "$cur")" "$(cygpath -m "$new")" "$ABL_SIZE" || die "image mới không qua kiểm tra cấu trúc"
  echo "2. Image mới khớp image đang chạy, vừa partition abl"
  local u
  u=$(asroot id -u | tr -d '\r')
  [ "$u" = "0" ] || die "không có root (uid=$u)"
  local level
  level=$(asroot "dumpsys battery" | tr -d '\r' | awk '/level/ {print $2}')
  [ -n "$level" ] && [ "$level" -ge 30 ] || die "pin ${level:-?}% < 30%"
  echo "3. Root OK, pin $level%"
  local cur_sha cur_size blocks ha hb slot
  cur_sha=$(sha_of "$cur")
  cur_size=$(stat -c %s "$cur")
  blocks=$(( (cur_size + 4095) / 4096 ))
  ha=$(asroot "dd if=/dev/block/by-name/abl_a bs=4096 count=$blocks 2>/dev/null | sha256sum" | cut -d' ' -f1 | tr -d '\r')
  hb=$(asroot "dd if=/dev/block/by-name/abl_b bs=4096 count=$blocks 2>/dev/null | sha256sum" | cut -d' ' -f1 | tr -d '\r')
  [ "$ha" = "$cur_sha" ] || die "abl_a trên máy không khớp '$cur' ($ha != $cur_sha) -> không rõ image đang chạy là gì"
  [ "$hb" = "$cur_sha" ] || die "abl_b trên máy không khớp '$cur' ($hb != $cur_sha)"
  echo "4. abl_a và abl_b trên máy đúng là image đang chạy: $cur_sha"
  slot=$(asroot "getprop ro.boot.slot_suffix" | tr -d '\r')
  [ "$slot" = "_a" ] || [ "$slot" = "_b" ] || die "slot đang chạy lạ: '$slot'"
  ACTIVE="abl$slot"
  [ "$slot" = "_a" ] && INACTIVE="abl_b" || INACTIVE="abl_a"
  echo "5. Slot đang chạy: $ACTIVE ; slot không hoạt động: $INACTIVE"
}

write_slot() {  # $1=slot $2=file tren may $3=sha mong doi $4=kich thuoc ; return 0 neu doc lai khop
  local slot="$1" f="$2" want="$3" size="$4" tries got
  local blocks=$(( (size + 4095) / 4096 ))
  for tries in 1 2 3; do
    asroot "dd if=$f of=/dev/block/by-name/$slot bs=4096 conv=fsync,notrunc >/dev/null 2>&1; sync"
    got=$(asroot "dd if=/dev/block/by-name/$slot bs=4096 count=$blocks 2>/dev/null | sha256sum" | cut -d' ' -f1 | tr -d '\r')
    if [ "$got" = "$want" ]; then echo "   $slot: lần $tries đọc lại KHỚP"; return 0; fi
    echo "   $slot: lần $tries đọc lại KHÔNG khớp ($got)" >&2
  done
  return 1
}

case "${1:-}" in
  check)
    [ $# -eq 4 ] || { sed -n '11,17p' "$0"; exit 1; }
    do_check "$2" "$3" "$4"
    echo "KẾT QUẢ: mọi kiểm tra qua (chưa ghi gì)."
    ;;
  upgrade)
    [ "${2:-}" = "YES-UPGRADE-OPENABL" ] && [ $# -eq 5 ] || { echo "Lệnh này GHI VÀO BOOTLOADER. Chạy: upgrade YES-UPGRADE-OPENABL <file-mới> <sha256> <file-đang-chạy>" >&2; exit 1; }
    do_check "$3" "$4" "$5"
    new="$3"; want="$4"; cur="$5"
    new_size=$(stat -c %s "$new"); cur_size=$(stat -c %s "$cur"); cur_sha=$(sha_of "$cur")
    asroot "mkdir -p $DEV"
    "$ADB" -s "$SER" push "$(cygpath -m "$new")" "$DEV/new.elf" | tail -1
    "$ADB" -s "$SER" push "$(cygpath -m "$cur")" "$DEV/cur.elf" | tail -1
    [ "$(asroot "sha256sum $DEV/new.elf" | cut -d' ' -f1 | tr -d '\r')" = "$want" ] || die "file mới trên máy bị hỏng khi chép"
    [ "$(asroot "sha256sum $DEV/cur.elf" | cut -d' ' -f1 | tr -d '\r')" = "$cur_sha" ] || die "file đang chạy trên máy bị hỏng khi chép"
    echo "6. Đã chép 2 file lên máy, hash khớp"
    echo "=== GHI $INACTIVE (không hoạt động) ==="
    if ! write_slot "$INACTIVE" "$DEV/new.elf" "$want" "$new_size"; then
      echo "LỖI: ghi trả image cũ vào $INACTIVE" >&2
      write_slot "$INACTIVE" "$DEV/cur.elf" "$cur_sha" "$cur_size" || echo "CẢNH BÁO: không ghi trả được $INACTIVE" >&2
      die "slot đang chạy $ACTIVE chưa bị đụng."
    fi
    echo "=== GHI $ACTIVE (đang chạy) ==="
    if ! write_slot "$ACTIVE" "$DEV/new.elf" "$want" "$new_size"; then
      echo "LỖI: ghi trả image cũ vào $ACTIVE" >&2
      write_slot "$ACTIVE" "$DEV/cur.elf" "$cur_sha" "$cur_size" || echo "CẢNH BÁO NGHIÊM TRỌNG: $ACTIVE không khớp image mới lẫn image cũ" >&2
      die "dừng."
    fi
    asroot "rm -f $DEV/new.elf $DEV/cur.elf"
    echo "XONG: OpenABL mới đã nằm ở $INACTIVE và $ACTIVE, đọc lại khớp. Khởi động lại để dùng."
    ;;
  *)
    sed -n '11,17p' "$0"
    exit 1
    ;;
esac
