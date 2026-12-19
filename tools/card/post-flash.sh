# ROCKNIX initramfs nap file nay ngay sau khi mount /flash (xem mount_flash() trong scripts/init).
# Phan thuc nam o diag-hook.sh, chay trong subshell nen loi khong lan sang qua trinh boot.
# Go hook: xoa file nay tren the nho.
( /bin/sh /flash/diag-hook.sh "$disk" ) >/dev/null 2>&1
