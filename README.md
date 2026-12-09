# 🕵️‍♂️ Spytify — Spy Music (v1.3.6 · Christmas Edition)

<div align="center">

![Spytify Badge](https://img.shields.io/badge/SPYTIFY-v1.3.6_CHRISTMAS-FF2A55?style=for-the-badge&logo=shield&logoColor=white)
![Tauri v2](https://img.shields.io/badge/TAURI-v2-FFC131?style=for-the-badge&logo=tauri&logoColor=black)
![React 19](https://img.shields.io/badge/REACT_19-OBSIDIAN_STUDIO-61DAFB?style=for-the-badge&logo=react&logoColor=black)
![Rust Engine](https://img.shields.io/badge/RUST_ENGINE-NATIVE_AUDIO_&_OTA-DEA584?style=for-the-badge&logo=rust&logoColor=black)
![Cloudflare R2](https://img.shields.io/badge/CLOUDFLARE_R2-$0_EGRESS_MEDIA-F38020?style=for-the-badge&logo=cloudflare&logoColor=white)
![Multiplatform](https://img.shields.io/badge/PLATFORMS-WINDOWS%20%7C%20MACOS%20%7C%20PWA-00E5FF?style=for-the-badge)

**Ultra-lightweight Hi-Fi Music Player & Real-time Spy Jam Community Hub — Holiday Christmas Edition.**

[Landing Page (spytify.stream)](https://www.spytify.stream) • [Download Releases](https://github.com/anhdangtutien/Spytify/releases) • [English](#-english--whats-new-in-v136) • [Tiếng Việt](#-tiếng-việt--điểm-mới-trong-v136)

</div>

---

## 🇻🇳 Tiếng Việt — Điểm mới trong v1.3.6

Spytify **v1.3.6** nâng cấp toàn diện **bảo mật API & tài khoản phía máy chủ**, tối ưu phát nhạc **không nháy khung hình**, hoàn thiện **Cài đặt Thoại & Video**, **chia sẻ màn hình** và thêm nút **Sửa ứng dụng**:

- **🔒 Bảo mật API & Tài khoản phía máy chủ (`/api/livekit-token`, `/api/account`)**:
  - Di dời toàn bộ việc ký token LiveKit và xác thực tài khoản lên serverless API bảo mật, hỗ trợ chuẩn khóa Supabase `sb_secret_*`, loại bỏ hoàn toàn `password_cipher`, đồng thời siết chặt CORS Allowlist & Rate Limit.
- **🎵 Chuyển nhạc mượt không nháy & Quản lý thư viện thông minh**:
  - Tái sử dụng iframe YouTube sạch qua `loadVideoById`, chặn gói pause thoáng qua khi chuyển bài/Crossfade, tránh nháy `LIVE 100%` và giữ vòng vẽ `AudioVisualizer` ổn định.
  - Tự động quét và nạp toàn bộ thư mục nhạc cục bộ khi khởi động; các tab YouTube / SoundCloud / Audius chỉ lưu bài bạn thực sự đã nghe qua.
- **🎙️ Cài đặt Thoại & Video hoạt động thật, Sửa Share màn hình & Chat**:
  - Áp dụng trực tiếp Web Audio Noise Gate + Gain, đổi Mic/Loa và chuyển 720p/1080p • 30/60 FPS ngay trong cuộc gọi; sửa phóng to/đè khung khi share màn hình và ngăn double-click gửi trùng ảnh.
- **🛠️ Sửa ứng dụng 1 chạm, Đồng bộ Album & Liên hệ hỗ trợ**:
  - Thêm nút **Sửa ứng dụng** cạnh **Kiểm tra cập nhật** để tải vá cài đè tức thì, đồng bộ Album Sáng/Giáng sinh, nhớ trạng thái thu thanh phát nhạc ở Spy Jam và bổ sung mục **Giới thiệu & Liên hệ**.

---

## 🇬🇧 English — What's New in v1.3.6

Spytify **v1.3.6** brings **server-side security hardening**, **flicker-free track switching**, working **live Voice & Video controls**, **screen-share fixes**, and **one-click App Repair**:

- **🔒 Server-Side Security Hardening (`/api/livekit-token`, `/api/account`)**:
  - Moves LiveKit JWT minting and account authentication to hardened serverless APIs with `sb_secret_*` key support, purges reversible `password_cipher` storage, and enforces strict CORS + sliding-window rate limits.
- **🎵 Flicker-Free Track Switching & Smarter Library**:
  - Reuses ready YouTube iframes seamlessly, suppresses transient switch pause packets and false `LIVE` bar flashes, stabilizes the `AudioVisualizer` animation loop, auto-loads full local folders on startup, and scopes YouTube/SoundCloud/Audius tabs to tracks you actually played.
- **🎙️ Working Live Voice & Video Settings, Screen Share & Chat Fixes**:
  - Activates live Web Audio Noise Gate/Gain, mid-call mic/speaker switching, and live 720p/1080p • 30/60 FPS screen-share changes; resolves fullscreen share overlaps/remote viewing issues and duplicate clipboard image sends.
- **🛠️ One-Click App Repair, Album Theme Polish & Contact Info**:
  - Adds a **Repair App** reinstall button beside Check for Updates, harmonizes Album View across Light & Christmas modes, remembers manual Spy Jam bar states, and adds About & Contact info.

---

## ✨ Tính năng cốt lõi (Core Features)

- **🎵 Phát nhạc đa nguồn không quảng cáo**: Gom nhạc cục bộ (`MP3`, `FLAC`, `WAV`), YouTube (hỗ trợ mix 10+ giờ & tự fallback bản YouTube thay thế khi Audius lỗi), SoundCloud và Audius vào một hàng đợi thống nhất; tích hợp **10-Band EQ + Spatial 3D**, **Crossfade 12s**, **Smart DJ**, **Karaoke tách lời**, **Listen Along** và **Desktop Mini Bar**.
- **🎙️ Trạm sóng cộng đồng Spy Jam**: Gọi thoại **LiveKit WebRTC**, **chia sẻ màn hình 1080p 60 FPS kèm âm thanh hệ thống miễn phí 100%**, **YouTube Watch Party** đồng bộ thời gian thực, Bot nhạc `/play` & Radio 24/7, cùng **Spytify Remote PWA** (`www.spytify.stream/app/`) điều khiển từ iPhone / iPad / Android.
- **🔒 Local-First & Siêu nhẹ**: Nền tảng **Tauri v2 + Rust + SQLite cục bộ** (~15 MB installer, ~60–100 MB RAM, tự xả bộ nhớ Spy Jam sau 30s rời tab), hỗ trợ Google Sign-In, Email OTP, 2FA (TOTP), Cloud Sync và **Silent In-Place Auto-Updater**.

---

## 📥 Tải về & Cài đặt (Download)

| Hệ điều hành | Định dạng | Phiên bản mới nhất |
| :--- | :--- | :--- |
| **Windows 10 / 11 (64-bit)** | `.exe` (NSIS Setup) / `.msi` | [📥 GitHub Releases (v1.3.6)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **macOS (Apple Silicon & Intel)** | `.dmg` (Universal) | [🍏 GitHub Releases (v1.3.6)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **iPhone / iPad / Android (Web PWA)** | Standalone PWA | [🌐 Mở Spy Jam Web](https://www.spytify.stream/app/) |

## 🛠️ Build từ mã nguồn (Development)

```bash
npm install
npm test               # Chạy unit test (Vitest)
npm run tauri dev      # Chạy môi trường phát triển Desktop
npm run tauri build    # Đóng gói bản cài đặt tại src-tauri/target/release/bundle/
```

Phát hành theo giấy phép [MIT](LICENSE).
