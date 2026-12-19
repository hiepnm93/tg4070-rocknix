#!/usr/bin/env bash
# Đọc thông tin máy TrimUI Brick Hammer Pro U (TG4070) qua adb. CHỈ ĐỌC, không ghi gì vào máy.
# Chạy từ Git Bash: bash device-info.sh [serial]
set -u
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'
ADB="${ADB:-/c/Users/Admin/platform-tools/adb.exe}"
SER="${1:-}"

g() { grep -E -- "$1" || true; }
prop() { "$ADB" $SER shell getprop | g "$1" | sed 's/^\[//; s/\]$//; s/\] : / = /'; }

echo "===== 1. Danh sách thiết bị ====="
"$ADB" devices -l | grep -v -E '^\*|^$'

echo; echo "===== 2. Nhận dạng / bản Android ====="
prop '^\[(ro\.product\.(system\.)?(manufacturer|brand|model|name|device|marketname)|ro\.build\.(version\.(release|sdk|security_patch)|display\.id|fingerprint|date\.utc|type|tags|flavor)|ro\.vendor\.build\.security_patch|ro\.build\.version\.incremental)'

echo; echo "===== 3. Chip / kiến trúc ====="
prop '^\[(ro\.soc\.(manufacturer|model)|ro\.board\.platform|ro\.hardware(\.sku)?|ro\.boot\.hardware|ro\.product\.cpu\.abilist|ro\.arch)'

echo; echo "===== 4. Bootloader / verified boot / A-B (quan trọng) ====="
prop '^\[(ro\.boot\.(flash\.locked|verifiedbootstate|vbmeta\.device_state|verifiedboot|avb_version|dynamic_partitions|slot_suffix|securizable|rpmb_state|device_state)|ro\.secure|ro\.debuggable|service\.adb\.root|ro\.virtual_ab\.enabled|sys\.oem_unlock_allowed|ro\.oem_unlock_supported|persist\.sys\.oem_unlock_enabled|ro\.boottime\.avb_version|init\.svc\.adbd|ro\.adb\.secure)'
echo "-- uname --"; "$ADB" $SER shell uname -a
echo "-- id của shell adb --"; "$ADB" $SER shell id
echo "-- su có sẵn? --"; "$ADB" $SER shell 'command -v su || echo "không có su trong PATH"'
echo "-- OEM unlocking (settings) --"
for k in adb_enabled development_settings_enabled; do
  printf '%s = ' "$k"; "$ADB" $SER shell settings get global "$k"
done

echo; echo "===== 5. Kernel / SELinux ====="
prop '^\[(ro\.build\.selinux|ro\.boot\.selinux|ro\.boot\. forcing|ro\.boot\.init_rc)'

echo; echo "===== 6. Phân vùng (cần root mới xem được by-name) ====="
echo "-- /proc/partitions --"; "$ADB" $SER shell cat /proc/partitions 2>&1 | head -40
echo "-- /dev/block/by-name (thường bị permission denied nếu chưa root) --"
"$ADB" $SER shell 'ls -l /dev/block/by-name 2>&1 | head -60'
echo "-- mount điểm quan trọng --"
"$ADB" $SER shell 'mount 2>/dev/null | grep -E " /data | / | /system | /vendor | /product " | cut -c1-200'

echo; echo "===== 7. Bộ nhớ / thẻ SD ====="
"$ADB" $SER shell 'df -h /data /sdcard 2>/dev/null'
echo "-- volumes --"; "$ADB" $SER shell sm list-volumes all 2>&1 | head -20
echo "-- /storage --"; "$ADB" $SER shell ls /storage 2>&1

echo; echo "===== 8. Màn hình / cảm ứng / pin / mạng ====="
"$ADB" $SER shell 'wm size; wm density'
echo "-- input devices --"
"$ADB" $SER shell 'getevent -pl 2>/dev/null | grep -E "add device|name:" | head -40'
"$ADB" $SER shell dumpsys battery 2>/dev/null | g 'level|status|AC powered|USB powered'
echo "-- wlan0 IPv4 --"; "$ADB" $SER shell 'ip -4 addr show wlan0 2>/dev/null | grep inet'

echo; echo "===== 9. App liên quan root / linux / cài sẵn (bên ngoài hệ thống) ====="
"$ADB" $SER shell 'pm list packages 2>/dev/null' | grep -i -E 'magisk|kernelsu|apatch|supersu|termux|rocknix|openabl|trimui|gamehub|launcher' | sort
echo "-- số app của người dùng --"; "$ADB" $SER shell 'pm list packages -3 2>/dev/null' | wc -l

echo; echo "===== 10. Root thử nghiệm (không cài gì; nếu có root manager sẽ hiện prompt trên máy) ====="
"$ADB" $SER shell 'su -c id' 2>&1 | head -3
