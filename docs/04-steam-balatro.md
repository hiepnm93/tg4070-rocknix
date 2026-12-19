# Steam và Việt hoá Balatro trên ROCKNIX (TG4070)

Đã làm thật 18–19/12/2026, ROCKNIX 20261202.

## Cài Steam

- Trong EmulationStation: hệ máy **tools** → *Install Steam* (chạy script `/storage/.config/modules/Install Steam.sh`
  trong terminal `foot`).
- Script **vẫn chạy nền khi thoát terminal** (bấm quay về menu). Mất ~15 phút, tải ~10 GB:
  FEX rootfs Arch Linux (`/storage/.local/share/fex-emu`, 4,3 GB — để chạy game/build x86_64),
  Steam Runtime ARM64, client Steam ARM64 (kênh publicbeta linuxarm64, tự cập nhật lần đầu),
  Proton‑CachyOS và GE‑Proton aarch64. Kiểm tra còn chạy không: `pgrep -f "Install [S]team.sh"`.
- Thư mục:
  - client Steam: `/storage/games-internal/roms/steam` (liên kết mềm từ `/storage/.local/share/Steam`);
  - thư mục game: `/storage/roms/steam` (`steamapps/common/…`), prefix Proton ở `steamapps/compatdata/<appid>/pfx`.
- **Sau khi cài xong phải khởi động lại giao diện** (`systemctl restart essway`) thì hệ máy `steam` mới hiện.
  EmulationStation quét `/storage/.local/share/applications/*.desktop`; mỗi game có một file riêng
  (`Exec=steam steam://rungameid/<appid>`), `Steam.desktop` chỉ là file rỗng.
- Chạy game: menu chính → **Steam** → chọn game. Script `start_steam_arm64.sh` dừng Sway/ES, chạy gamescope
  (DRM) + Steam Big Picture; thoát Steam xong ES tự bật lại.
- Game hiện cài chạy qua **Proton 11.0 (ARM64)** + FEX (Proton tải từ Steam, appid 4628740).
  Tổng dung lượng chiếm ~12 GB.
- Chưa kiểm: game nặng, bàn phím/chuột, hiệu năng lâu dài.

## Việt hoá Balatro

Balatro trên máy là bản Windows (`Balatro.exe`, LÖVE 2D, game 1.0.1o‑FULL nén trong file exe) chạy qua Proton ARM64 + FEX.
Game gốc không có tiếng Việt. Dùng:

| Thành phần | Phiên bản | Nguồn |
|---|---|---|
| Mod dịch **VietnameseBalatro** | 1.4.3 | Thunderstore `HuyTK/VietnameseBalatro` (mã ở <https://github.com/HuyTheKiller/VietnameseBalatro>) |
| **Lovely Injector** (bắt buộc; runtime lua injector cho LÖVE) | 0.10.0 | <https://github.com/ethangreen-dev/lovely-injector> |

- Không cần Steamodded (từ 1.4.0 mod chạy được chỉ với Lovely).
- Lưu ý: file release `VietnameseBalatro.zip` trên GitHub tuy ghi 1.4.3 nhưng là mã **cũ hơn** gói Thunderstore
  cùng số (khác khoảng trắng và cách lưu cấu hình). Dùng gói Thunderstore.

### Cài

Ba việc, không sửa file gốc của game:

1. `winmm.dll` của Lovely (bản Windows x86_64 — chạy tốt dưới FEX) → thư mục game
   `/storage/roms/steam/steamapps/common/Balatro/`.
2. Proton cần cho nạp `winmm` bản native: thêm `"winmm"="native,builtin"` vào khoá
   `[Software\Wine\DllOverrides]` trong `compatdata/2379780/pfx/user.reg` (sửa khi game **không chạy**).
   Cách khác của tác giả Lovely là launch option `WINEDLLOVERRIDES="winmm=n,b" %command%` — gõ trên máy game rất khó,
   nên sửa registry của prefix cho một lần.
3. Giải nén mod vào `compatdata/2379780/pfx/drive_c/users/steamuser/AppData/Roaming/Balatro/Mods/VietnameseBalatro/`
   (`%Appdata%\Balatro\Mods` nhìn từ trong Proton).

Rồi đặt ngôn ngữ: `settings.jkr` của game là luồng DEFLATE thô (không có header) chứa `["language"]="en-us"`;
đổi thành `"vi"`. Mod có patch cho phép game khởi động thẳng với `vi` và chèn thêm lựa chọn "Tiếng Việt" vào menu.

### Công cụ (chạy từ PC qua SSH)

```sh
# đưa 2 gói về /storage/.cache/bvi/ trên máy trước, tên file đúng như trong script:
#   lovely-x86_64-pc-windows-msvc.zip   (bản v0.10.0, sha256 trong script)
#   vietnamese-1.4.3.zip                (Thunderstore, sha256 trong script)
ssh root@<IP> 'sh -s' -- install  < tools/balatro-vi-install.sh     # cài (kiểm hash từng file)
ssh root@<IP> 'sh -s' -- vi       < tools/balatro-vi-setlang.sh     # đặt ngôn ngữ: vi | en-us
ssh root@<IP> 'sh -s' -- 240 stop < tools/balatro-vi-test.sh        # mở game đúng đường ES dùng, đọc log, rồi tắt
ssh root@<IP> 'sh -s' -- uninstall < tools/balatro-vi-install.sh    # gỡ (giữ save)
```

- `balatro-vi-test.sh <giây> <stop|keep>`: chạy `start_steam_arm64.sh` với file `.desktop` của game, chờ log của Lovely,
  in tình trạng rồi tắt game/Steam (ES tự bật lại). Có `PROTON_LOG=1` → `/storage/steam-2379780.log`.
- Log của Lovely: `…/Balatro/Mods/lovely/log/`, file game đã vá: `…/Mods/lovely/dump/`.
- Kết quả chạy thật: Lovely vá đủ (`Applied N patches to …`; 3 dòng `WARN` là mẫu dành cho mod Cryptid không cài — vô hại),
  game chạy không lỗi Lua, tốc độ khởi động như khi chưa có mod. Chưa xác nhận bằng mắt chữ tiếng Việt hiển thị đẹp hay không
  (không chụp được màn hình khi Steam đang chạy vì Sway bị dừng).
- Sao lưu trên máy: `/storage/.cache/balatro-vi-backup/` (`user.reg.orig`, `settings.jkr.orig`) và `settings.jkr.before-vi`.

### Lưu ý

- Cài đặt ngôn ngữ được Steam Cloud đồng bộ: mở Balatro ở máy khác **không có mod** sẽ lỗi khi vào game
  → đổi ngôn ngữ về English ở máy đó.
- Khi Balatro cập nhật, patch của mod có thể lệch (Lovely báo `Pattern … not found`) → chờ bản mod mới.
- `PROTON_LOG=1` sinh log rất ồn (`+seh`, `+unwind`). Bỏ qua `ERROR: ld.so … gameoverlayrenderer.so` và
  `Exception: Code: 80000002` (của FEX); lỗi thật thì tìm `traceback` / `attempt to`.
