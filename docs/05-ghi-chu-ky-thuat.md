# Ghi chú kỹ thuật gặp phải trên ROCKNIX 20261202 (SM6450 / TG4070)

Những điều phải mò mới biết, ghi lại để lần sau không phải mò lại. Đã kiểm trực tiếp trên máy hoặc đọc từ mã nguồn
ROCKNIX tại tag `20261202`.

## Đưa script vào máy khi chưa có mạng, chưa có SSH

- **`systemd.run=` trên dòng lệnh kernel KHÔNG chạy được**: gói systemd của ROCKNIX xoá mọi generator trừ
  `systemd-debug-generator` (`systemd.run=` thuộc `systemd-run-generator`), và generator này mặc định
  `SuccessAction=exit` / `FailureAction=exit` → lệnh xong là **tắt máy**. (`systemd.wants=`, `systemd.mask=` vẫn dùng được.)
- `/flash` (FAT32) được mount `ro,noatime` → muốn ghi phải `mount -o remount,rw /flash`, xong trả lại
  `mount -o remount,ro /flash`. (Không gọi `mount_part`/`mount_common` của init để làm việc này.)
- Initramfs nạp các hook từ `/flash` nếu có: `post-flash.sh` (ngay sau khi mount `/flash`, có biến `$boot`, `$disk`),
  `post-sysroot.sh`, `mount-storage.sh`. Luật khi viết hook:
  - **KHÔNG** gọi `mount_part` / `mount_common` của init: mount lỗi → init **tắt máy**. Gọi thẳng `mount`.
  - initramfs **không có `chmod`** (chỉ mkdir/cp/grep/echo/mount/umount…); `cp` giữ mode 0755 của file trên FAT;
    dùng `umask 077` trước khi tạo `authorized_keys`.
  - init không có `set -e`; hook nên chạy trong subshell và đổ output vào `/dev/null` để lỗi không treo boot.
- Trong hệ thống thật: script người dùng ở `/storage/.config/autostart/*` (ext4) chạy **đồng bộ** trước khi giao diện
  bật → phải tự chạy nền `( … & )` rồi thoát ngay.
- Bộ hook chẩn đoán viết theo các luật trên: `tools/card-diag.py` (cài/gỡ từ PC) + `tools/card/*` + `tools/rocknix-diag.sh`.
  Chỉ cần fix Wi‑Fi thì **không cần** tới bộ này — dùng `wifi-fix/`.

## Giao diện và hệ máy

- Giao diện chạy bởi **`essway.service`** (EmulationStation + Sway; `sway.service` là compositor), không phải `emustation`.
  `systemctl restart essway` để quét lại ROM/hệ máy. `gamelist.xml` chỉ được sinh khi chọn *Update Gamelists*.
- Hệ máy không có game không hiện trong menu (quan sát: hệ `steam` chỉ hiện sau khi cài; xem cách ES quét `.desktop`).
  Hệ máy → thư mục khai ở `/usr/config/emulationstation/es_systems.cfg`.
- **pico‑8**: ROCKNIX tự tạo file rỗng `/storage/roms/pico-8/Splore.png` ở mỗi lần boot
  (`/usr/lib/autostart/common/010-pico8`) nên menu hiện 1 "game" Splore dù không có PICO‑8. Script có sẵn công tắc:

  ```sh
  touch /storage/roms/pico-8/.disable_splore && rm -f /storage/roms/pico-8/Splore.png
  ```

- Steam trên máy: `start_steam_arm64.sh` dừng sway/ES và chạy gamescope trên DRM → lúc Steam đang chạy không chụp
  màn hình bằng `grim` được; thoát Steam thì script tự `systemctl start essway`.

## Kernel / firmware

- `/lib/firmware` là liên kết tới `/run/kernel-overlays/firmware` (kernel overlay `/usr/lib/kernel-overlays/base`);
  hệ gốc là squashfs chỉ đọc → không chép thêm firmware vào đó được, phải dùng `firmware_class.path=` (xem README).
- `CONFIG_FW_LOADER_USER_HELPER=y` trong kernel 7.2 của image.
- Dòng log vô hại đã gặp: `chan info: invalid frequency 0` (ath10k, lặp nhiều);
  `power_supply qcom-battmgr-usb: driver reporting unavailable enum value 9` (khi cắm cáp USB).
- Device tree: connector Type‑C `/pmic-glink/connector@0` không nối tới role‑switch của dwc3 → USB host mode không chạy.

## Trên PC Windows / Git Bash

- `grep` trên máy này là ugrep → dùng `/usr/bin/grep`. Lệnh `expand` của Coreutils trùng tên với `expand.exe` của
  Windows → gọi đủ đường dẫn `/c/Windows/System32/expand.exe`.
- Git Bash tự đổi `/storage/…` thành đường dẫn Windows → đặt `MSYS_NO_PATHCONV=1` khi gọi `adb`/`ssh`;
  với lệnh dài nên truyền script qua stdin (`ssh … 'sh -s' < script.sh`).
- GNU tar: `--null --verbatim-files-from` phải đứng **trước** `-T`.
- `wevtutil sl <log> /e:true` hỏi y/n → chạy `cmd /c "echo y| wevtutil …"`. Nhật ký `Kernel-PnP/Configuration`
  chỉ ghi lại lần cấu hình **đầu tiên** của một thiết bị USB (đọc qua `.Properties`); để xem sự kiện USB mức thấp
  bật ETW `Microsoft-Windows-USB-USBXHCI-Analytic` / `USBHUB3-Analytic` rồi tắt lại.
- Kiểm tra file có CR không nên **đếm byte**: `tr -cd '\r' < file | wc -c` (lệnh `grep -c $'\r'` có thể cho kết quả sai).
