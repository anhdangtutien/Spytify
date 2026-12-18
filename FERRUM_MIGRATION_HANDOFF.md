# Spytify Ferrum — Migration Handoff Guide (Flutter Desktop + Pure Rust Core)

> **Discipline:** `/ponytail ultra` — dừng ở nấc thang đúng đầu tiên, dùng code/std/dependency sẵn có, diff nhỏ nhất có thể, không vẽ thêm tính năng ngoài yêu cầu, giữ đủ guardrail bảo mật/dữ liệu và 1 test chạy được cho logic phi tầm thường.

## Latest Session Updates (2026-12-16)

- **Latest Parity & Native Video Updates (2026-12-16 — v0.0.1 Ferrum):**
  - **ScrollSpy Settings & Dialogs:** Đồng bộ highlight sidebar khi lướt qua 10 mục `SettingsScreen`, 5 mục `Server Settings` và 4 mục `Voice & Video Settings`.
  - **SpyJam Voice Stage, Kênh & Chia sẻ thực:** Khi vào phòng thoại mở sân khấu toàn vùng giữa (`ĐÃ NỐI THOẠI 18ms`, card thành viên, 9 nút dock nổi), sửa menu `+` bung lên trên thanh nhập, hỗ trợ tạo kênh chat/phòng thoại mới (`createSpyJamChannel`), tham gia bằng link mời (`joinSpyJamByInvite`), đính kèm ảnh/tệp & chia sẻ Album vào chat/DM.
  - **Home Caps, Album Mix & Clean Catalog:** `Your Top Artists` và `Your top mix` chỉ lấy từ lịch sử nghe tối đa 10 mục (ẩn kèm Hero & Daily Mix khi `history` rỗng); bấm thẻ hoặc `Xem Mix` mở `album_mix_modal.dart`; dọn sạch dữ liệu mẫu trong `Spytify Artist` (`catalog.rs`, `catalog_screen.dart`).
  - **Native YouTube Video (`media_kit`), Drag Window & `Escape`:** Thay nút Pin trên `PlayerBar` bằng Mini Player nổi; bấm badge nguồn (`📺 YOUTUBE` / `LOSSLESS`) mở `MiniTheatreOverlay` kéo thả tự do ở 3 chế độ (Nhỏ / Trung bình / Toàn màn hình) kèm giải luồng MP4/HLS đồng bộ thời gian thực qua `media_kit` (`YoutubeVideoResolver`); `KaraokeOverlay` phủ toàn vùng trên `PlayerBar` + phím `Escape` đóng nhanh.
  - **Exact Main App Palette, Font & 3-Mode Visualizer:** Nền đen trung tính `#060608`, font `Plus Jakarta Sans`, và port 1:1 3 kiểu sóng `AudioVisualizer.tsx` (`bars`, `dots`, `ribbon`) vào `visualizer_strip.dart`.

- **130-Screen Reference Parity & Extra Modals (`v0.0.1` Ferrum):**
  - **Version `0.0.1`:** Đặt version bản Ferrum về `0.0.1` (`pubspec.yaml`, `Cargo.toml`, `sidebar.dart`, `main.dart`, `settings_screen.dart`).
  - **7 Extra Desktop/SpyJam Modals & Flows:** `download_options_modal.dart`, `Tạo Album từ hàng đợi` (`queue_modal.dart`), `onboarding_modal.dart` (12 bước), `Khôi phục mật khẩu` (`auth_modal.dart`), `showBotCustomizerDialog` & `showSpyJamInviteDialog` chat/voice (`spyjam_dialogs.dart`), `DM riêng` & nút mời + Voice Stage/Watch Party/Call Stage/menu `+` & `Cài đặt đoạn chat` (`spyjam_screen.dart`).
  - **Voice & Video + Member Popover + Karaoke Offset:** `showVoiceVideoSettingsDialog` (4 mục cuộn liên tục), `showMemberProfileDialog`, thanh lệch lời `-0.5s 0.0s +0.5s` (`karaoke_modal.dart`).
  - **Continuous Scroll Settings + Typography + Uniform Thumbnails:** Toàn bộ 10 mục `SettingsScreen`, 5 mục `Server Settings` và 4 mục `Voice & Video Settings` hỗ trợ lăn xuống liên tục + nhảy neo từ rail trái; ảnh bìa TrackTable cố định `36×36` vuông đồng nhất (`library_source_screen.dart`, `track_table.dart`); đổi phông chữ mặc định sang **Montserrat** hỗ trợ đầy đủ tiếng Việt (`spytify_theme.dart`, `pubspec.yaml`).
  - **Responsive Mobile Shell (`390×844`, 130/130 screens covered):** `widgets/mobile_shell.dart` + breakpoint `< 760px` trong `main.dart` (top bar thu gọn, compact mobile player, bottom nav 5 tab `Trang chủ` / `Tìm kiếm` / `Thư viện` / `Spy Jam` / `Hồ sơ`).

## Previous Updates (2026-12-15)

- **P1 Stages 1–4 Complete (62-screen v1.5.8 Reference):**
  - **Settings (`frames 24–32`)**: `settings_screen.dart` đã nâng cấp đủ 9 tab phụ (`Thông tin tài khoản`, `Trạng thái tài khoản`, `Phát nhạc & Âm thanh` với Master + Crossfade 5 mức + phát nền, `Tải xuống & lưu trữ`, `Đồng bộ đám mây & Local Vault JSON`, `Hệ thống & cập nhật`, `Ngôn ngữ vi/en`, `Lịch sử & thống kê` KPI + 30 bài gần đây, `Hỗ trợ & Liên hệ` kèm `spytifycorp@gmail.com`).
  - **Modals (`frames 41–45 & 62`)**: `equalizer_modal.dart` (2 cột + đồ thị đáp tuyến Bezier + Preamp/Bass/3D/DSP Speed), `queue_modal.dart` (drawer phải + Smart DJ selection), `karaoke_modal.dart`, `remote_modal.dart`, `library_screen.dart` (`_CreateAlbumDialog`), `auth_modal.dart` (`Welcome to Spy Jam`).
  - **SpyJam Dialogs (`frames 56–61`)**: `spyjam_dialogs.dart` hoàn thiện 4 tab `Cài đặt máy chủ` (`Thành viên & Bot`, `Tag & Sở thích`, `Mời bạn bè`, `Vùng nguy hiểm`) và luồng 3 bước `Tạo Server Spy Jam`.
  - **Search & Light Mode (`frames 36–40, 46–55`)**: `search_screen.dart` hiển thị `localTracks` khi chọn `Bộ nhớ máy` + sửa contrast Light mode.
- **P2 Features Complete:**
  - **Real LAN Remote HTTP Server (`ferrum-core/src/remote_server.rs`)**: `std::net::TcpListener` (`0.0.0.0:17890`), xác thực mã ghép nối, điều khiển `/api/status|toggle|next|prev|volume` trực tiếp tới `AudioEngine::global_audio()`.
  - **Username + Email Cloud Login (`ferrum-core/src/cloud_auth.rs`)**: gọi `POST https://www.spytify.stream/api/account` (`action: "login"`, `identifier`) kèm chữ ký attestation HMAC, fallback Supabase cho email, lưu phiên DPAPI.
  - **Profile Banner `3:1` Cropper (`avatar_crop_dialog.dart`, `settings_screen.dart`)**: hỗ trợ cắt & xem trước ảnh bìa `3:1` (`768×256`).
  - **Theater / Cinema Dark Stage (`theater_modal.dart`, `player_bar.dart`)**: sân khấu tối `#06060A` toàn màn hình kèm lời đồng bộ LRCLIB, Vocal Cut, Seek & volume.
  - **Christmas Snowdrift Pile & Melt (`christmas_snow_overlay.dart`)**: vũng tuyết trên mép `PlayerBar`/idle footer tự tan mượt và tích tụ lại khi thu/mở thanh phát nhạc.
- **Verification Status:** `cargo test` (**43 passed, 0 failed, 1 ignored**), `flutter analyze` (**No issues found!**), `flutter test` (**All tests passed!**).

---

## 1. Mục tiêu & Ràng buộc cứng

- **Đích đến:** Chuyển **Spytify Ferrum** (`E:\Spytify Dev App`, branch `ferrum`) từ Rust + Dioxus 0.6/WebView2 sang **Flutter Desktop UI + lõi Rust thuần** kết nối qua `flutter_rust_bridge v2.13.0` (`ferrum_core.dll`), tham chiếu kiến trúc/bảo mật/hiệu năng/UI từ bản chính thức `E:\Spytify-main` và **UI reference chuẩn mới nhất**: `C:\Users\scout\Downloads\spytify-ui.html` + `README.md` (bộ mới 62 khung tại `E:\Spytify-main\figma-export\`: 23 chính + 39 trạng thái mở rộng, README/spytify-ui.html/main/extra), mỗi khung 1440×900), kèm `CHANGELOG-v1.5.8.md`.
- **Phạm vi được phép sửa:** Chỉ làm việc trong:
  - `E:\Spytify Dev App\ferrum-core\` (lõi Rust `cdylib` + unit tests)
  - `E:\Spytify Dev App\ferrum-flutter\` (UI Flutter Windows Desktop + widget tests)
- **Thư mục KHÔNG ĐƯỢC ĐỤNG:**
  - `E:\Spytify Dev App\ferrum-desktop\`, `src\`, `src-tauri\`, và `E:\Spytify-main\` (chỉ đọc tham chiếu).
- **Quy tắc an toàn:**
  - **TUYỆT ĐỐI KHÔNG** chạy `git commit` hoặc `git push` khi chưa có lệnh cho phép của user.
  - **TUYỆT ĐỐI KHÔNG** kill tiến trình `Spytify.exe` hoặc `spytify_ferrum.exe`. Trước khi `flutter build windows`, kiểm tra `Get-Process spytify_ferrum -ErrorAction SilentlyContinue`; nếu đang chạy thì bỏ qua bước rebuild EXE (tránh lỗi khóa `ferrum_core.dll` / `MSB3073`) và nhắc user tự đóng cửa sổ app.
  - UI app chỉ hỗ trợ **Tiếng Việt (`vi`)** và **Tiếng Anh (`en`)**.

---

## 2. Môi trường & Lệnh chuẩn (Windows PowerShell 5.1)

Luôn nạp `PATH` trước khi chạy bất kỳ lệnh Cargo/Flutter/Git nào (và điều hướng log dài ra `$env:TEMP\*.log` để tránh `StackOverflowException` trong PowerShell 5.1):

```powershell
$env:Path = "C:\Users\scout\.cargo\bin;C:\src\flutter\bin;C:\Program Files\Microsoft Visual Studio\18\Community\Common7\IDE\CommonExtensions\Microsoft\TeamFoundation\Team Explorer\Git\cmd;$env:Path"
```

| Tác vụ | Lệnh chuẩn |
|---|---|
| Test lõi Rust (unit) | `cd "E:\Spytify Dev App\ferrum-core"; cargo test > "$env:TEMP\cargo_test.log" 2>&1` |
| Test stream YouTube live | `cd "E:\Spytify Dev App\ferrum-core"; cargo test live_youtube_stream_fetches_and_decodes -- --ignored --nocapture` |
| Build lõi Rust | `cd "E:\Spytify Dev App\ferrum-core"; cargo build > "$env:TEMP\cargo_build.log" 2>&1` |
| Sinh lại FRB bindings (khi sửa `api.rs`) | `cd "E:\Spytify Dev App\ferrum-flutter"; flutter_rust_bridge_codegen generate` (config trong `flutter_rust_bridge.yaml`) |
| Analyze & Test Flutter | `cd "E:\Spytify Dev App\ferrum-flutter"; flutter analyze; flutter test` |
| Build Windows Debug | Kiểm tra `Get-Process spytify_ferrum -ErrorAction SilentlyContinue` trống → `flutter build windows --debug > "$env:TEMP\win_build.log" 2>&1` |

**Toolchain hiện tại:** Flutter `3.50.3` / Dart `3.14.3` (`C:\src\flutter`), VS 2026 Community (`Desktop development with C++`), `flutter_rust_bridge_codegen v2.13.0`.

---

## 3. Hiện trạng đã hoàn thành & Đã xác minh

### A. `ferrum-core/src` (26 file Rust — 39 passed, 1 ignored test, 0 warnings)
- **FFI & Models:** `api.rs` (`reference_version = "1.5.8"`), `lib.rs`, `models.rs`, `frb_generated.rs`, `env_config.rs`, `performance.rs` (120/90/60 FPS), `settings_store.rs` (`%APPDATA%\snutify\ferrum_settings.json`, thêm `visualizer_style` mặc định `"bars"` — FRB bindings đã regenerate).
- **Audio & DSP:**
  - `audio_dsp.rs`: EQ 10 dải RBJ peaking biquad, Vocal Cut, phổ 24-bin Goertzel.
  - `audio_engine.rs`: `rodio 0.20` (`OutputStream`, `recreate_sink`) + `ProgressiveStreamReader` (`512 KB` `&range=` chunks cho YouTube với `VISIONOS` UA + `Referer: https://music.youtube.com/`, streaming chunks cho nguồn khác) + `SymphoniaStreamSource` (giải mã trực tiếp `symphonia 0.5.5` với `MediaSource::byte_len()`). Đã pass cả test WAV cục bộ và `live_youtube_stream_fetches_and_decodes` (0.86s).
    - **Auto-advance:** phát hiện `sink.empty()` → tự chuyển bài theo queue + `repeat_mode` (`"all"`/`"one"`/`"off"`) + `shuffle` (`next_auto_index`), có test cho wrap/stop/restart.
    - **Crossfade:** `SetCrossfadeSecs` + `audio_set_crossfade(secs)`; 2 `Sink` song song, equal-power ramp (`cos`/`sin`) trong `crossfade_secs`, hỗ trợ pause/stop/next cắt fade; test xác nhận chuyển bài trước khi bài cũ kết thúc.
    - **Duration local:** `probe_local_duration` đọc trực tiếp bằng symphonia (tránh bug `total_duration` của rodio symphonia backend).
  - `playback_extras.rs`: 8 preset EQ, parser hẹn giờ tắt nhạc, Recap.
- **Nguồn nhạc, Thư viện & Mạng:**
  - `sources/{mod,youtube,audius,soundcloud}.rs`, `playlist_import.rs`, `offline_dl.rs`, `catalog.rs`, `lyrics.rs` (LRCLIB synced/plain).
  - `library_db.rs`: SQLite (`favorites`, `history`, `albums`, `album_tracks`, quét thư mục local).
  - `security.rs` (Windows DPAPI `enc1:`, HMAC-SHA256 attestation, URL guard), `totp.rs` (RFC 6238), `cloud_auth.rs` (Supabase + DPAPI), `livekit_auth.rs` (HS256 JWT), `spyjam.rs` (Envelope v2 + REST), `discord_rpc.rs`, `updater.rs` (`check_for_update` + `Repair App`).

### B. `ferrum-flutter/lib` (27 file Dart UI — `flutter analyze`: 0 issues, `flutter test`: All passed)
- **Theme & Trạng thái:** `theme/spytify_theme.dart` (6 theme: `Obsidian Glass`, `Crystal Frost`, `Dark Stealth`, `Light Dossier`, `Đêm Noel`, `Tuyết Trắng` + 8 Spy Accent + `SpyHairlineDivider`), `theme/ref_art.dart` (map ảnh demo trích từ HTML reference), `l10n/app_strings.dart` (`vi`/`en`), `state/ferrum_controller.dart`, `main.dart` (ưu tiên nạp `ferrum_core.dll` cạnh EXE trên Windows, báo `initError` nếu fallback Preview Mode, lifecycle 0% GPU khi ẩn). Font chính **Plus Jakarta Sans** (fallback `Segoe UI Emoji`), bundle trong `assets/fonts/`; ảnh demo trong `assets/ref/` (37 ảnh WebP/JPEG, ~518 KB) dùng làm fallback khi track chưa có cover URL.
- **v1.5.8:** `visualizer_strip.dart` HiDPI 224×28, 3 kiểu **Spectrum Bars / LED Matrix / Ribbon** (bấm trực tiếp để cycle, lưu vào settings `visualizer_style`); `splash_screen.dart` brand mark + nền/tile đồng bộ 6 theme (Christmas `#0d2219/#e2ebf4`, Obsidian `#09090d`); SpyJam server rail thành dock nổi bo góc 16px + bề mặt Liquid Glass cho rail/channel/chat/member; album grid populated chuyển sang card vuông giống official (cover gradient, ribbon, delete, check trạng thái).
- **v1.5.8 — Reference 23 khung mới:** thêm `screens/library_source_screen.dart` dùng chung cho **YouTube / SoundCloud / Audius / Yêu thích / Nhạc trên máy** (hero art collage 220×220, overline + title 38px + meta, play/shuffle, nút `Tìm bài hát`, search trong danh sách, chip thể loại, bảng borderless `# / TIÊU ĐỀ / NGHỆ SĨ-ALBUM / NGUỒN / actions / thời lượng`); sidebar nguồn giờ mở tab thư viện tương ứng (`libraryTab` 4=YouTube, 5=SoundCloud, 6=Audius, 0=Favorites, 2=Local, clamp 0..6) thay vì nhảy sang Search; `catalog_screen.dart` viết lại theo frame 04 (header + badge `4 nghệ sĩ · 4 album · 10 bài` + tìm kiếm + nút Đăng ký Artist, thanh Đăng ký Artist, vòng tròn nghệ sĩ có check, grid `Spytify Album`); preview catalog mock đổi sang 4 nghệ sĩ/album `Mộng Mơ / Sài Gòn 2AM / Mây Trôi / Tâm Sự Tuổi 20` + 10 bài; `assets/ref/` mở rộng lên 59 ảnh / 88 nhãn từ deck 23 khung; footer/sidebar fallback version đổi `1.5.8`.
- **Profile & Appearance (frame 14) + Album Detail v1.5.8:** `settings_screen.dart` đã có rail 255px + padding 28, profile card `Minh Anh / Sửa hồ sơ`, ô `Tìm kiếm cài đặt...` lọc mục, header nhóm `CÀI ĐẶT NGƯỜI DÙNG` / `CÀI ĐẶT ỨNG DỤNG`, tiêu đề `Hồ sơ & giao diện` khi chọn nhóm; card profile có banner + avatar + `Avatar đặc nhiệm có sẵn` (6 preset, lưu `controller.profileAvatarPreset`) + `Tên hiển thị` (input + Lưu, `controller.updateDisplayName`); hàng `Sắc thái kính` (Kính tối/Kính băng); grid Accent Color 4 cột với tên/mô tả kiểu reference.
- **Icon system:** `widgets/spy_icon.dart` (`SpyIcon` tint PNG trắng-alpha) + `assets/icons/` (41 PNG trích đúng SVG/mask từ HTML reference: Lucide `audio-lines`, `search`, `layers`, `hard-drive`, `heart`, `youtube`, `soundcloud`, `audius`, `home`, `globe`, `ellipsis`, `chevron-left/right/down`, `x`, `minus`, `square`, `copy`, `folder`, `user`, `settings`, `palette`, `trending-up`, `headphones`, `play`, `shuffle`, `skip-back/forward`, `repeat`, `repeat-one`, `pause`, `queue`, `lyrics`, `mini-player`, `audio-settings`, `volume`, `volume-x` + brand mask `spytify_mark`). Sidebar dùng brand mark cho brand/SpyJam/Spytify Artist đúng reference; icon app dùng chung mark này.
- **Screens:**
  - `home_screen.dart`: **đã đối chiếu HTML reference** — Hero Billboard `296px` dựa trên top artist (pill `ARTIST MIX • NGHỆ SĨ HAY NGHE`, tên nghệ sĩ, số lượt nghe, bài hát, `Phát Album Mix` / `Xem Mix`, poster `196px` + ribbon + 10 dots), shelf `Your Top Artists` (card vuông 196px, ribbon, caption), `Your top mix` (10 thẻ SPY MIX 3-circle collage có ảnh), `Top Trending` (dropdown thể loại + 10 track card), `Dành riêng cho` / `Daily Mix` 7 card. Đã bỏ bảng Smart DJ cũ & nút `Mở file local` trên hero.
  - `catalog_screen.dart` (Spytify Artist), `search_screen.dart` (search ở topbar, 6 filter chip `Tất cả / YouTube Stream / SoundCloud / Audius Hi-Fi / Spytify / Bộ nhớ máy`, lưới 16 thể loại có ảnh cover xoay), `library_screen.dart` (Album Của Bạn empty-state + dialog tạo album, Nhạc trên máy, Yêu thích, Lịch sử), `spyjam_screen.dart` (4 cột: server rail 64 + channel sidebar 224 + chat + member sidebar 224; friends view; profile card; preview demo data khớp reference), `settings_screen.dart` (rail danh mục + `_HeroStudioProfileCard` + lưới `2x2 Display Theme Mode` + 6 chip + 2FA + Crossfade + Repair App + Recap).
- **Widgets:** `liquid_backdrop.dart`, `top_bar.dart` (`48px`, chuẩn reference: menu 32 `•••` + back/forward 28 + home 32 + search pill cao 32 rộng tối đa 500 + Remote/globe/avatar 32 + window controls 48×48; search pill có nút X thu gọn + layers browse), `sidebar.dart` (`224px`/`64px`, brand mark + `Spytify / SPY MUSIC`, nhóm `THƯ VIỆN` + picker thư mục + footer `Spytify Client / v1.5.8`), `visualizer_strip.dart` (`Chờ phát` + badge queue + canvas 224x28 HiDPI, 3 mode bars/dots/ribbon), `player_bar.dart` (**full 52px** theo reference: progress 3px trên mép + left track info + center shuffle/prev/play/next/repeat/time + right audio-settings pill (mở EQ modal, hiện crossfade secs), lyrics, queue, mini-player, volume, collapse; compact `54px`; popup hover `BÀI TIẾP THEO`), `equalizer_modal.dart` (thêm chip Crossfade 0/3/6/12s), `track_table.dart`, `queue_modal.dart`, `karaoke_modal.dart`, `recap_modal.dart`, `auth_modal.dart`, `remote_modal.dart`, `christmas_snow_overlay.dart`, `splash_screen.dart`.
- **Shell footer:** khi chưa phát / đóng player bar hiển thị footer 32px (`Chưa phát bài hát` + `Mở thanh phát nhạc`); khi phát hoặc mở bar mới hiện `PlayerBar`.
- **Win32 bridge:** `platform/win32_bridge.dart` + `windows/runner/flutter_window.cpp` (channel `spytify/platform`): kéo/ minimize/ maximize/ close cửa sổ; `IFileOpenDialog` chọn file nhạc & chọn thư mục. Runner bỏ `WS_CAPTION` để dùng titlebar tùy biến; `home_screen`/`library_screen`/`main.dart` đã thay nhập đường dẫn tay bằng picker.
- **Windows runner (frameless fix — verified 5:07 PM build):** host window dùng `CreateWindowEx(WS_EX_APPWINDOW, WS_POPUP | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX)` + `WM_NCCALCSIZE`/`WM_NCHITTEST`/`WM_GETMINMAXINFO` work-area; PrintWindow capture xác nhận đã mất hẳn caption native, chỉ còn custom top bar 48px.  đã thêm `WM_NCCALCSIZE` + `WM_NCHITTEST` trong `flutter_window.cpp` để loại hẳn native title bar và giữ resize border 8px (thay vì chỉ bỏ `WS_CAPTION`); bỏ `hIconSm` khỏi `WNDCLASS` cho Windows SDK. **Windows runner:** `main.cpp` cửa sổ mặc định `1440×900` (title `Spytify`); `flutter_window.cpp` min `1100×700`; `resources/app_icon.ico` thay bằng icon chính thức Spytify (từ `src-tauri/icons/icon.ico`); `win32_window.cpp` set cả `hIcon` + `hIconSm`; `Runner.rc` FileDescription/InternalName/ProductName = `Spytify`; `pubspec.yaml` version `1.5.8+1`.

---

## 4. Việc cần làm tiếp (Ưu tiên P0 → P3)

> Ghi chú cho `/ponytail ultra`: Chỉ triển khai từng phần khi user xác nhận hoặc theo thứ tự ưu tiên; bám sát `E:\Spytify-main` cho phần logic backend/UX thực tế.

- **P0 — Hoàn thiện luồng phát nhạc thực chiến:**
  1. **[CÒN LẠI — cần user test tay]** Kiểm chứng thực tế trên `spytify_ferrum.exe` vừa build (`flutter run -d windows` sau khi user đóng bản cũ) cho cả 4 nguồn: **YouTube**, **Audius**, **SoundCloud**, **Local Lossless**, và nút **Seek / Next / Prev / Volume / EQ**. Bản build debug 12/15 đã biên dịch thành công; `live_youtube_stream_fetches_and_decodes` pass (0.86s).
  2. **[ĐÃ XONG 12/15]** Auto-advance hết bài trong `audio_engine.rs` theo `repeat_mode` (`"all"`/`"one"`/`"off"`) + `shuffle`; test local WAV cho auto-advance, wrap và stop.
  3. **[ĐÃ XONG 12/15]** Crossfade thực `0/3/6/12s` qua 2 `Sink` + equal-power ramp; `audio_set_crossfade` đã nối từ `ferrum_controller.dart` (`bootstrap` + `setCrossfadeSecs`); test xác nhận chuyển bài sớm hơn thời lượng bài cũ.
- **P1 — Tích hợp Win32 Desktop Native:**
  1. **[ĐÃ XONG 12/15]** Titlebar kéo thả cửa sổ & nút Minimize/Maximize/Close Win32 thực trong `flutter_window.cpp` + `top_bar.dart`; runner dùng `WS_OVERLAPPEDWINDOW & ~WS_CAPTION`. Cần test tay cạnh viền/resize/maximize.
  2. **[ĐÃ XONG 12/15]** Native file/folder picker (`IFileOpenDialog` trong runner C++ qua channel `spytify/platform`) thay nhập tay trong `home_screen.dart` / `library_screen.dart` / `main.dart`.
- **P2 — Đồng bộ sâu tính năng còn lại với `Spytify-main` & Design Ref:**
  1. **SpyJam & Remote thực:** Nối `remote_modal.dart` với local HTTP/WebSocket server nhẹ ở `ferrum-core`; nối Voice Stage trong `spyjam_screen.dart` với `livekit_auth.rs` / audio capture nếu triển khai call thật.
  2. **UI Refinement theo Design Ref & `main`:**
     - **[ĐÃ XONG 12/15]** `sidebar.dart` + `top_bar.dart` + `home_screen.dart` + `search_screen.dart` + `library_screen.dart` + `spyjam_screen.dart` + font/asset: đồng bộ bố cục & nội dung với 3 file HTML reference (`spytify-ui.html`, `spytify-ui-desktop.html`, `spytify-ui-web.html`); nhóm thư viện đúng thứ tự ref, search filter + genre grid, album empty-state, SpyJam 4 cột + friends.
     - **[ĐÃ XONG 12/15]** Icon chuẩn reference (`assets/icons/` + `SpyIcon`), app icon/task manager (`app_icon.ico` + metadata), titlebar 48px tỉ lệ chuẩn (window controls 48×48, back/forward 28, search pill max 500), PlayerBar playing 52px, window mặc định 1440×900 / min 1100×700.
     - **[ĐÃ XONG 12/15 — v1.5.8]** Visualizer 3 kiểu + HiDPI + persistence; loading 6 theme; SpyJam rail dock nổi + glass panels; populated Album card vuông.
     - **Còn lại (v1.5.8 chưa port đủ):** frame desktop 14 **Hồ sơ & giao diện** đã port rail 11 mục + card profile/avatar/tên hiển thị/glass tone/accent grid (các trang con đã tách nội dung riêng: Trạng thái tài khoản, Đồng bộ đám mây & Sao lưu, Tải xuống & Lưu trữ, Hỗ trợ & Liên hệ, Lịch sử & Thống kê); Spytify Artist + Album của bạn dùng chung `widgets/album_detail.dart` (hero ambient blur, 3 lớp bìa + đĩa than xoay khi hover, action bar play/pause/shuffle/ô tìm trong album, bảng borderless #/TIÊU ĐỀ/NGUỒN/LOSSLESS/thời lượng, thumbnail fallback bìa album/icon Music, action chỉ hiện khi hover, nút quay lại đóng album; catalog ẩn grid khi mở album); đã có auto-zoom cắt viền đen/nâu qua `widgets/cover_image.dart` (`SpyCoverImage` + `SpyCoverAutoZoom`: tải bytes không phụ thuộc CORS, đo mẫu 64×64, cache scale, fallback scale theo tỉ lệ ảnh) áp dụng cho album detail, catalog album/avatar, thư viện nguồn; glass hover popover SpyJam đã áp dụng cho rail friends/create server/server button/member list/voice buttons qua `spyJamGlassTooltip` (nền kính tối `#0E0E14` 93% / sáng `#F8FBFF` 95%, viền + shadow, hint `Chuột phải để tắt tiếng / tùy chọn`), đã bổ sung popover hồ sơ khi hover avatar/tên tin nhắn chat (sender + @handle + Thành viên SpyJam); mini player nổi always-on-top đã có (`windowEnterFloatingMini`/`windowExitFloatingMini` trong runner: lưu rect cũ, set HWND_TOPMOST + 420×160, nới min-size 320×110 khi bật; UI `_FloatingMiniPlayer` trong `main.dart`: cover, tên/nghệ sĩ, prev/play-pause/next, nút thoát, drag handle; nút mở từ PlayerBar); Theater mode; avatar riêng tải từ file + **crop vuông** đã có (`Win32Bridge.pickImageFile` + `IFileOpenDialog` filter ảnh trong runner, hộp thoại `widgets/avatar_crop_dialog.dart` dùng InteractiveViewer kéo/zoom, xuất PNG 256×256 vào temp, hiển thị trong profile card qua `controller.profileAvatarPath`); crop ảnh bìa album đã có (chọn ảnh → hộp thoại crop vuông → lưu file, controller `setAlbumCover`, Rust API `library_album_set_cover` + FRB regenerated; ảnh bìa hiển thị ở grid Album của bạn và `SpyAlbumDetail`); snow tích tụ quanh mép trên player bar/idle footer đã có trong `ChristmasSnowOverlay` (ledge 52px khi có player bar, 28px idle, co theo meltEnabled); friends/chat backend thật; Web-only: đã có dialog Tạo Server 3 bước (bước 1 chọn mẫu/join link, Preview tạo server + kênh local), dialog Cài đặt máy chủ (Tổng quan + lưu local) và dữ liệu **Cộng đồng Spytify** (kênh chào-mừng/trò-chuyện-chung/chia-sẻ-nhạc/Phòng Nghe Nhạc & Giao Lưu + tin nhắn chào mừng của Spytify Administration); còn thiếu backend thật cho create server/settings/chat/friends.
     - Theater / Cinema mode (`data-keep-dark`) khi mở Lyric/Video stage toàn màn hình.
     - Trình cắt ảnh bìa/avatar hồ sơ (`3:1`) trong Settings và hiệu ứng đọng/tan tuyết Noel quanh player bar.
- **P3 — Release & Đo hiệu năng:**
  - Chạy `flutter build windows --release` (đã có strip + LTO trong `ferrum-core/Cargo.toml`) và đo RAM/CPU/GPU khi phát & khi thu nhỏ app.

---

## 5. Cạm bẫy kỹ thuật đã gặp (Tránh vấp lại)

1. **Import sai Material trên Flutter 3.50.3:** Máy này cài SDK có lint/package bắt buộc dùng `import 'package:material_ui/material_ui.dart';` thay vì `package:flutter/material.dart`, và dùng `(_, _)` cho callback bỏ tham số (`unnecessary_underscores`).
2. **YouTube throttled & `rodio` panic:**
   - KHÔNG tải cả bài YouTube bằng 1 `GET` duy nhất — bị bóp tốc độ tới >60s. Giữ `ProgressiveStreamReader` chunk `512 KB` `&range=`.
   - KHÔNG dùng `rodio::Decoder::new(...)` cho luồng YouTube `itag 140` (fMP4) vì `ReadSeekSource::byte_len()` trả `None` gây panic tại `rodio-0.20.1/src/decoder/symphonia.rs:45`. Giữ `SymphoniaStreamSource`.
   - Không chọn `audio/webm` (Opus) làm ưu tiên trước `mp4` trong `sources/youtube.rs` vì `symphonia` 0.5.5 không giải mã Opus.
3. **Flutter BorderRadius:** Không đặt `borderRadius` cùng `Border(...)` có màu/độ dày khác nhau giữa các cạnh (gây exception lúc `paint()`). Nếu chỉ tô accent 1 cạnh như `_DailyMixCard`, đặt cạnh đó vào `Positioned` trong `Stack` + `ClipRRect`.
4. **Test cuộn `ListView`:** `ListView` build lazy — dùng `tester.scrollUntilVisible(uniqueFinder, ...)` trước khi `expect`/`tap`; tránh truyền finder khớp >=2 widget vào `scrollUntilVisible` hoặc `.first` trước khi scroll.
5. **CMake + Cargo (`windows/CMakeLists.txt`):** Không dùng `POST_BUILD` với target ngoài; `add_custom_target(ferrum_core_build ALL ...)` + `install(FILES "${FERRUM_CORE_DLL}" ...)` đã copy `ferrum_core.dll` cạnh `spytify_ferrum.exe`.
6. **`rodio::Decoder::total_duration()` với symphonia backend:** trả thời lượng sai (Duration::new với nanos từ `frac` nghịch đảo) — với file local 3s có thể ra 7s. Dùng `probe_local_duration` (symphonia probe trực tiếp `time_base`/`n_frames`) cho local và giữ custom `SymphoniaStreamSource::total_duration()` cho stream.
7. **Frameless runner:** bỏ `WS_CAPTION` khỏi style `WS_OVERLAPPEDWINDOW` là đủ cho titlebar tùy biến + resize; native drag dùng `ReleaseCapture()` + `SendMessage(WM_NCLBUTTONDOWN, HTCAPTION, 0)`. Đừng gọi `SetWindowLong` sau khi engine đã tạo nếu không cần (client size sẽ đổi).
8. **Font & asset reference:** dùng `Plus Jakarta Sans` (không phải Segoe UI) cho khớp reference; ảnh demo trích từ HTML (data URI WebP/JPEG) lưu ở `assets/ref/` và map bằng `lib/theme/ref_art.dart`; test golden/capture dùng `Image.asset` phải `precacheImage` trong `tester.runAsync`.
9. **UI test + dialog:** `find.byType(TextField).first` dễ trúng ô search trên topbar; luôn giới hạn finder trong `AlertDialog`. Không `dispose()` `TextEditingController` của dialog ngay sau `showDialog` (route còn animation → lỗi "used after being disposed"); để dialog tự quản hoặc bỏ dispose. Các nhãn dài trong `Row` phải bọc `Expanded`/`Flexible` + `overflow: ellipsis` (font Plus Jakarta rộng hơn Segoe UI).
10. **Chrome tối:** theme `liquidGlassDark` dùng `chrome`/`sidebarBg` đen đặc (`#000000`) như reference; giữ `background` bán trong suốt để thấy liquid backdrop. Accent là setting user (reference dùng nhiều preset khác nhau giữa các khung, ví dụ SpyJam frame dùng xanh lá) — không hardcode accent theo màn hình.
11. **Icon reference:** HTML export dùng nhiều icon là CSS `mask-image` PNG base64 (brand mark dùng lại cho SpyJam/Spytify Artist/hero pill/mix badge) và SVG Lucide. Có thể trích PNG mask + render SVG → PNG 96×96 nền trong suốt bằng Edge headless (`--default-background-color=00000000` — 8 hex digit, không phải 16) rồi tint bằng `Image.asset(color, colorBlendMode: BlendMode.srcIn)`. Không dùng `IconData` Material thay cho các icon đặc trưng này.
12. **Build khi app đang chạy:** DSH/handoff cấm kill `spytify_ferrum.exe`; nếu `Get-Process spytify_ferrum` còn sống thì bỏ qua `flutter build windows --debug` (file EXE/DLL bị khóa) và nhắc user tự đóng cửa sổ rồi build lại.
