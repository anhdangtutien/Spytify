import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/listening_waves.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';

/// Bước xong khi nào, sau khi người dùng đã bấm vào chỗ được chiếu sáng.
enum GuideGoal {
  /// Bấm là xong.
  tap,

  /// Một cửa sổ hoặc menu đã mở ra.
  window,

  /// [GuideStep.reached] trả về true.
  state,
}

/// Một thao tác thật trên app.
class GuideStep {
  const GuideStep({
    required this.spot,
    required this.title,
    required this.body,
    required this.action,
    required this.result,
    required this.missing,
    this.section = NavSection.home,
    this.goal = GuideGoal.tap,
    this.reached,
    this.already,
    this.isNew = false,
  });

  final TourSpot spot;
  final String title;
  final String body;

  /// Việc cần bấm, một câu ngắn.
  final String action;

  /// Lời giải thích sau khi làm xong.
  final String result;

  /// Hiện thay [body] khi chỗ cần chiếu sáng không có trên màn hình.
  final String missing;

  /// Trang phải mở trước.
  final NavSection section;
  final GuideGoal goal;
  final bool Function(FerrumController c)? reached;

  /// Câu thay cho [action] khi không cần bấm nữa, ví dụ nhạc đang phát sẵn.
  final String? already;

  /// Có mặt trong phần "điều mới" của bản này.
  final bool isNew;

  /// Tên lưu trong máy để nhớ bước đã xong.
  String get id => spot.name;
}

/// Một chặng gồm vài bước, xem lại riêng được.
class GuideChapter {
  const GuideChapter({
    required this.icon,
    required this.title,
    required this.steps,
  });

  final IconData icon;
  final String title;
  final List<GuideStep> steps;

  /// "Bật Sóng của bạn, đổi kiểu sóng, tìm một bài".
  String get summary => [
    for (final (index, step) in steps.indexed)
      index == 0
          ? step.title
          : step.title[0].toLowerCase() + step.title.substring(1),
  ].join(', ');
}

String _waveResult(FerrumController c) {
  final locked = SpyWave.values.where((w) => !c.waves.isUnlocked(w));
  if (locked.isEmpty) {
    return tr(
      'Bấm sóng lần nữa để xem kiểu khác.',
      'Click the wave again to see another style.',
    );
  }
  final next = locked.first;
  final time = listeningTimeLabel(next.minutes);
  return tr(
    'Nghe đủ $time là mở thêm kiểu ${next.label}.',
    'Listen for $time in total to unlock ${next.label}.',
  );
}

/// Các chặng của hướng dẫn, viết theo ngôn ngữ và trạng thái hiện tại.
List<GuideChapter> guideChapters(FerrumController c, {required bool phone}) {
  final playing = c.snapshot.isPlaying;
  final liked = c.isCurrentTrackFavorite;
  final needsMusic = tr(
    'Bật một bài nhạc là nút này hiện ra.',
    'Play any song and this button appears.',
  );
  final needsRoom = tr(
    'Phóng to cửa sổ là thấy chỗ này.',
    'Make the window larger to see this part.',
  );
  final openLibrary = !phone && !c.sidebarExpanded
      ? tr(
          'Bấm Kho nhạc, chọn Album của bạn.',
          'Click Library, then My Albums.',
        )
      : tr('Bấm vào đây để mở.', 'Press here to open it.');

  return [
    GuideChapter(
      icon: Icons.graphic_eq_rounded,
      title: tr('Nghe nhạc', 'Listen'),
      steps: [
        GuideStep(
          spot: TourSpot.play,
          title: tr('Bật Sóng của bạn', 'Start My Wave'),
          body: tr(
            'Sóng chọn bài theo gu của bạn, phát mãi không hết.',
            'My Wave picks songs to your taste and never runs out.',
          ),
          action: tr('Bấm Phát.', 'Press Play.'),
          already: playing
              ? tr('Nhạc đang chạy rồi.', 'Already playing.')
              : null,
          result: tr(
            'Các nút bên cạnh đổi thể loại.',
            'The buttons beside it change the genre.',
          ),
          missing: needsRoom,
        ),
        GuideStep(
          spot: TourSpot.wave,
          title: tr('Đổi kiểu sóng', 'Change the wave'),
          body: tr(
            'Nền hạt pixel chạy theo nhạc. Nghe càng lâu, bạn mở được càng nhiều kiểu.',
            'The pixel background moves with the music. Listen longer to unlock more styles.',
          ),
          action: tr('Bấm vào sóng.', 'Press the wave.'),
          result: _waveResult(c),
          missing: needsRoom,
          isNew: true,
        ),
        GuideStep(
          spot: TourSpot.search,
          title: tr('Tìm một bài', 'Find a song'),
          body: tr(
            'Một ô tìm cho YouTube, SoundCloud, Audius và nhạc trong máy. Dán link cũng được.',
            'One box for YouTube, SoundCloud, Audius and your own files. Links work too.',
          ),
          action: phone
              ? tr('Bấm Tìm kiếm.', 'Press Search.')
              : tr('Gõ tên bài, nhấn Enter.', 'Type a song, press Enter.'),
          result: phone
              ? tr(
                  'Gõ tên bài hoặc dán link vào ô trên cùng.',
                  'Type a song or paste a link in the box at the top.',
                )
              : tr(
                  'Kết quả từ mọi nguồn nằm chung một chỗ. Ctrl K mở ô tìm từ bất kỳ đâu.',
                  'Results from every source in one place. Ctrl K opens search from anywhere.',
                ),
          missing: needsRoom,
          goal: GuideGoal.state,
          reached: (c) => c.section == NavSection.search,
        ),
      ],
    ),
    GuideChapter(
      icon: Icons.play_arrow_rounded,
      title: tr('Bài đang phát', 'Now playing'),
      steps: [
        // Điện thoại chưa có ba nút này cạnh tên bài.
        if (!phone)
          GuideStep(
            spot: TourSpot.trackActions,
            title: tr('Giữ lại bài hay', 'Keep a good song'),
            body: tr(
              'Các nút cạnh tên bài: yêu thích, thêm vào album, tải xuống.',
              'Beside the title: like, add to album and download.',
            ),
            action: tr('Bấm trái tim.', 'Press the heart.'),
            already: liked
                ? tr('Bài này đã được yêu thích.', 'Already liked.')
                : null,
            result: liked
                ? tr(
                    'Bài đã vào Yêu thích trong Kho nhạc.',
                    'The song is in Liked songs in your library.',
                  )
                : tr(
                    'Các nút này luôn nằm cạnh tên bài đang phát.',
                    'These buttons always sit beside the current song.',
                  ),
            missing: needsMusic,
            isNew: true,
          ),
        GuideStep(
          spot: TourSpot.karaoke,
          title: tr('Hát theo', 'Sing along'),
          body: tr(
            'Lời chạy theo nhạc, tắt được cả giọng ca sĩ.',
            'Lyrics follow the music, and you can remove the vocals.',
          ),
          action: phone
              ? tr('Bấm vào tên bài.', 'Press the song title.')
              : tr('Bấm micro.', 'Press the microphone.'),
          result: phone
              ? tr(
                  'Bấm mũi tên phía trên để quay lại.',
                  'Use the arrow at the top to go back.',
                )
              : tr('Nhấn Esc để đóng Karaoke.', 'Press Esc to close Karaoke.'),
          missing: needsMusic,
          goal: phone ? GuideGoal.window : GuideGoal.state,
          reached: (c) => c.karaokeOpen,
        ),
        GuideStep(
          spot: TourSpot.queue,
          title: tr('Xem bài sắp phát', 'See what plays next'),
          body: tr(
            'Hàng chờ cho bạn đổi thứ tự, bỏ bài và xem bài gợi ý.',
            'In the queue you can reorder, remove songs and see suggestions.',
          ),
          action: tr('Mở hàng chờ.', 'Open the queue.'),
          result: tr(
            'Đây là những bài sẽ phát tiếp.',
            'These songs play next.',
          ),
          missing: needsMusic,
          goal: GuideGoal.window,
          isNew: !phone,
        ),
      ],
    ),
    GuideChapter(
      icon: Icons.library_music_outlined,
      title: tr('Kho nhạc', 'Library'),
      steps: [
        GuideStep(
          spot: TourSpot.library,
          title: tr('Mở Kho nhạc', 'Open your library'),
          body: tr(
            'Yêu thích, album và nhạc trong máy đều ở đây.',
            'Liked songs, albums and local music all live here.',
          ),
          action: openLibrary,
          result: tr(
            'Mọi thứ bạn giữ lại đều nằm ở đây.',
            'Everything you keep is here.',
          ),
          missing: needsRoom,
          goal: GuideGoal.state,
          reached: (c) => c.section == NavSection.library,
        ),
        GuideStep(
          spot: TourSpot.albumActions,
          section: NavSection.library,
          title: tr('Gom nhạc thành album', 'Build an album'),
          body: tr(
            'Tạo album mới, hoặc nhập playlist từ Spotify, YouTube Music, SoundCloud, Deezer và Audius.',
            'Make a new album, or import a playlist from Spotify, YouTube Music, SoundCloud, Deezer or Audius.',
          ),
          action: tr('Bấm một trong hai nút.', 'Press either button.'),
          result: tr(
            'Bây giờ chưa cần tạo gì.',
            'No need to make one right now.',
          ),
          missing: needsRoom,
          goal: GuideGoal.window,
          isNew: true,
        ),
      ],
    ),
    GuideChapter(
      icon: Icons.forum_outlined,
      title: 'Spy Jam',
      steps: [
        GuideStep(
          spot: TourSpot.spyJam,
          title: tr('Gặp bạn bè', 'Meet your friends'),
          body: tr(
            'Spy Jam có máy chủ, kênh chat và phòng nghe chung.',
            'Spy Jam has servers, chat channels and listening rooms.',
          ),
          action: tr('Bấm Spy Jam.', 'Press Spy Jam.'),
          result: c.authSession.authenticated
              ? tr(
                  'Chọn một máy chủ để thấy các kênh của nó.',
                  'Pick a server to see its channels.',
                )
              : tr(
                  'Đăng nhập để trò chuyện và vào phòng nghe.',
                  'Sign in to chat and join rooms.',
                ),
          missing: needsRoom,
          goal: GuideGoal.state,
          reached: (c) => c.section == NavSection.spyjam,
        ),
        GuideStep(
          spot: TourSpot.rooms,
          section: NavSection.spyjam,
          title: tr('Nghe cùng một bài', 'Hear the same song'),
          body: tr(
            'Vào phòng là mọi người nghe cùng lúc, nói chuyện và xem video với nhau.',
            'In a room, everyone listens in sync, talks and watches videos together.',
          ),
          action: tr('Đây là chỗ vào phòng.', 'Rooms are here.'),
          already: tr('Đây là chỗ vào phòng.', 'Rooms are here.'),
          result: '',
          missing: c.authSession.authenticated
              ? tr(
                  'Mở một máy chủ, các phòng nghe nằm dưới kênh chat.',
                  'Open a server. Its rooms are below the chat channels.',
                )
              : tr(
                  'Sau khi đăng nhập, các phòng nghe nằm dưới kênh chat của mỗi máy chủ.',
                  'After you sign in, rooms are below the chat channels of each server.',
                ),
        ),
      ],
    ),
    GuideChapter(
      icon: Icons.palette_outlined,
      title: tr('Của riêng bạn', 'Make it yours'),
      steps: [
        GuideStep(
          spot: TourSpot.appearance,
          title: tr('Chọn màu của bạn', 'Pick your colors'),
          body: tr(
            'Nền đen, trắng, Giáng sinh hoặc Tết, cùng màu nhấn tùy ý.',
            'Black, white, Christmas or Lunar New Year, with any accent color.',
          ),
          action: tr('Mở Giao diện.', 'Open Theme.'),
          result: tr(
            'Bấm thử một nền. Bạn đổi lại lúc nào cũng được.',
            'Try a background. You can change it back anytime.',
          ),
          missing: needsRoom,
          goal: GuideGoal.window,
        ),
        GuideStep(
          spot: TourSpot.remote,
          title: tr('Điều khiển từ điện thoại', 'Control from your phone'),
          body: tr(
            'Điện thoại cùng Wi-Fi đổi bài, tua và chỉnh âm lượng được cho máy tính.',
            'A phone on the same Wi-Fi can skip, seek and change the volume on your computer.',
          ),
          action: tr('Bấm Remote.', 'Press Remote.'),
          result: phone
              ? tr(
                  'Mở Remote trên máy tính rồi nhập mã ghép đôi vào đây.',
                  'Open Remote on your computer and enter its pairing code here.',
                )
              : tr(
                  'Bật Remote, rồi nhập mã ghép đôi trên điện thoại.',
                  'Turn on Remote, then enter the pairing code on your phone.',
                ),
          missing: needsRoom,
          goal: GuideGoal.window,
        ),
      ],
    ),
  ];
}
