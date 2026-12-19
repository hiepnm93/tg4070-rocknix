# Nguồn firmware Wi‑Fi trong thư mục này

2 file dưới `ath10k/WCN3990/hw1.0/` được lấy **nguyên vẹn** từ kho linux-firmware chính thức
(<https://gitlab.com/kernel-firmware/linux-firmware>, nhánh `main`), tải ngày 2026-12-19.
Không sửa gì; chỉ dùng cho chip Qualcomm Atheros WCN3990 (Wi‑Fi của TrimUI TG4070 / SM6450).

| File | Kích thước | SHA-256 | commit cuối cùng trong linux-firmware |
|---|---|---|---|
| `board-2.bin` | 893528 | `c49d2f1894de6edc0ab0c8c9a17ca0328703747c49b6e9428f1de501c2c02c1d` | `796029ba95ac` |
| `firmware-5.bin` | 60 | `fef6539e0127579536bc977be57a90d018b83f2931fedc3a8870fbe38d6c4127` | `b142c2e0229b` |

SHA-256 ở trên khớp với `content_sha256` mà GitLab API trả về cho 2 file này.

## Giấy phép

Mục tương ứng trong file `WHENCE` của linux-firmware:

```
File: ath10k/WCN3990/hw1.0/board-2.bin
File: ath10k/WCN3990/hw1.0/firmware-5.bin
File: ath10k/WCN3990/hw1.0/wlanmdsp.mbn
...
Licence: Redistributable. See LICENSE.QualcommAtheros-ath10k for details
SPDX-License-Identifier: LicenseRef-LICENSE.QualcommAtheros-ath10k
```

Nội dung giấy phép được chép nguyên văn vào `LICENSES/LICENSE.QualcommAtheros-ath10k`
(Copyright (c) 2015-2017, Qualcomm Atheros, Inc.): cho phép phân phối lại ở dạng nhị phân,
không sửa đổi, chỉ dùng kèm chip Qualcomm Atheros, với điều kiện giữ thông báo bản quyền
và đoạn miễn trừ trách nhiệm trong tài liệu. Mục này + file giấy phép là để đáp ứng điều kiện đó.

## Lấy lại từ nguồn (nếu muốn tự kiểm)

```
https://gitlab.com/kernel-firmware/linux-firmware/-/raw/main/ath10k/WCN3990/hw1.0/board-2.bin
https://gitlab.com/kernel-firmware/linux-firmware/-/raw/main/ath10k/WCN3990/hw1.0/firmware-5.bin
```

`board-2.bin` là file tổng hợp dữ liệu bo mạch của nhiều thiết bị; driver `ath10k_snoc` tự chọn
mục khớp với máy (TG4070: `bus=snoc,qmi-board-id=ff`, tương ứng `board_id 0xff` trong dmesg).
`firmware-5.bin` ở đây chỉ là file "ốc" rất nhỏ — firmware Wi‑Fi thật chạy trên phần WPSS của SoC.
