# 🕵️‍♂️ Spytify — Spy Music (v1.5.9 Update · Hotfix Anti-Loop & Liquid Glass Edition)

<div align="center">

![Spytify Badge](https://img.shields.io/badge/SPYTIFY-v1.5.9_UPDATE-FF2A55?style=for-the-badge&logo=shield&logoColor=white)
![Tauri v2](https://img.shields.io/badge/TAURI-v2-FFC131?style=for-the-badge&logo=tauri&logoColor=black)
![React 19](https://img.shields.io/badge/REACT_19-OBSIDIAN_&_CHRISTMAS-61DAFB?style=for-the-badge&logo=react&logoColor=black)
![Rust Engine](https://img.shields.io/badge/RUST_ENGINE-AUDIO_&_MP4_VIDEO-DEA584?style=for-the-badge&logo=rust&logoColor=black)
![Upstash Redis](https://img.shields.io/badge/UPSTASH_REDIS-DISTRIBUTED_LIMIT-00E9A3?style=for-the-badge&logo=redis&logoColor=black)
![Multiplatform](https://img.shields.io/badge/PLATFORMS-WINDOWS%20%7C%20MACOS%20%7C%20LINUX%20%7C%20PWA-00E5FF?style=for-the-badge)

**Ultra-lightweight Hi-Fi Music & Offline MP4 Player + Real-time Spy Jam Community Hub — v1.5.9 Update.**

[Landing Page (spytify.stream)](https://www.spytify.stream) • [Download Releases](https://github.com/anhdangtutien/Spytify/releases) • [v1.5.9 highlights](#v1-5-9) • [Changelog v1.5.9](docs/CHANGELOG-v1.5.9.md)

<a id="v1-5-9"></a>
## 🛡️ v1.5.9 — Fix triệt để lỗi vòng lặp bắt cập nhật Hotfix

- **Chống lặp cập nhật vô tận:** `evaluateUpdatePolicy` (`src/services/updater.ts`) chỉ kích hoạt Hotfix cùng phiên bản khi GitHub Release thực sự có bộ cài build mới hơn thời điểm build/cài của máy hiện tại, và tự lưu `spytify_applied_patch_id` nếu GitHub vẫn nằm trong cùng build window.
- **Realtime Remote Config an toàn hơn:** `handleRemoteConfigUpdated` (`src/App.tsx`) chuyển Hotfix cùng phiên bản qua `performStartupUpdateCheck()` để đối chiếu trực tiếp GitHub Release thay vì bật popup từ Remote Config đơn lẻ; `UpdateModal` làm mới mốc `spytify_installed_at_<version>` khi cài Hotfix.
- **Bao gồm toàn bộ nâng cấp của v1.5.8:** Liquid Glass Popovers, dock server Spy Jam bo tròn nổi, đồng bộ layout album Spytify Artist + xóa khoảng dư footer, màn hình Loading chuẩn 6 theme và AudioVisualizer HiDPI 3 kiểu sóng.
- **Chi tiết đầy đủ:** xem [docs/CHANGELOG-v1.5.9.md](docs/CHANGELOG-v1.5.9.md) · **Bản dự phòng:** v1.5.8 vẫn được giữ trên GitHub.

🇬🇧 **English:** v1.5.9 prevents infinite same-version hotfix update loops by verifying a genuinely newer GitHub Release asset timestamp before prompting, routing realtime same-version hotfix signals through GitHub verification, and persisting local patch/install timestamps during hotfix downloads.

<a id="v1-5-8"></a>
## ✨ v1.5.8 — Liquid Glass Popovers, Spytify Artist Sync, 6-Theme Loading & HiDPI Spectrum

- **Spy Jam Liquid Glass Popovers & Dock Server bo tròn:** khắc phục lỗi hover profile / hover server bị mờ ở chế độ Liquid Glass (`[data-glass-popover="true"]`, portal tooltip ra `document.body` và bỏ native tooltip đè), đồng thời thiết kế lại thanh server rail bên trái thành dock nổi `rounded-2xl` thẳng hàng với thanh hồ sơ.
- **Đồng bộ chi tiết Album Spytify Artist & xóa khoảng dư footer:** bố cục trang album nghệ sĩ đồng nhất 1:1 với *Album của tôi* (bìa nổi + đĩa than xoay, bảng bài hát không đường kẻ, `NGUỒN`, `✓ LOSSLESS`, fallback bìa, `applyCoverAutoZoom` cắt viền tối đóng khung sẵn) và bỏ scroll lồng gây khoảng trống thừa ở đáy.
- **Màn hình Loading chuẩn 6 Theme:** sửa `SpyJamLoadingScreen` (Spy Jam & Spytify Artist) để nhận đúng theme Giáng sinh Tối/Sáng kèm hạt tuyết sáng, đồng bộ nền Light Dossier `#ece9e2` và pre-paint Liquid Glass trong `index.html`.
- **AudioVisualizer siêu nét HiDPI & 3 kiểu sóng mới:** nâng supersampling canvas lên `2×–3×` và hỗ trợ bấm trực tiếp vào khung sóng để đổi qua lại giữa **Thanh Spectrum (`bars`)**, **LED Ma trận (`dots`)** và **Sóng Ribbon (`ribbon`)**.
- **Chi tiết đầy đủ:** xem [docs/CHANGELOG-v1.5.8.md](docs/CHANGELOG-v1.5.8.md) · **Bản dự phòng:** v1.5.7 vẫn được giữ trên GitHub.

🇬🇧 **English:** v1.5.8 sharpens Liquid Glass Spy Jam hover cards & adds a floating rounded server dock, aligns Spytify Artist album details 1:1 with My Albums (eliminating the residual footer gap and cropping baked-in cover bars), unifies loading screens across all 6 themes, and upgrades the AudioVisualizer to crisp 2×–3× HiDPI with 3 clickable studio styles (**Spectrum Bars**, **LED Matrix**, **Smooth Ribbon**).

<a id="v1-5-7"></a>
## 🐧 v1.5.7 — Fix triệt để Linux + bản ổn định

- **Linux portable (khuyến nghị — không cần FUSE):** tải `Spytify_1.5.7_linux-x64-portable.tar.gz`, giải nén và chạy:

  ```bash
  tar -xzf Spytify_1.5.7_linux-x64-portable.tar.gz
  ./Spytify-1.5.7-linux-x64/Spytify.sh
  ```

  Gói đã kèm WebKitGTK, không cần cài đặt, không cần `libfuse2`, chạy trên Ubuntu 22.04+ / Mint 21+.
- **AppImage:** vẫn phát hành; cần `sudo apt install libfuse2` rồi `chmod +x Spytify_1.5.7_amd64.AppImage && ./Spytify_1.5.7_amd64.AppImage`, hoặc `./Spytify_1.5.7_amd64.AppImage --appimage-extract-and-run` nếu không có FUSE2.
- **.deb:** `sudo apt install libwebkit2gtk-4.1-0 && sudo apt install ./Spytify_1.5.7_amd64.deb`.
- **Hết đứng hình splash trên Linux:** tắt DMA-BUF renderer của WebKitGTK mặc định cho **mọi** bản Linux (AppImage, .deb, portable — trước đây chỉ bật cho AppImage); tự đặt `WEBKIT_DISABLE_DMABUF_RENDERER=0` nếu muốn bật lại.
- **Tương thích:** build trên Ubuntu 22.04 (glibc 2.35) nên không chạy trên Ubuntu 20.04 / Mint 20.x — hãy dùng Mint 21+ / Ubuntu 22.04+.
- **Gồm các nâng cấp trước đó:** Home gọn hơn (bỏ Weekly Mix, tối đa 10 thẻ, carousel chỉ dùng nút mũi tên, ribbon chỉ tên artist), badge **LIVE** thay cho `00:00`, tải MP4 hàng loạt báo đúng trạng thái từng bài, nhấn **tick xanh** để tải lại MP4, Spy Jam giữ loading tới khi đồng bộ cloud xong + đối chiếu local/cloud, bộ lọc Daily/Top Mix không còn live/radio.
- **Test:** **333/333** frontend (46 file) + Rust unit test (gồm regression test tải hàng loạt và lọc mix).
- **Bản dự phòng:** v1.5.6 vẫn được giữ trên GitHub khi có bản mới hơn.

🇬🇧 **English:** v1.5.7 adds a FUSE-free portable Linux tarball, disables WebKitGTK's DMA-BUF renderer for every Linux package, keeps the Spy Jam loading screen until cloud sync settles, filters live/radio streams out of mixes, fixes batch-download file reuse, shows a LIVE badge, lets you re-download MP4 from the green tick, and simplifies Home carousels.

<a id="v1-5-6"></a>
## 🎨🐧 v1.5.6 — Khôi phục thiết kế Liquid Glass + fix AppImage Linux

- **Khôi phục thiết kế banner Home:** các lớp CSS của bản thiết kế **Liquid Glass / hero glass sheen** (`spytify-hero-banner`, `spytify-hero-glass-sheen`, `spytify-liquid-backdrop`, `spytify-settings-list`) từng bị bỏ sót khi commit nên bản build trước đó hiển thị banner Home và panel Settings **không có hiệu ứng kính**. Bản này đưa toàn bộ CSS + test tương phản light-mode vào build.
- **Fix Linux AppImage**: bật sẵn `WEBKIT_DISABLE_DMABUF_RENDERER=1` khi app chạy từ AppImage (chỉ Linux, và chỉ khi người dùng chưa tự đặt biến môi trường) — khắc phục lỗi cửa sổ chỉ vẽ khung splash rồi đứng hình trên X11 + Mesa cũ do WebKitGTK đóng gói sẵn không tương thích DMA-BUF renderer của driver.
- **Cài trên Linux:**

  ```bash
  # AppImage — cần FUSE2 (Ubuntu 22.04+ / Mint 21+; build trên Ubuntu 22.04 nên không chạy trên Ubuntu 20.04 / Mint 20.x)
  sudo apt install libfuse2
  chmod +x Spytify_1.5.6_amd64.AppImage && ./Spytify_1.5.6_amd64.AppImage

  # Không cài được FUSE2 / AppImage không mở: chạy giải nén trực tiếp
  ./Spytify_1.5.6_amd64.AppImage --appimage-extract-and-run

  # .deb (Ubuntu 22.04+ / Mint 21+; cần libwebkit2gtk-4.1-0 của hệ thống)
  sudo apt install libwebkit2gtk-4.1-0
  sudo apt install ./Spytify_1.5.6_amd64.deb
  ```

- Nếu vẫn trắng/đứng hình: chạy `WEBKIT_DISABLE_COMPOSITING_MODE=1 ./Spytify_1.5.6_amd64.AppImage` (hoặc `LIBGL_ALWAYS_SOFTWARE=1 …`) rồi gửi log terminal (app cũng ghi lỗi frontend vào `~/.local/share/snutify/frontend-errors.log`).
- Giữ nguyên toàn bộ thay đổi bảo mật/hiệu năng của v1.5.5 (DPAPI credential vault, 2FA TOTP server-side, fix Spy Jam, bìa Spytify Artist, tối ưu hiệu năng).

🇬🇧 **English:** v1.5.6 restores the Liquid Glass hero banner / liquid backdrop / Settings styles that were missing from previous builds and disables WebKitGTK's DMA-BUF renderer for AppImage runs so the Linux app no longer freezes on the splash screen.

<a id="v1-5-5"></a>
## 🛡️ v1.5.5 — Bảo mật credential, Spy Jam ổn định & bìa Spytify Artist

- **Mã hoá credential at rest (Windows DPAPI):** phiên Supabase, token API Spytify và mật khẩu "đăng nhập nhanh" được lưu mã hoá trong `%APPDATA%\snutify\secure-store.json`; `localStorage` chỉ còn mirror không mật khẩu, tự động migrate dữ liệu cũ và **fail-closed** (không hạ cấp về plaintext).
- **Siết 2FA & toàn bộ `/api/*`:** bật 2FA bắt buộc mã **TOTP hợp lệ phía server**, secret TOTP mã hoá DPAPI local, deep-link allowlist, mở thư mục an toàn (`open_allowed_directory`), audit toàn bộ handler (không tin `body.userId`) kèm regression test phân quyền catalog admin.
- **Fix Spy Jam crash:** khôi phục 5 handler bị thiếu trong facade memo hoá (`renderStatusDot`, `toggleMemberList`, `isMemberModerator`, `isMemberServerOwner`, `resolveMemberTags`) — vào Spy Jam không còn lỗi "Spy Jam tạm thời gặp lỗi". ErrorBoundary mới ghi lỗi ra `%APPDATA%\snutify\frontend-errors.log` và có nút *Sao chép chi tiết*.
- **Bìa Spytify Artist:** track thiếu ảnh bìa riêng tự kế thừa **bìa album** (server + client) → player/queue và nhạc tải về máy có bìa đúng.
- **Hiệu năng (gói tối ưu chưa phát hành):** Rust `build_mix_plan` + `filter_catalog`, external store cho playback clock (App không re-render 1Hz), cache URL stream ra đĩa, SQLite indices, guard `document.hidden` cho timer chat, GPU toggle trong Settings.
- **Test:** **326/326** frontend (44 file) + Rust unit tests (`cargo test`).

🇬🇧 **English:** v1.5.5 encrypts credentials at rest with Windows DPAPI (session, API token, quick-login passwords), requires a server-verified TOTP code to enable 2FA, fixes the Spy Jam error-boundary crash caused by a memoised handler facade, and makes Spytify Artist tracks inherit album artwork for the player, queue and offline downloads.

## 🚀 v1.5.0 — Pure Obsidian Redesign, Discord-style Spy Jam & Silky Timeline

- **Spy Jam chuẩn Discord & Obsidian thuần:** phân tách cột bằng bậc màu Obsidian trung tính (`#000000` → `#080808` → `#0e0e0e`), thêm thanh vị trí hiện tại trên cùng (`h-7`), thanh hồ sơ nổi (floating profile dock) trải ngang 2 cột kèm nút Mic/Tai nghe/Cài đặt, và **lưu vị trí cuộn (`scrollTop`) riêng từng kênh & đoạn chat DM**.
- **Obsidian đồng bộ toàn bộ app & Popup:** chuyển toàn bộ modal/popup, Spytify Artist và màn hình loading Spy Jam / Spytify Artist sang Obsidian thuần; tự ẩn thanh sóng (`AudioVisualizer`) khi đang loading; đồng bộ nền ambient Light/Dark cho chi tiết Album Spytify Artist và đưa Spytify Artist vào mục Thư viện trên Sidebar.
- **Tìm kiếm & Khám phá nâng cấp:** đưa **Lịch sử tìm kiếm** lên dropdown của thanh Searchbar phía trên, đóng tìm kiếm quay lại đúng trang cuối cùng, thêm nút **bộ lọc Spytify**, bỏ khung viền thừa ở kết quả tìm kiếm / danh sách phát / Trang chủ, thêm **Daily Mix 06–07 & Weekly Mix 06–07**, hỗ trợ **+ Thêm kênh YouTuber/Streamer** và hiện video/live gần đây.
- **Tua timeline & Video mượt hơn:** kéo tua trực tiếp bằng `Pointer Capture` loại bỏ lỗi nhảy vị trí khi tua video YouTube dài, sửa lỗi kéo cửa sổ xuyên từ `CustomTitleBar` làm kẹt `TUA NHANH`, thanh tiêu đề video tự đổi màu Light/Dark và hỗ trợ kéo trực tiếp trên tên bài hát; giữ phiên API Spytify Artist lâu hơn kèm cache 60s chống load trùng.

## ⚡ v1.5.1 — Tối ưu khởi động & giảm bundle ban đầu

- **Tách LiveKit (thoại/video Spy Jam) khỏi bundle khởi động:** `livekit-client` không còn được nạp khi mở app; chỉ tải khi người dùng thực sự vào kênh thoại/video Spy Jam → khởi động nhẹ và nhanh hơn.
- Bundle khởi động: **1.747 KB / 453 KB gzip** (trước 1.765 KB / 457 KB gzip), tách riêng các chunk theo nhu cầu.
- Giữ nguyên toàn bộ tính năng v1.5.0 (Obsidian UI, Spy Jam, timeline, Spytify Artist).
## ⚡ v1.5.2 — Chuyển lõi xử lý sang Rust & Home mượt hơn

- **Rust core mở rộng (8 command):** đọc duration (`symphonia`), xử lý ảnh (`image`: crop/resize/encode cho avatar–banner–chat), dedupe track & search results, ghép pool mix Daily/Weekly, matching playlist import.
- **Home/Smart DJ:** phần lọc–gộp–xếp hạng mix chạy trong Rust; hero carousel giảm tần suất re-render (6s, tự dừng khi ẩn cửa sổ) → Home mượt hơn rõ rệt.
- **Smart DJ:** `React.memo` + handler ổn định, không còn re-render theo tick phát nhạc.
- **Sửa lỗi:** modal Tạo Album đóng khi chạm ra ngoài.
## ⚡ v1.5.3 — Home nhẹ hơn 65%, 14 lệnh Rust & Spy Jam composer mới

- **Home giảm mạnh code**: `HomeTrendingView` **3.490 → 1.223 dòng**, tách 9 module (`homeData`, `HeroCarousel`, `ArtistShelf`, `TopMixShelf`, `DailyWeeklyMixShelf`, `CreatorShelf`, `Top10Shelf`, `CreatorVideoOverlay`, `ShelfArrows`); handler ổn định + `React.memo` cho toàn bộ shelf, lazy ảnh dưới màn hình, blur nhẹ hơn, hero auto-slide 12s.
- **Rust core mở rộng** (15 lệnh native mới, 13 unit test): `build_artist_previews`, `seeded_shuffle`, `split_member_sections`, `merge_read_states`, `find_advanced_read_targets`, `compute_recap`, `compact_message_cache`, `sanitize_cloud_server`, `decode_message_envelope`, `sanitize_cloud_message_row`, `sanitize_realtime_community_message`, `parse_lrc`, `score_related_tracks` — đều có fallback JS khi chạy web.
- **Spy Jam composer kiểu Discord**: nút **"+" nằm trong thanh nhập** (Tải Lên Tệp / Ảnh / Chia sẻ Album), **bỏ nút Send** (Enter để gửi), server và private chat dùng **cùng layout** — nền nhẹ, không viền.
- **Community**: tách `CommunityShared` (1.156 dòng), `CommunityMessageUtils`, `MemberRow`, `MemberSectionHeader`, `MembersRail`, `ServerMessageItem`, `DmMessageItem`, `DmComposer`, `CommunityPlusMenu`; 6 hook miền (`useChatMessages`, `useServersState`, `useMemberSections`, ...); member list chia nhóm chạy bằng Rust.
- **Chống spam OTP email**: endpoint `api/otp.js` giới hạn theo IP (3/phút) và email (1/30s, 5/giờ) + cooldown 30s phía client (giữ qua reload).
- **Test**: **300/300** frontend + **13/13** Rust unit test (`cargo test`).
## ⚡ v1.5.4 — Liquid Glass, installer nhẹ hơn 60% & khởi động nhanh hơn

- **Liquid Glass theme**: lớp kính mờ cho Splash screen, Spytify Catalog và thanh điều khiển MV; đồng bộ biến thể sáng/tối và màu nền (theme-init) để tránh nháy trắng khi mở app.
- **Installer/bundle nhẹ hơn ~60%**: dist giảm **12.1MB → 4.8MB** — bỏ 4 ảnh preview (~6MB) khỏi payload app, nén spytify-logo.png 726KB → 34KB và logo Spy Jam 93KB → 11KB.
- **Khởi động nhẹ hơn**: LiveKit **không còn nạp lúc boot** (bỏ eager fps sync; tự áp preference khi vào voice), preload Spy Jam hoãn tới **idle sau 8s**.
- **Chat private mượt hơn**: state soạn tin chuyển vào DmComposer (draft ref + reset key) — gõ tin nhắn không còn re-render CommunityView 28k dòng.
- **Test**: **301/301** frontend + **13/13** Rust unit test.


> **v1.5.9 là bản ổn định (stable)** — bản phát hành mới nhất trên GitHub; v1.5.8 được giữ làm bản dự phòng.

## ⬇️ Tải xuống / Downloads (Stable · v1.5.9)

| Nền tảng | Bản ổn định (Stable · v1.5.9) |
| :--- | :--- |
| **Windows** | [.exe (NSIS)](https://github.com/anhdangtutien/Spytify/releases/download/v1.5.9/Spytify_1.5.9_x64-setup.exe) · [.msi](https://github.com/anhdangtutien/Spytify/releases/download/v1.5.9/Spytify_1.5.9_x64_en-US.msi) |
| **macOS** | [.dmg Universal](https://github.com/anhdangtutien/Spytify/releases/download/v1.5.9/Spytify_1.5.9_universal.dmg) · [.app.tar.gz](https://github.com/anhdangtutien/Spytify/releases/download/v1.5.9/Spytify_universal.app.tar.gz) |
| **Linux** | [Portable tar.gz (khuyên dùng, không cần FUSE)](https://github.com/anhdangtutien/Spytify/releases/download/v1.5.9/Spytify_1.5.9_linux-x64-portable.tar.gz) · [AppImage](https://github.com/anhdangtutien/Spytify/releases/download/v1.5.9/Spytify_1.5.9_amd64.AppImage) · [.deb](https://github.com/anhdangtutien/Spytify/releases/download/v1.5.9/Spytify_1.5.9_amd64.deb) · [Release page](https://github.com/anhdangtutien/Spytify/releases/tag/v1.5.9) |

## 🚀 v1.4.9 — Spytify Artist & R2 Downloads

- **Spytify Artist redesign theo phong cách Spotify:** card nghệ sĩ/album không khung nền, avatar tròn + hover zoom, album card có badge Spytify + ribbon tên trên bìa (màu luân phiên), nút Play hiện khi hover.
- **Album detail inline:** tiêu đề "Album Nghệ sĩ Spytify", mô tả, số bài, tổng thời lượng, số bài published; nút **Play · Xáo · Thêm bài hát (folder) · Sửa · Xoá** dạng icon không màu (hover theo accent theme); bìa album có hiệu ứng **mở folder + đĩa than xoay** như album người dùng.
- **Tải nhạc từ R2:** track Spytify Catalog giờ **tải được** (lưu `.m4a` kèm cover) thay vì bị chặn.
- **Fix:** lỗi encoding tiếng Việt (mojibake) trong notification/catalog, thẻ card Home đồng kích thước, mix Daily/Weekly/Top **không chứa live/stream**, MP4 chọn độ phân giải + tải lại, thanh tiêu đề + mini bar luôn hiện khi xem MV.

## 🚀 v1.4.8 — Theater Video, MP4 Quality & Live Streams

- **Video toàn layout không còn tự ẩn:** thanh tiêu đề video và mini player bar luôn hiển thị (kể cả khi đang phát), thêm nền ambient cho phần letterbox.
- **Chọn độ phân giải MP4 khi tải:** 2160p / 1440p / 1080p / 720p / 480p / 360p, có thể **tải lại cùng URL để đổi độ phân giải** (file cũ được thay thế).
- **Thẻ LIVE cho kênh YouTube:** modal kênh hiện stream đang phát trực tiếp trước (Lofi Girl, Chillhop…), thêm các kênh lofi/radio gợi ý.
- **Giao diện:** ô card Trang chủ đồng kích thước, không còn grid phóng to bất thường; nhãn nguồn catalog hiển thị đúng "Spytify Catalog (R2)".
- **Hiệu năng & bảo mật:** giảm re-render khi phát nhạc, tắt backdrop-blur trên WKWebView, visualizer dừng khi MV phủ layout, nâng JS heap 512MB; giữ nguyên các lớp bảo mật Phase 6 (RLS, CORS, rate limit, HMAC session, SHA-256 cho binary/update).

</div>

---

## 🚀 v1.4.7 — Kho nhạc Catalog, Video Full-Layout & Bảo mật / Catalog, Ambient Video & Security

- **Kho nhạc & MV (`Spytify Catalog`):** Bổ sung **Spytify Catalog** hỗ trợ nghe nhạc, phát & upload Video MV, trang **Hồ sơ nghệ sĩ**, bộ lọc kiểm duyệt và chế độ video phóng to / toàn khung có viền **Ambient Cover Glow**.
- **Bảo mật:** chặn pre-hijack Google/email, PBKDF2 local auth, OAuth `state` + PKCE, rate limit theo tài khoản, R2 upload allowlist, siết Supabase Storage, member-list authorization và session secret riêng.
- **Hiệu năng:** cache metadata thư viện local theo `path + mtime + size`, giảm rescan khi focus, lazy-load Search/Library views, timeline 12/18/24 FPS theo chế độ hiệu năng và nén avatar lên Cloudflare R2.
- **Catalog & Ambient Video:** Adds **Spytify Catalog** (audio + MV video upload/playback, artist profiles & moderation), plus full-layout/enlarged video mode with ambient cover letterbox bars.
- **Security & Performance:** Google/email pre-hijack protection, PBKDF2 local auth, OAuth state + PKCE, per-account rate limits, R2 upload allowlist, hardened Supabase Storage, cached local scans, always-on Loudness Normalization, and R2 avatar compression.

---

## 📸 Giao diện Spytify v1.4.7 — 3 Chế độ hiển thị (Themes)

### 🎄 Christmas Edition (Giáng Sinh)
| Trang chủ & Smart DJ | Cộng đồng Spy Jam |
| :---: | :---: |
| ![Spytify Home Smart DJ - Christmas](website/assets/preview-home-smartdj-christmas.png) | ![Spytify Spy Jam - Christmas](website/assets/preview-spy-jam-christmas.png) |

### 🌑 Obsidian Dark Mode (Đen mờ)
| Trang chủ & Smart DJ | Cộng đồng Spy Jam |
| :---: | :---: |
| ![Spytify Home Smart DJ - Obsidian Dark](website/assets/preview-home-smartdj.png) | ![Spytify Spy Jam - Obsidian Dark](website/assets/preview-spy-jam-community.png) |

### ☀️ Light Mode (Sáng)
| Trang chủ & Smart DJ | Cộng đồng Spy Jam |
| :---: | :---: |
| ![Spytify Home Smart DJ - Light](website/assets/preview-home-smartdj-light.png) | ![Spytify Spy Jam - Light](website/assets/preview-spy-jam-community-light.png) |

---

## 🇻🇳 Tiếng Việt — Điểm mới trong v1.4.7 Big Update

**v1.4.7 Big Update** bổ sung kho nhạc **Spytify Catalog** (nhạc & MV Video, hồ sơ nghệ sĩ, kiểm duyệt), trình phát video phóng to / toàn khung có viền màu bìa đĩa **Ambient**, cùng nâng cấp trải nghiệm nghe nhạc, xem video `.mp4` ngoại tuyến, giao diện Trang chủ mới, cộng đồng Spy Jam và bảo mật Phase 6:

- **🎨 Thiết kế lại Trang chủ & Smart DJ (`HomeTrendingView`, `SearchView`, `LibraryAlbumView`)**:
  - Giao diện **Obsidian đen mờ** kết hợp **Christmas Edition** đồng bộ banner Nghệ sĩ hay nghe (`Solo Artist Mix` & `Your top mix`), kệ **Top 10 Thịnh hành** đặt tên bài trực tiếp trên banner thẻ, **Daily Mix** (cập nhật mỗi ngày) và **Weekly Mix** bắt đầu từ `Tuần 1` cho từng tài khoản.
  - Thư viện nhạc trên máy, YouTube, SoundCloud, Audius và Yêu thích dùng chung giao diện **Album Detail** hiện đại với hiệu ứng đĩa than nổi không che thanh sóng, đồng bộ đa ngôn ngữ (`vi`, `en`, `ja`, `zh`, `ko`) và mục **Browse theo thể loại** trong Tìm kiếm.

- **🎬 Quét & phát Video `.mp4` cục bộ với nhãn `LOSSLESS` + Popup tải Video/Nhạc & Checklist Album**:
  - Cho phép quét file `.mp4` trong thư mục nhạc (Windows/macOS/Web); nếu file có luồng video, tự động phát hình ảnh tại khung nổi 4 góc của YouTube Stream gắn nhãn **`LOSSLESS`** (luồng âm thanh vẫn đi qua EQ & Crossfade, không bao giờ phát trùng tiếng).
  - Thêm hộp thoại tùy chọn **Chỉ tải nhạc (`.m4a / .mp3`)** hoặc **Tải kèm Video MP4 (`.mp4`)** trước khi tải xuống; khi tải cả Album sẽ mở **Checklist** chọn từng bài kèm trạng thái đã có nhạc/video (tự động tải sẵn `ffmpeg` tĩnh đã kiểm chứng SHA-256 khi cần ghép DASH MP4).
  - Sửa triệt để lỗi **Repeat 1 bài bị dừng** và lỗi **thanh timeline nháy liên tục** khi chuyển bài.

- **💬 Nâng cấp Spy Jam, Ghim tin & Trung tâm Hỗ trợ (`Support Desk`)**:
  - Hỗ trợ **Ghim tin nhắn (Pin)** và **Xem lịch sử chỉnh sửa tin nhắn** trong cả kênh máy chủ lẫn tin nhắn riêng 1-1, đồng bộ thời gian thực và thông báo của `Spytify Administration (@spytifycorp)`.
  - Thiết kế lại **Trung tâm Hỗ trợ & Báo lỗi**: lấy sẵn Email Google, hỗ trợ **Ctrl+V dán ảnh**, kéo thả/upload tối đa 3 ảnh đính kèm qua `/api/support-ticket` (Resend), tự nhớ bản nháp khi chuyển cửa sổ chụp ảnh và chuẩn hóa thông tin thiết bị gọn đẹp.
  - Thêm nút **Tạo album** & **Thêm vào album** trực tiếp ngay trong bảng Hàng đợi phát (`QueueModal`), sửa lỗi nhân đôi màn hình tải Spy Jam.

- **🛡️ Vá bảo mật Phase 6 (Binary Integrity, Tauri CSP, Upstash Redis & Fail-Closed OTA)**:
  - **Cập nhật & Tải công cụ an toàn (`downloader.rs` & `lib.rs`):** Ghim mã băm **SHA-256** cho `ffmpeg` tĩnh & đối chiếu `SHA2-256SUMS` cho `yt-dlp`, bỏ tìm binary theo đường dẫn tương đối `CWD/bin` (chặn binary hijacking) và khóa **fail-closed SHA-256** cho trình tự cập nhật OTA.
  - **Tauri CSP & Asset Scope (`tauri.conf.json`):** Bật **Content Security Policy (CSP)** chặt chẽ và giới hạn `assetProtocol` chỉ đọc đúng các định dạng âm thanh/video hợp lệ thay vì toàn ổ đĩa `**`.
  - **Upstash Distributed Rate Limiter (`api/*.js`):** Nâng cấp toàn bộ `/api/community`, `/api/livekit-token`, `/api/r2-upload`, `/api/library`, `/api/admin-config` và toàn bộ action của `/api/account` lên `checkDistributedRateLimit` dùng **Upstash Redis**.
  - **Khóa ghi trực tiếp trên Client (`supabase.ts`):** Loại bỏ fallback ghi/sửa/ghim tin nhắn trực tiếp từ `anon` key, bắt buộc đi qua `/api/community` xác thực token phiên + `service_role`.

---

## 🇬🇧 English — What's New in v1.4.7 Big Update

**v1.4.7 Big Update** introduces **Spytify Catalog** (tracks & MV video uploads/playback, artist profiles & moderation), full-layout & ambient-glow enlarged video playback, redesigned Home & Smart DJ, local `.mp4` floating video playback, selective Audio/MP4 Album downloads, Spy Jam pin & edit history, screenshot-enabled Support Desk, and **Phase 6 Security Hardening**:

- **🎨 Redesigned Home, Smart DJ & Album Library Views**:
  - New **Smoky Obsidian** + **Christmas Edition** layout featuring curated **Artist Mix** shelves, **Top 10** cards with integrated title banners, real-time **Daily Mix**, per-user **Weekly Mix**, unified Album Detail headers across Local/YouTube/SoundCloud/Audius/Favorites, and Browse Categories in Search across all 5 languages.

- **🎬 Local `.mp4` Floating Video (`LOSSLESS` Badge) + Video/Audio & Album Checklist Popup**:
  - Scans local `.mp4` files and automatically renders embedded video tracks inside the draggable 4-corner floating player using the **`LOSSLESS`** badge while routing all sound through the active audio pipeline (zero double-audio, full EQ & Crossfade).
  - Opens a unified **Download Options Modal** choosing **Audio Only (`.m4a / .mp3`)** vs **Video (MP4)**, with an interactive track checklist when downloading albums and SHA-256-verified static `ffmpeg` + `yt-dlp` muxing.
  - Fixes Repeat-One track-end stops and timeline progress flickering on track transitions.

- **💬 Spy Jam Pinning, Message History & Support Desk Screenshots**:
  - Adds **Pin/Unpin** and **Message Edit History** modals across both server channels and 1-on-1 DMs, live queue album creation buttons (`QueueModal`), and clean Spy Jam loading transitions.
  - Upgrades **Support & Contact** (`ProfileView.tsx` & `/api/support-ticket`) with Ctrl+V clipboard screenshot pasting, draft preservation, drag-and-drop image attachments (up to 3 images), Google email sync, and readable OS/client summaries.

- **🛡️ Phase 6 Security Hardening**:
  - **SHA-256 Binary Integrity & Anti-CWD Hijacking:** Pins and verifies SHA-256 digests for auto-provisioned `ffmpeg` and `yt-dlp` (`SHA2-256SUMS`), removes relative `bin/` CWD lookups, and enforces **fail-closed SHA-256 verification** on OTA installers.
  - **Strict Tauri CSP & Scoped Asset Protocol:** Enables an explicit Tauri **Content Security Policy** and narrows `assetProtocol.scope` to audio/video extensions instead of `**`.
  - **100% Distributed Rate Limiting & API-Only Community Writes:** Migrates `/api/community`, `/api/livekit-token`, `/api/r2-upload`, `/api/library`, `/api/admin-config`, and all `/api/account` actions to **Upstash Redis** `checkDistributedRateLimit`, and removes direct `anon` fallback mutations for DM/server edit & pin operations.

---

## 🏗️ Kiến trúc hệ thống (System Architecture)

| Lớp (Layer) | Công nghệ (Stack) | Vai trò chính |
| :--- | :--- | :--- |
| **Desktop Client** | Tauri v2, Rust, React 19, TypeScript, Tailwind CSS, SQLite (`spytify.db`) | Phát nhạc cục bộ (`Rodio` + Web Audio EQ 10-band + Crossfade 12s), quét file `.mp3/.flac/.m4a/.mp4`, LAN audio proxy có token bảo vệ, Discord Rich Presence, Silent OTA Updater |
| **API Gateway** | Vercel Serverless Functions (`api/*.js`) | Xác thực phiên HMAC `spytify_v1.` (`token_version`), Google OAuth bridge, 2FA TOTP, Email OTP (Resend), Community/DM moderation, Support Tickets đính kèm ảnh |
| **Rate Limiter & Cache** | Upstash Redis REST (`checkDistributedRateLimit`) | Giới hạn tần suất phân tán chống spam/brute-force trên toàn bộ endpoint nhạy cảm kèm fallback an toàn |
| **Database & Realtime** | Supabase Postgres + Realtime + RLS | Lưu hồ sơ, máy chủ/kênh chat, tin nhắn & đồng bộ thư viện đám mây; WebSocket broadcast + Postgres state |
| **Voice, Video & Media** | LiveKit Cloud WebRTC + Cloudflare R2 + Cloud Streams | Phòng thoại WebRTC, chia sẻ màn hình 1080p 60fps kèm âm thanh, Watch Party, lưu trữ ảnh/tệp chia sẻ `$0` egress |

---

## ✨ Tính năng cốt lõi (Core Features)

- **🎵 Phát nhạc & Video đa nguồn không quảng cáo**: Gom nhạc/video cục bộ (`MP3`, `FLAC`, `WAV`, `M4A`, `MP4`), YouTube, SoundCloud và Audius vào một hàng đợi thống nhất; tích hợp **10-Band EQ + Spatial 3D**, **Crossfade 12s**, **Smart DJ**, **Karaoke tách lời**, **Listen Along** và **Desktop Mini Bar**.
- **🎙️ Trạm sóng cộng đồng Spy Jam**: Gọi thoại **LiveKit WebRTC**, **chia sẻ màn hình 1080p 60fps kèm âm thanh hệ thống miễn phí 100%**, **YouTube Watch Party** đồng bộ thời gian thực, ghim tin nhắn & lịch sử chỉnh sửa, Bot nhạc `/play` & Radio 24/7, cùng **Spy Jam Web PWA** (`www.spytify.stream/app/`).
- **🔒 Local-First & Siêu nhẹ**: Bộ cài ~6 MB, RAM ~60–100 MB (tự xả bộ nhớ Spy Jam sau 30s rời tab), hỗ trợ Google Sign-In, Email OTP, 2FA (TOTP), Cloud Sync và **Silent In-Place Auto-Updater** kiểm chứng SHA-256.

---

## 📥 Tải về & Cài đặt (Download)

| Hệ điều hành | Định dạng | Phiên bản mới nhất |
| :--- | :--- | :--- |
| **Windows 10 / 11 (64-bit)** | `.exe` (NSIS Setup) / `.msi` | [📥 GitHub Releases (v1.5.9)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **macOS (Apple Silicon & Intel)** | `.dmg` (Universal) | [🍏 GitHub Releases (v1.5.9)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **Linux** | Portable `tar.gz` (no FUSE) / AppImage / `.deb` | [🐧 GitHub Releases (v1.5.9)](https://github.com/anhdangtutien/Spytify/releases/latest) |
| **iPhone / iPad / Android (Web PWA)** | Standalone PWA | [🌐 Mở Spy Jam Web](https://www.spytify.stream/app/) |

## 📁 Cấu trúc thư mục

| Thư mục | Nội dung |
| :--- | :--- |
| [`app/`](app) | Giao diện Spytify mới (Flutter), bộ cài Windows |
| [`core/`](core) | Lõi phát nhạc, tải nhạc, tài khoản và Spy Jam (Rust) |
| [`website/`](website) | Trang [spytify.stream](https://www.spytify.stream) đang chạy, Spy Jam Web và API |
| [`website-next/`](website-next) | Bản sao trang giới thiệu, giống `website/index.html` |
| [`supabase/`](supabase) | Các file SQL của cơ sở dữ liệu |
| [`docs/`](docs) | Ghi chú phiên bản và tài liệu bàn giao |
| [`legacy/`](legacy) | App 1.5.9 (React + Tauri), Spy Jam Web gốc và bản thử `ferrum-desktop` |

Vercel tự đăng trang web từ thư mục `website/` mỗi khi nhánh `main` thay đổi, nên đừng đổi tên hay chuyển chỗ thư mục này.

## 🛠️ Build từ mã nguồn (Development)

Cần Flutter `3.50.3` (stable), Rust stable và Visual Studio C++ build tools trên Windows.

```powershell
cargo test --manifest-path core/Cargo.toml

cd app
flutter pub get
flutter test
flutter build windows --release
```

Bản build nằm ở `app\build\windows\x64\runner\Release\`. Workflow [`build-ferrum.yml`](.github/workflows/build-ferrum.yml) tự build và đóng gói bộ cài Windows khi `app/` hoặc `core/` trên `main` thay đổi.

App 1.5.9 vẫn build được trong `legacy/` bằng `npm install` rồi `npm run tauri build`.

Phát hành theo giấy phép [MIT](LICENSE).
