# 🕵️‍♂️ Spytify — Spy Music (v1.3.2)

<div align="center">

![Spytify Badge](https://img.shields.io/badge/SPYTIFY-v1.3.2-FF2A55?style=for-the-badge&logo=shield&logoColor=white)
![Tauri v2](https://img.shields.io/badge/TAURI-v2-FFC131?style=for-the-badge&logo=tauri&logoColor=black)
![React 19](https://img.shields.io/badge/REACT_19-OBSIDIAN_STUDIO-61DAFB?style=for-the-badge&logo=react&logoColor=black)
![Rust Engine](https://img.shields.io/badge/RUST_ENGINE-NATIVE_AUDIO_&_OTA-DEA584?style=for-the-badge&logo=rust&logoColor=black)
![Multiplatform](https://img.shields.io/badge/PLATFORMS-WINDOWS%20%7C%20MACOS%20%7C%20PWA-00E5FF?style=for-the-badge)

**Ultra-lightweight Hi-Fi Music Player & Real-time Spy Jam Community Hub.**

[Landing Page (spytify.stream)](https://www.spytify.stream) • [Download Releases](https://github.com/anhdangtutien/Spytify/releases) • [English](#-english--whats-new-in-v132) • [Tiếng Việt](#-tiếng-việt--điểm-mới-trong-v132)

</div>

---

## 🇻🇳 Tiếng Việt — Điểm mới trong v1.3.2

Spytify **v1.3.2** làm dịu toàn bộ **Chế độ sáng (Light Mode)**, ra mắt máy chủ **Cộng đồng Spytify** trong Spy Jam, bổ sung **dán ảnh trực tiếp vào ô chat**, sửa **Crossfade khi Lặp bài** và khóa chặt **đồng bộ xóa Album đa thiết bị**:

- **☀️ Chế độ sáng tông trắng kem dịu mắt & sửa toàn bộ lỗi tương phản**:
  - Đổi bảng màu sáng sang tông giấy ấm (`#ece9e2` / `#f4f2ec`) giúp nhìn lâu không chói mắt; bảo toàn chữ trắng sắc nét trên các nút tối (`bg-slate-900`), badge màu đậm và vùng media (`Karaoke`, hero Album, khung crop ảnh).
- **🤝 Máy chủ "Cộng đồng Spytify" mặc định trên Spy Jam**:
  - Tự động thêm mọi tài khoản (mới tạo & hiện có) vào server chính thức với lời cảm ơn chân thành tại `#chào-mừng`, các kênh `#trò-chuyện-chung`, `#chia-sẻ-nhạc`, phòng thoại chung — người dùng có thể bấm **Rời máy chủ** bất cứ lúc nào mà không bị thêm lại.
- **🖼️ Copy-paste ảnh (`Ctrl+V`) trực tiếp vào ô chat Server & DM**:
  - Dán ảnh chụp màn hình hoặc file ảnh từ clipboard thẳng vào khung nhập tin nhắn Spy Jam và DM để tự động nén & gửi nhanh.
- **🔁 Crossfade 12s mượt mà khi Lặp lại 1 bài & Đồng bộ xóa Album chống Zombie**:
  - Bật Lặp lại 1 bài (`Repeat One`) giờ phát song song 2 kênh hòa âm Equal-Power đúng 12s thay vì cắt ngang; khóa hàng đợi push/delete và đồng bộ xóa đa thiết bị cho Album.

---

## 🇬🇧 English — What's New in v1.3.2

Spytify **v1.3.2** brings a soothing **Soft Light Mode**, launches the official **Cộng đồng Spytify** Spy Jam server, adds **clipboard image paste** in chat, fixes **Repeat-One Crossfade**, and closes all **multi-device zombie album** paths:

- **☀️ Soft Warm Light Mode & Contrast Safeguards**:
  - Replaces glaring white with a calm off-white palette (`#ece9e2` / `#f4f2ec`), protecting crisp white labels on dark buttons, colored badges, and intentionally dark media canvases (`data-keep-dark`).
- **🤝 Official "Cộng đồng Spytify" Server in Spy Jam**:
  - Automatically welcomes every new and existing account with a sincere thank-you note in `#chào-mừng`, `#trò-chuyện-chung`, `#chia-sẻ-nhạc`, and a shared voice room — users can freely leave anytime via **Rời máy chủ**.
- **🖼️ Clipboard Image Paste (`Ctrl+V`) in Server & DM Chat**:
  - Paste screenshots or copied image files directly into Spy Jam server chat and DM inputs with automatic resizing before upload.
- **🔁 Parallel Repeat-One Crossfade & Multi-Device Album Sync**:
  - Repeat-One transitions now overlap across dual audio channels with smooth Equal-Power crossfading instead of cutting off early, and authoritative cloud deletion tracking prevents deleted albums from resurrecting across devices.

---

## ✨ Tính năng cốt lõi (Core Features)

- **🎵 Phát nhạc đa nguồn không quảng cáo**: Gom nhạc cục bộ (`MP3`, `FLAC`, `WAV`), YouTube (hỗ trợ mix 10+ giờ & tự fallback bản YouTube thay thế khi Audius lỗi), SoundCloud và Audius vào một hàng đợi thống nhất; tích hợp **10-Band EQ + Spatial 3D**, **Crossfade 12s**, **Smart DJ**, **Karaoke tách lời**, **Listen Along tự giải quyết nguồn online** và **Desktop Mini Bar**.
- **🎙️ Trạm sóng cộng đồng Spy Jam**: Gọi thoại **LiveKit WebRTC**, **chia sẻ màn hình 1080p 60 FPS kèm âm thanh hệ thống miễn phí 100%**, **YouTube Watch Party** đồng bộ thời gian thực, Bot nhạc `/play` & Radio 24/7, cùng **Spytify Remote PWA** (`www.spytify.stream/app/`) điều khiển từ iPhone / iPad / Android.
- **🔒 Local-First & Siêu nhẹ**: Nền tảng **Tauri v2 + Rust + SQLite cục bộ** (~15 MB installer, ~60–100 MB RAM, tự xả bộ nhớ Spy Jam sau 30s rời tab), hỗ trợ Google Sign-In, 2FA (TOTP), Cloud Sync và **Silent In-Place Auto-Updater**.

---

## 📥 Tải về & Cài đặt (Download)

| Hệ điều hành | Định dạng | Phiên bản mới nhất |
| :--- | :--- | :--- |
| **Windows 10 / 11 (64-bit)** | `.exe` (NSIS Setup) / `.msi` | [📥 GitHub Releases (v1.3.2)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **macOS (Apple Silicon & Intel)** | `.dmg` (Universal) | [🍏 GitHub Releases (v1.3.2)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **iPhone / iPad / Android (Web PWA)** | Standalone PWA | [🌐 Mở Spy Jam Web](https://www.spytify.stream/app/) |

## 🛠️ Build từ mã nguồn (Development)

```bash
npm install
npm test               # Chạy unit test (Vitest)
npm run tauri dev      # Chạy môi trường phát triển Desktop
npm run tauri build    # Đóng gói bản cài đặt tại src-tauri/target/release/bundle/
```

Phát hành theo giấy phép [MIT](LICENSE).
