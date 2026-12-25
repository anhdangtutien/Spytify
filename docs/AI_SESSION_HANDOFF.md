# Spytify Ferrum — Session Handoff (v1.5.8, 2026-12-15)

> File này tóm tắt toàn bộ công việc đã làm trong phiên agent gần nhất để AI/người tiếp theo nắm ngay trạng thái. File nền cũ vẫn là `FERRUM_MIGRATION_HANDOFF.md` (chi tiết kiến trúc/roadmap từ trước); **file này ưu tiên trạng thái hiện tại**.

## 1. Mục tiêu & phạm vi

- Workspace: `E:\Spytify Dev App`
- App: **Spytify Ferrum** — Flutter Desktop UI + Rust core (`flutter_rust_bridge v2.13.0`, `ferrum_core.dll`)
- Chỉ được sửa trong `ferrum-core/` và `ferrum-flutter/`.
- **Không** `git commit`, **không** `git push`.
- **Không** kill `spytify_ferrum.exe` / `Spytify.exe`.
- Nếu app đang chạy thì **không** build đè; đóng app trước hoặc dùng script chờ đóng app.
- UI chỉ `vi` / `en`; dùng `package:material_ui/material_ui.dart`.
- Approval prompts bị tắt: không yêu cầu escalation.
- Toolchain PATH:
  ```powershell
  $env:Path = "C:\Users\scout\.cargo\bin;C:\src\flutter\bin;$env:Path"
  ```

## 2. Bộ reference mới nhất (62 màn hình)

Đường dẫn mới: `E:\Spytify-main\figma-export\`

- `README.md` — mô tả 62 màn hình
- `spytify-ui.html` — full 62 màn hình
- `spytify-ui-main.html` — 23 màn chính
- `spytify-ui-extra.html` — 39 trạng thái mở rộng
- `spytify-ui-desktop.html`, `spytify-ui-web.html`
- `html/<slug>.html` — từng màn standalone
- `screens.json` — danh sách slug/title/group
- `previews/deck-01.png` … `deck-62.png` — ảnh preview 1568×1000
- Thư mục này được cập nhật lúc 15/12/2026 ~17:18 (62 khung), bản cũ 23 khung ở `C:\Users\scout\Downloads\spytify-ui.html`.

### 23 màn chính
Desktop 14: home dark/light, search, Spytify Artist, YouTube, SoundCloud, Audius, Favorites, Local, Albums, SpyJam friends, SpyJam chat dark/light, Profile & appearance.
Web 9: login dark/light, chat dark/light, friends, official community, create server, server settings, profile.

### 39 trạng thái mở rộng (chưa port xong)
- 24–32: 9 tab Hồ sơ/Settings chi tiết.
- 33–35: Spytify Artist — artist detail, album detail, artist register form.
- 36–40: Search source tabs (YouTube/SoundCloud/Audius/Spytify/Local).
- 41–45: EQ, Queue, Karaoke, Remote, Create Album modals.
- 46–55: biến thể Light.
- 56–59: Server settings tabs (members/tags/invites/danger).
- 60–61: Create server step 2/3.
- 62: Auth login modal.

## 3. Tính năng đã hoàn thành trong phiên này

### 3.1 v1.5.8 core
- [ferrum-core/src/settings_store.rs](../ferrum-core/src/settings_store.rs): thêm `visualizer_style` (default `"bars"`), roundtrip test.
- Version bump:
  - `ferrum-core/src/api.rs` → `reference_version = "1.5.8"`
  - `ferrum-flutter/pubspec.yaml` → `1.5.8+1`
  - sidebar/settings/updater/version fallbacks → 1.5.8
- FRB đã regenerate sau khi thêm `visualizer_style` và `library_album_set_cover`.

### 3.2 AudioVisualizer
- `ferrum-flutter/lib/widgets/visualizer_strip.dart`:
  - 224×28; 3 style: `bars` (36 cột, peak-hold, breathing), `dots` (LED 32×7), `ribbon` (2 quadratic Bezier).
  - Bấm trực tiếp để cycle; lưu vào settings `visualizer_style`.
  - Có test cycle `bars → dots → ribbon → bars`.
- Persist qua `FerrumController.visualizerStyle`, `setVisualizerStyle`, `cycleVisualizerStyle`.

### 3.3 Splash / Loading 6 themes
- `lib/widgets/splash_screen.dart`: brand `SpyIcon('spytify_mark')`, nền Obsidian `#09090D`, Christmas tile `#0D2219/#E2EBF4`; đồng bộ Light Dossier/Christmas Light.

### 3.4 SpyJam Liquid Glass / SpyJam rail
- `lib/screens/spyjam_screen.dart`:
  - Server rail thành dock nổi bo góc 16px, margin 8, bottom 68.
  - Channel sidebar bo trên-trái 16px.
  - Nền kính (semi-transparent) cho rail/channel/chat/member/friends khi theme glass.
  - Popover kính mờ `spyJamGlassTooltip`:
    - dark `#0E0E14` 93%, light `#F8FBFF` 95%, border + shadow, wait 160ms.
    - áp dụng cho rail friends/create server/server button/member list/voice buttons/avatar+tên chat.
    - server hint `Chuột phải để tắt tiếng / tùy chọn`.
- Thêm `member row` hover profile (`@handle • trạng thái`).

### 3.5 Thư viện nguồn (frames 05–09)
- `lib/screens/library_source_screen.dart` dùng chung:
  - `favorites`, `local`, `youtube`, `soundcloud`, `audius`.
  - Hero art 220×220, overline/title 38px/meta, play/shuffle, search pill, chip thể loại, bảng borderless `# / TIÊU ĐỀ / NGHỆ SĨ-ALBUM / NGUỒN / actions / thời lượng`.
  - Tab Local có nút Chọn thư mục/Thêm file nhạc/Quét lại + empty state.
  - Demo fallback trong Preview nếu chưa có dữ liệu.
- `libraryTab` mapping: 0 favorites, 1 history, 2 local, 3 albums, 4 youtube, 5 soundcloud, 6 audius; clamp 0..6.
- Sidebar nguồn mở đúng library tab (không nhảy sang Search).

### 3.6 Settings / Hồ sơ & giao diện (frame 14 + extra tab states một phần)
- `lib/screens/settings_screen.dart`:
  - Rail 11 mục đúng reference, default mở `Hồ sơ & giao diện`.
  - Có search lọc rail.
  - List mục:
    1. Hồ sơ & giao diện
    2. Thông tin tài khoản
    3. Trạng thái tài khoản
    4. Phát nhạc & Âm thanh
    5. Tải xuống & lưu trữ
    6. Đồng bộ đám mây & sao lưu
    7. Hệ thống & cập nhật
    8. Ngôn ngữ
    9. Lịch sử & thống kê
    10. Hỗ trợ & Liên hệ
    - Nút Đăng xuất cuối rail.
  - Profile card: banner + avatar, 6 preset avatar, nút upload ảnh riêng, Tên hiển thị + Lưu.
  - Avatar upload: `Win32Bridge.pickImageFile()` → crop dialog vuông (InteractiveViewer, xuất PNG 256×256) → `controller.profileAvatarPath`.
  - Theme grid 2×2, hàng `Sắc thái kính` (Kính tối/Kính băng), accent grid 4 cột.
  - Các trang con đã tách nội dung riêng: Trạng thái tài khoản, Đồng bộ đám mây & Sao lưu, Tải xuống & Lưu trữ, Hỗ trợ & Liên hệ, Lịch sử & Thống kê.
  - Một số trang vẫn khác layout chi tiết của 9 tab extra (xem mục 7).

### 3.7 Spytify Artist & Album detail
- `lib/screens/catalog_screen.dart`:
  - Header `Spytify Artist` + badge `4 nghệ sĩ · 4 album · 10 bài`, search, Đăng ký Artist.
  - Thanh Đăng ký Artist + Đăng ký ngay/Gửi ticket.
  - Artist circles + check, selected card highlight.
  - Lọc nghệ sĩ: heading `Album của <tên> (n)`, nút `× Bỏ lọc`, `× Tất cả album`, icon check xanh.
  - Form `Hồ sơ Artist` inline: Tên nghệ sĩ*, Ảnh đại diện URL + Chọn ảnh từ máy, Giới thiệu, Hủy/Gửi hồ sơ (disable khi chưa nhập tên).
  - Album grid card vuông, cover reference.
  - Chọn album ẩn grid + mở `SpyAlbumDetail`.
- `lib/widgets/album_detail.dart` (widget chung):
  - Hero ambient blur, 3-layer cover + vinyl xoay khi hover.
  - Action bar Play/Pause 52px, Shuffle, nút tròn thêm/sửa album (nếu callback), ô `Tìm trong album...`.
  - Bảng borderless `# / TIÊU ĐỀ / NGUỒN / LOSSLESS / thời lượng`, hover actions, thumbnail fallback.
  - Nút `Quay lại tất cả Album`.
  - Dùng cho cả `Spytify Artist` và `Album của bạn`.
- Rust catalog fallback (quan trọng — app thật dùng Rust, không dùng Flutter mock!):
  - `ferrum-core/src/catalog.rs`: fallback 4 nghệ sĩ `Minh Anh / Mây Lang Thang / Bảo Trâm / Neon Lofi`, 4 album `Mộng Mơ / Sài Gòn 2AM / Mây Trôi / Tâm Sự Tuổi 20`, 10 track. Trước đây fallback là `Spytify Originals / Nocturne Echoes...` nên app hiện vòng tròn đỏ placeholder.
- Ảnh bìa/avatar: `assets/ref/` có **59 ảnh / 88 nhãn** trích từ deck; `lib/theme/ref_art.dart` map nhãn → asset.
- Auto-zoom cover:
  - `lib/widgets/cover_image.dart`: `SpyCoverImage` + `SpyCoverAutoZoom`.
  - Tải bytes asset/HTTP, decode, đo mẫu 64×64, dò viền tối, scale `min(1.55, 1/(1-2*inset)+0.02)`, fallback scale theo tỉ lệ.
  - Áp dụng cho album detail, catalog album/artist, library source hero/thumb.
  - Hỗ trợ `filePath` cho ảnh bìa local.
- Crop bìa album:
  - Rust `library_db.rs::album_set_cover`, `api.rs::library_album_set_cover`, FRB regenerated.
  - Controller `setAlbumCover`.
  - Library album detail có nút sửa album → chọn ảnh → crop vuông → lưu.
  - Grid Album của bạn hiển thị ảnh bìa đã chọn.
  - `lib/widgets/avatar_crop_dialog.dart` dùng chung cho avatar/album cover.

### 3.8 Home carousel (mới nhất)
- `lib/widgets/shelf_carousel.dart` — `SpyShelf`:
  - Bọc ListView ngang, hover mới hiện 2 nút tròn chevron giống `ShelfArrows` gốc.
  - Vị trí left/right 6, top `height*0.38 - 18`, 36×36; dark nền đen 75%, light nền trắng; scroll 680px smooth, clamp maxScrollExtent.
- Áp dụng trong `lib/screens/home_screen.dart` cho 4 shelf:
  - `Your Top Artists`
  - `Your top mix`
  - `Top Trending`
  - `Daily Mix`
- Test mới mô phỏng mouse hover → chevron xuất hiện → bấm phải → pixels tăng.

### 3.9 SpyJam server dialogs
- `lib/widgets/spyjam_dialogs.dart`:
  - **Tạo Server Spy Jam** (frame 21): bước 1/3, join link, 4 template (Cyber Lounge/Lofi Chill Hub/Bar & Nightclub/Tự do sáng tạo), Hủy/Tiếp tục.
    - Preview: `controller.createSpyJamServer()` tạo server local + kênh mặc định.
  - **Cài đặt máy chủ** (frame 22): rail Tổng quan/Thành viên & Bot/Tag & Sở thích/Mời bạn bè/Vùng nguy hiểm; form tổng quan (tên/mô tả/logo emoji/logo upload/màu nhấn/member limit/biệt danh/allow invites); lưu local; tab khác placeholder.
  - Nối nút `+` rail → dialog tạo server; nút bánh răng header kênh → dialog cài đặt.
- Controller: `createSpyJamServer`, `updateSpyJamServerSettings`, metadata maps.

### 3.10 Rust SpyJam default data (quan trọng)
- `ferrum-core/src/spyjam.rs`:
  - `default_servers()`: `Lofi Chill Hub` (☕) + `Cộng đồng Spytify` (🎧) — thay cho `Spytify HQ`/`Lossless Lounge`.
  - `default_channels()`:
    - community: `chào-mừng`, `trò-chuyện-chung`, `chia-sẻ-nhạc`, `Phòng Nghe Nhạc & Giao Lưu`.
    - lofi: `chill-chat`, `nhạc-hay`, `Phòng Học Tập & Chill`, `Lounge`.
  - `default_messages(channel_id)` khi chưa đăng nhập:
    - `chào-mừng`: welcome dài của `Spytify Administration`.
    - `chill-chat`: 6 tin nhắn demo.
    - `nhac-hay`, `chia-se-nhac`, `tro-chuyen-chung`: tin nhắn mẫu.
  - `fetch_spyjam_messages` không token trả demo messages (trước đây trả rỗng → app hiện “Chưa có tin nhắn nào”).
- Controller preview cũng có dữ liệu community tương ứng; `_MemberSidebar` fallback selfName cố định `Minh Anh` để danh sách thành viên community đúng.
- Test Rust mới: default servers/channels/messages + catalog fallback.

### 3.11 Floating Mini Player
- `windows/runner/flutter_window.cpp`:
  - `windowEnterFloatingMini` / `windowExitFloatingMini` (lưu rect cũ, topmost, 420×160, restore).
  - `WM_GETMINMAXINFO` min-size 320×110 khi mini.
- `Win32Bridge.setFloatingMiniPlayer`.
- Controller `floatingMiniPlayer`, `toggleFloatingMiniPlayer`.
- `lib/main.dart`: `_FloatingMiniPlayer` UI (cover, title/artist, prev/play/pause/next, exit, drag handle).
- PlayerBar có nút `Mini Player nổi (Luôn ghim trên cùng màn hình)`.
- Test toggle mini và kiểm tra tooltip thoát; lưu ý trong widget test gọi `toggleFloatingMiniPlayer().ignore()` vì platform channel không được mock (await sẽ treo).

### 3.12 Native window frameless — **đã fix & verify**
- Nguyên nhân title bar native còn:
  - Chỉ bỏ `WS_CAPTION` không đủ trên Win11.
  - Thêm `WM_NCCALCSIZE` vẫn còn do host window dùng `WS_OVERLAPPEDWINDOW`.
- Giải pháp cuối (đã build 17:07:05 và verify bằng PrintWindow capture):
  - `win32_window.cpp`: tạo window bằng `CreateWindowEx(WS_EX_APPWINDOW, ..., WS_POPUP | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX)`.
  - `flutter_window.cpp`:
    - Xử lý `WM_NCCALCSIZE` sớm trước Flutter dispatcher, dùng `params->rgrc[0]` (không phải `rgvrc`).
    - `WM_NCHITTEST`: resize border 8px 4 cạnh/góc, còn lại HTCLIENT.
    - `WM_GETMINMAXINFO`: min size 1100×700 (hoặc 320×110 mini); max size giới hạn theo `rcWork` của monitor để maximize không đè taskbar.
  - `win32_window.cpp`: bỏ `hIconSm` (WNDCLASS không có field này) — lỗi C2039 trước đó.
- Kết quả verify: ảnh PrintWindow 1440×900 chỉ có custom top bar, **không còn caption native**.

### 3.13 Windows picker / scripts
- `windows/runner/flutter_window.cpp`:
  - `pickAudioFile`, `pickFolder`, `pickImageFile`; `ShowNativePicker` filter ảnh PNG/JPG/JPEG/WebP/BMP/GIF.
- `lib/platform/win32_bridge.dart`: thêm `pickImageFile`, `setFloatingMiniPlayer`.
- Thêm:
  - `ferrum-flutter/rebuild-and-run.bat`
  - `ferrum-flutter/rebuild-and-run.ps1`
  - Script chờ app đóng rồi build + mở app; dùng `Set-Location` đúng `ferrum-flutter`.
- `FERRUM_MIGRATION_HANDOFF.md` và bản copy trong Downloads đã cập nhật nhiều lần.

## 4. Trạng thái kiểm chứng hiện tại

- `flutter analyze`: **0 issues** (lần cuối sau carousel + Artist).
- `flutter test`: **All tests passed**.
  - Test hiện cover: shell navigation, version, visualizer cycle, home shelves/carousel hover+scroll, catalog filter/artist form/album detail, library sources, SpyJam community + server dialogs + create server, settings tabs, EQ/queue/recap, mini player toggle.
- `cargo test`: **41 passed, 1 ignored** (sau Rust catalog fallback + SpyJam default tests).
- FRB codegen đã chạy lại sau `library_album_set_cover` và `visualizer_style`.
- **Build trạng thái cập nhật sau background job `pwsh-f278d8c499e147ac`:**
  - Job báo `BUILD OK` và đã mở app mới (PID **39092**, start **18:58:37**).
  - `build/windows/x64/runner/Debug/data/flutter_assets/kernel_blob.bin` cập nhật lúc **18:58:31** — bản mới đã chứa **toàn bộ thay đổi Dart** (carousel, Artist filter/register form, settings mới, album cover edit, avatar crop...).
  - `spytify_ferrum.exe` vẫn LastWriteTime **17:07:05** vì Flutter chỉ relink C++ khi runner thay đổi; thay đổi Dart chỉ cập nhật `flutter_assets`/`kernel_blob.bin`. Vì vậy **không dựa vào timestamp exe để kết luận bản Dart chưa build**; hãy kiểm tra `kernel_blob.bin` và process start time.
  - Nếu AI khác tiếp quản: kiểm tra process/job trước khi build lại.
- Lưu ý: Mỗi lần người dùng mở lại exe cũ sẽ thấy lại các lỗi cũ; luôn kiểm tra **timestamp exe** và **process path** trước khi kết luận fix chưa có tác dụng.

## 5. Lệnh build / chạy chuẩn

PowerShell (phải đứng trong `ferrum-flutter`, không phải root):
```powershell
$env:Path = "C:\Users\scout\.cargo\bin;C:\src\flutter\bin;$env:Path"
Set-Location "E:\Spytify Dev App\ferrum-flutter"
Get-Process spytify_ferrum -ErrorAction SilentlyContinue   # phải trống
flutter build windows --debug
Get-Item ".\build\windows\x64\runner\Debug\spytify_ferrum.exe" | Select-Object LastWriteTime
Start-Process ".\build\windows\x64\runner\Debug\spytify_ferrum.exe"
```
Hoặc nhấp đúp `E:\Spytify Dev App\ferrum-flutter\rebuild-and-run.bat`.

Lỗi thường gặp:
- `No pubspec.yaml file found` → chạy `flutter build` ở root `E:\Spytify Dev App`; phải `cd ferrum-flutter`.
- C++ compile error `hIconSm`: đã sửa; nếu gặp lại kiểm tra đúng source mới được compile.
- C++ compile error `rgvrc`: field đúng là `rgrc`.
- Build fail do exe đang chạy → đóng app trước.
- Widget test treo khi await platform channel `toggleFloatingMiniPlayer` → dùng `.ignore()` khi test.

## 6. Reference/asset notes

- `C:\Users\scout\Downloads\spytify-ui.html` và `README.md` là bộ 23 khung cũ (vẫn dùng để tham chiếu nhanh).
- Bộ **62 khung mới** nằm ở `E:\Spytify-main\figma-export\`.
- Ảnh `assets/ref/` đã trích từ bộ 23 khung (59 ảnh / 88 nhãn), chưa trích thêm từ 39 trạng thái extra; nếu cần ảnh mới thì trích bằng lxml/base64 tương tự từ `spytify-ui-extra.html`.
- Demo data preview (Flutter) và Rust fallback cần đồng bộ tên nghệ sĩ/album/server; app thật **luôn ưu tiên Rust**, mock Flutter chỉ dùng khi `rustReady == false`.
- Reference mới note hạn chế: chưa có phòng thoại có người, DM hội thoại, watch party, share screen, player đang phát thật, các bước 3/3 khác của tạo server, modal mời/kick/xoá server, mobile layout.

## 7. Việc còn lại / roadmap tiếp theo

### Ưu tiên P1 — 39 trạng thái mở rộng (62-screen deck)
- **Settings extra 24–32**: khớp layout chi tiết:
  - 26 Phát nhạc & Âm thanh: card Master volume 80% + slider, Crossfade segmented 0/3/5/8/12s, toggle phát nền khi tắt màn hình.
  - 27 Tải xuống & lưu trữ: thư mục nhạc Offline + Đổi/Mở thư mục, App Cache + Dọn cache, Local Vault xuất/khôi phục JSON.
  - 28 Đồng bộ đám mây: trạng thái sẵn sàng, Đồng bộ ngay, Cài đặt Supabase nâng cao, sao lưu/khôi phục.
  - 29 Hệ thống & cập nhật: PWA build, hướng dẫn sử dụng, hiện hướng dẫn sau cập nhật, website.
  - 24/25/30/31/32: account/status/language/history/about (hiện mới ở mức card đơn giản).
- **Artist extra 33–35**: đã làm filter/selected card + register form; cần đối chiếu lại layout chi tiết artist detail (heading “Album của …”, nút × Bỏ lọc/× Tất cả album, card selected) và album detail (frame 34) với bản 17:07 sau khi build lại.
- **Search 36–40**: xác nhận chip nguồn selected + grid; hiện search có chip nhưng chưa đối chiếu kỹ extra.
- **Modals 41–45**: EQ, Queue, Karaoke, Remote, Tạo Album; Flutter đã có modal cũ, cần so layout/reference mới.
- **Light 46–55**: palette light đã có; cần kiểm tra từng screen.
- **Web SpyJam 56–62**:
  - Server settings 4 tab (members/tags/invites/danger) — hiện dialog có tab placeholder.
  - Create server step 2/3 — hiện mới bước 1.
  - Auth login modal (frame 62) — `auth_modal.dart` hiện có nhưng chưa đối chiếu.
- **Feature còn thiếu**:
  - Backend thật cho friends/chat/tạo server/server settings (Rust hiện chỉ có default demo + Supabase fetch cơ bản; chưa có API tạo server/kênh/friend).
  - Theater mode (video/MV fullscreen) — app chưa có video player.
  - Watch party / voice room participants / DM / share screen (reference ghi ngoài phạm vi desktop).
- **Dữ liệu Rust cần đồng bộ thêm**:
  - Search/home defaults? Hiện home dùng dữ liệu lịch sử/top artists seed từ Rust/JS; tên artists hiện có thể khác reference (Sơn Tùng M-TP, Bruno Mars...) — nếu muốn giống ảnh reference có thể xem Rust/controller defaults.
  - Catalog fallback đã sửa; SpyJam defaults đã sửa.

### P2 — hoàn thiện hành vi
- Kiểm tra lại các thay đổi Dart sau 17:07 bằng build + test thủ công (carousel, Artist form/filter, settings mới, avatar/album cover crop).
- Có thể thêm test cho settings subpages mới/album cover/avatar crop ở mức UI.
- Đồng bộ `FERRUM_MIGRATION_HANDOFF.md` nếu tiếp tục phát sinh thay đổi.

## 8. File/thành phần đã thêm/sửa đáng chú ý

### Thêm mới
- `ferrum-flutter/lib/screens/library_source_screen.dart`
- `ferrum-flutter/lib/widgets/album_detail.dart`
- `ferrum-flutter/lib/widgets/cover_image.dart`
- `ferrum-flutter/lib/widgets/avatar_crop_dialog.dart`
- `ferrum-flutter/lib/widgets/spyjam_dialogs.dart`
- `ferrum-flutter/lib/widgets/shelf_carousel.dart`
- `ferrum-flutter/rebuild-and-run.bat`
- `ferrum-flutter/rebuild-and-run.ps1`
- `AI_SESSION_HANDOFF.md` (file này)

### Sửa lớn
- `ferrum-core/src/settings_store.rs` (visualizer_style)
- `ferrum-core/src/catalog.rs` (fallback reference)
- `ferrum-core/src/spyjam.rs` (default servers/channels/messages + tests)
- `ferrum-core/src/library_db.rs` + `api.rs` (album_set_cover)
- `ferrum-flutter/windows/runner/win32_window.cpp` (WS_POPUP + icon)
- `ferrum-flutter/windows/runner/flutter_window.cpp` (frameless messages, pickImageFile, floating mini, min/max size)
- `ferrum-flutter/lib/main.dart` (floating mini player, version fallback)
- `ferrum-flutter/lib/state/ferrum_controller.dart` (visualizer style, avatar path, album cover, SpyJam server settings, floating mini, catalog/community data, etc.)
- `ferrum-flutter/lib/screens/catalog_screen.dart` (artist filter/detail + register form + album detail)
- `ferrum-flutter/lib/screens/library_screen.dart` (album cover crop/grid)
- `ferrum-flutter/lib/screens/settings_screen.dart` (11-item rail, profile card, 9 subpages)
- `ferrum-flutter/lib/screens/spyjam_screen.dart` (glass popovers, server dialogs wiring, community topics)
- `ferrum-flutter/lib/screens/home_screen.dart` (SpyShelf carousels)
- `ferrum-flutter/lib/widgets/player_bar.dart` (floating mini button)
- `ferrum-flutter/lib/widgets/track_table.dart` (existing; track table)
- `ferrum-flutter/assets/ref/*` + `lib/theme/ref_art.dart`
- `ferrum-flutter/lib/src/rust/*` (FRB generated)

## 9. Ghi chú cuối cho AI tiếp theo

1. **Kiểm tra app có đang chạy không trước khi build**; nếu có, đừng kill, hãy bảo user đóng hoặc dùng script chờ.
2. **Kiểm tra timestamp exe + `data/flutter_assets/kernel_blob.bin`**: exe chỉ đổi khi relink C++; thay đổi Dart làm `kernel_blob.bin` đổi. Nếu user báo “vẫn còn lỗi”, kiểm tra process start time, kernel_blob và xem có đang mở lại exe cũ không.
3. Khi sửa UI Flutter, nhớ rằng app thật (`rustReady=true`) dùng Rust fallback, không dùng mock `!rustReady`; phải sửa cả Rust defaults nếu muốn dữ liệu hiển thị giống reference.
4. Sau khi đổi C++ runner, bắt buộc build lại Windows; `flutter analyze` không kiểm tra C++.
5. Sau khi đổi API Rust, chạy `cargo test` và regenerate FRB (`flutter_rust_bridge_codegen generate` từ `ferrum-flutter`).
6. Giữ phong cách UI theo reference: dark/glass, topbar 48px, sidebar 224px/64px, player bar 52px, visualizer 224×28, icon assets `SpyIcon`, font Plus Jakarta Sans.
7. Nếu tiếp tục trạng thái mở rộng, ưu tiên build & kiểm tra bản hiện tại trước khi làm thêm để tránh chồng lỗi chưa verify.
