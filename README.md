# 🕵️‍♂️ Spytify — Spy Music (v1.3.1)

<div align="center">

![Spytify Badge](https://img.shields.io/badge/SPYTIFY-v1.3.1-FF2A55?style=for-the-badge&logo=shield&logoColor=white)
![Tauri v2](https://img.shields.io/badge/TAURI-v2-FFC131?style=for-the-badge&logo=tauri&logoColor=black)
![React 19](https://img.shields.io/badge/REACT_19-OBSIDIAN_STUDIO-61DAFB?style=for-the-badge&logo=react&logoColor=black)
![Rust Engine](https://img.shields.io/badge/RUST_ENGINE-NATIVE_AUDIO_&_OTA-DEA584?style=for-the-badge&logo=rust&logoColor=black)
![Multiplatform](https://img.shields.io/badge/PLATFORMS-WINDOWS%20%7C%20MACOS%20%7C%20PWA-00E5FF?style=for-the-badge)

**Ultra-lightweight Hi-Fi Music Player & Real-time Spy Jam Community Hub.**

[Landing Page (spytify.stream)](https://www.spytify.stream) • [Download Releases](https://github.com/anhdangtutien/Spytify/releases) • [English](#-english--whats-new-in-v131) • [Tiếng Việt](#-tiếng-việt--điểm-mới-trong-v131)

</div>

---

## 🇻🇳 Tiếng Việt — Điểm mới trong v1.3.1

Spytify **v1.3.1** nâng cấp mạnh bộ nhập Album với nguồn **SoundCloud** phát trực tiếp, mở rộng YouTube Playlist lên **1.000 bài**, chuẩn hóa khóa tỉ lệ ảnh vuông `1:1`, thêm **trình cắt/thu phóng ảnh Hồ sơ** và sửa triệt để lỗi nháy thanh thời gian (timeline) khi chuyển bài:

- **🔗 Nhập Album từ YouTube (tới 1.000 bài), SoundCloud (tới 500 bài) & Spotify công khai (≤100 bài)**:
  - Hỗ trợ thêm đầy đủ link **SoundCloud** (`/sets/...`, `/likes`, trang nghệ sĩ, track lẻ, link rút gọn `on.soundcloud.com` / `m.soundcloud.com`, kèm giữ `secret_token=` cho set riêng tư), tự hydrate theo cụm 50 bài và tạo Album phát trực tiếp không cần ghép chéo.
  - Sửa bộ thu thập token phân trang YouTube Playlist để nạp tối đa **10 trang (~1.000 bài)**; hỗ trợ đầy đủ Spotify Playlist/Album công khai (giới hạn 100 bài đầu theo trang embed Spotify).
- **✂️ Trình cắt & thu phóng ảnh Hồ sơ (Avatar & Banner Cropper)**:
  - Kéo thả căn vị trí (có lưới bố cục 3×3) và thu phóng **100%–300%** trong khung tròn (Avatar `256×256`) hoặc khung `3:1` (Banner `960×320`) ngay cả trong trình sửa hồ sơ **Spy Jam** lẫn **Cài đặt**.
- **🖼️ Chuẩn hóa tỉ lệ hình ảnh `1:1` & Album Đĩa than xoay 3 tầng**:
  - Khóa cứng tỉ lệ vuông `1:1` cho toàn bộ thẻ Album, chi tiết Album, đĩa than xoay in bìa đĩa 3 tầng, trang Chủ và AI Mix để ảnh dọc hay siêu rộng không còn làm biến dạng khung thẻ.
- **⏱️ Sửa lỗi nháy Timeline khi chuyển bài & Hướng dẫn tương tác 12 bước**:
  - Loại bỏ hoàn toàn hiện tượng giật, quét ngược hoặc nháy trạng thái loading trên thanh thời gian khi đổi bài YouTube, SoundCloud, Audius hay nhạc cục bộ.
  - Giữ nguyên **hướng dẫn tương tác 12 bước** cho Spytify & Spy Jam (thử chuyển Smart DJ `FRESH`/`MIX`/`Tắt` trực tiếp, nút **Bỏ qua** ở mọi bước, tự hiện sau mỗi bản cập nhật và quản lý trong Cài đặt).

---

## 🇬🇧 English — What's New in v1.3.1

Spytify **v1.3.1** adds native **SoundCloud** link album importing, lifts YouTube Playlist pagination to **1,000 tracks**, locks strict `1:1` square image ratios across views, introduces an interactive **Profile Avatar & Banner Cropper**, and fixes timeline seekbar flicker:

- **🔗 Import Albums from YouTube (up to 1,000), SoundCloud (up to 500) & Public Spotify (max 100)**:
  - Full support for **SoundCloud** playlists/sets, `/likes`, artist tracks, single tracks, `secret_token=` unlisted sets, and shortlinks (`on.soundcloud.com`, `m.soundcloud.com`) with 50-track batch hydration and instant native playback.
  - Fixed YouTube continuation pagination to crawl up to **10 pages (~1,000 tracks)** cleanly; public Spotify Playlists/Albums remain supported (capped at 100 tracks by Spotify's public embed).
- **✂️ Interactive Profile Image Cropper (Avatar & Banner)**:
  - Smooth drag-to-pan (with 3×3 composition guides on drag) and **100%–300%** zoom controls inside both the **Spy Jam Profile Editor** and **Settings**.
- **🖼️ Strict `1:1` Image Ratios & Spinning 3-Layer Vinyl Covers**:
  - Locked `1:1` square frames across Album grids, detail heroes, picture-label spinning Vinyl discs, Home Trending cards, and AI Mix so portrait or ultrawide art never stretches layout cards.
- **⏱️ Zero-Flicker Timeline Transitions & 12-Step Interactive Walkthrough**:
  - Eliminated backwards CSS progress sweeps, stale timestamp flashes, and false buffering states when switching tracks across YouTube, SoundCloud, Audius, and local files.
  - Includes the 12-step spotlight tour for Spytify & Spy Jam with live Smart DJ switching, an always-visible **Skip** button, and per-update auto-launch.

---

## ✨ Tính năng cốt lõi (Core Features)

- **🎵 Phát nhạc đa nguồn không quảng cáo**: Gom nhạc cục bộ (`MP3`, `FLAC`, `WAV`), YouTube (hỗ trợ mix 10+ giờ & tự fallback bản YouTube thay thế khi Audius lỗi), SoundCloud và Audius vào một hàng đợi thống nhất; tích hợp **10-Band EQ + Spatial 3D**, **Crossfade 12s**, **Smart DJ**, **Karaoke tách lời**, **Listen Along tự giải quyết nguồn online** và **Desktop Mini Bar**.
- **🎙️ Trạm sóng cộng đồng Spy Jam**: Gọi thoại **LiveKit WebRTC**, **chia sẻ màn hình 1080p 60 FPS kèm âm thanh hệ thống miễn phí 100%**, **YouTube Watch Party** đồng bộ thời gian thực, Bot nhạc `/play` & Radio 24/7, cùng **Spytify Remote PWA** (`www.spytify.stream/app/`) điều khiển từ iPhone / iPad / Android.
- **🔒 Local-First & Siêu nhẹ**: Nền tảng **Tauri v2 + Rust + SQLite cục bộ** (~15 MB installer, ~60–100 MB RAM, tự xả bộ nhớ Spy Jam sau 30s rời tab), hỗ trợ Google Sign-In, 2FA (TOTP), Cloud Sync và **Silent In-Place Auto-Updater**.

---

## 📥 Tải về & Cài đặt (Download)

| Hệ điều hành | Định dạng | Phiên bản mới nhất |
| :--- | :--- | :--- |
| **Windows 10 / 11 (64-bit)** | `.exe` (NSIS Setup) / `.msi` | [📥 GitHub Releases (v1.3.1)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **macOS (Apple Silicon & Intel)** | `.dmg` (Universal) | [🍏 GitHub Releases (v1.3.1)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **iPhone / iPad / Android (Web PWA)** | Standalone PWA | [🌐 Mở Spy Jam Web](https://www.spytify.stream/app/) |

## 🛠️ Build từ mã nguồn (Development)

```bash
npm install
npm test               # Chạy unit test (Vitest)
npm run tauri dev      # Chạy môi trường phát triển Desktop
npm run tauri build    # Đóng gói bản cài đặt tại src-tauri/target/release/bundle/
```

Phát hành theo giấy phép [MIT](LICENSE).
