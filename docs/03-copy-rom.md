# Chép game từ Android sang ROCKNIX

Đã làm thật 19/12/2026 trên TrimUI Brick Hammer Pro U (TG4070).

## Vì sao không "dùng chung" được thư mục game của Android

- Phân vùng `userdata` của Android (`/dev/sda13`, ~107 GB) bị **mã hoá mức khối** (đầu partition có magic `UEAB`,
  không phải ext4/f2fs) → ROCKNIX không đọc được.
- Kernel của ROCKNIX bản này không có exFAT (chỉ ext4, f2fs, vfat; NTFS đọc được nhưng chỉ‑đọc) → không lấy
  thẻ exFAT để trung gian được.
- ⇒ Phải chép **từ trong Android** (qua `adb`) về PC, rồi từ PC đẩy sang ROCKNIX (qua `ssh`).
- Game Android dạng app (APK) không chuyển sang Linux được.

## Công cụ: `tools/roms-copy.py` (chạy trên PC Windows)

Cần: `adb` (platform‑tools), `ssh.exe` của Windows, GNU tar của Git for Windows, PC đã có khóa SSH trên máy
(xem `docs/02-ssh-usb.md`). Chạy: `python -I -X utf8 tools/roms-copy.py <lệnh>`

| Lệnh | Việc |
|---|---|
| `scan` | xem trong Android có thư mục game nào (`/sdcard/Roms/*`, `/sdcard/Bios`), sẽ map sang thư mục nào của ROCKNIX |
| `pull [--only MD,FC] [--all] [--dry-run]` | Android → PC, vào `D:\roms-tg4070\roms\<hệ>`; lần đầu chép nguyên thư mục, lần sau từng file; kiểm size |
| `status` | đối chiếu Android ↔ PC ↔ máy |
| `push [--target usb\|lan] [--ip IP] [--only …] [--dry-run]` | PC → `/storage/roms/<hệ>` trên máy qua `tar \| ssh`; **không ghi đè** file trùng tên khác size (báo ra chứ không gửi) |
| `verify [--target …]` | so danh sách file + kích thước giữa PC và máy |
| `map <Android>=<rocknix>` | ghi đè map thủ công (lưu ở `map.json` trong thư mục staging) |
| `clean` | xoá thư mục staging trên PC |

- Máy chuyển sang Android trước (giữ **Vol−** lúc bật nguồn → menu OpenABL → Boot mode Android), bật gỡ lỗi USB.
  Máy có thể hiện với `adb` qua 2 đường cùng lúc (cáp USB và gỡ lỗi Wi‑Fi) — script ưu tiên đường USB.
- Tên thư mục Android (`/sdcard/Roms/MD`, `SFC`, `PS2`…) được map sang thư mục của EmulationStation
  (`megadrive`, `snes`, `ps2`…) theo bảng `MAP` trong script, không có thì đoán theo core trong
  `/sdcard/Emus/<hệ>/config.json`, vẫn lạ thì để `_unmapped`.
- Bỏ qua rác của launcher Android (`android_cache7.db`, `thumbs.db`, `gamelist.xml`…).
- Sau khi `push` xong: `systemctl restart essway` để EmulationStation quét lại.
  `gamelist.xml` chỉ được sinh khi chọn *Update Gamelists*.

## Ghi chú riêng của từng hệ

- **PS2** trên máy dùng core `aethersx2-sa`: BIOS phải nằm ở `/storage/roms/bios/aethersx2/bios/`
  (`/storage/.config/aethersx2/inis/PCSX2.ini` có `Bios = /storage/roms/bios/aethersx2/bios`).
  `push` tự chép thêm các `*.bin` từ `/storage/roms/bios/` sang đó.
- Đã chép và verify khớp SHA‑256: 4 ROM Mega Drive, 1 ISO PS2, BIOS PS2.
- Hiệu năng PS2 trên chip này chưa kiểm kỹ.
