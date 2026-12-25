<div align="center">

# Spytify

**Play music, talk and watch together in one app.**

Local files, YouTube, SoundCloud and Audius share a single queue. Open Spy Jam when you want friends to listen along.

[Website](https://www.spytify.stream) · [Download](https://github.com/anhdangtutien/Spytify/releases/latest) · [Tiếng Việt](README.vi.md)

<img src="docs/images/home-en.webp" alt="Spytify home screen in English, light theme" width="100%">

</div>

> **Status:** `main` holds the new 0.0.1 beta, written in Flutter and Rust. It is still in progress and not released yet. The version on the Releases page is 1.5.9, which looks different from the screenshots below.

Screenshots show the new app's real interface with sample data. The app is available in English and Vietnamese; most screenshots below use Vietnamese.

## What's inside

### Search once, find it everywhere

Results from YouTube, SoundCloud, Audius and your own files appear in one list. You can also paste a link into the search box.

<img src="docs/images/tim-kiem.webp" alt="Search results from several sources" width="100%">

### Your library

Liked songs, your own albums, local files and recently played tracks live in one place. You can import a playlist from a link and download songs to play offline.

<img src="docs/images/kho-nhac.webp" alt="Library showing liked songs" width="100%">

### Karaoke

Lyrics follow the song. You can lower the singer's voice and shift the lyrics earlier or later.

<img src="docs/images/karaoke.webp" alt="Karaoke screen" width="100%">

### Spy Jam: listen and watch with friends

Servers have chat channels and listening rooms. In a room, everyone hears the same song or watches the same video.

<table>
  <tr>
    <td width="50%"><img src="docs/images/spy-jam.webp" alt="Chat channel in Spy Jam"></td>
    <td width="50%"><img src="docs/images/phong-nghe.webp" alt="Shared listening room"></td>
  </tr>
  <tr>
    <td align="center">Chat channel</td>
    <td align="center">Listening room</td>
  </tr>
  <tr>
    <td><img src="docs/images/xem-chung.webp" alt="Watching a video together in a room"></td>
    <td><img src="docs/images/chinh-am.webp" alt="Equalizer and sleep timer"></td>
  </tr>
  <tr>
    <td align="center">Watch together</td>
    <td align="center">10-band equalizer, crossfade, sleep timer</td>
  </tr>
</table>

### Dark, light, or your own color

<img src="docs/images/trang-chu.webp" alt="Spytify home screen, dark theme" width="100%">

### On a phone screen

<p align="center">
  <img src="docs/images/dien-thoai-trang-chu.webp" alt="Home on a phone" width="30%">
  <img src="docs/images/dien-thoai-karaoke.webp" alt="Karaoke on a phone" width="30%">
  <img src="docs/images/dien-thoai-phong-nghe.webp" alt="Listening room on a phone" width="30%">
</p>

## Download

| Device | Version 1.5.9 | New 0.0.1 beta |
| --- | --- | --- |
| Windows | [Yes](https://github.com/anhdangtutien/Spytify/releases/latest) | Test builds only |
| macOS, Linux | [Yes](https://github.com/anhdangtutien/Spytify/releases/latest) | Not yet |
| iPhone | No | Testing an unsigned IPA |
| Android | No | Not yet |

## Folders

| Folder | Contents |
| --- | --- |
| `app/` | The new Flutter app |
| `core/` | Rust core: playback, sources, downloads, security |
| `website/` | spytify.stream, Spy Jam Web and the API, hosted on Vercel |
| `website-next/` | A copy of the new landing page |
| `supabase/` | Database schema and security rules |
| `legacy/` | Source of version 1.5.9 (React and Tauri) |
| `docs/` | Changelogs, technical notes and images |

## Run from source (Windows)

You need Flutter 3.50.3, stable Rust, and Visual Studio with "Desktop development with C++".

```powershell
cd app
flutter pub get
flutter run -d windows
```

Release build:

```powershell
flutter build windows --release
```

The Rust core is built along with the app. Before pushing code, run:

```powershell
cd app; flutter analyze; flutter test
cd ../core; cargo test --locked
```

GitHub builds the Windows version when `app/` or `core/` changes on `main`. The iPhone version is built only when you start the [iOS workflow](.github/workflows/build-ios.yml) from the Actions tab.

Older versions: [1.5.9](docs/CHANGELOG-v1.5.9.md), [1.5.8](docs/CHANGELOG-v1.5.8.md).

## License

© 2026 anhdangtutien. All rights reserved. See [LICENSE](LICENSE).
