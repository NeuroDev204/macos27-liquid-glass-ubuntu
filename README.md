# macOS 27 Liquid Glass Dark — Ubuntu 26.04 (GNOME 50)

Bộ cài đặt tự động tái lập 100% giao diện **macOS 27 Liquid Glass Dark** (Dynamic Island `Isle`, `Liquid Glass`, `Dhruva` Dock, `Kiwi Menu`, `Coverflow Alt-Tab`, `MacTahoe-Dark`, `Ptyxis` kính mờ) trên mọi máy **Ubuntu 26.04 x86_64** có Internet.

**An toàn tuyệt đối:**
- Không đụng phím tắt hệ thống, `Super`, hay bộ gõ tiếng Việt (`ibus-bamboo` / `fcitx5`).
- Không xóa `favorite-apps`, không xóa `~/Desktop`, không ghi đè `~/.config/gtk-3.0/bookmarks`.
- Tự động sao lưu trước khi cài (`~/.local/share/macos27-liquid-glass/backup/stock/`) để hoàn tác sạch bất cứ lúc nào.

## 1. Cài đặt trên máy mới

```bash
git clone https://github.com/NeuroDev204/macos27-liquid-glass-ubuntu.git
cd macos27-liquid-glass-ubuntu
./install.sh
```

Sau khi cài xong:
1. **Log Out → Log In** để GNOME Shell 50 nạp đủ 8 extension.
2. Chạy kiểm tra:
   ```bash
   ./verify.sh
   ```

Tùy chọn cho `./install.sh`:
- `--no-sudo`: không gọi `sudo apt-get` (báo danh sách gói thiếu nếu cần).
- `--skip-deps`: bỏ qua kiểm tra gói hệ thống.
- `--force`: bỏ qua kiểm tra phiên bản GNOME / kiến trúc CPU.

## 2. Chuyển chế độ hiệu ứng kính / nhẹ hơn

```bash
./switch-blur.sh blur-my-shell   # Chế độ nhẹ (tắt Liquid Glass, dùng Blur my Shell)
./switch-blur.sh liquid-glass    # Chế độ đầy đủ (Liquid Glass + Launchpad-only Blur my Shell)
```

## 3. Hoàn tác về giao diện gốc Ubuntu

```bash
./restore.sh          # Hoàn tác dconf + gtk-4.0 về trạng thái gốc (giữ backup & assets)
./restore.sh --purge  # Hoàn tác + xóa sạch themes, icons, fonts, extensions, cache & backup
```

## 4. Đồng bộ cấu hình mới từ máy chuẩn (`snapshot.sh`)

Khi bạn tinh chỉnh thêm giao diện trên máy chuẩn và muốn cập nhật vào repo:

```bash
./snapshot.sh
git diff profiles/
```

`snapshot.sh` tự động lọc nhiễu runtime, đổi `$HOME` thành `{{HOME}}`, giữ tắt `voice-assistant` và không ghi đè phím tắt máy đích.

## 5. (Tùy chọn) Đổi giao diện màn hình đăng nhập GDM

Trình cài mặc định không đụng quyền hệ thống GDM. Nếu muốn đồng bộ GDM thủ công:

```bash
cd ~/.local/share/macos27-liquid-glass/cache/MacTahoe-gtk-theme
sudo ./tweaks.sh -g -c dark
```
