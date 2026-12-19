# TrimUI Brick Hammer Pro U (TG4070) chạy Linux bằng ROCKNIX

Ghi chú cài đặt và các bản sửa cho máy **TrimUI Brick Hammer Pro U** (model *TG4070*, SoC Qualcomm SM6450)
chạy **ROCKNIX 20261202** (bản SM6450) từ thẻ microSD, dual boot với Android gốc nhờ **OpenABL 1.3**.

Toàn bộ dưới đây đã **chạy thật trên một máy** trong tháng 12/2026. Đây là ghi chú cá nhân, không phải hướng dẫn
chính thức; làm theo thì rủi ro là của bạn. Phần có ích cho người khác nhất là **mục 3 — Fix Wi‑Fi**.

1. Thiết bị và phiên bản
2. Cài ROCKNIX + OpenABL (kèm tiểu mục **Vì sao lên OpenABL 1.3**)
3. **Fix Wi‑Fi** (image 20261202 thiếu firmware WCN3990)
4. SSH và USB
5. Chép game từ Android sang
6. Steam và Việt hoá Balatro
7. Bẫy kỹ thuật đã gặp
8. Bố cục repo
9. Wi‑Fi fix — English summary

---

## 1. Thiết bị và phiên bản

| | |
|---|---|
| Máy | TrimUI Brick Hammer Pro U — TG4070. Android 15 (A/B), bootloader đã mở sẵn, `adb root` chạy được |
| SoC | Qualcomm SM6450 (`ro.soc.model=SG6150`, platform `parrot`) |
| ROCKNIX | release [`20261202`](https://github.com/ROCKNIX/distribution/releases/tag/20261202) — `ROCKNIX-SM6450.aarch64-20261202.img.gz`, kernel 7.2 |
| Bootloader Linux | [OpenABL](https://github.com/OpenHandheldCollective/OpenABL) **v1.3** trong `abl_a` + `abl_b` |
| Wi‑Fi | Qualcomm WCN3990, driver `ath10k_snoc` |

Tình hình sau khi cài: ROCKNIX boot từ thẻ, Wi‑Fi hoạt động (sau khi áp dụng mục 3), SSH qua Wi‑Fi và qua cáp USB,
Steam chạy (Proton ARM64 + FEX), game Android đã chép sang được.

## 2. Cài ROCKNIX + OpenABL — chi tiết: [`docs/01-cai-rocknix-openabl.md`](docs/01-cai-rocknix-openabl.md)

1. Ghi `ROCKNIX-SM6450.aarch64-20261202.img` ra thẻ (thẻ bị ghi đè toàn bộ).
2. Bootloader gốc của TrimUI chỉ boot Android → ghi **OpenABL** vào `abl_a` và `abl_b`.
   `fastboot flash abl_*` **không được** (bootloader gốc trả `unknown command`) → ghi bằng `dd` từ trong Android
   với `adb root`: `tools/android-openabl.sh` rồi nâng lên v1.3 bằng `tools/android-openabl-upgrade.sh`.
3. Giữ **Vol−** lúc bật nguồn → menu OpenABL → *Boot mode* Linux/Android (được ghi nhớ).
4. **Vì sao lên v1.3** (không dùng v1.2 đi kèm image): xem tiểu mục *Vì sao lên OpenABL 1.3* ngay bên dưới.
5. Lưu ý: cả OTA của TrimUI lẫn cơ chế update của ROCKNIX (`/usr/bin/updateabl`) đều **ghi đè abl** →
   sau các lần update có thể phải cài lại OpenABL v1.3.

### Vì sao lên OpenABL 1.3 (và vì sao 1.2 đen màn)

**Sự việc trên máy này**

- OpenABL **v1.2** (đi kèm image 20261202, ghi đúng cả 2 slot, hash khớp): chọn boot Linux → **màn đen / treo**, không vào được ROCKNIX.
- OpenABL **v1.3** (ra 08/12/2026): chọn lại *Device model* → **boot vào ROCKNIX được ngay**. Từ đó chỉ dùng 1.3.

**Lý do nhiều khả năng**

1. Mục boot của ROCKNIX (`loader/entries/rocknix.conf`) chỉ có `linux /KERNEL` + `options`, **không có dòng `devicetree`**
   → OpenABL phải lấy device tree theo *Device model* đang chọn. Không có device tree thì kernel không boot được.
   (Đã kiểm trên máy: kernel đang chạy nhận đúng device tree `trimui,tg4070 qcom,sm6450`, từ file duy nhất trên thẻ
   `\dtbs\sm6450-trimui-tg4070.dtb`.)
2. **v1.2 không nhắc khi chưa chọn Device model** — cứ boot tiếp, và màn đen.
   [Commit `7bc320c1`](https://github.com/OpenHandheldCollective/OpenABL/commit/7bc320c1) (10/11/2026, chỉ có trong 1.3)
   sửa điều này: *"ask for a device model before booting Linux without one"*.
3. **v1.3 chặn lại và bắt chọn model** trước khi boot Linux, và chỉ liệt kê model đúng SoC đang chạy (commit `50635125`).
   1.3 không kế thừa cài đặt của 1.2 nên trên máy được yêu cầu chọn lại model; chọn xong là boot được.

⇒ Nhiều khả năng màn đen với 1.2 là do **chưa chọn Device model**, chứ không hẳn 1.2 không boot được máy này.
**Chưa kiểm chứng lại** bằng cách cài lại 1.2 (phải ghi lại bootloader 2 lần, và 1.3 đang chạy ổn).

Hai sửa lỗi "màn đen" trong [changelog 1.3](https://github.com/OpenHandheldCollective/OpenABL/releases/tag/v1.3) **không liên quan**
máy này (đã loại trừ): một cái chỉ cho Android chạy kernel mainline; cái kia cần device tree có đặt xoay màn hình (TG4070 không đặt).

**Khi gặp màn đen với OpenABL:** giữ **Vol−** lúc bật nguồn để vào menu → kiểm *Device model* (phải là `sm6450-trimui-tg4070`),
*Boot mode* = Linux, *Boot source* đúng nơi có thẻ → *Start*. Ở menu 1.3: `fastboot oem log` gửi log của OpenABL về PC.

Ngoài ra 1.3 còn có: `fastboot oem log`, sửa nhiều lỗi nhận thẻ SD, *Reset OpenABL settings*, chỉ hiện model đúng SoC.
Chi tiết đầy đủ: [`docs/01-cai-rocknix-openabl.md`](docs/01-cai-rocknix-openabl.md).

## 3. Fix Wi‑Fi — image 20261202 thiếu firmware ath10k

### 3.1 Triệu chứng

- Trong EmulationStation bật Wi‑Fi thì công tắc chuyển sang "bật" nhưng **không quét thấy mạng nào**; máy không có giao diện `wlan0`.
- `dmesg` trên máy:

  ```text
  ath10k_snoc 22800000.wifi: qmi chip_id 0x150 chip_family 0x4002 board_id 0xff soc_id 0x400f0000
  ath10k_snoc 22800000.wifi: qmi fw_version 0x34380286 fw_build_timestamp 2024-10-16 06:47 fw_build_id QC_IMAGE_VERSION_STRING=WLAN.HL.3.4.3-00646-QCAHLSWMTPLZ-2
  ath10k_snoc 22800000.wifi: failed to fetch board-2.bin or board.bin from ath10k/WCN3990/hw1.0
  ```

- Trên image, `/lib/firmware` (liên kết tới `/run/kernel-overlays/firmware`) chỉ có `qca/`, `qcom/`, `regulatory.db*`
  — **không có thư mục `ath10k/`**. Tìm toàn bộ hệ thống gốc cũng không có file `board-2.bin` nào (chỉ có module `ath10k_snoc.ko`).

### 3.2 Nguyên nhân

- Driver `ath10k_snoc` cần 2 file: `ath10k/WCN3990/hw1.0/board-2.bin` (dữ liệu bo mạch) và
  `ath10k/WCN3990/hw1.0/firmware-5.bin` (file "ốc" rất nhỏ — firmware Wi‑Fi thật chạy trên phần WPSS của SoC).
- ROCKNIX **đã khai báo đúng** firmware này trong `projects/ROCKNIX/devices/SM6450/config/kernel-firmware.dat` (tag `20261202`):

  ```text
  # WCN3990
  # The WLAN firmware itself runs on the WPSS
  ath10k/WCN3990/hw1.0/*.bin
  ```

- Nhưng file danh sách đó chỉ được gói **`kernel-firmware`** đọc (`packages/linux-firmware/kernel-firmware/package.mk`),
  còn `devices/SM6450/options` chỉ đặt `FIRMWARE="extra-firmware"`. Gói `extra-firmware` chỉ chép sẵn firmware của
  riêng nó (Bluetooth `qca/*`, `qcom/sm6450|sm8450/*`, GPU) — đếm trên máy: đúng **19 file**, không có gì từ `kernel-firmware`.
- ⇒ **Firmware được khai báo nhưng không bao giờ có trong image.** (Kết luận dựa trên đọc mã nguồn ROCKNIX tại tag
  `20261202` và liệt kê firmware thật trên máy; chưa kiểm trên máy build nên không khẳng định vì sao build bỏ gói `kernel-firmware`.)
- Hệ thống gốc là squashfs **chỉ đọc** → không thể chép firmware vào `/lib/firmware` như thường lệ.

### 3.3 Cách sửa (không đụng vào image, không cần build lại)

Kernel cho phép thêm **một thư mục tìm firmware ưu tiên nhất** bằng tham số dòng lệnh `firmware_class.path=<thư mục>`
(module `firmware_class`; các đường dẫn mặc định vẫn giữ nguyên). `/flash` chính là phân vùng FAT32 của thẻ —
cùng phân vùng Windows nhìn thấy khi cắm thẻ vào PC. Nên:

1. đặt 2 file firmware vào `fw/ath10k/WCN3990/hw1.0/` ở gốc thẻ;
2. thêm `firmware_class.path=/flash/fw` vào dòng `options` của `loader/entries/rocknix.conf` trên thẻ:

  ```diff
   title      ROCKNIX
   version    20261202
   linux      /KERNEL
  -options    boot=LABEL=ROCKNIX disk=LABEL=STORAGE quiet rootwait console=tty0 video=efifb:off gpt
  +options    boot=LABEL=ROCKNIX disk=LABEL=STORAGE quiet rootwait console=tty0 video=efifb:off gpt firmware_class.path=/flash/fw
  ```

Hai công cụ trong [`wifi-fix/`](wifi-fix/) làm đúng việc này (đã chạy thử cả hai trên máy; chạy lại nhiều lần vẫn an toàn;
bản gốc của `rocknix.conf` được giữ ở `rocknix.conf.bak`):

**Cách A — qua PC, rút thẻ cắm vào đầu đọc** (không cần máy có mạng, phù hợp khi mới cài):

```sh
python -I -X utf8 wifi-fix/apply.py apply  E:      # E: = ổ thẻ
python -I -X utf8 wifi-fix/apply.py status E:      # xem tình trạng, không ghi gì
python -I -X utf8 wifi-fix/apply.py remove E:      # gỡ fix
```

**Cách B — ngay trên máy đang chạy ROCKNIX, qua SSH** (không cần rút thẻ; cáp USB của ROCKNIX mặc định là card mạng
nên **không cần Wi‑Fi** — xem mục 4; máy phải đã có khóa SSH của bạn):

```sh
scp -r wifi-fix root@169.254.170.2:/tmp/                       # qua cáp USB, hoặc dùng IP LAN
ssh -b 169.254.170.1 root@169.254.170.2 sh /tmp/wifi-fix/on-device.sh status
ssh -b 169.254.170.1 root@169.254.170.2 sh /tmp/wifi-fix/on-device.sh apply
# rồi khởi động lại máy
```

Cả hai đều nhận `--ssh` để **thêm luôn `ssh` vào dòng lệnh kernel** (ROCKNIX chỉ start `sshd` khi có từ này) —
tiện khi máy chưa có SSH. `remove [--ssh]` để gỡ.

### 3.4 Kiểm chứng

```sh
cat /proc/cmdline            # phải thấy firmware_class.path=/flash/fw
dmesg | grep ath10k | tail
ls /sys/class/net/wlan0
```

Kết quả thật trên máy sau khi sửa:

```text
ath10k_snoc 22800000.wifi: wcn3990 hw1.0 target 0x00000008 chip_id 0x00000000 sub 0000:0000
ath10k_snoc 22800000.wifi: firmware ver  api 5 features wowlan,mgmt-tx-by-reference,non-bmi crc32 b3d4b790
ath10k_snoc 22800000.wifi: htt-ver 3.136 wmi-op 4 htt-op 3 cal file max-sta 32 raw 0 hwcrypto 1
```

Quét thấy cả băng 2,4 GHz lẫn 5 GHz; đã kết nối mạng 5 GHz và giữ được sau khi reboot.

### 3.5 Ghi chú thêm

- 2 file firmware lấy nguyên vẹn từ [linux-firmware](https://gitlab.com/kernel-firmware/linux-firmware) — nguồn, SHA‑256
  và giấy phép (Qualcomm Atheros, cho phép phân phối lại dạng nhị phân kèm thông báo bản quyền) ở
  [`wifi-fix/fw/PROVENANCE.md`](wifi-fix/fw/PROVENANCE.md).
- `board-2.bin` là file tổng hợp dữ liệu bo mạch của nhiều máy; driver tự chọn mục khớp với TG4070
  (`bus=snoc,qmi-board-id=ff`, tương ứng `board_id 0xff` trong dmesg).
- Log có dòng lặp `chan info: invalid frequency 0` — vô hại.
- SM6115 (máy khác cũng dùng WCN3990) có sẵn trong ROCKNIX patch kernel
  `0078-wifi-ath10k-wcn3990-firmware-workarounds` (sửa crash khi vào quiet mode + quét 5 GHz) mà bản SM6450 không có;
  hiện chưa gặp vấn đề nên chưa cần.
- **Khi nào hết cần fix:** khi bản ROCKNIX mới hơn đã có sẵn firmware (kiểm trên máy: `ls /lib/firmware/ath10k/WCN3990/hw1.0`).
  Hướng sửa phía upstream (chưa gửi): thêm `kernel-firmware` vào `FIRMWARE` của `devices/SM6450/options`, hoặc thêm
  2 file này vào `SM6450/` trong repo `ROCKNIX/extra-firmware`.

## 4. SSH và USB — chi tiết: [`docs/02-ssh-usb.md`](docs/02-ssh-usb.md)

- `sshd` chỉ start khi dòng lệnh kernel có từ `ssh` (hoặc có `/storage/.cache/services/sshd.conf`);
  khóa ở `/storage/.ssh/authorized_keys` (home của root là `/storage`).
- Cáp USB‑C: mặc định là card mạng (CDC‑NCM) → `ssh -b 169.254.170.1 root@169.254.170.2`;
  `usbgadget file_transfer` đổi sang MTP (thấy `/storage/roms` trên PC). Chỉ USB 2.0 high‑speed.
- **Chế độ host không chạy** trên build này (device tree không nối connector Type‑C với dwc3) → adapter Ethernet‑USB, USB OTG vô dụng.
- Từ Git Bash trên Windows: `MSYS_NO_PATHCONV=1 ssh root@<IP> 'sh -s' < script.sh`.

## 5. Chép game từ Android sang — chi tiết: [`docs/03-copy-rom.md`](docs/03-copy-rom.md)

Phân vùng dữ liệu Android bị mã hoá mức khối và kernel ROCKNIX không có exFAT → phải chép Android → PC (`adb`) →
ROCKNIX (`ssh`) bằng `tools/roms-copy.py` (`scan`, `pull`, `push`, `verify`…). Đã chép và đối chiếu SHA‑256 xong:
4 ROM Mega Drive, 1 ISO PS2, BIOS PS2.

## 6. Steam và Việt hoá Balatro — chi tiết: [`docs/04-steam-balatro.md`](docs/04-steam-balatro.md)

- Steam cài qua EmulationStation: hệ máy **tools** → *Install Steam* (~15 phút, ~12 GB: FEX, Steam ARM64, Proton).
  Cài xong phải `systemctl restart essway` thì hệ máy *steam* mới hiện. Game chạy qua Proton 11.0 (ARM64) + FEX.
- Balatro đã **Việt hoá** bằng mod *VietnameseBalatro* 1.4.3 + *Lovely Injector* 0.10.0, game mở thẳng lên tiếng Việt.
  Công cụ: `tools/balatro-vi-install.sh`, `tools/balatro-vi-setlang.sh`.

## 7. Bẫy kỹ thuật đã gặp — chi tiết: [`docs/05-ghi-chu-ky-thuat.md`](docs/05-ghi-chu-ky-thuat.md)

- `systemd.run=` trên dòng lệnh kernel **không chạy** trên ROCKNIX và có thể làm tắt máy; `/flash` mount chỉ đọc;
  initramfs không có `chmod`; mount lỗi trong hook initramfs → init tắt máy.
- Script trong `/storage/.config/autostart/` chạy đồng bộ trước giao diện → phải tự chạy nền.
- Giao diện là `essway.service` (không phải `emustation`).
- pico‑8 hiện 1 "game" Splore do ROCKNIX tự tạo file rỗng: `touch /storage/roms/pico-8/.disable_splore` để ẩn.

## 8. Bố cục repo

```
wifi-fix/                 Fix Wi‑Fi: apply.py (PC + thẻ SD), on-device.sh (trên máy qua SSH),
                          fw/ = 2 file firmware + giấy phép + PROVENANCE.md, rocknix.conf.20261202 (file gốc của image)
tools/                    Script đã dùng: ghi image, OpenABL, driver Windows, hook chẩn đoán, chép ROM, Balatro
                          (mô tả từng cái trong tools/README.md)
docs/                     01 cài đặt + OpenABL · 02 SSH/USB · 03 chép ROM · 04 Steam/Balatro · 05 ghi chú kỹ thuật
```

Không có trong repo (lớn hoặc là dữ liệu riêng của máy): image ROCKNIX, file OpenABL, bản sao lưu abl, log chẩn đoán, ROM.

## 9. Wi‑Fi fix — English summary

**Device:** TrimUI Brick Hammer Pro U (TG4070, Qualcomm SM6450), ROCKNIX release 20261202, OpenABL 1.3.

**Symptom:** Wi‑Fi can be switched on in EmulationStation but no networks are found; there is no `wlan0`.
`dmesg` shows `ath10k_snoc 22800000.wifi: failed to fetch board-2.bin or board.bin from ath10k/WCN3990/hw1.0`.
The image ships no `ath10k` firmware at all (`/lib/firmware` only contains `qca/`, `qcom/`, `regulatory.db*`).

**Cause:** The WCN3990 firmware *is* declared in `projects/ROCKNIX/devices/SM6450/config/kernel-firmware.dat`
(`ath10k/WCN3990/hw1.0/*.bin`), but that list is only consumed by the `kernel-firmware` package, while
`devices/SM6450/options` sets `FIRMWARE="extra-firmware"`. The image therefore contains only the 19 files of
`extra-firmware` and none from `kernel-firmware`. The root filesystem is a read-only squashfs, so the firmware
cannot simply be copied into `/lib/firmware`.

**Fix** (no image rebuild needed):

1. Put `ath10k/WCN3990/hw1.0/board-2.bin` and `firmware-5.bin` (from linux-firmware, included in `wifi-fix/fw/`)
   into the `fw/` folder of the FAT32 boot partition of the SD card (= `/flash` on the device).
2. Add `firmware_class.path=/flash/fw` to the `options` line of `loader/entries/rocknix.conf` on that partition,
   so the kernel looks there first for firmware. Reboot.

```sh
python -I -X utf8 wifi-fix/apply.py apply <drive>        # on a PC with the SD card in a card reader
# or, on the running device via SSH (USB network works without Wi‑Fi):
scp -r wifi-fix root@169.254.170.2:/tmp/ && ssh -b 169.254.170.1 root@169.254.170.2 sh /tmp/wifi-fix/on-device.sh apply
```

**Verify:** `dmesg | grep ath10k` now prints `wcn3990 hw1.0 target 0x00000008` and `firmware ver api 5 …`;
`/sys/class/net/wlan0` exists; 2.4 GHz and 5 GHz networks are found. `remove` undoes the change.

**Possible upstream fix:** add `kernel-firmware` to `FIRMWARE` in `devices/SM6450/options`, or add the two files to
`SM6450/` in `ROCKNIX/extra-firmware`.
