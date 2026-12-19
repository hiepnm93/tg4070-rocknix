# tools/ — các script đã dùng khi cài ROCKNIX cho TrimUI TG4070

Đây là bản đã chạy thật trên một máy Windows (Git Bash + PowerShell), giữ nguyên hành vi. Mọi lệnh **ghi** vào máy
đều phải kèm chuỗi xác nhận kiểu `YES-…`; không có cờ đó thì chỉ đọc/kiểm tra. Không script nào chứa mật khẩu hay khóa.

Chạy script từ thư mục gốc của repo (đường dẫn `tools/...`). Nhóm OpenABL trỏ mặc định tới thư mục làm việc cũ
`D:\Downloads\rocknix-tg4070` (chứa `image-esp/`, `backup-abl/`, `openabl-1.3/` — **không có trong repo**);
đổi bằng biến môi trường nếu để chỗ khác. Đọc `docs/01-cai-rocknix-openabl.md` trước khi chạy nhóm OpenABL.

## Wi‑Fi

| File | Chạy ở | Lệnh | Ghi chú |
|---|---|---|---|
| `../wifi-fix/apply.py` | PC, thẻ SD cắm qua đầu đọc | `python -I -X utf8 wifi-fix/apply.py apply\|status\|remove <ổ:> [--ssh]` | Fix Wi‑Fi (và bật sshd nếu `--ssh`) |
| `../wifi-fix/on-device.sh` | trên máy ROCKNIX (SSH) | `sh on-device.sh apply\|status\|remove [--ssh]` | Như trên nhưng không rút thẻ |

## Cài image và OpenABL (xem `docs/01-…`)

| File | Chạy ở | Lệnh | Ghi chú |
|---|---|---|---|
| `flash-sd.ps1` | PC (PowerShell) | `.\flash-sd.ps1 -ImagePath <img> [-DiskNumber N] [-Execute -ConfirmDiskNumber N]` | Ghi image ra thẻ; mặc định dry‑run, chặn đĩa hệ thống, đọc lại đối chiếu SHA‑256 |
| `device-info.sh` | PC → Android (adb) | `bash device-info.sh [serial]` | Đọc thông tin máy, chỉ đọc |
| `android-openabl.sh` | PC → Android (`adb root`) | `root-status`, `backup`, `flash YES-DD-OPENABL`, `restore YES-RESTORE-ABL <elf>` | Ghi/khôi phục OpenABL bằng `dd`; `flash` dùng file v1.2 đi kèm image |
| `android-openabl-upgrade.sh` | PC → Android (`adb root`) | `check <elf mới> <sha256> <elf đang chạy>`, `upgrade YES-UPGRADE-OPENABL <elf mới> <sha256> <elf đang chạy>` | Nâng OpenABL (dùng để lên v1.3); ghi slot không hoạt động trước |
| `abl-check.py` | PC | `python -I -X utf8 abl-check.py <elf đang chạy> <elf mới> [giới hạn byte]` | Kiểm cấu trúc image ABL, chỉ đọc |
| `openabl-flash.sh` | PC (adb/fastboot) | `info`, `bootloader`, `fastboot-info`, `reboot`, `android`, `flash-abl YES-FLASH-OPENABL`, `restore-stock-abl YES-RESTORE-ABL` | Đường fastboot — **không flash được** trên bootloader gốc |
| `ota-peek.py` | PC | `python -I ota-peek.py <url gói OTA .zip>` | Soi manifest gói OTA qua HTTP Range |
| `ota-extract-part.py` | PC | `python -I ota-extract-part.py <url> <partition> <file ra>` | Cắt 1 partition khỏi OTA (lấy abl gốc để hoàn tác) |
| `fix-adb-driver.ps1` | PC (PowerShell, Administrator) | `.\fix-adb-driver.ps1 [-InstanceId …] [-Undo]` | Sửa driver WinUSB cho adb |
| `gpt-info.py`, `make-vhd.py` | PC | `gpt-info.py <img>`, `make-vhd.py <img> <vhd>` | Xem bảng phân vùng / bọc image thành VHD để mount xem |

Biến môi trường: `TG4070_WORK` + `TG4070_WORK_WIN` (thư mục làm việc dạng `/d/…` và `D:/…`),
`TG4070_ADB` / `PLATFORM_TOOLS` (adb, fastboot), `SERIAL` (serial adb để chỉ định máy).

## Chẩn đoán khi máy chưa có mạng (xem `docs/05-…`)

| File | Chạy ở | Lệnh | Ghi chú |
|---|---|---|---|
| `card-diag.py` | PC, thẻ SD | `python -I -X utf8 card-diag.py install\|pull\|clean\|remove <ổ:>` | Cài/gỡ bộ hook chẩn đoán lên thẻ; kéo log về `card-backup/`. `clean` giữ firmware Wi‑Fi + 2 tham số boot |
| `card/post-flash.sh`, `card/diag-hook.sh`, `card/autostart-sdcard.sh`, `card/boot-hook.sh` | trên thẻ → initramfs/autostart | (do `card-diag.py` cài) | Chuỗi hook: initramfs → autostart → chạy `rocknix-diag.sh`. `diag-hook.sh` có chỗ `__SSH_PUBKEY__` |
| `rocknix-diag.sh` | trên máy ROCKNIX | (do hook gọi) | Thu thập log Wi‑Fi/USB, thử phục hồi trong bộ nhớ, ghi `/flash/rocknix-diag.txt` |
| `check-link.ps1` | PC | `powershell -NoProfile -ExecutionPolicy Bypass -File check-link.ps1 [-Since "yyyy-MM-dd HH:mm:ss"]` | PC có thấy máy qua USB không; ping + thử SSH |
| `watch-usb.ps1` | PC | `… -File watch-usb.ps1 [-Minutes 12] [-PollSeconds 2] [-Log file]` | Canh máy xuất hiện trên USB; log mặc định `usb-watch.log` cạnh script |

Biến môi trường: `TG4070_BACKUP_DIR` (thư mục chứa `rocknix.conf.orig`), `TG4070_PUBKEY` (khóa công khai SSH để đưa vào máy).

## Chép game (xem `docs/03-…`)

| File | Chạy ở | Lệnh |
|---|---|---|
| `roms-copy.py` | PC (adb + ssh + GNU tar) | `python -I -X utf8 roms-copy.py scan\|pull\|status\|push\|verify\|map\|clean` với `--only`, `--all`, `--dry-run`, `--target usb\|lan`, `--ip` |

Biến môi trường: `TG4070_ADB`, `TG4070_SSH`, `TG4070_TAR`, `TG4070_STAGING`, `TG4070_IP` (IP LAN của máy).

## Steam / Balatro (xem `docs/04-…`)

| File | Chạy ở | Lệnh |
|---|---|---|
| `balatro-vi-install.sh` | máy ROCKNIX (qua `ssh … 'sh -s' -- install\|uninstall < …`) | Cài/gỡ Lovely + mod tiếng Việt; kiểm SHA‑256 từng file; cần 2 gói đặt sẵn ở `/storage/.cache/bvi/` |
| `balatro-vi-setlang.sh` | máy ROCKNIX | `-- vi` hoặc `-- en-us`: đổi ngôn ngữ game |
| `balatro-vi-test.sh` | máy ROCKNIX | `-- <giây chờ> stop\|keep`: mở game đúng cách ES mở, đọc log Lovely, rồi tắt |
