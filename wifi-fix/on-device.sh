#!/bin/sh
# Fix Wi-Fi cho ROCKNIX trên TrimUI Brick Hammer Pro U (TG4070, SM6450) — chạy NGAY TRÊN MÁY đang chạy ROCKNIX
# (qua SSH, không cần rút thẻ). Cùng cách sửa với apply.py, xem README.md, mục "Fix Wi-Fi".
#
# Trên PC:   scp -r wifi-fix root@<ip máy>:/tmp/
# Rồi trên máy (SSH):
#   sh /tmp/wifi-fix/on-device.sh apply [--ssh]     áp dụng; --ssh = thêm luôn `ssh` để bật sshd. Cần reboot.
#   sh /tmp/wifi-fix/on-device.sh status            xem tình trạng, không ghi gì
#   sh /tmp/wifi-fix/on-device.sh remove [--ssh]    gỡ fix (Wi-Fi sẽ hết chạy); --ssh = gỡ luôn `ssh`
#
# /flash (phân vùng FAT32 của thẻ) được mount chỉ đọc: script tự remount rw trong lúc sửa rồi trả lại ro.
# Chạy nhiều lần vẫn an toàn. Bản gốc của rocknix.conf được giữ ở rocknix.conf.bak.
set -u

CMD="${1:-status}"
WITH_SSH=0
[ "${2:-}" = "--ssh" ] && WITH_SSH=1
case "$CMD" in apply|status|remove) ;; *) sed -n '2,12p' "$0"; exit 2 ;; esac

FLASH="${TG4070_FLASH_DIR:-/flash}"     # ghi đè được để thử trên thư mục thường
FLASH="${FLASH%/}"
CONF="$FLASH/loader/entries/rocknix.conf"
HERE="$(cd "$(dirname "$0")" && pwd)"
FW="$HERE/fw/ath10k/WCN3990/hw1.0"
FWDST="$FLASH/fw/ath10k/WCN3990/hw1.0"
TOKEN="firmware_class.path=/flash/fw"
SSH_TOKEN="ssh"
B1="c49d2f1894de6edc0ab0c8c9a17ca0328703747c49b6e9428f1de501c2c02c1d"
B2="fef6539e0127579536bc977be57a90d018b83f2931fedc3a8870fbe38d6c4127"
RW=0

die() { echo "DỪNG: $*"; exit 1; }

on_exit() {
  if [ "$RW" = 1 ]; then
    sync
    mount -o remount,ro "$FLASH" || echo "CẢNH BÁO: không remount ro được $FLASH — kiểm tra: mount | grep /flash"
  fi
}
trap on_exit EXIT

hash_ok() {  # $1 = file, $2 = sha256 mong đợi
  [ -f "$1" ] && [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$2" ]
}

has_token() { case " $1 " in *" $2 "*) return 0 ;; esac; return 1; }

read_opts() {  # in token của dòng options; dừng nếu không đúng 1 dòng
  n="$(awk '$1=="options"' "$CONF" | wc -l)"
  [ "$n" = 1 ] || die "mong đúng 1 dòng options trong $CONF, thấy $n"
  awk '$1=="options"{ $1=""; sub(/^ /,""); print }' "$CONF"
}

write_opts() {  # $1 = token mới của dòng options
  awk -v o="$1" '$1=="options"{ print "options    " o; next } { print }' "$CONF" > /tmp/rocknix.conf.new \
    || die "không ghi được /tmp/rocknix.conf.new"
  cat /tmp/rocknix.conf.new > "$CONF" || die "không ghi được $CONF"
  rm -f /tmp/rocknix.conf.new
}

drop_tokens() {  # $1 = token, các tham số sau = token cần bỏ; in token còn lại
  list="$1"
  shift
  printf '%s\n' "$list" | tr ' ' '\n' | while read -r t; do
    skip=0
    for d in "$@"; do [ "$t" = "$d" ] && skip=1; done
    [ "$skip" = 0 ] && printf '%s\n' "$t"
  done | tr '\n' ' ' | sed 's/ $//'
}

report() {  # $1 = token của dòng options; trả 0 nếu fix đã đủ
  rep_opts="$1"
  rep_ok=1
  echo "$CONF:"
  echo "  options    $rep_opts"
  for t in "$TOKEN" "$SSH_TOKEN"; do
    if has_token "$rep_opts" "$t"; then echo "  [x] $t"; else echo "  [ ] $t"; fi
  done
  for f in board-2.bin firmware-5.bin; do
    want="$B1"; [ "$f" = firmware-5.bin ] && want="$B2"
    if hash_ok "$FWDST/$f" "$want"; then
      echo "  [x] fw/ath10k/WCN3990/hw1.0/$f"
    else
      if [ -f "$FWDST/$f" ]; then echo "  [ ] fw/ath10k/WCN3990/hw1.0/$f (KHÁC hash — không đụng vào)"; else echo "  [ ] fw/ath10k/WCN3990/hw1.0/$f (không có)"; fi
      rep_ok=0
    fi
  done
  if grep -q -w -- "$TOKEN" /proc/cmdline; then rep_run=có; else rep_run=không; fi
  if [ -e /sys/class/net/wlan0 ]; then rep_wlan=có; else rep_wlan=không; fi
  echo "  kernel đang chạy: $rep_run '$TOKEN'; wlan0: $rep_wlan"
  [ "$rep_ok" = 1 ] && has_token "$rep_opts" "$TOKEN"
}

[ -f "$CONF" ] || die "không thấy $CONF — máy này không boot ROCKNIX từ '$FLASH'?"
[ -f "$FW/board-2.bin" ] || die "không thấy $FW/board-2.bin — chép cả thư mục wifi-fix sang máy chưa?"
hash_ok "$FW/board-2.bin" "$B1" || die "board-2.bin nguồn sai hash"
hash_ok "$FW/firmware-5.bin" "$B2" || die "firmware-5.bin nguồn sai hash"

opts="$(read_opts)"

if [ "$CMD" = status ]; then
  if report "$opts"; then echo "=> Đã fix Wi-Fi."; else echo "=> Chưa fix Wi-Fi."; fi
  exit 0
fi

need_fw=0
hash_ok "$FWDST/board-2.bin" "$B1" && hash_ok "$FWDST/firmware-5.bin" "$B2" || need_fw=1

if [ "$CMD" = apply ]; then
  new="$opts"
  has_token "$new" "$TOKEN" || new="$new $TOKEN"
  if [ "$WITH_SSH" = 1 ]; then has_token "$new" "$SSH_TOKEN" || new="$new $SSH_TOKEN"; fi
  if [ "$new" = "$opts" ] && [ "$need_fw" = 0 ]; then
    echo "Đã có sẵn, không cần sửa gì."
    report "$opts"
    exit 0
  fi
  if mount | grep -q " on $FLASH "; then
    mount -o remount,rw "$FLASH" || die "không remount rw được $FLASH"
    RW=1
  fi
  if [ "$new" != "$opts" ]; then
    [ -f "$CONF.bak" ] || { cp "$CONF" "$CONF.bak" && echo "Đã sao lưu bản gốc -> $CONF.bak"; }
    echo "  cũ: options    $opts"
    echo "  mới: options    $new"
    write_opts "$new"
  fi
  if [ "$need_fw" = 1 ]; then
    mkdir -p "$FWDST" || die "không tạo được thư mục fw"
    cp "$FW/board-2.bin" "$FW/firmware-5.bin" "$FWDST/" || die "không chép được firmware"
    chmod 0644 "$FWDST"/*.bin 2>/dev/null
    echo "Đã chép firmware vào $FWDST/"
  fi
  sync
  if report "$(read_opts)" >/dev/null; then
    echo "XONG. Reboot để có hiệu lực."
  else
    die "kiểm tra lại sau khi ghi thấy chưa đủ — xem các dòng [ ] ở trên"
  fi
  exit 0
fi

# remove
if [ "$WITH_SSH" = 1 ]; then new="$(drop_tokens "$opts" "$TOKEN" "$SSH_TOKEN")"; else new="$(drop_tokens "$opts" "$TOKEN")"; fi
if mount | grep -q " on $FLASH "; then
  mount -o remount,rw "$FLASH" || die "không remount rw được $FLASH"
  RW=1
fi
if [ "$new" != "$opts" ]; then
  write_opts "$new"
  echo "Đã sửa $CONF:"
  echo "  cũ: options    $opts"
  echo "  mới: options    $new"
fi
for f in board-2.bin firmware-5.bin; do
  want="$B1"; [ "$f" = firmware-5.bin ] && want="$B2"
  if hash_ok "$FWDST/$f" "$want"; then rm -f "$FWDST/$f" && echo "Đã xoá fw/ath10k/WCN3990/hw1.0/$f"; fi
done
rmdir "$FWDST" "$FLASH/fw/ath10k/WCN3990" "$FLASH/fw/ath10k" "$FLASH/fw" 2>/dev/null
sync
report "$(read_opts)" >/dev/null
report "$(read_opts)"
echo "Đã gỡ fix. Wi-Fi sẽ hết chạy sau lần boot tới (trừ khi bản ROCKNIX mới hơn đã tự có firmware)."
