# Spytify v1.5.8 — Changelog & Release Notes

Ngày phát hành / Release date: `2026-12-15`

## Tổng quan (Tiếng Việt)

Phiên bản **v1.5.8** tập trung hoàn thiện trải nghiệm **Liquid Glass**, đồng bộ giao diện chi tiết Album của **Spytify Artist** với **Album của tôi**, đồng bộ màn hình **Loading** cho toàn bộ 6 theme và nâng cấp thanh sóng âm **AudioVisualizer** lên chuẩn siêu nét HiDPI.

### 1. Liquid Glass & Spy Jam (Cộng đồng)
- **Fix độ mờ của Hover Profile & Hover Server trong Liquid Glass**:
  - Giới hạn quy tắc nền trong suốt `--lg-main-bg` (`0.36` opacity) chỉ áp dụng cho khung gốc `[data-tour="spyjam-root"].spyjam-font`, tránh làm nhạt các popup/hover card được portal ra `document.body`.
  - Bổ sung hệ thống `[data-glass-popover="true"]` với nền kính mờ đậm sắc nét (`rgba(14, 14, 20, 0.93)` ở Dark / `rgba(248, 251, 255, 0.95)` ở Light, `blur(32px) saturate(195%)`), kèm fallback đặc cho `prefers-reduced-transparency` và `low-power-mode`.
  - Portal `hoveredServerTooltip` ra `document.body` (`z-[9985]`) để thoát khỏi bẫy `backdrop-filter` của `[data-tour="spyjam-rail"]`; bỏ `title` mặc định của OS gây đè khung và đưa gợi ý *"Chuột phải để tắt tiếng / tùy chọn"* vào gọn trong card.
- **Thiết kế lại thanh Server Rail bo tròn (`spyjam-rail`)**:
  - Chuyển từ khung chữ nhật vuông sát mép sang dock nổi bo góc `rounded-2xl` (`w-14 ml-2 mr-2 mb-[68px] border`), bổ sung ánh viền specular ở chế độ Liquid Glass.
  - Đồng bộ bán kính góc trên trái của cột kênh `[data-tour="spyjam-channels"]` lên `md:rounded-tl-2xl` và căn thẳng mép trái thanh hồ sơ nổi (`-left-[64px]`) với thanh server.

### 2. Spytify Artist — Đồng bộ chi tiết Album & Fix Footer
- **Đồng bộ 1:1 với layout `AlbumsView` (Album của tôi)**:
  - Khung card sử dụng `overflow-visible` để hiệu ứng 3 lớp bìa nghiêng + đĩa than xoay khi hover không bị cắt; nền ambient blur phủ trọn chiều cao phần Hero loại bỏ đường gãy ngang giữa card.
  - Đồng bộ thanh điều khiển (Play/Pause `w-12 sm:w-14`, Shuffle, các nút tròn `w-9 h-9`, ô `Tìm trong album...`), badge đếm `CheckCircle2` và đồng bộ trạng thái đang phát từ trình phát nhạc.
  - Đồng bộ bảng bài hát không đường kẻ giữa các hàng (`border-b` chỉ ở hàng tiêu đề `#`, `TIÊU ĐỀ`, `NGUỒN`, trạng thái, `<Clock3 />`), ảnh thumbnail `w-10 h-10 rounded-md` tự fallback sang bìa album / icon `<Music />` (không còn ô đen trống), cột `NGUỒN` (`Spytify`) + huy hiệu `✓ LOSSLESS`, và cụm action chỉ hiện khi hover.
- **Xóa triệt để khoảng trống dư ở footer**:
  - Loại bỏ container cuộn lồng `h-full overflow-y-auto` trong `MusicCatalogView` (nguyên nhân khiến `100% + AudioVisualizer` tạo khoảng cuộn trống ở đáy các album ngắn), dùng `flex-1 w-full pb-0 select-none` giống `AlbumsView` và tắt khoảng cách `space-y-*` ảo khi đang mở chi tiết album.
- **Tự động cắt viền đen/nâu đóng khung trên ảnh bìa vuông**:
  - Nâng cấp `applyCoverAutoZoom` (`src/utils/trackUtils.ts`) để đo và phóng to gọn các viền tối đóng khung sẵn trên ảnh vuông (có cache theo URL và CORS probe an toàn).

### 3. Màn hình Loading đồng bộ 6 Theme
- **Fix `SpyJamLoadingScreen` bỏ qua theme Giáng sinh**:
  - Sửa thứ tự phân nhánh trong `resolveSplashPalette` (`src/components/SplashScreen.tsx`) để cả Spy Jam và Spytify Artist hiển thị đúng nền Giáng sinh Tối (`#06110d`), Giáng sinh Sáng (`#edf2f8`) cùng hiệu ứng hạt sáng `ChristmasAmbientParticles`.
  - Đồng bộ nền Light Dossier (`#ece9e2`, chữ `#1f242d`) và Obsidian Dark (`#09090d`).
  - Nền tile của `SpytifyBrandLogo` (`src/components/Icons.tsx`) tự phối màu theo `seasonalTheme` (`#0d2219` / `#e2ebf4` cho Giáng sinh).
  - Truyền đủ `seasonalTheme` và `liquidGlass` vào loader nội bộ của `MusicCatalogView`, đồng thời bổ sung pre-paint CSS cho `html.liquid-glass` và `html.liquid-glass.light-mode` trong `index.html`.

### 4. AudioVisualizer HiDPI & 3 Kiểu Sóng Mới
- **Siêu nét trên mọi màn hình**: Nâng `dpr` canvas lên `Math.max(2, Math.min(window.devicePixelRatio || 1, 3))` (tối thiểu 2× supersampling, 3× trên màn hình Retina/DPI cao) ở kích thước `224×28`.
- **3 kiểu hiển thị bấm trực tiếp để chuyển** (lưu trong `localStorage.spytify_visualizer_style`):
  1. **Thanh Spectrum (`bars`, mặc định)**: 36 cột bo tròn đối xứng theo đường cong chuông + chấm đỉnh `peak-hold` + nhịp thở mượt khi tạm dừng.
  2. **LED Ma trận (`dots`)**: Ma trận micro-LED `32×7` đối xứng với đèn nền dịu và điểm đỉnh nổi.
  3. **Sóng Ribbon (`ribbon`)**: Sóng hài đôi vẽ bằng đường cong Bezier `quadraticCurveTo` mượt, loại bỏ `shadowBlur` gây nhòe.

---

## English Summary

**Spytify v1.5.8** refines the **Liquid Glass** experience, aligns **Spytify Artist** album details with **My Albums**, unifies **loading screens** across all 6 themes, and introduces an ultra-sharp **HiDPI AudioVisualizer** with 3 selectable styles:
- **Liquid Glass Spy Jam Popovers & Floating Server Rail**: Scoped `.spyjam-font` transparency to `[data-tour="spyjam-root"]`, added high-legibility frosted `[data-glass-popover="true"]` surfaces, portaled `hoveredServerTooltip` out of the rail blur trap, removed native tooltip overlap, and redesigned `[data-tour="spyjam-rail"]` as a rounded floating dock (`rounded-2xl`) aligned with the channel drawer and user dock.
- **Spytify Artist Album Sync & Footer Fix**: Matched `AlbumsView` hero (`overflow-visible`, seamless ambient backdrop, spinning vinyl peek), action bar, borderless track table (`#`, equalizer, cover fallback, `NGUỒN`, `✓ LOSSLESS`, `<Clock3 />`, hover actions), CORS-safe baked-bar cover auto-zoom, and removed nested `h-full overflow-y-auto` scroll trap eliminating bottom whitespace.
- **6-Theme Loading Consistency**: Fixed `SpyJamLoadingScreen` ignoring Christmas Dark/Light and Light Dossier ivory palettes, tinted `SpytifyBrandLogo` for Christmas, wired `liquidGlass` + `seasonalTheme` into `MusicCatalogView`, and added `html.liquid-glass` pre-paint styles in `index.html`.
- **HiDPI Studio Visualizer**: 2×–3× canvas supersampling with click-to-cycle **Spectrum Pill Bars**, **LED Matrix**, and **Smooth Bezier Ribbon** modes.
