# 🕵️‍♂️ Spytify — Spy Music (v1.4.1 · Christmas Edition)

<div align="center">

![Spytify Badge](https://img.shields.io/badge/SPYTIFY-v1.4.1_CHRISTMAS-FF2A55?style=for-the-badge&logo=shield&logoColor=white)
![Tauri v2](https://img.shields.io/badge/TAURI-v2-FFC131?style=for-the-badge&logo=tauri&logoColor=black)
![React 19](https://img.shields.io/badge/REACT_19-OBSIDIAN_STUDIO-61DAFB?style=for-the-badge&logo=react&logoColor=black)
![Rust Engine](https://img.shields.io/badge/RUST_ENGINE-NATIVE_AUDIO_&_OTA-DEA584?style=for-the-badge&logo=rust&logoColor=black)
![Cloudflare R2](https://img.shields.io/badge/CLOUDFLARE_R2-$0_EGRESS_MEDIA-F38020?style=for-the-badge&logo=cloudflare&logoColor=white)
![Multiplatform](https://img.shields.io/badge/PLATFORMS-WINDOWS%20%7C%20MACOS%20%7C%20PWA-00E5FF?style=for-the-badge)

**Ultra-lightweight Hi-Fi Music Player & Real-time Spy Jam Community Hub — Holiday Christmas Edition.**

[Landing Page (spytify.stream)](https://www.spytify.stream) • [Download Releases](https://github.com/anhdangtutien/Spytify/releases) • [English](#-english--whats-new-in-v141) • [Tiếng Việt](#-tiếng-việt--điểm-mới-trong-v141)

</div>

---

## 🇻🇳 Tiếng Việt — Điểm mới trong v1.4.1

Spytify **v1.4.1** bổ sung **bảo mật Phase 5** kế thừa toàn bộ nền tảng v1.3.7–v1.4.0:

- **🛡️ Bảo mật Phase 5 (Thu hồi phiên `token_version`, Realtime chống phá rối, Redis Rate-Limit & `/api/yt-*`)**:
  - Tự động vô hiệu hóa mọi token phiên cũ khi đổi mật khẩu hoặc bấm **Đăng xuất mọi thiết bị khác** (`token_version`).
  - Đối chiếu server cho mọi tín hiệu `member_kicked`, `server_updated`, `voice_kick`, chặn `voice_session_takeover` giả và kiểm chứng quyền quản trị viên trong LiveKit.
  - Hỗ trợ rate-limit phân tán qua Upstash Redis REST và bảo vệ `/api/yt-search` / `/api/yt-stream` trước hotlink & spam ngoài luồng.

- **🔐 Xác thực Client chính thức, SHA-256 OTA & Đổi mật khẩu qua Email OTP**:
  - Ký xác thực các yêu cầu API từ binary Rust chính thức (`SPYTIFY_CLIENT_ATTEST_SECRET`), đối chiếu checksum **SHA-256** (`SHA256SUMS-*.txt`) trước khi chạy bộ cài OTA.
  - Chặn giả mạo sửa/xóa tin nhắn DM & máy chủ qua Supabase Realtime Broadcast bằng cách đối chiếu trực tiếp từ `/api/community` và bỏ cơ chế upsert ghi đè `send_message`.
  - Bổ sung gửi & xác minh **Email OTP** thật cùng sửa luồng xác minh 2FA trong hộp thoại Đổi mật khẩu tài khoản.

- **🔐 Bảo mật Phase 4 (PBKDF2, 2FA Challenge Gating, `/api/library` & LiveKit Vault)**:
  - Khóa tuyệt đối hành vi ghi đè tài khoản ở `/api/account` (`register`), nâng cấp băm mật khẩu lên PBKDF2-SHA256 và chỉ cấp session token sau khi vượt qua bước 2FA (`challengeToken`).
  - Bảo vệ thư viện nhạc (`spytify_albums`, `spytify_favorites`, `spytify_history`) qua `/api/library`, giới hạn tần suất lời mời Realtime và hỗ trợ không giới hạn node LiveKit bảo mật từ Server Vault.

- **🔄 Đồng bộ Server tự phục hồi, API Theo dõi & Sửa lỗi gửi tin nhắn (`502`)**:
  - Đồng bộ hóa mã phòng hệ thống & API `follow_graph` trên `/api/community`, tự động khôi phục danh sách máy chủ bị ẩn nhầm khi lỗi mạng tạm thời.
  - Bổ sung endpoint `/api/admin-config` xác thực quyền quản trị trên máy chủ và vá triệt để lỗi `502` khi gửi tin nhắn / ảnh.

- **🛡️ Bảo mật cập nhật OTA, Proxy LAN & Bộ tải nhạc (`yt-dlp`)**:
  - Chỉ cho phép tải bản cập nhật từ đường dẫn chính thức trên GitHub Releases (`github.com/anhdangtutien/Spytify/releases/download/...`), chặn giả mạo OTA URL & redirect độc hại.
  - Khóa proxy phát nhạc LAN bằng token phiên ngẫu nhiên + danh sách thư mục/file nhạc hợp lệ & lọc SSRF trên `/stream`.
  - Siết chặt đối số truyền vào `yt-dlp` (chèn `--` và kiểm tra chặt URL SoundCloud / ID YouTube / Audius) nhằm chặn hoàn toàn Argument & Output-Template Injection.
- **🔒 Bảo mật Community API, Phòng thoại LiveKit & Chống Poison-Pill UI**:
  - Đưa toàn bộ thao tác chat, DM, quản trị server và mời bạn bè lên `/api/community` có xác thực token phiên, chặn leo thang quyền `member` → `admin` và giả danh người gửi.
  - Xác thực tư cách thành viên khi cấp token LiveKit trong `/api/livekit-token` (chặn người ngoài hoặc tài khoản bị kick vào phòng thoại).
  - Bọc lớp lọc dữ liệu nghiêm ngặt cho tin nhắn/Realtime (`track_embed`, `file_attachment`, `album_embed`, `reply_to`, `reactions`, thông tin server) để chống payload gây crash giao diện.
- **🎵 Phát nhạc & Spy Jam ổn định từ v1.3.6**:
  - Chuyển nhạc không nháy khung hình, quét thư mục tự động, cài đặt Mic/Loa/FPS thật trong cuộc gọi, chia sẻ màn hình mượt và nút **Sửa ứng dụng** 1 chạm.

---

## 🇬🇧 English — What's New in v1.4.1

Spytify **v1.4.1** adds **Phase 5 Security Hardening** on top of v1.3.7–v1.4.0:

- **🛡️ Phase 5 Security (`token_version` Session Revocation, Realtime Guards, Distributed Rate Limiting & YouTube API Protection)**:
  - Automatically revokes older `spytify_v1.` session tokens on password change or **Log out other devices**.
  - Reconciles `member_kicked`, `server_updated`, and `voice_kick` signals against server membership and disables unauthenticated `voice_session_takeover` kick-outs.
  - Supports distributed Upstash Redis REST rate limiting and enforces Referer/client attestation/tiered quotas on `/api/yt-search` & `/api/yt-stream`.

Spytify **v1.4.0** adds official release client attestation, OTA SHA-256 checksum verification, Realtime chat broadcast tamper protection, and real Email OTP password change on top of v1.3.7–v1.3.9:

- **🔐 Client Attestation, OTA SHA-256 & Email OTP Password Change**:
  - Signs official desktop API requests inside native Rust (`SPYTIFY_CLIENT_ATTEST_SECRET`) and verifies installer SHA-256 digests (`SHA256SUMS-*.txt`) during OTA updates.
  - Eliminates unauthenticated Realtime DM/server broadcast edit spoofing by reconciling changes against `/api/community` database state and switching `send_message` to pure `INSERT`.
  - Adds real Email OTP verification and server-checked 2FA proof to the Account Password Change modal.

- **🔐 Phase 4 Security (PBKDF2, 2FA Challenge Gating, `/api/library` & LiveKit Vault)**:
  - Locks `register` against account takeover, upgrades passwords to PBKDF2-SHA256, gates `spytify_v1.` session tokens behind server-verified 2FA `challengeToken`s, moves music library sync behind `/api/library`, throttles Realtime invites, and adds unlimited Vault LiveKit pools.

- **🔄 Self-Healing Server Sync, Follow-Graph API & Messaging Reliability (`502` Fix)**:
  - Aligns server registry & follow-graph endpoints in `/api/community` with automatic self-healing restoration for transiently missed servers.
  - Introduces server-verified `/api/admin-config` publishing and resolves the `502` error when sending messages and images.

- **🛡️ Hardened OTA Updates, Authenticated LAN Proxy & `yt-dlp` Guard**:
  - Strictly pins silent updates and downloads to official GitHub Release assets (`github.com/anhdangtutien/Spytify/releases/download/...`) with redirect verification.
  - Secures the local/LAN streaming proxy with per-session cryptographic tokens, scanned audio allowlists, and strict HTTPS public-domain SSRF checks on `/stream`.
  - Enforces `--` argument separation and strict SoundCloud/YouTube/Audius input validation before invoking `yt-dlp` to block command/flag injection.
- **🔒 Server-Authoritative Community API, LiveKit Room Auth & Poison-Pill Protection**:
  - Routes community chat, DMs, server administration, and invites through session-authenticated `/api/community`, preventing role escalation (`member` → `admin`) and sender spoofing.
  - Verifies DM participants and server membership inside `/api/livekit-token` before minting room tokens.
  - Deep-sanitizes incoming database & Realtime payloads (`track_embed`, `file_attachment`, `album_embed`, `reply_to`, `reactions`, servers) to prevent UI crash poison pills.
- **🎵 Playback & Spy Jam Experience**:
  - Flicker-free track switching, full startup local folder loading, live Voice & Video controls, fullscreen screen-share fixes, and one-click App Repair.

---

## ✨ Tính năng cốt lõi (Core Features)

- **🎵 Phát nhạc đa nguồn không quảng cáo**: Gom nhạc cục bộ (`MP3`, `FLAC`, `WAV`), YouTube (hỗ trợ mix 10+ giờ & tự fallback bản YouTube thay thế khi Audius lỗi), SoundCloud và Audius vào một hàng đợi thống nhất; tích hợp **10-Band EQ + Spatial 3D**, **Crossfade 12s**, **Smart DJ**, **Karaoke tách lời**, **Listen Along** và **Desktop Mini Bar**.
- **🎙️ Trạm sóng cộng đồng Spy Jam**: Gọi thoại **LiveKit WebRTC**, **chia sẻ màn hình 1080p 60 FPS kèm âm thanh hệ thống miễn phí 100%**, **YouTube Watch Party** đồng bộ thời gian thực, Bot nhạc `/play` & Radio 24/7, cùng **Spytify Remote PWA** (`www.spytify.stream/app/`) điều khiển từ iPhone / iPad / Android.
- **🔒 Local-First & Siêu nhẹ**: Nền tảng **Tauri v2 + Rust + SQLite cục bộ** (~15 MB installer, ~60–100 MB RAM, tự xả bộ nhớ Spy Jam sau 30s rời tab), hỗ trợ Google Sign-In, Email OTP, 2FA (TOTP), Cloud Sync và **Silent In-Place Auto-Updater**.

---

## 📥 Tải về & Cài đặt (Download)

| Hệ điều hành | Định dạng | Phiên bản mới nhất |
| :--- | :--- | :--- |
| **Windows 10 / 11 (64-bit)** | `.exe` (NSIS Setup) / `.msi` | [📥 GitHub Releases (v1.4.1)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **macOS (Apple Silicon & Intel)** | `.dmg` (Universal) | [🍏 GitHub Releases (v1.4.1)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **iPhone / iPad / Android (Web PWA)** | Standalone PWA | [🌐 Mở Spy Jam Web](https://www.spytify.stream/app/) |

## 🛠️ Build từ mã nguồn (Development)

```bash
npm install
npm test               # Chạy unit test (Vitest)
npm run tauri dev      # Chạy môi trường phát triển Desktop
npm run tauri build    # Đóng gói bản cài đặt tại src-tauri/target/release/bundle/
```

Phát hành theo giấy phép [MIT](LICENSE).
