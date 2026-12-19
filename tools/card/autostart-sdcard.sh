#!/bin/sh
# File nay duoc cai vao /storage/.config/autostart/ cua ROCKNIX boi hook tren the SD
# (tools/card-diag.py trong repo).
# Sau autostart, ROCKNIX chay file nay voi quyen root. No chay /flash/boot-hook.sh
# (nam tren phan vung FAT32 cua the SD, sua duoc tu Windows) o tien trinh nen roi thoat ngay,
# khong chan giao dien. Khong co boot-hook.sh thi khong lam gi.
# Go hoan toan: rm -f /storage/.config/autostart/zz-sdcard-hook.sh
[ -f /flash/boot-hook.sh ] || exit 0
( /bin/sh /flash/boot-hook.sh >/dev/null 2>&1 & )
exit 0
