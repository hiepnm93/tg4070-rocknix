#!/bin/sh
# Bo thu thap chan doan LAN 2 cho ROCKNIX tren TrimUI TG4070.
# Duoc /storage/.config/autostart/zz-sdcard-hook.sh chay voi quyen root ngay sau autostart, o tien trinh nen.
# Lan nay kiem tra:
#  - Wi-Fi sau khi bo sung firmware (board-2.bin) qua "firmware_class.path=/flash/fw" tren dong lenh kernel.
#  - USB khi co cap cam vao PC: VBUS, typec, trang thai UDC; thu vai buoc phuc hoi (CHI trong bo nho).
# Ghi tung phan ra /flash/rocknix-diag.txt (phan vung FAT32 cua the SD, doc duoc tren Windows).
# Cong cu cai / go hook tren the: tools/card-diag.py (trong repo)

OUT=/flash/rocknix-diag.txt
PART=/tmp/rocknix-diag.part

have() { command -v "$1" >/dev/null 2>&1; }
ts() { echo "[$(date '+%T') uptime $(cut -d. -f1 /proc/uptime)s] $*"; }
sec() { echo; echo "################ $* ################"; ts "$*"; }
run() {
  echo "--- \$ $*"
  if have timeout; then timeout 45 "$@" 2>&1; else "$@" 2>&1; fi
}
shrun() {
  echo "--- \$ $1"
  if have timeout; then timeout 45 sh -c "$1" 2>&1; else sh -c "$1" 2>&1; fi
}
wlan_name() { ls /sys/class/net 2>/dev/null | grep '^wlan' | head -n1; }
dmesg_new() {  # dong dmesg moi ke tu dong thu $1, loc theo tu khoa wifi / usb
  dmesg 2>/dev/null | tail -n +"$(($1 + 1))" | grep -i -E "ath10k|wcn|wlan|wifi|remoteproc|firmware|mac80211|cfg80211|usb|dwc3|typec|ucsi|glink|role|udc|gadget|ncm|phy|vbus|charger" | tail -n 100
}

# Binh thuong /flash la chi doc: mo de ghi trong gang tat, ghi xong dong lai ngay.
flash_rw() { mount -o remount,rw /flash 2>/dev/null; }
flash_ro() { sync; mount -o remount,ro /flash 2>/dev/null; }
flush() {
  flash_rw
  if cat "$PART" >"$OUT" 2>/dev/null; then r=OK; else r=LOI; fi
  echo "[flush $r $(date '+%T')]"
  sync
  flash_ro
}

wifi_report() {  # $1 = nhan
  WLAN=$(wlan_name)
  sec "WI-FI: $1 (wlan=[$WLAN])"
  run ls /sys/class/net
  run rfkill list
  run iw dev
  shrun 'dmesg | grep -i -E "ath10k|wcn|wpss|wlan|mac80211|cfg80211|regulat" | tail -n 70'
  run nmcli device
  run nmcli radio
  if [ -n "$WLAN" ]; then
    shrun 'iw phy 2>&1 | head -n 60'
    run iw reg get
    shrun 'nmcli -w 15 dev wifi rescan 2>&1'
    sleep 6
    shrun 'nmcli -w 10 device wifi list 2>&1 | head -n 40'
    shrun 'timeout 30 iw dev '"$WLAN"' scan 2>&1 | grep -E "^BSS |freq:|signal:|SSID:" | head -n 100'
    shrun 'wifictl list 2>&1 | head -n 30'
    shrun 'iw dev '"$WLAN"' link 2>&1'
  fi
  flush
}

usb_sample() {  # $1 = nhan
  UDC=$(ls -1 /sys/class/udc 2>/dev/null | head -n1)
  echo "[$(date '+%T')] $1: UDC=[$UDC] state=[$(cat "/sys/class/udc/$UDC/state" 2>/dev/null)] speed=[$(cat "/sys/class/udc/$UDC/current_speed" 2>/dev/null)] cdcUDC=[$(cat /sys/kernel/config/usb_gadget/cdc/UDC 2>/dev/null)] mtpUDC=[$(cat /sys/kernel/config/usb_gadget/mtp/UDC 2>/dev/null)]"
  echo "    data_role=[$(cat /sys/class/typec/port0/data_role 2>/dev/null)] power_role=[$(cat /sys/class/typec/port0/power_role 2>/dev/null)] op_mode=[$(cat /sys/class/typec/port0/power_operation_mode 2>/dev/null)] orientation=[$(cat /sys/class/typec/port0/orientation 2>/dev/null)] partner=[$(ls /sys/class/typec/port0-partner 2>/dev/null | tr '\n' ' ')]"
  for p in /sys/class/power_supply/qcom-battmgr-usb /sys/class/power_supply/ucsi-source-psy-*; do
    [ -d "$p" ] || continue
    echo "    $(basename "$p"): online=[$(cat "$p/online" 2>/dev/null)] usb_type=[$(cat "$p/usb_type" 2>/dev/null)] voltage_now=[$(cat "$p/voltage_now" 2>/dev/null)] current_now=[$(cat "$p/current_now" 2>/dev/null)] status=[$(cat "$p/status" 2>/dev/null)]"
  done
  echo "    battery: status=[$(cat /sys/class/power_supply/battery/status 2>/dev/null)] capacity=[$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)]"
}

umask 077
: >"$PART" 2>/dev/null || PART=/var/tmp/rocknix-diag.part
exec >>"$PART" 2>&1

echo "===== ROCKNIX diag lan 2 $(date '+%F %T') ====="
ts "MARK 1: autostart da goi script, uid=$(id -u)"
echo "cmdline: $(cat /proc/cmdline 2>&1)"
echo "firmware_class.path = [$(cat /sys/module/firmware_class/parameters/path 2>&1)]"
shrun 'ls -la /flash/fw/ath10k/WCN3990/hw1.0 2>&1'
shrun 'dmesg | grep -i -E "ath10k|wcn|wpss" | tail -n 40'
flush

sleep 25
wifi_report "sau 25 giay"

WLAN=$(wlan_name)
if [ -z "$WLAN" ]; then
  sec "WI-FI: chua co wlan -> thu nap lai ath10k_snoc"
  N=$(dmesg | wc -l)
  modprobe -r ath10k_snoc 2>&1
  echo "rc rmmod=$?"
  sleep 2
  modprobe ath10k_snoc 2>&1
  echo "rc modprobe=$?"
  sleep 12
  dmesg_new "$N"
  WLAN=$(wlan_name)
  echo "wlan sau nap lai: [$WLAN]"
  flush
  if [ -z "$WLAN" ]; then
    sec "WI-FI: van chua co wlan -> thu buoc ghi vao tham so path roi nap lai"
    N=$(dmesg | wc -l)
    echo /flash/fw >/sys/module/firmware_class/parameters/path 2>&1
    echo "rc ghi path=$? ; path = [$(cat /sys/module/firmware_class/parameters/path 2>&1)]"
    modprobe -r ath10k_snoc 2>&1
    sleep 2
    modprobe ath10k_snoc 2>&1
    echo "rc modprobe=$?"
    sleep 12
    dmesg_new "$N"
    WLAN=$(wlan_name)
    echo "wlan sau buoc 2: [$WLAN]"
    flush
  fi
  if [ -z "$WLAN" ]; then
    sec "WI-FI: van chua co wlan -> thu bind-mount bo sung /lib/firmware (chi trong bo nho)"
    N=$(dmesg | wc -l)
    shrun 'ls -la /lib/firmware 2>&1 | head -n 12; readlink -f /lib/firmware'
    mkdir -p /tmp/fwover && mount -t tmpfs tmpfs /tmp/fwover 2>&1
    cp -a /lib/firmware/. /tmp/fwover/ 2>&1 | head -n 5
    mkdir -p /tmp/fwover/ath10k/WCN3990/hw1.0 && cp /flash/fw/ath10k/WCN3990/hw1.0/*.bin /tmp/fwover/ath10k/WCN3990/hw1.0/ 2>&1
    shrun 'ls -la /tmp/fwover /tmp/fwover/ath10k/WCN3990/hw1.0 2>&1 | head -n 30'
    mount --bind /tmp/fwover /lib/firmware 2>&1
    echo "rc bind=$?"
    shrun 'ls -la /lib/firmware/ath10k/WCN3990/hw1.0 2>&1'
    modprobe -r ath10k_snoc 2>&1
    sleep 2
    modprobe ath10k_snoc 2>&1
    echo "rc modprobe=$?"
    sleep 12
    dmesg_new "$N"
  fi
  wifi_report "sau cac buoc thu"
fi

sec "USB: thong tin co ban"
shrun 'for f in port_type data_role power_role preferred_role power_operation_mode usb_power_operation_mode orientation vconn_source usb_capability usb_typec_revision usb_power_delivery_revision supported_accessory_modes; do [ -e "/sys/class/typec/port0/$f" ] && echo "  $f = [$(cat "/sys/class/typec/port0/$f" 2>&1)]"; done; ls /sys/class/typec'
shrun 'ls -la /sys/class/typec/port0-partner 2>&1 | head -n 12'
shrun 'for f in /sys/class/typec/port0-partner/* /sys/class/typec/port0-cable/* /sys/class/typec/port0-plug/*; do [ -f "$f" ] && echo "  $f = [$(cat "$f" 2>&1 | tr "\0\n" "  " | cut -c1-200)]"; done'
shrun 'ls /sys/bus/rpmsg/devices 2>&1'
shrun 'mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null; for f in mode link_state testmode; do [ -e "/sys/kernel/debug/usb/a600000.usb/$f" ] && echo "  debugfs $f = [$(cat "/sys/kernel/debug/usb/a600000.usb/$f" 2>&1 | tr "\n" " " | cut -c1-300)]"; done; ls /sys/kernel/debug/usb/a600000.usb 2>&1 | tr "\n" " "; echo'
shrun 'ls /sys/bus/platform/devices/a600000.usb/ | tr "\n" " "; echo; echo "power/control=[$(cat /sys/bus/platform/devices/a600000.usb/power/control 2>&1)] runtime_status=[$(cat /sys/bus/platform/devices/a600000.usb/power/runtime_status 2>&1)]"'
shrun 'dmesg | grep -i -E "ucsi|typec|pmic.glink|dwc3|usb.*role|vbus|connector|gadget" | tail -n 50'
run /usr/bin/usbgadget
flush

sec "USB: theo doi 40 giay (cap phai cam vao PC)"
N=$(dmesg | wc -l)
usb_sample "t=0s"
i=1
while [ "$i" -le 8 ]; do
  sleep 5
  usb_sample "t=$((i * 5))s"
  i=$((i + 1))
done
echo "dmesg moi trong 40s:"
dmesg_new "$N"
flush

sec "USB: thu cac buoc phuc hoi (chi trong bo nho, khong bao gio ghi 'host')"
UDC=$(ls -1 /sys/class/udc 2>/dev/null | head -n1)
ST=$(cat "/sys/class/udc/$UDC/state" 2>/dev/null)
ON=$(cat /sys/class/power_supply/qcom-battmgr-usb/online 2>/dev/null)
DR=$(cat /sys/class/typec/port0/data_role 2>/dev/null)
PR=$(cat /sys/class/typec/port0/power_role 2>/dev/null)
echo "truoc khi thu: state=[$ST] VBUS online=[$ON] data_role=[$DR] power_role=[$PR]"
if [ "$ON" != "1" ]; then
  echo ">>> KHONG co VBUS tu phia PC (online=0): cap chua cam / PC khong cap dien -> chua the ket luan ve USB."
fi
N=$(dmesg | wc -l)
echo "--- buoc 1: usbgadget network"
verbose=1 /usr/bin/usbgadget network 2>&1
echo "rc=$?"
sleep 5
usb_sample "sau buoc 1"
if [ "$DR" != "device" ] && [ -n "$DR" ]; then
  echo "--- buoc 2: doi data_role sang device (dang: [$DR])"
  echo device >/sys/class/typec/port0/data_role 2>&1
  echo "rc=$?"
  sleep 4
fi
if [ "$PR" != "sink" ] && [ -n "$PR" ]; then
  echo "--- buoc 2b: doi power_role sang sink (dang: [$PR])"
  echo sink >/sys/class/typec/port0/power_role 2>&1
  echo "rc=$?"
  sleep 4
fi
usb_sample "sau buoc 2"
ST=$(cat "/sys/class/udc/$UDC/state" 2>/dev/null)
if [ -n "$UDC" ] && [ "$ST" != "configured" ]; then
  echo "--- buoc 3: ngat roi noi lai soft_connect"
  echo disconnect >"/sys/class/udc/$UDC/soft_connect" 2>&1
  sleep 2
  echo connect >"/sys/class/udc/$UDC/soft_connect" 2>&1
  sleep 8
fi
usb_sample "sau buoc 3"
echo "dmesg moi:"; dmesg_new "$N"
flush
ST=$(cat "/sys/class/udc/$UDC/state" 2>/dev/null)
if [ -n "$UDC" ] && [ "$ST" != "configured" ]; then
  sec "USB: thu che do truyen file (gadget mtp) 15s roi quay lai network"
  N=$(dmesg | wc -l)
  verbose=1 /usr/bin/usbgadget file_transfer 2>&1
  echo "rc=$?"
  sleep 15
  usb_sample "che do file_transfer"
  echo "dmesg moi:"; dmesg_new "$N"
  verbose=1 /usr/bin/usbgadget network 2>&1
  echo "rc=$?"
  sleep 5
  usb_sample "quay lai network"
  flush
fi

sec "KET QUA CUOI"
WLAN=$(wlan_name)
echo "wlan=[$WLAN]"
run nmcli device
usb_sample "cuoi"
shrun 'ip -4 addr show 2>&1 | grep -E "^[0-9]+: |inet "'
shrun 'journalctl -b --no-pager -p warning 2>&1 | grep -i -E "ath10k|wlan|NetworkManager|iwd|usb|dwc3|typec|ucsi|sshd" | tail -n 40'
ts "MARK END: xong het"
echo "===== het ====="
flush
rm -f "$PART" 2>/dev/null
exit 0
