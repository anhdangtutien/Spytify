# Spytify Ferrum (Alpha)

> **Codename:** **Spytify Ferrum (Alpha)** (*Ferrum* = Fe / Iron — biểu tượng cho lõi Rust bền bỉ, nhẹ RAM và độ trễ thấp)  
> **Branch:** `ferrum` (giữ nguyên nhánh `main` ổn định cho bản phát hành hiện tại)

## Mục tiêu kiến trúc
Chuyển dần toàn bộ phần xử lý nặng, lưu trữ trạng thái, cache media và điều phối logic từ TypeScript/WebView (`CommunityView.tsx` & `App.tsx`) sang **Rust Core** (`src-tauri/src/`), đồng thời duy trì lớp tương thích cho bản Web PWA qua `tauriWebShim.ts`.

---

## Lộ trình đã triển khai (Steps 1 – 3)

### Step 1 — Rust SQLite Community Storage & Media Cache (`db.rs` + `ferrumBridge.ts`)
- Bổ sung 3 bảng mới vào SQLite (`spytify.db`):
  - `dm_messages`: lưu lịch sử chat riêng 1-1 theo phòng, sắp xếp theo thời gian, hỗ trợ xóa từng tin, xóa cả phòng và dọn tin tự hủy (`6h / 12h / 24h`).
  - `community_kv`: lưu key-value theo scope cho danh sách server, biệt danh theo server, danh sách bạn bè đã nhắn DM, thay thế việc đọc/ghi JSON nặng vào `localStorage`.
  - `media_cache`: lưu cache ảnh đại diện/media với chính sách LRU (giới hạn 250 mục mỗi loại).
- Nâng giới hạn lưu trữ tin nhắn server tối đa từ `80` lên `500` tin.
- Tạo `src/services/ferrumBridge.ts` bọc Tauri `invoke('ferrum_*')` an toàn và bổ sung fallback đầy đủ trong `src/services/tauriWebShim.ts`.

### Step 2 — Tách module `CommunityView.tsx` (`src/components/community/`)
- `src/components/community/constants.ts`: tách toàn bộ hằng số, server/user mặc định, DJ options, tags và bảng màu hồ sơ.
- `src/components/community/serverHelpers.ts`: tách các hàm thuần xử lý YouTube ID, sắp xếp tin nhắn, khử trùng lặp server, phân quyền Chủ/Mod và bot state.
- `src/components/community/avatarCache.ts`: quản lý cache avatar đồng bộ hai chiều với Rust SQLite `media_cache`.

### Step 3 — Rust Music Bot Resolver & Queue Engine (`src-tauri/src/ferrum/bot_engine.rs`)
- Tạo module Rust `src-tauri/src/ferrum/` với `FerrumBotEngine`:
  - `resolve_play_query`: nhận từ khóa hoặc URL YouTube, truy xuất metadata (`oEmbed` / `noembed`) và **kiểm tra trực tiếp khả năng nhúng qua Rust Innertube (`check_youtube_embeddable`)** để tự động tránh video bị chặn nhúng (101/150).
  - Quản lý hàng đợi Bot (`enqueue`, `advance_next`, `skip`, `clear`, `set_loop`, `get_state`, `sync_state`) kèm cơ chế bảo vệ 4 giây chống sự kiện kết thúc giả.
- Tích hợp thẳng vào lệnh `/play` và `syncBotState` trong `CommunityView.tsx`, kèm fallback đầy đủ cho Web PWA.

---

## Các giai đoạn đã triển khai UI Native (Iced 0.13)

### Chặng 1A — Pure Rust Standalone Mini Player (`ferrum-desktop/`)
- Tạo binary Rust thuần (`spytify-ferrum` trong `ferrum-desktop/`) chạy bằng **Iced 0.13** — **không dùng WebView2, Tauri hay JS**.
- Tái sử dụng trực tiếp các module backend từ `src-tauri/src/` (`models.rs`, `audio.rs` với `rodio`, `db.rs` với SQLite `spytify.db`, `sources/` YouTube & Audius) mà không trùng lặp code.
- Tính năng đã chạy được trong Chặng 1A:
  - Cửa sổ Mini Player không viền (frameless), nút **PIN Always-on-Top**, kéo thả di chuyển cửa sổ (`window::drag`).
  - Phát/tạm dừng, chuyển bài Trước/Sau, thanh tua tiến độ thời gian thực 250ms, điều chỉnh âm lượng & Mute.
  - Ngăn mở rộng nhanh (3 tab): **Thư viện** (nạp thẳng Favorites & History từ `spytify.db`), **Tìm kiếm Rust** (tìm song song YouTube + Audius bất đồng bộ), và **Hàng đợi**.

### Chặng 1B — Obsidian Studio Full App Shell (`ferrum-desktop/`)
- Nâng cấp toàn bộ `spytify-ferrum` lên kiến trúc **App Desktop Full-Rust (`1200×760`)** mô phỏng sát thiết kế **Spytify Obsidian Studio**:
  - **SVG Icon Engine (`src/icons.rs`)**: nhúng logo Spytify thật (`128x128.png`) và bộ icon vector Lucide SVG sắc nét (`svg` + `image` feature của Iced 0.13), loại bỏ hoàn toàn nút chữ ASCII thô.
  - **TitleBar tùy chỉnh (`48px`)**: lịch sử Back/Forward (`NavHistory`), nút Home nhanh, thanh tìm kiếm pill đa nguồn (YouTube + Audius 320K + SoundCloud song song), badge tài khoản `@username` từ SQLite, nút chuyển **Mini Player** và 3 nút điều khiển cửa sổ Windows (Thu nhỏ / Phóng to / Đóng).
  - **Sidebar thu gọn/mở rộng (`222px / 64px`)**: Trang chủ & Smart DJ, Tìm kiếm, Hàng đợi phát, và mục Thư viện (YouTube, SoundCloud, Audius 320k, Yêu thích có số lượng live, Lịch sử nghe).
  - **Trang chính & Tải ảnh bìa bất đồng bộ**: Hero Banner (`Phát Mix`), cụm **Nghe nhanh & Yêu thích** 2 cột, lưới **Audius 320K Thịnh hành** 4 cột kèm cache ảnh bìa bất đồng bộ (`cover_cache` giới hạn LRU 120 mục).
  - **PlayerBar (`84px`) & Mini Player (`360×136`) chuẩn Spytify**: Shuffle / Prev / nút Play tròn `#ff2a55` / Next / Repeat (`All / One / Off`), toggle Tim (lưu thẳng SQLite `spytify.db`), thanh tua thời gian thực 250ms, điều chỉnh âm lượng & Mute, chuyển đổi mượt giữa cửa sổ đầy đủ và Mini Player Always-on-Top không ngắt nhạc.

### Chặng 2 — Spy Jam Realtime Presence, Server Chat & LiveKit SFU Engine (`ferrum-desktop/`)
- **Quản lý cấu hình `.env` bảo mật (`src/env_config.rs` + `.env.example`)**:
  - Đọc thông số Supabase và LiveKit từ file cục bộ `ferrum-desktop/.env` (được `.gitignore`, **không đẩy secret lên Git**), chuẩn hóa tự động URL Supabase (cắt `/rest/v1/`) và tạo URL WebSocket Realtime.
- **Realtime Presence & Server Chat thuần Rust (`src/spyjam_rt.rs`)**:
  - Background worker chạy trên `tokio` + `tokio-tungstenite` (TLS `rustls`) kết nối thẳng vào **Supabase Realtime Phoenix WebSocket** (`spytify_global_social` và `spytify_server_<id>`).
  - Gửi heartbeat mỗi 25s, phát `user_presence` kèm tên bài hát đang nghe mỗi 15s, nhận chat realtime, tự dọn user offline sau TTL, và đồng bộ hai chiều với **Supabase REST** + **SQLite** (`server_chat_messages`).
  - Hỗ trợ lệnh `/play <tên bài>` ngay trong phòng chat qua lõi `ferrum::bot_engine::resolve_play_query`.
- **LiveKit HS256 JWT Auth (`src/livekit_auth.rs`)**:
  - Tạo token `HS256` thuần Rust (`hmac` + `sha2` + `base64`) và xác thực phòng thoại trực tiếp với LiveKit Cloud SFU (`/rtc/validate`).
### Chặng 3 — Binary Media Disk Cache & Image Compression (`ferrum-desktop/src/media_cache.rs`)
- **Lưu file nhị phân thuần trên ổ cứng (`%LOCALAPPDATA%\Spytify\ferrum_media_cache\`)**:
  - Thay thế hoàn toàn việc lưu Base64 cồng kềnh bằng file ảnh `.jpg` / `.png` băm SHA-256 trên 2 thư mục `covers/` (tối đa `384×384`, JPEG Q82) và `avatars/` (tối đa `192×192`, JPEG Q80).
  - Tự động giải mã ảnh `data:image/...;base64,...` trong SQLite `users.avatar`, nén kích thước & giữ nguyên PNG nếu ảnh có kênh trong suốt (alpha).
  - Tự động cắt giảm LRU theo ngưỡng **64 MB / 500 file** và chạy bất đồng bộ qua `tokio::task::spawn_blocking` để không làm khựng UI.
  - Hiển thị thanh trạng thái dung lượng cache + nút **Dọn cache** ngay trên Trang chủ và avatar thật trên TitleBar.
### Chặng 4 — Tái kiến trúc sang Dioxus Desktop v0.2 (`Spytify.exe` + Sửa nghe nhạc đa nguồn)
- **Kiến trúc Rust UI + WebView2 (`dioxus 0.6` desktop)**:
  - Giữ toàn bộ logic giao diện viết bằng **Rust `rsx!`** (`src/main.rs`, `src/styles.rs`, `src/ui_icons.rs`) chạy trên engine WebView `wry` — bỏ hoàn toàn React/Node.js runtime ở tầng UI nhưng vẫn dùng CSS chuẩn Spytify Obsidian Studio.
  - Đóng gói tên tiến trình thành **`Spytify.exe`** (`[[bin]] name = "Spytify"`) kèm **`build.rs` (`winresource`)** nhúng biểu tượng [icon.ico](file:///E:/Spytify%20Dev%20App/src-tauri/icons/icon.ico) và thông số `ProductName / FileDescription = "Spytify"` để hiển thị đúng tên & logo trong Windows Task Manager.
  - **Bộ phát nhạc đa nguồn thực thụ (`src/media_bridge.rs`)**:
    - **YouTube:** dùng **YouTube IFrame Player API** vượt triệt để lỗi chặn `LOGIN_REQUIRED` từ Innertube.
    - **SoundCloud:** dùng **SoundCloud Widget API** phát chuẩn link SoundCloud.
    - **Audius 320K:** phát trực tiếp streaming HTML5 `<audio>` tức thì không cần tải cả file vào RAM.
    - **Local Audio:** phát trực tiếp bằng **Rust `rodio`**.
  - **Custom Protocol `spytify`**: phục vụ trực tiếp logo nhúng và avatar nhị phân từ `DiskMediaCache` qua HTTP nội bộ không dùng Base64 DOM.
  - **Đồng bộ 100% giao diện Spytify gốc (`src/styles.rs`, `src/main.rs`)**:
    - `CustomTitleBar`: menu `•••`, thanh tìm kiếm **Carpet-Unroll** co giãn mượt, nút chuyển ngôn ngữ `VI/EN` và nút Hồ sơ (hỗ trợ avatar đặc vụ).
    - `Sidebar` + `Home`: tiêu đề Smart DJ thống nhất, **Hero Showcase Billboard** ảnh nền grayscale kèm chấm chuyển nghệ sĩ tự xoay 8s, hàng ngang **Nghệ sĩ bạn hay nghe gần đây**, **Bảng Xếp Hạng Thịnh Hành TOP 10** 2 vùng (Champion `#1` bên trái + danh sách `#02–#10` bên phải + thanh equalizer nhảy động ở bài đang phát + menu thả xuống **11 thể loại**).
    - **Tìm kiếm & Bảng bài hát chuẩn gốc**: trộn kết quả đa nguồn `2 YT : 1 SC : 1 Audius`, tab lọc **Nhạc máy tính**, chip **Tìm kiếm gần đây** (lưu SQLite) & **Xu hướng tìm kiếm**, thanh **lọc nhanh + sắp xếp** (`Mặc định / Tên A-Z / Nghệ sĩ / Thời lượng`) và tiêu đề cột `# / TIÊU ĐỀ / NGUỒN / THỜI LƯỢNG`.
    - **Equalizer 5 băng tần & Live YouTube MV PiP 4 góc**: cửa sổ chỉnh âm **Equalizer FX** (`Flat / Bass Boost / Vocal Clear / Electronic / Lo-Fi / Rock`, kéo `-12dB..+12dB` qua Web Audio `BiquadFilterNode`, tốc độ `0.85x Slowed / 1.0x / 1.15x / 1.22x Nightcore`, **Visualizer** dải sóng trên PlayerBar, hẹn giờ tắt nhạc) cùng nút **Tv** bật **MV YouTube PiP** ghim **4 góc màn hình (`↖ ↗ ↙ ↘`)** không ngắt nhạc.
    - **Karaoke Studio Toàn Màn Hình (`karaoke-overlay`)**: nền ảnh bìa làm mờ, chữ lời bài hát đồng bộ cỡ lớn bấm để tua ngay, chỉnh **Sync Offset (`-0.5s / +0.5s / 0s`)**, tải lại lời & nút điều khiển phát nhạc ngay trong màn Karaoke.
    - **Quản lý Album đầy đủ CRUD, Artist Mix & Hàng đợi thông minh**: lưới thẻ **Album của tôi**, banner chi tiết cho phép **Đổi tên / Xóa Album / Xóa từng bài**, **AddToAlbumModal** chọn hoặc tạo Album mới ở mọi nút `+`, **ArtistMixModal** nghe tuyển tập nghệ sĩ, **WhatsNewModal** xem nhật ký bản cập nhật `v0.2-ferrum`, và ngăn **Hàng đợi** hỗ trợ Trộn / Lặp / Xóa từng bài / Xóa sạch.
    - **Spy Jam 4 cột kiểu Discord**: dải icon Server tròn bên trái (`+` tạo server), cột kênh Chat & Phòng thoại LiveKit kèm thanh User Footer, khung chat hỗ trợ `/play`, và danh sách thành viên online.
    - **Hồ sơ & Cài đặt đầy đủ**: sửa Tên & Tiểu sử (lưu SQLite), chọn **6 Avatar Đặc vụ SVG**, bảng **8 màu Spy Accent**, Dark/Light mode, **Karaoke Lời đồng bộ** (`lrclib.net`), **Hàng đợi phát** và **Dọn cache nhị phân AppData**.
### Chặng 5 — Spy Jam Thực Chiến (Thoại WebRTC, Gọi 1-1, Nghe cùng, Watch Party & Bạn bè)
- **Bộ máy Thoại WebRTC thực (`ferrum-desktop/src/voice_bridge.rs`):**
  - Tải SDK `livekit-client@2` theo nhu cầu, kết nối trực tiếp vào phòng thoại Server (`spytify_<srv>_<ch>`) và cuộc gọi DM 1-1 (`spytify_dm_voice_<room>`).
  - Hỗ trợ **Tắt/Bật Mic**, **Tắt/Bật Loa (Deafen)**, danh sách người đang trong phòng thoại kèm hiệu ứng phát sáng xanh khi nói (`ActiveSpeakersChanged`) và **nhạc chuông gọi đến/đi bằng Web Audio API**.
- **Realtime DM, Tín hiệu Cuộc gọi & Nghe cùng (`ferrum-desktop/src/spyjam_rt.rs` + `src/main.rs`):**
  - Nhận tin nhắn DM theo thời gian thực (`dm_message_notify`), lưu cache cục bộ vào SQLite (`dm_messages`) và hiển thị chấm thông báo tin chưa đọc.
  - Chuông gọi đến nổi (`incoming-call-toast`) với nút **Nghe máy / Từ chối / Hủy gọi** đồng bộ giữa bản Ferrum và bản Spytify gốc.
  - Tính năng **Nghe cùng (Listen Along)** phát kèm `listeningTrack` + tiến độ bài hát thời gian thực (`listeningProgress`) và tự động chuyển bài theo bạn bè khi bật đồng bộ.
  - **Watch Party (`Xem MV cùng`)**: chia sẻ MV YouTube kèm mốc thời gian đồng bộ ngay trong DM hoặc kênh Server.
- **Bạn bè, Mời Server & Quản trị Kênh:**
  - Tab **Thêm bạn mới** tìm theo `@username`, đồng ý lời mời kết bạn (`spytify_follow_graph`) và chấp nhận lời mời vào Server (`spytify_community_invites`).
  - Thiệp mời tham gia máy chủ hiển thị trực tiếp trong DM kèm nút **Tham gia**, plus Modal **Mời bạn bè vào máy chủ** và **Tạo / Xóa kênh Chat & Phòng thoại**.

### Chặng 6 — Tài khoản, Cloud Sync, System Tray, Phím Media & Spytify Remote
- **Đăng nhập / Đăng ký & Đồng bộ Đám mây (`ferrum-desktop/src/cloud_auth.rs` + `AuthModal`):**
  - Xác thực tài khoản cục bộ (SQLite) kết hợp đồng bộ Cloud (`spytify_profiles`), hỗ trợ chọn nhanh tài khoản đã lưu trên máy và chuyển đổi danh tính trực tiếp không cần khởi động lại app.
  - Đồng bộ hai chiều **Tải từ Đám mây** (`cloud_sync_pull`) và **Đồng bộ ngay** (`cloud_sync_push`) cho hồ sơ, bảng màu/giao diện, danh sách Yêu thích, Album và Lịch sử nghe.
- **Trải nghiệm Desktop Windows (`dioxus::desktop::trayicon` + `use_global_shortcut`):**
  - **System Tray** tích hợp menu chuột phải (*Mở Spytify, Mini Player, Phát/Tạm dừng, Bài trước, Bài tiếp, Thoát Spytify*) và tùy chọn **Thu xuống khay hệ thống khi bấm X**.
  - **Global Media Keys** hỗ trợ phím cứng bàn phím (`MediaPlayPause`, `MediaTrackNext`, `MediaTrackPrevious`) kể cả khi cửa sổ thu nhỏ hoặc chạy ẩn dưới khay.
  - **Mini Player** bổ sung nút Yêu thích trực tiếp và nút đóng quay lại cửa sổ đầy đủ.
- **Spytify Remote Host (`ferrum-desktop/src/spyjam_rt.rs` + `SpytifyRemoteModal`):**
  - Phát sóng trạng thái phát nhạc (`state_update`) và nhận lệnh điều khiển từ điện thoại (`PLAY / PAUSE / TOGGLE_PLAY / NEXT / PREV / SEEK / SET_VOLUME / PLAY_TRACK / REQUEST_STATE`) qua kênh `spytify_remote_<user_id>`.

- Chạy thử bản Dioxus Desktop (`Spytify.exe`):
  ```bash
  cargo run --manifest-path ferrum-desktop/Cargo.toml
  ```

## Các giai đoạn tiếp theo (Future Alpha -> Beta)
- **Step 4:** Chuyển toàn bộ máy trạng thái phòng thoại, presence heartbeat và dọn user offline sang Rust background task (`tokio`).
- **Step 5:** Tích hợp nén ảnh WebP/JPEG & cache file nhị phân trong `AppData` thay cho Base64 data URL.
- **Step 6:** Thử nghiệm DSP âm thanh & lọc nhiễu RNNoise thuần Rust cho Desktop.
