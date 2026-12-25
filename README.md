<div align="center">

# Spytify

**Nghe nhạc, gọi thoại, xem chung trong một app.**

Nhạc trên máy, YouTube, SoundCloud và Audius nằm chung một hàng chờ. Muốn có bạn nghe cùng thì mở Spy Jam.

[Trang web](https://www.spytify.stream) · [Tải về](https://github.com/anhdangtutien/Spytify/releases/latest) · [English](#english)

<img src="docs/images/trang-chu.webp" alt="Trang chủ Spytify, nền đen" width="100%">

</div>

> **Tình trạng:** `main` là bản mới 0.0.1 beta, viết bằng Flutter và Rust, đang hoàn thiện và chưa phát hành. Bản tải được ở trang Releases hiện là 1.5.9, giao diện khác với ảnh bên dưới.

Ảnh trong trang này là giao diện thật của app bản mới, hiển thị với dữ liệu mẫu.

## Có gì trong app

### Tìm một lần, ra mọi nguồn

Kết quả từ YouTube, SoundCloud, Audius và nhạc trên máy hiện chung một danh sách. Dán link vào ô tìm kiếm cũng được.

<img src="docs/images/tim-kiem.webp" alt="Kết quả tìm kiếm từ nhiều nguồn" width="100%">

### Kho nhạc của bạn

Bài yêu thích, album tự tạo, nhạc trên máy và bài vừa nghe ở cùng một chỗ. Có thể nhập playlist từ link và tải bài về nghe khi không có mạng.

<img src="docs/images/kho-nhac.webp" alt="Kho nhạc với danh sách bài hát yêu thích" width="100%">

### Karaoke

Lời chạy theo bài, có nút hạ giọng ca sĩ và chỉnh lời sớm hay trễ.

<img src="docs/images/karaoke.webp" alt="Màn hình karaoke" width="100%">

### Spy Jam: nghe và xem cùng bạn bè

Máy chủ có kênh chat và phòng nghe. Trong phòng, cả nhóm nghe cùng bài hoặc xem cùng một video.

<table>
  <tr>
    <td width="50%"><img src="docs/images/spy-jam.webp" alt="Kênh chat trong Spy Jam"></td>
    <td width="50%"><img src="docs/images/phong-nghe.webp" alt="Phòng nghe nhạc chung"></td>
  </tr>
  <tr>
    <td align="center">Kênh chat</td>
    <td align="center">Phòng nghe</td>
  </tr>
  <tr>
    <td><img src="docs/images/xem-chung.webp" alt="Xem chung video trong phòng"></td>
    <td><img src="docs/images/chinh-am.webp" alt="Bảng chỉnh âm và hẹn giờ"></td>
  </tr>
  <tr>
    <td align="center">Xem chung video</td>
    <td align="center">Chỉnh âm 10 dải, chuyển bài mượt, hẹn giờ tắt</td>
  </tr>
</table>

### Nền đen, nền trắng, màu tự chọn

<img src="docs/images/trang-chu-sang.webp" alt="Trang chủ Spytify, nền trắng" width="100%">

### Trên màn hình điện thoại

<p align="center">
  <img src="docs/images/dien-thoai-trang-chu.webp" alt="Trang chủ trên điện thoại" width="30%">
  <img src="docs/images/dien-thoai-karaoke.webp" alt="Karaoke trên điện thoại" width="30%">
  <img src="docs/images/dien-thoai-phong-nghe.webp" alt="Phòng nghe trên điện thoại" width="30%">
</p>

## Tải về

| Máy | Bản 1.5.9 | Bản mới 0.0.1 beta |
| --- | --- | --- |
| Windows | [Có](https://github.com/anhdangtutien/Spytify/releases/latest) | Đang build thử |
| macOS, Linux | [Có](https://github.com/anhdangtutien/Spytify/releases/latest) | Chưa có |
| iPhone | Không | Đang thử file IPA chưa ký |
| Android | Không | Chưa có |

## Cấu trúc thư mục

| Thư mục | Nội dung |
| --- | --- |
| `app/` | App mới bằng Flutter |
| `core/` | Lõi Rust: phát nhạc, tìm nguồn, tải nhạc, bảo mật |
| `website/` | Trang spytify.stream, Spy Jam Web và API, chạy trên Vercel |
| `website-next/` | Bản sao của trang giới thiệu mới |
| `supabase/` | Cấu trúc và quy tắc bảo mật của cơ sở dữ liệu |
| `legacy/` | Mã nguồn bản 1.5.9 (React và Tauri) |
| `docs/` | Nhật ký thay đổi, ghi chú kỹ thuật và ảnh |

## Chạy từ mã nguồn (Windows)

Cần Flutter 3.50.3, Rust bản stable và Visual Studio với gói "Desktop development with C++".

```powershell
cd app
flutter pub get
flutter run -d windows
```

Bản phát hành:

```powershell
flutter build windows --release
```

Lõi Rust được build kèm, không cần chạy riêng. Kiểm tra trước khi đẩy code:

```powershell
cd app; flutter analyze; flutter test
cd ../core; cargo test --locked
```

GitHub tự build bản Windows khi `app/` hoặc `core/` trên `main` thay đổi. Bản iPhone chỉ build khi bấm chạy [workflow iOS](.github/workflows/build-ios.yml) trong tab Actions.

Lịch sử bản cũ: [1.5.9](docs/CHANGELOG-v1.5.9.md), [1.5.8](docs/CHANGELOG-v1.5.8.md).

<a id="english"></a>
## English

Spytify plays local files, YouTube, SoundCloud and Audius in one queue. It also has karaoke, a 10-band equalizer and Spy Jam, where friends chat, talk, listen and watch together.

The `main` branch holds the new 0.0.1 beta, built with Flutter (`app/`) and Rust (`core/`). It is not released yet. The download on the Releases page is still 1.5.9, whose source is in `legacy/`. Screenshots show the new app's real interface with sample data.

## Bản quyền

© 2026 anhdangtutien. Giữ mọi quyền, xem [LICENSE](LICENSE).
