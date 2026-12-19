# SSH và USB trên ROCKNIX (TrimUI TG4070 / SM6450)

Đã kiểm trên máy 19/12/2026, ROCKNIX 20261202.

## SSH

- `sshd` của ROCKNIX **chỉ start** khi một trong hai điều kiện đúng:
  - dòng lệnh kernel có từ `ssh` → thêm `ssh` vào dòng `options` của `loader/entries/rocknix.conf`
    (`wifi-fix/apply.py apply <ổ> --ssh` hoặc `wifi-fix/on-device.sh apply --ssh` làm luôn việc này);
  - hoặc có file `/storage/.cache/services/sshd.conf`.
  Unit systemd dùng `ConditionKernelCommandLine=|ssh`.
- Home của `root` là `/storage`. Khóa công khai đặt ở `/storage/.ssh/authorized_keys`:

  ```sh
  mkdir -p /storage/.ssh && chmod 700 /storage/.ssh
  # nội dung file ~/.ssh/id_ed25519.pub của PC, mỗi khóa 1 dòng
  chmod 600 /storage/.ssh/authorized_keys
  ```

  Khi máy chưa có mạng lẫn SSH, có thể đưa khóa bằng hook initramfs từ thẻ SD (`tools/card-diag.py`, xem `docs/05-ghi-chu-ky-thuat.md`).
- Kết nối:
  - qua Wi‑Fi/LAN: `ssh root@<IP>` (IP hiện trên thanh trạng thái của EmulationStation; DHCP, có thể đổi).
  - qua cáp USB: `ssh -b 169.254.170.1 root@169.254.170.2` (xem mục USB bên dưới).
- Từ Git Bash trên Windows: `MSYS_NO_PATHCONV=1` để Git Bash không tự sửa đường dẫn kiểu `/storage/…`,
  và truyền script qua stdin thay vì gõ lệnh dài:

  ```sh
  MSYS_NO_PATHCONV=1 ssh root@<IP> 'sh -s' < script.sh            # script không có đối số
  MSYS_NO_PATHCONV=1 ssh root@<IP> 'sh -s' -- vi < script.sh       # có đối số
  MSYS_NO_PATHCONV=1 scp -r wifi-fix root@<IP>:/tmp/               # chép cả thư mục
  ```

## USB

Máy cắm vào PC bằng cáp USB‑C ở cạnh máy. Trên build này cổng USB chỉ làm việc ở chế độ **peripheral**
(ROCKNIX dùng "USB gadget"), có 2 chế độ và trạng thái được ghi vào `/storage/.cache/usbgadget/usbgadget.conf`
(giữ nguyên sau khi reboot):

| Lệnh (trong SSH) | Máy hiện với PC là | PC nhận |
|---|---|---|
| `usbgadget network` | card mạng USB (CDC‑NCM) | card "UsbNcm Host Device", PC `169.254.170.1`, máy `169.254.170.2` |
| `usbgadget file_transfer` | thiết bị MTP "ROCKNIX Device" | thấy thư mục `/storage/roms` |
| `usbgadget disabled` | không có gì | — |

- Mặc định sau khi cài là `network` → có SSH qua USB mà **không cần Wi‑Fi** (tiện khi Wi‑Fi đang hỏng).
- Chỉ chạy ở high‑speed (USB 2.0, 480 Mbit/s). Đo thực tế: ping 1 ms, `scp` 10 MB mất ~0,7 s.
- VID:PID của gadget: `1D6B:0104` (NCM) và `1D6B:0100` (MTP). Windows tự nhận driver, không cần cài gì.
- **Nếu PC cũng có địa chỉ 169.254.x.x khác** (Wi‑Fi chưa có DHCP → APIPA, hoặc Tailscale) Windows sẽ không
  coi `169.254.170.2` là "on‑link" → phải buộc gói tin đi từ card mạng USB: `ping -S 169.254.170.1 169.254.170.2`,
  `ssh -b 169.254.170.1 root@169.254.170.2` (`tools/check-link.ps1` để kiểm).
- Khi cắm cáp, `dmesg` lặp dòng `power_supply qcom-battmgr-usb: driver reporting unavailable enum value 9` — vô hại.
  Muốn biết cáp đã có điện chưa: `cat /sys/class/power_supply/qcom-battmgr-usb/online` (1 = đã cắm).
- **Chế độ host KHÔNG chạy** trên build này (đã đọc device tree trên máy): connector Type‑C
  (`/pmic-glink/connector@0`) khai `data-role = dual`, `power-role = dual` nhưng không nối tới role‑switch của
  controller dwc3 (`a600000.usb`), còn dwc3 để `role-switch-default-mode = peripheral`.
  → cắm adapter Ethernet‑USB, USB OTG, bàn phím… vào máy sẽ **không nhận**. Sửa được thì phải sửa DTS/kernel upstream.

## Một vài lệnh hay dùng trên máy

```sh
cat /proc/cmdline                                  # dòng lệnh kernel đang chạy
ls /sys/class/net                                  # wlan0 có chưa
dmesg | grep -i ath10k | tail                      # trạng thái Wi‑Fi
systemctl restart essway                           # khởi động lại giao diện (EmulationStation + Sway)
ls -la /flash; mount | grep /flash                 # phân vùng boot (FAT32, chỉ đọc)
```
