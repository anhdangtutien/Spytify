# 🕵️‍♂️ Spytify — Spy Music (v1.3.4 · Christmas Edition)

<div align="center">

![Spytify Badge](https://img.shields.io/badge/SPYTIFY-v1.3.4_CHRISTMAS-FF2A55?style=for-the-badge&logo=shield&logoColor=white)
![Tauri v2](https://img.shields.io/badge/TAURI-v2-FFC131?style=for-the-badge&logo=tauri&logoColor=black)
![React 19](https://img.shields.io/badge/REACT_19-OBSIDIAN_STUDIO-61DAFB?style=for-the-badge&logo=react&logoColor=black)
![Rust Engine](https://img.shields.io/badge/RUST_ENGINE-NATIVE_AUDIO_&_OTA-DEA584?style=for-the-badge&logo=rust&logoColor=black)
![Cloudflare R2](https://img.shields.io/badge/CLOUDFLARE_R2-$0_EGRESS_MEDIA-F38020?style=for-the-badge&logo=cloudflare&logoColor=white)
![Multiplatform](https://img.shields.io/badge/PLATFORMS-WINDOWS%20%7C%20MACOS%20%7C%20PWA-00E5FF?style=for-the-badge)

**Ultra-lightweight Hi-Fi Music Player & Real-time Spy Jam Community Hub — Holiday Christmas Edition.**

[Landing Page (spytify.stream)](https://www.spytify.stream) • [Download Releases](https://github.com/anhdangtutien/Spytify/releases) • [English](#-english--whats-new-in-v134) • [Tiếng Việt](#-tiếng-việt--điểm-mới-trong-v134)

</div>

---

## 🇻🇳 Tiếng Việt — Điểm mới trong v1.3.4

Spytify **v1.3.4 (Christmas Edition)** khoác lên giao diện **Giáng sinh ấm áp (Đêm Noel mặc định & Tuyết Trắng)** đồng bộ toàn bộ ứng dụng, bổ sung lưu trữ ảnh **$0 Egress qua Cloudflare R2**, hoàn thiện **5 ngôn ngữ**, và cải tiến loạt trải nghiệm Spy Jam:

- **🎄 Giao diện Giáng sinh (Đêm Noel & Tuyết Trắng) + Tuyết rơi đọng vũng**:
  - Đặt **Đêm Noel (Tối)** làm chủ đề mặc định đồng bộ từ trình phát nhạc, karaoke, landing page đến toàn bộ khung chat và cột server của Spy Jam.
  - Hiệu ứng tuyết rơi đọng vũng nhẹ nhàng trên thanh `TrackTable` và `PlayerBar`, tự **tan tuyết** khi thu thanh phát nhạc hoặc khi chạm/lướt chuột — kèm nút **Bật/Tắt Tuyết rơi** và **Bật/Tắt Tan tuyết** riêng trong Cài đặt.
- **☁️ Lưu ảnh qua Cloudflare R2 (`$0 Egress`) & Tối ưu băng thông Supabase**:
  - Tích hợp serverless `/api/r2-upload` cho toàn bộ ảnh chat/DM, avatar, banner và icon server; kết hợp cache avatar/banner theo `updated_at`, giảm tần suất heartbeat Realtime và bỏ đọc trùng bảng legacy giúp tiết kiệm **70–85% Supabase Egress**.
- **🌐 Đồng bộ 5 ngôn ngữ & Thiết kế lại Hồ sơ**:
  - Chuẩn hóa **5 ngôn ngữ** (`Tiếng Việt`, `English`, `日本語`, `中文`, `한국어`) trên toàn bộ Hồ sơ, Cài đặt, Popup Cắt ảnh và Spy Jam.
  - Làm gọn thẻ Hồ sơ chống tràn layout khi thu nhỏ, thêm hover Camera trên ảnh bìa, gộp Cắt & Xóa vào popup **Chỉnh sửa ảnh hồ sơ** với 2 lựa chọn khi xóa avatar (**Avatar chữ mặc định** hoặc **Dùng ảnh Google**).
- **📎 Gửi tệp trong DM, Nhạc chuông cuộc gọi & Menu 3 chấm Bot**:
  - Hỗ trợ đính kèm và tải xuống tệp ngay trong tin nhắn riêng (DM), thêm nhạc chuông cuộc gọi mới và gom thao tác **Tùy biến / Xóa bot** vào menu 3 chấm (`⋮`) gọn gàng.

---

## 🇬🇧 English — What's New in v1.3.4

Spytify **v1.3.4 (Christmas Edition)** introduces the **Silent Night & Winter Frost Christmas theme** across the entire player and Spy Jam, adds **$0-egress Cloudflare R2 image storage**, unifies **5-language localization**, and refines daily ergonomics:

- **🎄 Christmas Edition Themes, Snowdrifts & Snow-Melt Toggle**:
  - Sets **Silent Night (Dark Evergreen)** as the default seasonal palette across the player, karaoke view, landing page, and Spy Jam chat/server rails (with **Winter Frost Light** ready anytime).
  - Lightweight 30fps snowfall gently accumulates on `TrackTable` and `PlayerBar`, cascading and melting when collapsing the bar or brushing the snow — with dedicated **Snowfall** and **Snow Melt** toggles in Settings.
- **☁️ Cloudflare R2 Media Storage ($0 Egress) & Supabase Optimization**:
  - Routes chat/DM images, avatars, banners, and server icons through `/api/r2-upload` to Cloudflare R2 CDN, pairs with incremental `updated_at` profile media caching, leaner Realtime heartbeats, and skips redundant legacy table reads to slash database egress.
- **🌐 5-Language Parity & Redesigned Profile Studio**:
  - Unifies Vietnamese, English, Japanese, Chinese, and Korean across Settings, Cropper, and Spy Jam.
  - Streamlines the Profile Hero Card to stay clean at narrow widths, adds cover-banner Camera hover upload, and moves Crop/Remove into one **Edit Profile Media** modal with Letter Avatar / Google Photo options.
- **📎 DM File Attachments, Call Ringtone & Unified Bot Menu**:
  - Adds file uploads/downloads in 1-on-1 DM rooms, bundles a fresh incoming call ringtone, and moves bot Customize/Remove actions cleanly into the 3-dots (`⋮`) menu.

---

## ✨ Tính năng cốt lõi (Core Features)

- **🎵 Phát nhạc đa nguồn không quảng cáo**: Gom nhạc cục bộ (`MP3`, `FLAC`, `WAV`), YouTube (hỗ trợ mix 10+ giờ & tự fallback bản YouTube thay thế khi Audius lỗi), SoundCloud và Audius vào một hàng đợi thống nhất; tích hợp **10-Band EQ + Spatial 3D**, **Crossfade 12s**, **Smart DJ**, **Karaoke tách lời**, **Listen Along** và **Desktop Mini Bar**.
- **🎙️ Trạm sóng cộng đồng Spy Jam**: Gọi thoại **LiveKit WebRTC**, **chia sẻ màn hình 1080p 60 FPS kèm âm thanh hệ thống miễn phí 100%**, **YouTube Watch Party** đồng bộ thời gian thực, Bot nhạc `/play` & Radio 24/7, cùng **Spytify Remote PWA** (`www.spytify.stream/app/`) điều khiển từ iPhone / iPad / Android.
- **🔒 Local-First & Siêu nhẹ**: Nền tảng **Tauri v2 + Rust + SQLite cục bộ** (~15 MB installer, ~60–100 MB RAM, tự xả bộ nhớ Spy Jam sau 30s rời tab), hỗ trợ Google Sign-In, Email OTP, 2FA (TOTP), Cloud Sync và **Silent In-Place Auto-Updater**.

---

## 📥 Tải về & Cài đặt (Download)

| Hệ điều hành | Định dạng | Phiên bản mới nhất |
| :--- | :--- | :--- |
| **Windows 10 / 11 (64-bit)** | `.exe` (NSIS Setup) / `.msi` | [📥 GitHub Releases (v1.3.4)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **macOS (Apple Silicon & Intel)** | `.dmg` (Universal) | [🍏 GitHub Releases (v1.3.4)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **iPhone / iPad / Android (Web PWA)** | Standalone PWA | [🌐 Mở Spy Jam Web](https://www.spytify.stream/app/) |

## 🛠️ Build từ mã nguồn (Development)

```bash
npm install
npm test               # Chạy unit test (Vitest)
npm run tauri dev      # Chạy môi trường phát triển Desktop
npm run tauri build    # Đóng gói bản cài đặt tại src-tauri/target/release/bundle/
```

Phát hành theo giấy phép [MIT](LICENSE).
