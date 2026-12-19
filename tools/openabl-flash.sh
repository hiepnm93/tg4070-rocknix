#!/usr/bin/env bash
# Thao tac tren TrimUI TG4070 (Brick Hammer Pro U) qua adb / fastboot de cai / go OpenABL cho ROCKNIX.
#
# MAC DINH MOI LENH DEU CHI DOC. Chi 2 lenh GHI VAO MAY va can chuoi xac nhan lam tham so thu 2:
#   openabl-flash.sh flash-abl YES-FLASH-OPENABL         -> ghi OpenABL vao abl_a + abl_b
#   openabl-flash.sh restore-stock-abl YES-RESTORE-ABL   -> ghi lai ABL goc cua TrimUI (hoan tac)
#
# Lenh chi doc:
#   openabl-flash.sh info        -> trang thai adb + bootloader cua may (Android dang chay)
#   openabl-flash.sh bootloader  -> adb reboot bootloader, sua driver fastboot neu can, in fastboot getvar all
#   openabl-flash.sh fastboot-info
#   openabl-flash.sh reboot      -> khoi dong lai tu fastboot
#   openabl-flash.sh android     -> khoi dong lai tu Android
set -u
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

PT="${PLATFORM_TOOLS:-/c/Users/Admin/platform-tools}"   # dat PLATFORM_TOOLS=/duong/dan/platform-tools neu khac
ADB="$PT/adb.exe"
FASTBOOT="$PT/fastboot.exe"
# OpenABL cap serial adb khac bootloader goc -> tu lay may dau tien adb thay (hoac dat SERIAL=...)
SER="${SERIAL:-$("$ADB" devices | awk 'NR>1 && NF>=2 {print $1; exit}')}"
DIR_WIN="${TG4070_WORK_WIN:-D:/Downloads/rocknix-tg4070}"   # thu muc chua image-esp/ (OpenABL) + backup-abl/
DIR="${TG4070_WORK:-/d/Downloads/rocknix-tg4070}"
OPENABL="$DIR_WIN/image-esp/openabl/abl_signed-SM6450.elf"
OPENABL_SHA='b4431158f594f5b529f6c689c868b30c8cb8c56299034836151243c877c3d77f'
STOCK="$DIR_WIN/backup-abl/abl_stock_TG4070_20261207.105831.elf"
STOCK_SHA='4bcf18b7f01eb6694770380cfa66a7a13f0bd56eb233ab58566e4d4745712586'
FIXDRV="$(cygpath -w "$(dirname "$0")/fix-adb-driver.ps1")"   # cung thu muc voi script nay

check_sha() {  # $1=file (win path dang D:/...) $2=sha mong doi
  local got p
  p="$(echo "$1" | sed -E 's#^([A-Za-z]):(.*)$#/\L\1\E\2#')"   # D:/x -> /d/x cho cac lenh cua Git Bash
  got=$(sha256sum "$p" | cut -d' ' -f1)
  if [ "$got" != "$2" ]; then echo "SAI HASH $1: '$got' != '$2' -> DUNG, khong flash." >&2; exit 1; fi
  echo "Hash OK: $(basename "$1") ($got)"
}

wait_fastboot() {  # cho fastboot thay may, neu khong thy thi thu sua driver WinUSB
  local i
  for i in 1 2 3 4 5 6; do
    if "$FASTBOOT" devices | grep -q -v '^$'; then return 0; fi
    sleep 2
  done
  echo "fastboot chua thay may -> thu them DeviceInterfaceGUIDs cho interface fastboot ..."
  powershell -NoProfile -ExecutionPolicy Bypass -File "$FIXDRV"
  for i in 1 2 3 4 5 6; do
    if "$FASTBOOT" devices | grep -q -v '^$'; then return 0; fi
    sleep 2
  done
  return 1
}

case "${1:-}" in
  info)
    "$ADB" devices -l | grep -v -E '^\*|^$'
    echo "flash.locked (0 = bootloader DA MO): $("$ADB" -s "$SER" shell getprop ro.boot.flash.locked | tr -d '\r')"
    echo "verifiedbootstate: $("$ADB" -s "$SER" shell getprop ro.boot.verifiedbootstate | tr -d '\r')"
    echo "slot hien tai: $("$ADB" -s "$SER" shell getprop ro.boot.slot_suffix | tr -d '\r')"
    echo "firmware: $("$ADB" -s "$SER" shell getprop ro.build.display.id | tr -d '\r')"
    "$ADB" -s "$SER" shell dumpsys battery | grep -E 'level|USB powered'
    ;;
  bootloader)
    "$ADB" -s "$SER" reboot bootloader || { echo "adb reboot that bai" >&2; exit 1; }
    echo "Da lenh reboot bootloader, cho fastboot ..."
    wait_fastboot || { echo "KHONG thay may o che do fastboot. Kiem ny (may can giu Vol- luc bat nguon?) hoac cab." >&2; exit 1; }
    "$FASTBOOT" devices
    "$FASTBOOT" getvar all 2>&1 | grep -v '^$'
    ;;
  fastboot-info)
    "$FASTBOOT" devices
    "$FASTBOOT" getvar all 2>&1 | grep -v '^$'
    ;;
  flash-abl)
    [ "${2:-}" = "YES-FLASH-OPENABL" ] || { echo "Lenh nay GHI VAO BOOTLOADER cua may. Chay lai voi: flash-abl YES-FLASH-OPENABL" >&2; exit 1; }
    [ -f "$DIR/image-esp/openabl/abl_signed-SM6450.elf" ] || { echo "Thieu $OPENABL" >&2; exit 1; }
    wait_fastboot || { echo "Khong thay may o che do fastboot (chay: openabl-flash.sh bootloader)" >&2; exit 1; }
    check_sha "$OPENABL" "$OPENABL_SHA"
    "$FASTBOOT" flash abl_a "$OPENABL" || { echo "FLASH abl_a THAT BAI" >&2; exit 1; }
    "$FASTBOOT" flash abl_b "$OPENABL" || { echo "FLASH abl_b THAT BAI (abl_a da ghi OpenABL)" >&2; exit 1; }
    echo "Da ghi OpenABL vao abl_a + abl_b."
    echo "Tat may, gio Vol- roi bat nguon de mo menu OpenABL -> Start Linux."
    ;;
  restore-stock-abl)
    [ "${2:-}" = "YES-RESTORE-ABL" ] || { echo "Lenh nay GHI VAO BOOTLOADER cua may. Chay lai voi: restore-stock-abl YES-RESTORE-ABL" >&2; exit 1; }
    [ -f "$DIR/backup-abl/abl_stock_TG4070_20261207.105831.elf" ] || { echo "Thieu $STOCK" >&2; exit 1; }
    wait_fastboot || { echo "Khong thay may o che do fastboot" >&2; exit 1; }
    check_sha "$STOCK" "$STOCK_SHA"
    "$FASTBOOT" flash abl_a "$STOCK" || { echo "FLASH abl_a THAT BAI" >&2; exit 1; }
    "$FASTBOOT" flash abl_b "$STOCK" || { echo "FLASH abl_b THAT BAI" >&2; exit 1; }
    echo "Da tra lai ABL goc vao abl_a + abl_b."
    ;;
  reboot)
    "$FASTBOOT" reboot
    ;;
  android)
    "$ADB" -s "$SER" reboot
    ;;
  *)
    sed -n '2,13p' "$0"
    exit 1
    ;;
esac
