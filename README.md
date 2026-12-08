# 🕵️‍♂️ Spytify — Spy Music (v1.3.0)

<div align="center">

![Spytify Badge](https://img.shields.io/badge/SPYTIFY-v1.3.0-FF2A55?style=for-the-badge&logo=shield&logoColor=white)
![Tauri v2](https://img.shields.io/badge/TAURI-v2-FFC131?style=for-the-badge&logo=tauri&logoColor=black)
![React 19](https://img.shields.io/badge/REACT_19-OBSIDIAN_STUDIO-61DAFB?style=for-the-badge&logo=react&logoColor=black)
![Rust Engine](https://img.shields.io/badge/RUST_ENGINE-NATIVE_AUDIO_&_OTA-DEA584?style=for-the-badge&logo=rust&logoColor=black)
![Multiplatform](https://img.shields.io/badge/PLATFORMS-WINDOWS%20%7C%20MACOS%20%7C%20PWA-00E5FF?style=for-the-badge)

**Ultra-lightweight Hi-Fi Music Player & Real-time Spy Jam Community Hub.**

[Landing Page (spytify.stream)](https://www.spytify.stream) • [Download Releases](https://github.com/anhdangtutien/Spytify/releases) • [English](#-english--whats-new-in-v130) • [Tiếng Việt](#-tiếng-việt--điểm-mới-trong-v130)

</div>

---

## 🇻🇳 Tiếng Việt — Điểm mới trong v1.3.0

Spytify **v1.3.0** bổ sung tính năng nhập Album trực tiếp từ link YouTube & Spotify, lột xác giao diện Album với đĩa than xoay in bìa đĩa, thêm hướng dẫn tương tác 12 bước và hàng loạt nâng cấp trải nghiệm nghe nhạc:

- **🔗 Nhập Album trực tiếp từ YouTube & Spotify công khai**:
  - Dán link **YouTube / YouTube Music Playlist** (`?list=...`) hoặc **Spotify Playlist / Album công khai** (`open.spotify.com` hoặc shortlink) ngay tại mục Album mà **không cần đăng nhập** tài khoản bên thứ ba.
  - Tự động đọc tên Album, ảnh bìa và toàn bộ danh sách bài, sau đó ghép nguồn phát song song **4 luồng** kèm thanh tiến độ trực tiếp (`X/Y bài`).
- **💿 Giao diện Album kiểu Spotify & Đĩa than 3 tầng xoay có bìa đĩa**:
  - Thiết kế lại trang chi tiết Album với nền mờ ambient lấy màu từ ảnh bìa, bảng bài hát không viền cân đối kèm tick xanh tải xuống + `LOSSLESS`.
  - Ngoài danh sách Album, bìa vuông gọn gàng ở trạng thái nghỉ sẽ bung **3 lớp vỏ đĩa** khi rê chuột và nhô lên **đĩa than in chính bìa đĩa xoay liên tục** (`@keyframes`), kèm chỉ báo tải góc dưới bên phải.
- **🧭 Hướng dẫn tương tác Spytify & Spy Jam (12 bước)**:
  - Tour spotlight 12 bước hướng dẫn chi tiết từ Trang chủ, Tìm kiếm, TrackTable, Hàng đợi (cho phép **bấm thử chuyển Smart DJ `FRESH` / `MIX` / `Tắt`** trực tiếp), Album, PlayerBar (EQ/Karaoke/MV) đến 3 bước khám phá **Spy Jam**.
  - Luôn có nút **Bỏ qua** ở mọi bước trước bước cuối, tự động bật lại một lần sau mỗi bản cập nhật mới và có công tắc bật/tắt hoặc mở lại thủ công trong **Cài đặt → Hệ thống**.
- **🎧 Nâng cấp Listen Along, Hàng đợi, Font chữ & Bộ cài Windows**:
  - Tự tìm và ghép bản phát online khi **Listen Along** cùng bạn bè đang nghe file local/lossless trên máy họ, đồng thời tránh gắn nhầm tick "Đã tải" cho file cục bộ của người khác.
  - Bổ sung thao tác **Phát tiếp theo / Thêm vào hàng đợi** trong Tìm kiếm đa nguồn và sửa kéo-thả sắp xếp hàng đợi bằng Pointer Events trên Tauri Desktop.
  - Đồng bộ kiểu chữ sans-serif `tabular-nums` cho các nhãn thông số nhỏ toàn app và khắc phục biểu tượng Spytify chuẩn độ phân giải cho file cài đặt **Windows NSIS (`.exe`)**.

---

## 🇬🇧 English — What's New in v1.3.0

Spytify **v1.3.0** introduces direct Album importing from YouTube & Spotify links, a Spotify-inspired Album redesign with spinning picture-disc vinyl covers, an interactive 12-step tour, and quality-of-life refinements:

- **🔗 Import Albums from YouTube & Public Spotify Links**:
  - Paste any **YouTube / YouTube Music Playlist** (`?list=...`) or **public Spotify Playlist / Album** URL (including shortlinks) right from the Albums view with **no third-party login required**.
  - Automatically parses metadata, artwork, and tracklists, resolving playable streams concurrently across **4 parallel workers** with live progress (`X/Y`).
- **💿 Spotify-Style Album View & Spinning 3-Layer Vinyl Covers**:
  - Redesigned Album detail layout featuring an ambient blurred artwork hero, clean action controls, and aligned track rows with compact emerald downloaded ticks + `LOSSLESS` badges.
  - Grid album covers stay clean squares at rest and fan out into **3 layered sleeves** with a **continuously spinning picture-label vinyl disc** on hover.
- **🧭 12-Step Interactive Walkthrough (Spytify & Spy Jam)**:
  - Spotlight walkthrough covering Home, Search, TrackTable, live Queue (with interactive **Smart DJ `FRESH` / `MIX` / `Off`** mode switching), Vinyl Albums, PlayerBar, and 3 dedicated **Spy Jam** steps.
  - Includes an always-visible **Skip** button on every step, auto-shows once after each app update, and can be replayed or toggled in **Settings → System**.
- **🎧 Smart Listen Along, Queue Drag, Typography & NSIS Installer Icon**:
  - Automatically resolves playable online tracks during **Listen Along** when friends play local/lossless files and prevents false downloaded badges.
  - Adds **Play Next / Add to Queue** actions in multi-source Search, fixes Tauri pointer drag reordering in the Queue modal, unifies `tabular-nums` sans-serif typography, and ships a multi-resolution ICO icon for the Windows NSIS setup executable.

---

## ✨ Tính năng cốt lõi (Core Features)

- **🎵 Phát nhạc đa nguồn không quảng cáo**: Gom nhạc cục bộ (`MP3`, `FLAC`, `WAV`), YouTube (hỗ trợ mix 10+ giờ & tự fallback bản YouTube thay thế khi Audius lỗi), SoundCloud và Audius vào một hàng đợi thống nhất; tích hợp **10-Band EQ + Spatial 3D**, **Crossfade 12s**, **Smart DJ**, **Karaoke tách lời** và **Desktop Mini Bar**.
- **🎙️ Trạm sóng cộng đồng Spy Jam**: Gọi thoại **LiveKit WebRTC**, **chia sẻ màn hình 1080p 60 FPS kèm âm thanh hệ thống miễn phí 100%**, **YouTube Watch Party** đồng bộ thời gian thực, Bot nhạc `/play` & Radio 24/7, cùng **Spytify Remote PWA** (`www.spytify.stream/app/`) điều khiển từ iPhone / iPad / Android.
- **🔒 Local-First & Siêu nhẹ**: Nền tảng **Tauri v2 + Rust + SQLite cục bộ** (~15 MB installer, ~60–100 MB RAM, tự xả bộ nhớ Spy Jam sau 30s rời tab), hỗ trợ Google Sign-In, 2FA (TOTP), Cloud Sync và **Silent In-Place Auto-Updater**.

---

## 📥 Tải về & Cài đặt (Download)

| Hệ điều hành | Định dạng | Phiên bản mới nhất |
| :--- | :--- | :--- |
| **Windows 10 / 11 (64-bit)** | `.exe` (NSIS Setup) / `.msi` | [📥 GitHub Releases (v1.3.0)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **macOS (Apple Silicon & Intel)** | `.dmg` (Universal) | [🍏 GitHub Releases (v1.3.0)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **iPhone / iPad / Android (Web PWA)** | Standalone PWA | [🌐 Mở Spy Jam Web](https://www.spytify.stream/app/) |

## 🛠️ Build từ mã nguồn (Development)

```bash
npm install
npm test               # Chạy unit test (Vitest)
npm run tauri dev      # Chạy môi trường phát triển Desktop
npm run tauri build    # Đóng gói bản cài đặt tại src-tauri/target/release/bundle/
```

Phát hành theo giấy phép [MIT](LICENSE).
