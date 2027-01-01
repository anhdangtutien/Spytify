Spytify has been rebuilt from the ground up: a new look, a faster core and, for the first time, versions for Android and iPhone.

### New in 0.1.1

- **Vesper remembers you.** Tell Vesper your name and what you like or can't stand, and it keeps that in a notebook stored on your device. You can edit or clear it any time. With Premium, Vesper can also use your listening taste and albums, after asking you first.
- **Casual outfit for Vesper (Premium).** A new hoodie look with its own movements: tap the hat, hair, bag or shoes to see how Vesper reacts.
- **Chibi Vesper.** A small Vesper now lives on My Wave, standing in the corner or inside a card. Pick Mixed, Chibi or Anime in Appearance.
- **Albums in Search.** Search for an artist to see their real albums, singles and EPs, then play, shuffle or save a whole album.
- **Longer albums.** Artist mixes now hold 20 to 25 songs, and Vesper asks how many you want: up to 15 on Free, up to 30 with Premium.
- **👍 👎 for Vesper.** Rate an answer to help Vesper improve. Nothing is sent until you agree.
- **Spy Jam.** You can create up to 2 servers on Free and 5 with Premium. Servers you already have stay.

### New in 0.1.0

- **Lunar New Year themes & redesigned Recap.** Seasonal Lunar New Year light/dark themes with drifting petals, new theme preview art in Appearance, and a refreshed Recap experience.
- **Vesper AI token quota & synced pinned playlists.** Daily AI usage is now counted by real tokens (Free 5,000 / Premium 60,000 tokens/day), and pinned Vesper playlists sync privately across your devices.
- **Smart DJ music-region filter & gift codes.** Filter Smart DJ up-next picks by Auto, V-Pop, US-UK, K-Pop, J-Pop, or C-Pop; redeem Premium gift codes right in Settings → Account & Security; plus in-app network announcements from Spytify Admin.
- **Reliability fixes.** Fixed album sync dropping same-title tracks, removing the currently playing track from Queue stopping playback, and shuffle Next repeating the same track.

### New in 0.0.9

- **Vesper-07 AI music agent (early preview).** New "Ask Vesper" panel on My Wave with interactive backdrop ripples, album pinning to My Wave (tap a pinned card to view all tracks, tap ▶ to play immediately), and a 35s request timeout for AI chat.
- **Song-coloured Liquid Glass & redesigned layouts.** Dynamic background tinted from the playing cover art, single-layer Liquid Glass shader, redesigned Queue ("Your picks" & "Smart DJ") with mouse drag-to-reorder across Queue, albums, and Liked songs, updated Search, Settings, Equalizer, Standby, and multi-artist Mix covers.
- **Mobile Canvas/Karaoke & background audio ducking.** Silent video backdrops in mobile Canvas/Karaoke, a new "Play alongside other apps" toggle with automatic audio ducking on Android/iOS, square lock-screen artwork, Enter-to-search, and Windows minimize-to-taskbar fix.
- **Audio stability & new red-white app icon.** Automatic playback recovery when audio stalls, plus refreshed red-and-white Spytify icons across all five platforms.

### New in 0.0.8

- **Native LiveKit Voice & Camera on iOS & Android.** Voice rooms and private calls on phones now run directly inside the app via native WebRTC (`livekit_client`) with live camera tiles, speaker/mic controls, auto-reconnect, and realtime call-decline sync between PC and mobile (no more switching to an external browser tab).
- **Watch Together cinema HUD & realtime seek sync.** Redesigned Watch Together with a full-bleed video frame and a Liquid Glass floating timeline that auto-hides after 3.5s of inactivity. Seeking, `-10s / +10s`, play/pause, and late-join timestamps sync in real time across everyone in the room.
- **SQLite chat sync & 95% lower bandwidth.** Spy Jam messages are now persisted in Rust SQLite (`spyjam_messages`) with server-first reconciliation and offline fallback. Realtime chat events in voice rooms travel over encrypted LiveKit DataChannel with zero database re-fetching, while private servers/DMs keep message bodies off shared broadcast topics.
- **Mobile Spy Jam & DM redesign.** Mobile servers now show a clean vertical channel & listening-room list with smooth right-to-left slide-in chat and left-to-right back navigation; DM chats expand full-width on both desktop and mobile; friend filter tabs fit cleanly in one row; and mobile voice-room chat no longer jumps when the keyboard opens.
- **Server & Bot upgrades.** Added server-wide auto-delete messages (`Off / 6h / 12h / 24h`), text channel renaming, Rhythm bot retention until the current song finishes when the last listener leaves and rejoins, full 11-prefix support for all music bots, and resilient bot avatar uploads.
- **Spytify Artist Admin moderation.** Admin accounts can now delete tracks/albums, edit track metadata directly, or request content revisions (`changes_requested`) with notes right from Spytify Artist.
- **Full Liquid Glass controls & mobile local folder picker.** Upgraded pill buttons, choice pills, search fields, Volume popover, and Equalizer to Liquid Glass; added native iOS folder import (`UIDocumentPickerViewController`) and Android Scoped Storage fallback; removed unused genre tag clutter and the dead `15 FPS` / visualizer switches; and added a GitHub shortcut in the landing page header.

### New in 0.0.7

- **Standby Lock Screen & upgraded OS Now Playing.** New fullscreen Standby mode using your current app wave background, live clock, active synced lyrics, and the Pinned Player pixel-corner card (swipe up or double-tap to exit), plus upgraded native iOS/Android lock-screen Now Playing metadata and branded fallback artwork.
- **Mobile Spy Jam navigation & friends reliability.** Fixed the root cause of Spy Jam locking mobile tab switching (`_FerrumShell` / `SpyMobileShell` now rebuild directly on controller changes), guaranteed full friends & servers loading without getting stuck on `0`, and made avatars and sender names in Spy Jam chat tappable to open user profiles.
- **Circular Artist results in Search.** Searching for an artist now shows prominent, relevant artists in circular cards (filtering out unrelated reupload channels); tapping an artist opens an aggregated collection of their songs.
- **Cleaner Wave mixes & Karaoke vocal-cut.** Recommended mixes on My Wave no longer mix instrumental versions with lyric versions of the same song; Karaoke auto-switches subsequent songs to instrumental only when vocal removal is turned on inside Karaoke.
- **Two-device liked-songs sync & deleted local fallback.** Unfavoriting on phone now syncs cleanly to PC (with bandwidth-saving sync on app resume instead of resurrecting deleted favorites), and deleted local files automatically fall back to their saved or matched online stream with cover art.
- **Mobile local music picker & Liquid Glass consistency.** Added native iOS audio file import (`UIDocumentPickerViewController`) and Android folder picker (`ACTION_OPEN_DOCUMENT_TREE`), fixed the `• LIVE` player bar layout sticking when returning to a previous song, and unified Liquid Glass styling across Queue, Mix/Playlist dialogs, and mobile member sheets.

### New in 0.0.6

- **Mobile cover art & photo sync.** Uploading album covers now uploads directly to cloud CDN (R2) and syncs across PC and phones, and iPhone now supports the native photo picker (`PHPickerViewController`) for album covers, avatars, banners, server icons, and chat images.
- **Spy Jam mobile stability.** Fixed mobile navigation getting locked after Spy Jam loads by deduplicating server keys, using delayed long-press drag for server reordering, keeping Spy Jam mounted offstage on mobile, and adding keyboard-dismiss gestures.
- **Force Repair & Reinstall.** Clicking **Repair and reinstall** in Settings now forces downloading and reinstalling the latest installer on Windows and Android even when on the same version.

### New in 0.0.5

- **Liquid Glass theme & shader.** A brand-new **Liquid Glass** theme with a GLSL refraction shader, MeeTune-style spring sliding navigation (with finger drag-scrubbing on mobile), and translucent Liquid Glass styling across popups and dropdown menus.
- **Redesigned Home covers & Trending ranks.** Trending now cards show `#1`, `#2`, `#3`… rank badges; Today's Music Profile gets a new Vinyl Spine sleeve design; and Mixes from several artists gets an editorial split-collage poster with overlapping artist avatars.
- **Library order unified.** Library now opens on **Albums** first, followed by **Liked songs → Local music → Recently played** on both desktop and mobile, with automatic silent cloud sync for liked songs.
- **Smarter offline downloads.** Unified `Artist - Title` filenames, automatic real cover art sidecars (`.jpg`), and a **Skip songs already on this device** option to prevent duplicate downloads.
- **Mainstream genre discovery.** Genre tiles in Search now return popular mainstream hits.
- **Spy Jam & Mobile fixes.** Fixed mobile-to-PC private calling and hangup (with in-tab Leave button and mobile browser resilience), left-aligned mobile member lists, fixed occasional tab-switch locks, defaulted Spy Jam startup to **Friends**, moved community join-request approvals directly into each server with numeric badges on server icons, preloaded recent private DMs for instant open, fixed official/community server avatars and Home friends-listening avatars, and added a pixel-dot loading loop while Spy Jam & DMs load.
- **Smoother mobile audio playback.** Decoupled audio decoding onto a dedicated background thread with a ~2s PCM buffer, optimized real-time spectrum DSP, and increased iOS CoreAudio IO buffer headroom to eliminate crackling and stuttering on phones, Bluetooth headphones, and lock-screen playback.
- **Desktop polish.** Fixed the desktop splash pixel-gathering animation so it plays in full on fast SSDs, added a Settings toggle to control pausing background UI processes when unfocused, and showed real profile avatars on mobile.

### New in 0.0.4

- **Favorites follow your account.** Liked songs are now separated by account, so people sharing a computer no longer mix up their favorites.
- **Real device info.** Settings now shows your actual operating system, CPU and RAM, with a copy button for bug reports.
- **Google sign-in & voice calls on iPhone.** Sign in with Google directly inside the iOS app, and join Spy Jam voice rooms or private calls on iPhone and Android via the browser voice tab.
- **Phone remote & Windows firewall.** Spytify detects when Windows Firewall blocks your phone and offers an in-app button to allow it; iPhone automatically rediscovers your PC once local network permission is granted.
- **Redesigned Queue & Mix/Fresh.** Queue now opens centered from the top bar next to Remote (with a large Up Next cover panel on desktop and a clean sheet on mobile), plus a single 3-mode switch (**Order → Fresh → Mix**) that blends mainstream hits matching your music taste.
- **Mobile Equalizer.** Open the 10-band EQ and sound effects directly from the mobile mini player.
- **Background album downloads.** Closing the download modal keeps downloading in the background, with per-track loading spinners in the album view and Rust-backed queue state.
- **Spy Jam improvements.** Non-friend DMs are persisted in Rust SQLite and only bump to the top when messaging (not when just viewing), call logs render as clean cards, private calls stop ringing immediately when answered, unread messages show a numeric badge with a chime, strangers are hidden from username search, private calls require being friends, and a new Settings toggle blocks messages & calls from strangers.
- **Admin Artist Review & polish.** Admin accounts can review Artist applications and pending tracks directly inside Spytify Artist; duplicate YouTube artist channels are merged on Home; saved accounts display their real avatars.

### New in 0.0.3

- **Everyone should update.** 0.0.3 and older versions can't call each other or see each other online.
- **Security.** Google sign-in now asks for your 6-digit code if two-factor authentication is on, and you turn it on by scanning a QR code. Calls, messages and online status are better protected, and sign-in data is encrypted on Linux and Android.
- **Albums follow your account.** You only see your own albums, and they appear when you sign in on another computer.
- **Tray menu.** On Windows, the system tray menu is redesigned with the current song, playback buttons, volume, the pinned player and the sleep timer.
- **Queue.** It opens from a faint button floating at the middle of the left side, and has a new Spytify filter.
- **Sound.** The speed slider, Preamp and 3D audio now change the music itself, and the equalizer is remembered when you reopen the app.
- **SoundCloud.** Songs play and download again.
- **Weak network.** If the connection drops in the middle of a song, Spytify reconnects and continues from the same spot.
- **Downloads.** Downloaded songs show a tick instead of the download button, and the download window can also save the instrumental version.
- **Discord.** The song you're playing shows on Discord again and follows when the song changes or you seek.
- **Your data.** Listening history, albums and settings are stored more safely, so closing the app in the middle of a save no longer damages them. Your data is brought over the first time you open the app.
- **Captions.** The CC button in the video window shows YouTube's own captions, and tells you when a video has none.
- **Pictures.** Images over 1.5 MB, animated GIFs included, are shrunk when you upload them. If an upload fails, the app says why.
- **Listening rooms.** The room list shows who is inside, and owners and Mods can rename a room from its three-dot menu. Turning your microphone back on now works after it failed once, and the room tells you when it can't open it.
- **Music bots.** A bot plays the same song at the same moment for everyone in the room, once they all have this version. A server can have up to 10 bots, each with its own command character.
- **Communities.** The tab loads its list again.
- **Keyboard.** Space only plays or pauses while you watch a video or sing karaoke.

### New in 0.0.2

- **My Wave.** The home page has a new name and eight background waves that unlock as you listen. Click the wave to switch.
- **Video.** Full-window theatre with a hidden song list, a new small video window, and a pinned player with pixels in the cover's colors.
- **Player bar.** Add to album and download sit next to the heart.
- **Albums.** Pick a cover and search for songs while creating an album. Import playlists and albums by link from YouTube Music, SoundCloud, Spotify, Deezer and Audius.
- **Playback.** Smoother crossfade between songs, and YouTube songs start without waiting for the full download.
- **Trending.** Each category now shows only songs of that genre.
- **Spytify Artist.** The page has been redesigned.
- **Spy Jam.** Every voice room has its own chat, servers can have several music bots, and channels and rooms can be deleted. Messages no longer vanish after sending, and a new menu lets you reply, copy, pin, edit or delete them.
- **Karaoke.** Download the instrumental version of a song and sing offline.
- **Recap.** A new look back at your listening, shown once after an update and always available in Settings.
- **Guided tour.** Five short stops where you press the real buttons. You can replay any of them.
- **Logo.** The logo in the app has its pixel tail again.

### What's new since 1.5.9

- **New design.** Black or white, with your own accent color, glass panels, a moving pixel wave and three icon sets. The interface is in English or Vietnamese.
- **Home and search.** Trending songs by genre, what plays next, and search across YouTube, SoundCloud and Audius.
- **Playback.** If a song can't be played, Spytify looks for the same song on another source.
- **Karaoke.** Large synced lyrics, better lyrics matching, and "Remove vocals" looks for an instrumental version first.
- **Spy Jam.** New voice rooms, private messages with auto-delete, a list of communities you can ask to join, and one window for adding channels and rooms.
- **Phone remote.** Control the computer from your phone on the same Wi-Fi.

### Good to know

- On Windows, your 1.5.9 library is brought over the first time you open the app.
- On macOS and Linux, voice rooms, radio and video open in a browser tab.
- This is a beta. "Listen together" links, giving Mod rights and handing over a community from 1.5.9 are not back yet.

### Download

- **Windows:** download `Spytify_*_x64-setup.exe` and run it.
- **macOS:** open `Spytify_*_universal.dmg` and drag Spytify to Applications. The first time, macOS blocks it: allow it in System Settings, Privacy & Security, Open Anyway.
- **Linux:** install `Spytify_*_amd64.deb`, or unpack the `portable.tar.gz` and run `Spytify.sh`.
- **Android (test version):** download `Spytify_*_android.apk` on the phone, open it and allow installing from this source.
- **iPhone (test version):** see [how to install it](https://www.spytify.stream/#cai-dien-thoai).

The phone versions have not been tested on real phones yet, and voice rooms are not available on them.

---

### Tiếng Việt

Spytify được làm lại từ đầu: giao diện mới, lõi nhanh hơn, và lần đầu có bản cho Android và iPhone.

**Mới trong bản 0.1.1**

- **Vesper nhớ bạn.** Nói cho Vesper biết tên, thứ bạn thích và không thích, Vesper sẽ ghi vào sổ nhớ nằm trên máy bạn. Bạn sửa hoặc xóa sổ lúc nào cũng được. Với Premium, Vesper còn dựa vào gu nhạc và album của bạn, sau khi hỏi bạn trước.
- **Trang phục thường ngày của Vesper (Premium).** Áo hoodie mới với bộ động tác riêng: chạm vào mũ, tóc, túi hoặc giày để xem Vesper phản ứng.
- **Vesper chibi.** Vesper nhỏ nhắn có mặt trên Sóng, đứng ở góc màn hình hoặc nằm trong một thẻ. Chọn Kết hợp, Chibi hoặc Anime trong phần Giao diện.
- **Tìm album.** Tìm tên nghệ sĩ là thấy album, đĩa đơn và EP thật của họ, rồi phát, trộn hoặc lưu cả album.
- **Album dài hơn.** Mix nghệ sĩ giờ có 20 đến 25 bài, và Vesper hỏi bạn muốn bao nhiêu bài: tối đa 15 bài với Free, 30 bài với Premium.
- **👍 👎 cho Vesper.** Chấm câu trả lời để Vesper tốt hơn. Chưa có gì được gửi đi khi bạn chưa đồng ý.
- **Spy Jam.** Mỗi người tạo được tối đa 2 máy chủ với Free và 5 với Premium. Máy chủ đang có vẫn giữ nguyên.

**Mới trong bản 0.1.0**

- **Theme Tết & Recap mới.** Giao diện Tết sáng/tối theo mùa kèm hiệu ứng hoa rơi, thẻ chọn giao diện mới và trải nghiệm Recap được làm lại.
- **Hạn mức AI Vesper theo token & đồng bộ playlist ghim.** Hạn mức AI tính theo token thực tế (Free 5.000 / Premium 60.000 token mỗi ngày), và playlist ghim từ Vesper tự đồng bộ riêng tư giữa các thiết bị.
- **Smart DJ lọc dòng nhạc & nhập Giftcode.** Chọn nhạc tiếp theo trong Smart DJ theo Tự động, V-Pop, US-UK, K-Pop, J-Pop hoặc C-Pop; nhập mã Giftcode Premium ngay trong Cài đặt → Tài khoản & bảo mật; bổ sung thông báo mạng trực tiếp từ Spytify Admin.
- **Sửa lỗi phát nhạc & đồng bộ.** Sửa lỗi đồng bộ album làm mất bài trùng tên, xóa bài đang phát khỏi hàng chờ làm nhạc dừng và bấm Bài tiếp khi trộn bài bị lặp lại bài cũ.

**Mới trong bản 0.0.9**

- **Đặc vụ âm nhạc AI Vesper-07 (bản thử nghiệm).** Khung "Hỏi Vesper" mới ở My Wave với nền tỏa sóng khi chạm, ghim album Vesper lên My Wave (bấm vào thẻ để xem đầy đủ danh sách bài, bấm ▶ để phát ngay) và tăng thời gian chờ trò chuyện AI lên 35 giây.
- **Liquid Glass theo màu bìa nhạc & giao diện mới.** Nền kính một lớp tự lấy tông màu từ bài đang phát; hàng chờ mới chia "Bạn chọn" và "Smart DJ" hỗ trợ giữ chuột kéo đổi thứ tự trong hàng chờ, album và Bài hát yêu thích; làm mới các màn Tìm kiếm, Cài đặt, Equalizer, Màn hình chờ và bìa Mix nhiều nghệ sĩ.
- **Canvas/Karaoke trên điện thoại & tự hạ nhỏ nhạc.** Nền video không tiếng cho Canvas/Karaoke trên di động, công tắc "Phát nhạc cùng ứng dụng khác" kèm tự hạ nhỏ nhạc khi app khác phát tiếng trên Android/iOS, bìa vuông màn hình khóa, nhấn Enter ra kết quả tìm kiếm và sửa nút `-` thu xuống thanh tác vụ Windows.
- **Phát nhạc ổn định hơn & logo đỏ trắng mới.** Tự mở lại luồng âm thanh khi bị đứng tiếng, cùng bộ biểu tượng Spytify đỏ trắng mới cho cả năm nền tảng.

**Mới trong bản 0.0.6**

- **Đồng bộ ảnh bìa từ điện thoại & chọn ảnh trên iPhone.** Tải ảnh bìa album từ điện thoại/PC nay tự đẩy lên cloud CDN (R2) để đồng bộ đầy đủ giữa mọi thiết bị, đồng thời bổ sung trình chọn ảnh gốc trên iPhone (`PHPickerViewController`) cho ảnh bìa album, avatar, banner, icon server và ảnh chat.
- **Ổn định điều hướng Spy Jam trên điện thoại.** Sửa lỗi kẹt thanh menu dưới sau khi tải xong Spy Jam (lọc trùng server, nhấn giữ mới kéo sắp xếp, giữ Spy Jam ở chế độ `Offstage` giống Desktop và hạ bàn phím khi chạm ngoài/kéo chat).
- **Ép cài lại khi bấm Sửa và cài lại.** Nút **Sửa và cài lại** trong Cài đặt nay ép tải lại bộ cài mới nhất và cài đè ngay trên Windows & Android kể cả khi đang ở cùng phiên bản.

**Mới trong bản 0.0.5**

- **Theme Liquid Glass & Shader khúc xạ.** Thêm giao diện **Liquid Glass** riêng kèm GLSL Fragment Shader khúc xạ ánh sáng, thanh điều hướng trượt vật lý lò xo kiểu MeeTune (hỗ trợ kéo ngón tay trực tiếp trên mobile) và áp dụng kính lỏng cho toàn bộ popup/menu.
- **Bìa Trang chủ mới & bảng xếp hạng Đang thịnh hành.** Thêm huy hiệu xếp hạng `#1`, `#2`, `#3`… cho Đang thịnh hành; khung bìa gáy đĩa than (`SPYTIFY · 01`) cho Hồ sơ nhạc hôm nay; và bìa tạp chí bất đối xứng kèm cụm avatar chồng tròn cho Mix nhiều nghệ sĩ.
- **Đồng nhất thứ tự Kho nhạc.** Kho nhạc giờ mở mặc định ở **Album**, tiếp theo là **Bài hát yêu thích → Nhạc trên máy → Nghe gần đây** trên cả Desktop lẫn Mobile, kèm tự động đồng bộ ngầm bài yêu thích lên Cloud.
- **Tải nhạc thông minh hơn.** Chuẩn hóa tên file `Artist - Title`, tự lưu ảnh bìa thật `.jpg` đi kèm và thêm tùy chọn **Chặn tải trùng bài đã có trên máy**.
- **Gợi ý tìm kiếm nhạc mainstream.** Các ô thể loại trong Tìm kiếm trả về bài hit phổ biến hơn.
- **Sửa lỗi Spy Jam & Mobile.** Sửa lỗi gọi riêng giữa Mobile–PC và lỗi không ngắt cuộc gọi được (thêm nút ngắt ngay trên tab trình duyệt), căn trái danh sách thành viên trên mobile, sửa lỗi kẹt chuyển tab ở Spy Jam, mở Spy Jam mặc định vào **Bạn bè**, chuyển duyệt yêu cầu xin vào cộng đồng vào chính từng server kèm badge số tin nhắn & số yêu cầu trên icon server, tải sẵn tin nhắn private để mở lên là hiện ngay, sửa ảnh đại diện server cộng đồng & bạn bè đang nghe ở Home, và thêm hiệu ứng vòng lặp hạt pixel khi tải Spy Jam.
- **Âm thanh Mobile mượt hơn, hết rè & khựng.** Tách luồng giải mã nhạc ra nền kèm bộ đệm ~2 giây PCM, tối ưu bộ tính spectrum trên luồng âm thanh và tăng buffer CoreAudio cho iOS giúp nghe nhạc trên điện thoại, tai nghe Bluetooth và khi khóa màn hình không còn bị rè hay khựng.
- **Hoàn thiện Desktop & Mobile.** Sửa màn hình mở app tụ hạt pixel chạy trọn vẹn trên PC SSD nhanh, thêm tùy chọn tắt/bật dừng tiến trình khi chạy nền trong Cài đặt, và hiển thị avatar thật trên nút hồ sơ Mobile.

**Mới trong bản 0.0.4**

- **Bài yêu thích đi theo tài khoản.** Bài yêu thích giờ cũng đi theo tài khoản, không còn lẫn giữa các người dùng chung máy.
- **Thông tin máy thật.** Thông tin máy trong Cài đặt giờ hiện đúng phiên bản hệ điều hành, chip và RAM, và sao chép được để gửi kèm khi báo lỗi.
- **Đăng nhập Google & Đàm thoại trên iPhone.** Mở trang đăng nhập Google trực tiếp ngay trong ứng dụng iOS, và hỗ trợ tham gia phòng thoại / gọi riêng Spy Jam trên iPhone & Android qua tab trình duyệt.
- **Điều khiển từ xa & Tường lửa Windows.** App tự phát hiện khi tường lửa Windows chặn điện thoại và có nút cho phép ngay trong app; iPhone tự tìm lại máy tính sau khi cấp quyền mạng cục bộ.
- **Hàng chờ mới & chế độ Mix / Fresh.** Nút Hàng chờ đặt cạnh Remote mở popup căn giữa (có cột ảnh bìa Bài tiếp theo trên Desktop và bottom sheet trên Mobile), kèm 1 nút chuyển vòng 3 chế độ (**Tuần tự → Fresh → Mix**) tự trộn bài mainstream cùng gu âm nhạc của bạn.
- **Equalizer trên điện thoại.** Mở trực tiếp bộ chỉnh âm EQ 10 dải ngay từ thanh phát nhạc thu gọn trên mobile.
- **Tải album dưới nền có vòng tròn tiến độ.** Nút X đóng được cửa sổ tải album để nhạc tải tiếp dưới nền, hiện vòng tròn xoay đúng bài đang tải trong album và quản lý hàng đợi bằng lõi Rust.
- **Nâng cấp Spy Jam.** Lưu đoạn chat với người chưa kết bạn vào SQLite Rust và chỉ đẩy lên đầu khi nhắn tin, hiển thị thẻ lịch sử cuộc gọi gọn gàng, tự dừng chuông khi bên kia bắt máy, hiện badge số + âm báo tin nhắn mới, ẩn danh sách người lạ khi tìm username, chỉ cho phép gọi riêng khi đã kết bạn và thêm cài đặt chặn tin nhắn & cuộc gọi từ người lạ.
- **Duyệt Artist (Admin) & hoàn thiện.** Tài khoản admin có bảng duyệt hồ sơ nghệ sĩ và bài hát chờ duyệt ngay trong Spytify Artist; gộp nghệ sĩ trùng tên trên Trang chủ; hiện avatar thật ở danh sách Tài khoản trên máy.

**Mới trong bản 0.0.3**

- **Mọi người nên cập nhật.** Bản 0.0.3 và các bản cũ hơn không gọi được cho nhau và không thấy nhau trực tuyến.
- **Bảo mật.** Đăng nhập bằng Google sẽ hỏi mã 6 số nếu bạn đã bật xác thực hai lớp, và bật lớp này bằng cách quét mã QR. Cuộc gọi, tin nhắn và trạng thái trực tuyến được bảo vệ tốt hơn, dữ liệu đăng nhập trên Linux và Android được mã hóa.
- **Album theo tài khoản.** Mỗi người chỉ thấy album của mình, và đăng nhập ở máy khác thì album tự hiện ra.
- **Menu khay hệ thống.** Trên Windows, menu được thiết kế lại, có bài đang phát, nút điều khiển, âm lượng, trình phát ghim và hẹn giờ tắt nhạc.
- **Hàng chờ.** Mở từ nút mờ nổi ở giữa bên trái, có thêm bộ lọc Spytify.
- **Âm thanh.** Thanh tốc độ, Preamp và âm thanh 3D giờ tác động thật lên nhạc, và EQ được nhớ khi mở lại app.
- **SoundCloud.** Bài hát phát và tải về được trở lại.
- **Mạng yếu.** Đứt mạng giữa bài thì Spytify nối lại và phát tiếp đúng chỗ đó.
- **Tải xuống.** Bài đã tải hiện dấu tích thay cho nút tải, và hộp tải xuống có ô chọn tải thêm bản không lời.
- **Discord.** Bài đang nghe lại hiện trên Discord, đổi theo khi chuyển bài hoặc tua.
- **Dữ liệu của bạn.** Lịch sử nghe, album và cài đặt được lưu an toàn hơn, tắt app đúng lúc đang lưu cũng không hỏng. Dữ liệu cũ được chuyển sang khi mở app lần đầu.
- **Phụ đề.** Nút CC trong cửa sổ video hiện phụ đề thật của YouTube, và báo rõ khi video không có phụ đề.
- **Hình ảnh.** Ảnh nặng hơn 1,5 MB, kể cả GIF động, được tự thu nhỏ khi tải lên. Khi không tải được, app nói rõ lý do.
- **Phòng nghe.** Danh sách phòng hiện ảnh đại diện của người đang ở trong, chủ máy chủ và Mod đổi được tên phòng từ nút ba chấm. Bật lại micro sau một lần lỗi đã có tiếng, và phòng báo rõ khi không mở được micro.
- **Bot nhạc.** Bot phát cùng bài, cùng đoạn cho cả phòng khi mọi người đều dùng bản này. Mỗi máy chủ có tối đa 10 bot, mỗi bot một ký tự gọi riêng.
- **Cộng đồng.** Tab đã hiện lại danh sách.
- **Bàn phím.** Phím Space chỉ phát hoặc dừng nhạc khi đang xem video hoặc hát Karaoke.

**Mới trong bản 0.0.2**

- **Sóng.** Trang chủ có tên mới và tám kiểu sóng nền mở dần theo giờ nghe. Bấm vào sóng để đổi kiểu.
- **Video.** Rạp hát chiếm trọn cửa sổ với danh sách bài ẩn sẵn, cửa sổ video nhỏ kiểu mới, và trình phát ghim có hạt pixel theo màu ảnh bìa.
- **Thanh phát.** Thêm vào album và tải xuống nằm cạnh nút tim.
- **Album.** Chọn ảnh bìa và tìm bài ngay khi tạo album. Nhập playlist và album bằng link từ YouTube Music, SoundCloud, Spotify, Deezer và Audius.
- **Phát nhạc.** Chuyển bài mượt hơn, bài YouTube phát ngay mà không chờ tải hết.
- **Đang thịnh hành.** Mỗi mục chỉ hiện bài đúng thể loại.
- **Spytify Artist.** Trang được thiết kế lại.
- **Spy Jam.** Mỗi phòng thoại có khung chat riêng, máy chủ có được nhiều bot nhạc, xóa được kênh và phòng. Tin nhắn vừa gửi không còn biến mất, và có menu để trả lời, sao chép, ghim, sửa hoặc xóa.
- **Karaoke.** Tải bản không lời của bài hát để hát cả khi mất mạng.
- **Recap.** Màn nhìn lại nhạc bạn đã nghe được làm mới, hiện một lần sau khi cập nhật và mở lại được trong Cài đặt.
- **Hướng dẫn.** Năm chặng ngắn, bấm thật trên các nút của app, xem lại được từng chặng.
- **Logo.** Logo trong app có lại đuôi tan thành pixel.

**Có gì mới so với 1.5.9**

- **Giao diện mới.** Nền đen hoặc trắng, tự chọn màu nhấn, tấm kính, sóng pixel chuyển động và ba bộ icon. Có tiếng Anh và tiếng Việt.
- **Trang chủ và tìm kiếm.** Nhạc thịnh hành theo thể loại, bài tiếp theo, tìm trên YouTube, SoundCloud và Audius.
- **Phát nhạc.** Bài nào không phát được thì Spytify tìm chính bài đó ở nguồn khác.
- **Karaoke.** Lời đồng bộ cỡ lớn, tìm lời chính xác hơn, và "Tách giọng ca sĩ" tìm bản không lời trước.
- **Spy Jam.** Phòng thoại mới, tin nhắn riêng có tự hủy, danh sách cộng đồng để xin vào, thêm kênh và phòng trong một cửa sổ.
- **Remote.** Điều khiển máy tính từ điện thoại cùng Wi-Fi.

**Cần biết**

- Trên Windows, thư viện của bản 1.5.9 được chuyển sang khi mở app lần đầu.
- Trên macOS và Linux, phòng thoại, radio và video mở trong một tab trình duyệt.
- Đây là bản beta. Link cùng nghe, cấp quyền Mod và nhượng quyền chủ cộng đồng của bản 1.5.9 chưa có lại.

**Tải về**

- **Windows:** tải `Spytify_*_x64-setup.exe` rồi mở để cài.
- **macOS:** mở `Spytify_*_universal.dmg`, kéo Spytify vào Applications. Lần đầu macOS sẽ chặn: vào System Settings, Privacy & Security, bấm Open Anyway.
- **Linux:** cài `Spytify_*_amd64.deb`, hoặc giải nén `portable.tar.gz` rồi chạy `Spytify.sh`.
- **Android (bản thử nghiệm):** tải `Spytify_*_android.apk` trên điện thoại, mở ra và cho phép cài từ nguồn này.
- **iPhone (bản thử nghiệm):** xem [cách cài](https://www.spytify.stream/#cai-dien-thoai).

Hai bản điện thoại chưa được thử trên máy thật và chưa có phòng thoại.
