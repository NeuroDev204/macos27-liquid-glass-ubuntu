# Thiết kế Project: `macos27-liquid-glass-ubuntu` (Pinned Lockfile + Exact Snapshot)

- **Ngày:** 2026-11-27
- **Thư mục project (Git repo sạch):** `/home/neuro/macos27-liquid-glass-ubuntu/`
- **Môi trường đích:** Ubuntu 26.04 LTS (GNOME Shell 50, Wayland, x86_64) có kết nối Internet.
- **Kích thước repo mục tiêu:** ~2–3 MB (sẵn sàng đẩy thẳng lên GitHub mà không cần Git LFS).

---

## 1. Mục tiêu & Lý do (Intent & Why)

Đóng gói toàn bộ bộ giao diện macOS 27 Liquid Glass Dark đang chạy ổn định trên máy nguồn thành **1 project độc lập, có cấu trúc chuẩn và khóa cứng phiên bản**, để khi mang sang bất kỳ máy Ubuntu 26.04 mới nào (qua `git clone`, USB hoặc SCP) và chạy `./install.sh`, máy mới có giao diện, hiệu ứng kính, Dynamic Island, Dock, Launchpad và Terminal **chuẩn 100% y hệt máy này** — không bị lệch do upstream đổi bản, không thiếu thư viện nền, và không làm hỏng phím tắt hay bộ gõ của máy đích.

## 2. Mục tiêu, Phi-mục tiêu & Điều tuyệt đối tránh

### Mục tiêu (Goals)
1. **Tái tạo chính xác 100% giao diện máy nguồn:**
   - Theme `MacTahoe-Dark` (GTK3, GTK4/Libadwaita, GNOME Shell), màu nhấn Apple Blue (`blue`), bộ icon `MacTahoe-dark`, con trỏ `WhiteSur-cursors`, font UI `Inter 11`, hình nền `MacTahoe-night.jpeg`, nút cửa sổ góc trên trái (`close,minimize,maximize:`).
   - **Terminal (Ptyxis) đồng bộ hoàn toàn:** cài cả font **`JetBrains Mono NL`** (`v2.304`), áp bảng màu `dracula`, độ trong suốt `0.78`, `interface-style='dark'` và shader kính `Liquid Glass` bo góc `24px` (không viền lòi góc) cho **mọi profile Ptyxis hiện có** trên máy đích (tự nhận diện UUID động, không hardcode UUID của máy nguồn).
   - **Đủ 8 extension GNOME 50 đúng phiên bản đã kiểm chứng:** `user-theme` (v79), `dhruva` (v38 / 5.2.0), `kiwimenu` (v36 / 1.6.8), `CoverflowAltTab` (v88), `just-perfection` (v37), `blur-my-shell` (v78), `liquid-glass` (commit `9ec82ed...`), `isle` (`v1.7.3` + dịch vụ `isled` có Ngày + Giờ trong viên kính Dynamic Island ở giữa).
   - **Tách bề mặt kính sạch không chồng lấn:** `Liquid Glass` phụ trách Top Bar, Dock, Control Center (1 thẻ kính nền `apply-to=0`), Menu, Thông báo, OSD, Desktop Menu, Spotlight Launcher, Terminal; `Blur my Shell` **chỉ** phụ trách Launchpad (`overview`), App Folders (`appfolder`), Lockscreen và Cover Flow.
2. **Tự xử lý thư viện nền trên máy Ubuntu mới:** Tự kiểm tra các lệnh bắt buộc (`git`, `curl`, `unzip`, `tar`, `xz`, `python3`, `dconf`, `gsettings`, `gnome-extensions`, `glib-compile-schemas`, `fc-cache`, `sha256sum`, `gnome-shell`). Nếu thiếu gói nào, tự cài đúng 1 lệnh `sudo apt-get update && sudo apt-get install -y ...` (chỉ hỏi `sudo` khi thật sự thiếu; có cờ `--no-sudo` cho chạy tự động/SSH).
3. **Khóa cứng phiên bản + kiểm tra toàn vẹn:**
   - 6 extension từ EGO được **đóng gói sẵn (vendor)** trong `vendor/extensions/` (~1.5 MB) kèm `SHA256SUMS` — không bao giờ gặp lỗi EGO trả bản `OUT OF DATE`.
   - 4 repo GitHub (`MacTahoe-gtk-theme`, `MacTahoe-icon-theme`, `WhiteSur-cursors`, `liquid-glass`) được khóa cứng commit SHA trong `manifest.lock`.
   - Các gói phát hành (`Isle v1.7.3`, `Inter v4.1`, `JetBrains Mono v2.304`) được khóa cứng tag phiên bản và kiểm tra SHA-256 (`Isle` có `.sha256` chính thức; `Inter` và `JetBrains Mono` kiểm tra SHA-256 lưu trong `manifest.lock`).
4. **Hỗ trợ đầy đủ vòng đời sử dụng:** `install.sh` (cài/cập nhật idempotent), `verify.sh` (kiểm chứng sau Log Out → Log In), `restore.sh [--purge]` (hoàn tác an toàn theo nhánh), `switch-blur.sh` (chuyển `liquid-glass` ↔ `blur-my-shell` trong 2 giây), và `snapshot.sh` (xuất lại cấu hình mới nhất từ máy nguồn vào repo bất cứ khi nào tinh chỉnh thêm).
5. **Chạy tốt cả trực tiếp lẫn qua SSH:** Tự động gắn `XDG_RUNTIME_DIR` và `DBUS_SESSION_BUS_ADDRESS` khi chạy từ phiên SSH.

### Phi-mục tiêu (Non-Goals)
1. **Không hỗ trợ cài hoàn toàn offline:** Cần Internet để tải `MacTahoe` repos, `WhiteSur-cursors`, `liquid-glass`, `Isle v1.7.3`, `Inter v4.1`, `JetBrains Mono v2.304` (đúng bản đã khóa trong `manifest.lock`).
2. **Không hỗ trợ distro/phiên bản GNOME ngoài GNOME 50 (Ubuntu 26.04):** Do `user-theme` v79 và `CoverflowAltTab` v88 khóa GNOME 50 và `isled` là `x86_64`, `install.sh` sẽ báo rõ lỗi sớm (có thể vượt bằng `--force` nếu người dùng muốn thử trên bản GNOME khác).
3. **Không can thiệp phím tắt & bộ gõ:** Tuyệt đối không sửa `overlay-key`, `input-sources`, `wm.keybindings`, `media-keys` (giữ nguyên `fcitx5` hoặc `ibus-bamboo` của máy đích).
4. **Không ghi đè danh sách app ghim trên Dock (`favorite-apps`) và màn hình đăng nhập GDM:** Mỗi máy cài bộ ứng dụng khác nhau nên giữ nguyên `favorite-apps` của máy đích; GDM chỉ in lệnh 1 dòng tùy chọn ở cuối.
5. **Không đẩy `backup/` hay `cache/` vào Git repo:** Mọi dữ liệu runtime (backup gốc, cache tải về) lưu ngoài repo tại `~/.local/share/macos27-liquid-glass/` để thư mục project luôn sạch (`git status` clean).

### Điều tuyệt đối tránh (Anti-Goals)
1. Lọt đường dẫn cứng `/home/neuro`, UUID Ptyxis riêng của máy nguồn, hoặc khóa runtime chứa PID (`detected-extra-menus`, `agents-announced`, `focus-dnd-owned`, `update-shown`) vào trong project.
2. Ghi đè backup gốc khi người dùng chạy lại `install.sh` nhiều lần.
3. Gây xung đột giữa `liquid-glass` và `blur-my-shell`, hoặc giữa `dhruva` và `ubuntu-dock` / `dash-to-dock`.
4. Chạy `install.sh` dưới quyền `root` (làm hỏng quyền sở hữu `$HOME/.config`, `$HOME/.local`).

---

## 3. Ràng buộc kỹ thuật (Constraints)

1. **Nền tảng đích:** Ubuntu 26.04 LTS, GNOME Shell 50 (Wayland), kiến trúc `x86_64`.
2. **Phiên đồ họa đang đăng nhập (kể cả khi chạy qua SSH):** `install.sh` và `restore.sh` yêu cầu người dùng đích đã đăng nhập desktop ít nhất vào phiên hiện tại để có user D-Bus (`/run/user/$UID/bus` hoặc `$DBUS_SESSION_BUS_ADDRESS`). Khi chạy qua SSH, `lib/common.sh` tự gắn `XDG_RUNTIME_DIR` và `DBUS_SESSION_BUS_ADDRESS`; nếu không thấy user D-Bus (máy đang đứng ở màn hình GDM chưa đăng nhập), script thoát sớm kèm thông báo rõ thay vì tạo backup rỗng.
3. **Wayland 2 pha:** Sau khi `./install.sh` chạy xong trên máy mới, người dùng bắt buộc **Log Out → Log In 1 lần** (~30 giây) để GNOME Shell nạp 8 extension mới, rồi chạy `./verify.sh`.
4. **Không dùng `sudo` cho phần user-space:** Chỉ cho phép `sudo apt-get install` duy nhất ở bước tiền kiểm nếu máy mới thiếu lệnh nền (và tắt hoàn toàn khi truyền `--no-sudo`). `MacTahoe-Dark` dùng gói biên dịch sẵn `release/MacTahoe-Dark.tar.xz` nên không cần `sassc`.
5. **Khóa commit Git khi clone:** Dùng `git init` + `git fetch --depth 1 <url> <commit_sha>` + `git checkout FETCH_HEAD` (nhanh, nhẹ, luôn lấy đúng commit kể cả khi repo đã có commit mới hơn ở `main`, có fallback `git fetch` đầy đủ nếu remote không cho shallow fetch SHA).
6. **Thứ tự cấu hình `Isle`:** Chạy bộ cài `Isle v1.7.3` (`ISLE_VERSION=1.7.3`) **trước** bước nạp `profiles/dconf/`, vì bộ cài `Isle` ghi đè 3 khóa mặc định lúc cài; bước nạp `profiles/dconf/` chạy sau sẽ luôn áp chính xác cấu hình đã chốt (`island-clock=true`, `clock-date=true`, `top-bar-color=false`, `voice-assistant=false`, `voice-shortcut=@as []`).

---

## 4. Các hướng tiếp cận đã cân nhắc (Approaches)

| Hướng | Mô tả | Đánh đổi | Trạng thái |
|---|---|---|---|
| **Hướng A** | **Git Project gọn nhẹ khóa cứng phiên bản (`Pinned Lockfile + Exact Snapshot`, ~2–3 MB):** vendor 6 EGO zip + `manifest.lock` khóa commit/tag/SHA-256 + `profiles/dconf/` chuẩn hóa | Cực gọn để push GitHub, tái tạo chuẩn 100% nhờ khóa phiên bản & snapshot thật, dễ cập nhật bằng `snapshot.sh`. Đánh đổi: cần Internet (~2–3 phút) khi cài trên máy mới. | **Đã chọn** |
| **Hướng B** | **Project Offline trọn gói (~55–75 MB):** đóng gói sẵn toàn bộ theme, icon, font, 8 extension, binary `isled` | Cài cực nhanh (~30 giây) không cần GitHub/EGO; nhưng repo nặng nhiều binary, khó quản lý bằng Git thường. | Không chọn |
| **Hướng C** | **Hybrid (Hướng A + `build-bundle.sh` xuất gói offline `.tar.gz`):** kết hợp cả repo gọn lẫn xuất bản offline | Đầy đủ nhất nhưng tăng độ phức tạp và thêm nhánh kiểm thử offline không cần thiết cho máy có mạng. | Không chọn |

**Lý do chọn Hướng A:** Mọi máy đích đều là Ubuntu 26.04 có mạng; Hướng A giữ project gọn ~2–3 MB chuẩn để quản lý/chia sẻ qua Git, đồng thời vẫn khóa chặt từng commit, đóng gói sẵn 6 EGO zip và dùng snapshot dconf thật nên độ chuẩn khi cài sang máy mới đạt 100%.

---

## 5. Kiến trúc thư mục & Thành phần Project

```text
/home/neuro/macos27-liquid-glass-ubuntu/
├── README.md                       # Hướng dẫn 3 bước cài, verify, switch-blur, restore, snapshot
├── .gitignore                      # Chặn file tạm, log, không bao giờ lọt backup/cache vào repo
├── manifest.lock                   # Khóa cứng commit SHA, version tag và SHA-256 checksum
├── vendor/
│   └── extensions/
│       ├── SHA256SUMS              # Checksum xác thực 6 gói EGO zip
│       ├── user-theme@gnome-shell-extensions.gcampax.github.com.zip
│       ├── dhruva@narkagni.zip
│       ├── kiwimenu@kemma.zip
│       ├── CoverflowAltTab@palatis.blogspot.com.zip
│       ├── just-perfection-desktop@just-perfection.zip
│       └── blur-my-shell@aunetx.zip
├── profiles/
│   ├── desktop.conf                # Các khóa visual curated (interface, wm, background) — dùng {{HOME}}
│   ├── ptyxis.conf                 # Interface dark, JetBrains Mono NL 12, dracula, opacity 0.78
│   └── dconf/                      # Snapshot chính xác 8 extension (đã lọc khóa runtime & thay {{HOME}})
│       ├── liquid-glass.ini
│       ├── isle.ini
│       ├── dhruva.ini
│       ├── kiwimenu.ini
│       ├── coverflowalttab.ini
│       ├── just-perfection.ini
│       ├── blur-my-shell.ini
│       └── user-theme.ini
├── lib/
│   ├── common.sh                   # Hằng số, SSH DBus bootstrap, đọc manifest.lock, log helpers
│   ├── deps.sh                     # Kiểm tra OS/GNOME 50/arch & tự cài gói apt nền thiếu (--no-sudo)
│   ├── backup.sh                   # Backup gốc vào ~/.local/share/macos27-liquid-glass/backup/stock/ & restore
│   ├── assets.sh                   # Tải đúng commit/tag + check SHA-256: MacTahoe, icons, cursors, Inter, JetBrains Mono, wallpaper
│   ├── extensions.sh               # Cài 6 EGO zip từ vendor/ (check SHA256SUMS) + liquid-glass@SHA + Isle v1.7.3
│   └── configure.sh                # Nạp profiles/dconf/ (thay {{HOME}}), áp desktop.conf & ptyxis.conf (UUID động), bật/tắt extension
├── install.sh                      # Entrypoint cài đặt chính (--no-sudo, --force, --skip-deps)
├── verify.sh                       # Kiểm chứng Pha 2 sau khi Log Out -> Log In
├── restore.sh                      # Hoàn tác an toàn theo nhánh (tùy chọn --purge)
├── switch-blur.sh                  # Đổi chế độ liquid-glass <-> blur-my-shell trong 2 giây
├── snapshot.sh                     # Chụp lại cấu hình live từ máy này cập nhật vào profiles/ và manifest.lock
├── tests/
│   └── run-tests.sh                # Bộ test tự động chạy trong sandbox tách biệt ($HOME tạm, không chạm máy thật)
└── docs/
    └── superpowers/specs/
        └── 2026-11-27-macos27-project-design.md
```

### Chi tiết xử lý những điểm tinh tế đảm bảo "chuẩn 100% y như máy này"
1. **Dữ liệu runtime tách ngoài repo & Hoàn tác chính xác theo từng khóa (`STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/macos27-liquid-glass"`):**
   - `backup/stock/` và `cache/` nằm tại `$STATE_DIR`, tách hoàn toàn khỏi thư mục Git repo.
   - `backup/stock/` lưu:
     - `keys-stock.json`: giá trị chính xác trước khi cài (hoặc `null` nếu đang ở giá trị mặc định schema) của từng khóa bị sửa (visual keys của `interface`, `wm/preferences button-layout`, `background`, `shell enabled-extensions` / `disabled-extensions`, và `Ptyxis` + từng profile UUID). Khi chạy `restore.sh`, script chỉ khôi phục/reset đúng những khóa này → **bảo toàn 100%** `favorite-apps`, `/org/gnome/shell/keybindings/`, `~/.config/gtk-3.0/bookmarks`, và profile Ptyxis mới tạo về sau.
     - `gtk-4.0/` (chỉ sao lưu/khôi phục `gtk-4.0/`, tuyệt đối không đụng `~/.config/gtk-3.0/` vì GTK3 đọc theme từ `~/.themes/`).
     - `keyboard-guard/*.ini` (4 nhánh phím tắt/bộ gõ để `verify.sh` đối chiếu byte-for-byte).
     - `dconf-full.ini` (chỉ để lưu trữ khẩn cấp, `restore.sh` không bao giờ nạp toàn bộ file này).
     - `marker.done` (khóa chống ghi đè khi chạy lại `install.sh`).
   - `restore.sh --purge`: sau khi hoàn tác cấu hình xong, xóa sạch toàn bộ tài nguyên đã cài (`MacTahoe*`, `WhiteSur-cursors`, `Inter`, `JetBrainsMono`, hình nền, các extension do project quản lý, gọi `isle-uninstall`), xóa `$STATE_DIR/cache/` **và** xóa `$STATE_DIR/backup/stock/` để trả về trạng thái sạch hoàn toàn cho lần cài mới về sau.
2. **Chính sách extension trên máy đích (Conflict Denylist — không dùng allowlist cứng):**
   - Tắt danh sách xung đột cố định: `ubuntu-dock@ubuntu.com`, `ding@rastersoft.com` (dọn sạch icon Desktop cho giống Mac, không xóa file trong `~/Desktop`), `dash-to-dock@micxgx.gmail.com`, `dash-to-panel@jderose9.github.com`, `compiz-alike-magic-lamp-effect@hermes83.github.com`, `rounded-window-corners@fxgn`, `burn-my-windows@schneegans.github.com`, `logomenu@aryan_k`, `window-title-is-back@fthx`, `quick-settings-tweaks@qwreey`.
   - Giữ nguyên `ubuntu-appindicators@ubuntu.com`, `tiling-assistant@ubuntu.com`, và mọi extension năng suất khác người dùng máy đích đang cài.
   - Bật đúng 8 extension đã chốt trong `manifest.lock` qua `gsettings` (`enabled-extensions` & `disabled-extensions`).
3. **Nạp `profiles/dconf/*.ini` sạch & `Isle` UI-first trên máy đích:**
   - Mọi đường dẫn chứa thư mục cá nhân được lưu dạng `{{HOME}}` trong `profiles/` và thay thế bằng `$HOME` thực của máy đích khi nạp.
   - Trước khi `dconf load /org/gnome/shell/extensions/<name>/`, chạy `dconf reset -f` chỉ riêng nhánh extension đó rồi nạp snapshot chuẩn.
   - Riêng `profiles/dconf/isle.ini` giữ **chế độ Dynamic Island UI chuẩn, tắt mặc định trợ lý giọng nói AI** (`voice-assistant=false`, xóa `voice-provider`, `voice-shortcut=@as []`) để máy đích không bị tự gọi binary `agy` (~470 MB RAM) nếu máy đó chưa cài `agy`; giữ nguyên toàn bộ Ngày+Giờ, Nhạc + Lyrics, Thông báo, OSD, Lịch, Timer, Clipboard.
4. **Hợp đồng `snapshot.sh` (thuần offline, chỉ xuất cấu hình):**
   - `snapshot.sh` chạy 100% offline: xuất lại `profiles/desktop.conf`, `profiles/ptyxis.conf`, và 8 file `profiles/dconf/*.ini` từ máy nguồn, tự lọc khóa runtime (`detected-extra-menus`, `agents-announced`, `update-shown`, `focus-dnd-owned`, `prefs-open-count`) + áp bộ lọc an toàn (`voice-assistant=false`, `voice-shortcut=@as []`), thay `$HOME` → `{{HOME}}`, và kiểm tra chéo phiên bản extension đang chạy với `vendor/extensions/` (cảnh báo rõ nếu lệch bản chứ không tự tải mạng).
5. **Áp dụng Ptyxis cho mọi UUID profile trên máy đích & Kiểm tra thư viện nền (`lib/deps.sh`):**
   - Áp `interface-style='dark'`, `font-name='JetBrains Mono NL 12'`, `use-system-font=false`, và cho từng UUID trong `profile-uuids` (hoặc `default-profile-uuid` nếu rỗng): `palette='dracula'`, `opacity=0.78`.
   - `lib/deps.sh` ánh xạ lệnh → gói apt Ubuntu 26.04 (`git`, `curl`, `unzip`, `xz-utils`, `python3`, `dconf-cli`, `libglib2.0-bin`, `fontconfig`, `tar`, `coreutils`). Thiếu gói nào mới gọi 1 lệnh `sudo apt-get update && sudo apt-get install -y ...` (cờ `--no-sudo` thì thoát lỗi kèm lệnh copy-paste).
6. **Khởi tạo Git repo sạch:**
   - Khởi tạo `git init` ngay tại `/home/neuro/macos27-liquid-glass-ubuntu/` và tạo commit đầu tiên sạch sẽ để có thể `git remote add origin ... && git push` ngay.

---

## 6. Các lựa chọn mình tự quyết (để bạn kiểm tra khi duyệt)

1. **Vị trí project sạch tách riêng:** Tạo Git repo mới tại `/home/neuro/macos27-liquid-glass-ubuntu/` (giữ nguyên thư mục cũ `/home/neuro/macos-liquid-glass/` không xáo trộn); backup/cache lưu tại `~/.local/share/macos27-liquid-glass/` để `git status` luôn sạch.
2. **Bảo toàn dữ liệu cá nhân của máy đích:** Giữ nguyên `favorite-apps` (app ghim trên Dock), phím tắt/bộ gõ, `~/.config/gtk-3.0/bookmarks`, và các extension không xung đột; chỉ tắt danh sách xung đột cố định (gồm `ubuntu-dock`, `ding`, `dash-to-dock`, `dash-to-panel`, v.v.); `restore.sh` hoàn tác chính xác từng khóa đã sửa (kể cả reset về mặc định gốc) và `--purge` dọn sạch cả `cache/` + `backup/stock/`.
3. **Terminal Ptyxis giống hệt máy này:** Đóng gói cài thêm font `JetBrains Mono NL` (`v2.304`) + palette `dracula` + `opacity=0.78`, tự áp cho mọi profile UUID hiện có trên máy đích.
4. **Dynamic Island (`Isle`) bản gọn sạch trên máy đích:** Mặc định tắt tính năng trợ lý giọng nói AI (`voice-assistant=false`, bỏ `voice-provider='agy'`) để máy mới không cố khởi chạy `agy` nếu chưa cài; giữ nguyên Ngày+Giờ, Nhạc + Lyrics, Thông báo, OSD, Lịch, Timer, Clipboard.
5. **Tự cài gói `apt` thiếu & `snapshot.sh` thuần offline:** Chỉ gọi `sudo apt-get` khi máy đích thật sự thiếu gói nền (có cờ `--no-sudo` cho SSH); `install.sh` yêu cầu máy đích đã đăng nhập phiên desktop (tự gắn DBus khi chạy qua SSH); `snapshot.sh` chỉ xuất cấu hình offline và cảnh báo nếu extension lệch bản với `vendor/`.

## 7. Phần để lại cho bước lập kế hoạch & thực thi (Left to Builder)

- Tính và ghi chính xác `SHA-256` của 6 file `.zip` trong `vendor/extensions/SHA256SUMS`, `Inter-4.1.zip`, và `JetBrainsMono-2.304.zip` vào `manifest.lock`.
- Xác nhận cấu trúc thư mục bên trong `JetBrainsMono-2.304.zip` để trích xuất đúng các file `JetBrainsMonoNL-*.ttf` (và `JetBrainsMono-*.ttf`) vào `~/.local/share/fonts/JetBrainsMono/`.
- Xác nhận `Isle` installer hỗ trợ `ISLE_VERSION=1.7.3` khi tải release `v1.7.3` (đã thấy comment trong `get.sh`: `ISLE_VERSION=1.0.5 picks a release`).
- Kiểm tra mọi khóa `dconf` của `dhruva`, `liquid-glass`, `isle`, `blur-my-shell` trên máy nguồn khi chạy `snapshot.sh` để đảm bảo không sót dữ liệu mang tính riêng của máy nguồn (PID, đường dẫn `/home/neuro`, tên/serial màn hình).
- Chạy `tests/run-tests.sh` và kiểm thử đối chiếu với máy thật (`verify.sh`) trước khi hoàn tất.
