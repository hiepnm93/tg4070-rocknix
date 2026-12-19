# Cài ROCKNIX + OpenABL trên TrimUI Brick Hammer Pro U (TG4070)

Ghi lại đúng những gì đã làm và đã kiểm trên máy (18–19/12/2026). **Không phải hướng dẫn chính thức** —
hướng dẫn cài của ROCKNIX ở <https://rocknix.org/play/install/>. Mọi thao tác với bootloader là rủi ro riêng của bạn.

## 0. Máy

| | |
|---|---|
| Model | TrimUI Brick Hammer Pro U — TG4070 |
| SoC | Qualcomm SM6450 (Android báo `ro.soc.model=SG6150`, platform `parrot`; ROCKNIX mô tả "Snapdragon G2 Gen 1") |
| Android | 15, A/B (slot `_a`); bootloader **đã mở sẵn** (`ro.boot.flash.locked=0`, `verifiedbootstate=orange`); `adb root` chạy được; SELinux permissive |
| Phân vùng ABL | `abl_a`, `abl_b` — mỗi partition 1 048 576 byte; file ABL 532 480 byte |

Đọc thông tin máy (chỉ đọc, không ghi gì): `bash tools/device-info.sh` khi máy đang ở Android, cắm cáp USB.

## 1. Ghi image ROCKNIX ra thẻ microSD

- Bản dùng: release **20261202** — <https://github.com/ROCKNIX/distribution/releases/tag/20261202>,
  file `ROCKNIX-SM6450.aarch64-20261202.img.gz` (có `.sha256` kèm). Giải nén ra `.img`.
- Ghi bằng balenaEtcher / Rufus, hoặc `tools/flash-sd.ps1` (mặc định **chỉ xem**; ghi thật phải thêm
  `-Execute -ConfirmDiskNumber <số đĩa>`; sau khi ghi đọc lại đối chiếu SHA‑256):

  ```powershell
  .\tools\flash-sd.ps1 -ImagePath D:\downloads\ROCKNIX-SM6450.aarch64-20261202.img
  .\tools\flash-sd.ps1 -ImagePath D:\downloads\ROCKNIX-SM6450.aarch64-20261202.img -DiskNumber 3 -Execute -ConfirmDiskNumber 3
  ```

- Bố cục thẻ sau khi ghi (bootloader EFI): phân vùng FAT32 nhãn `ROCKNIX` (= `/flash` trên máy, Windows nhìn thấy)
  chứa `KERNEL`, `SYSTEM`, `loader/entries/rocknix.conf`, `openabl/`, `dtbs/`; phần còn lại là ext4 nhãn `STORAGE` (= `/storage`).
- **Thẻ bị ghi đè hoàn toàn** — sao lưu trước nếu trên thẻ có dữ liệu.

## 2. OpenABL (để máy boot được Linux)

- Bootloader gốc của TrimUI chỉ boot Android. **OpenABL** (<https://github.com/OpenHandheldCollective/OpenABL>)
  là ABL mở có menu boot, cho phép boot Linux từ thẻ; Android vẫn boot bình thường. Ghi vào cả `abl_a` và `abl_b`.
- **`fastboot flash abl_*` KHÔNG được** trên bootloader gốc (trả `unknown command`) → phải ghi bằng `dd`
  **từ trong Android** với `adb root`. (Cách chính thức trong image cũng vậy: file `/flash/openabl/flash_abl.sh`
  là 2 lệnh `dd if=/sdcard/openabl/abl_signed-SM6450.elf of=/dev/block/by-name/abl_a|abl_b`.)
- Hai phiên bản:

  | Phiên bản | SHA‑256 của `abl_signed-SM6450.elf` | Trên máy này |
  |---|---|---|
  | v1.2 (24/10/2026) — **đi kèm image 20261202** (`openabl/` trên thẻ) | `b4431158f594f5b529f6c689c868b30c8cb56299034836151243c877c3d77f` | boot Linux không hiện gì |
  | **v1.3** (08/12/2026) — đang dùng | `20507ff56e2ebb9881f7ff125c12e7d972540de32777fce05cd0a993eebaa7e3` | **boot được** |

  Nguyên nhân màn đen với v1.2 **không rõ** (có thể do chọn Device model trong menu, có thể do bản 1.3).
  Tải v1.3: <https://github.com/OpenHandheldCollective/OpenABL/releases/download/v1.3/abl_signed-SM6450.elf>.

### Trình tự đã làm (từ Git Bash trên PC; máy đang ở Android, bật gỡ lỗi USB, cắm cáp)

```sh
# (a) kiểm tra adb chạy với root, rồi sao lưu abl_a, abl_b, misc, devinfo từ máy
#     về backup-abl/from-device-<ngày giờ>/ trên PC
bash tools/android-openabl.sh root-status
bash tools/android-openabl.sh backup

# (b) ghi OpenABL vào cả 2 slot bằng dd. Script tự: đẩy file lên máy, kiểm SHA-256 sau khi đẩy,
#     dd, rồi ĐỌC LẠI từng partition so SHA-256 — lệch là dừng ngay.
#     - android-openabl.sh flash YES-DD-OPENABL   : dùng file đi kèm image (v1.2) theo đường dẫn trong script
#     - android-openabl-upgrade.sh                : nâng lên một file bất kỳ (dùng cho v1.3):
bash tools/android-openabl-upgrade.sh check   <elf v1.3> <sha256 v1.3> <elf v1.2 đang chạy>
bash tools/android-openabl-upgrade.sh upgrade YES-UPGRADE-OPENABL <elf v1.3> <sha256 v1.3> <elf v1.2 đang chạy>
```

- `upgrade` ghi slot **không hoạt động trước**, đọc lại kiểm, rồi mới ghi slot đang chạy; sai là ghi trả image cũ.
  Nó đòi file "đang chạy" trùng byte với cả `abl_a` và `abl_b` trên máy.
- `python -I -X utf8 tools/abl-check.py <elf đang chạy> <elf mới>` kiểm cấu trúc image ABL
  theo logic `AblImageRead`/`AblImageMismatch` của OpenABL 1.3 (chỉ đọc file trên PC).
- `tools/openabl-flash.sh` là đường fastboot (`info`, `bootloader`, `flash-abl YES-FLASH-OPENABL`, `restore-stock-abl YES-RESTORE-ABL`):
  để tham khảo, trên bootloader gốc sẽ không flash được.

### Menu OpenABL

- **Giữ Vol− lúc bật nguồn** → menu. Chọn *Boot mode* Linux/Android (được ghi nhớ), *Device model*.
- v1.3 **không giữ** cài đặt của v1.2 (`settings: none in misc yet`) → Boot mode về mặc định Linux; không có thẻ thì rơi vào menu.
- Ở menu v1.3, `fastboot oem log` cho biết lý do không boot được.

## 3. Hoàn tác về bootloader gốc

- Bản abl gốc lấy từ OTA chính thức của TrimUI
  (<https://github.com/trimui/ota/releases/download/tg4070/trimui_tg4070_full_20261207.105831.zip>, op `REPLACE_XZ`
  của partition `abl`, hash khớp manifest) bằng `tools/ota-peek.py` (soi gói OTA qua HTTP Range) và
  `tools/ota-extract-part.py <url> abl abl_stock.elf` (cắt 1 partition, tự đối chiếu SHA‑256 với manifest trước khi ghi).
- Rồi từ Android: `bash tools/android-openabl.sh restore YES-RESTORE-ABL <file abl gốc>`
  (hoặc dùng bản `backup` đã lấy ở mục 2).

## 4. Lưu ý quan trọng

- **OTA của TrimUI ghi đè abl** → sau mỗi lần update Android phải cài lại OpenABL.
- **ROCKNIX cũng tự ghi OpenABL**: khi update hệ thống, `devices/SM6450/bootloader/update.sh` chạy `/usr/bin/updateabl`.
  Script này so SHA‑256 của `abl_a`/`abl_b` với file OpenABL đi kèm image; **khác là ghi đè cả hai slot**.
  Với image 20261202 (OpenABL v1.2) → v1.3 sẽ bị thay về v1.2. Nếu sau khi update ROCKNIX máy không boot Linux nữa,
  cài lại v1.3 như mục 2.
- Driver Windows cho adb/fastboot: `tools/fix-adb-driver.ps1` (PowerShell chạy với quyền Administrator; `-Undo` để gỡ).
  Interface fastboot (VID `18D1` PID `D00D`) cần driver "Android Bootloader Interface" từ Microsoft Update Catalog —
  không có trong Google USB Driver.
- `adb` có thể thấy máy qua 2 đường cùng lúc (cáp USB và gỡ lỗi Wi‑Fi); các script tự lấy đường đầu tiên,
  hoặc đặt `SERIAL=…` để chỉ định.
- Chuyển hệ: giữ **Vol−** lúc bật nguồn → menu → Boot mode → Start.
