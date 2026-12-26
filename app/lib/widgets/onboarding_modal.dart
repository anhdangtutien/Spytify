import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/equalizer_modal.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

class OnboardingTourTargets {
  OnboardingTourTargets._();

  static final GlobalKey topBar = GlobalKey(debugLabel: 'tour-top-bar');
  static final GlobalKey sidebar = GlobalKey(debugLabel: 'tour-sidebar');
  static final GlobalKey mainContent = GlobalKey(
    debugLabel: 'tour-main-content',
  );
  static final GlobalKey playerBar = GlobalKey(debugLabel: 'tour-player-bar');
}

Future<void> showOnboardingModal(
  BuildContext context,
  FerrumController controller,
) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Đóng hướng dẫn', 'Close guide'),
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, _, _) => _OnboardingDialog(controller: controller),
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(opacity: curved, child: child);
    },
  );
}

class _OnboardingStep {
  const _OnboardingStep({
    required this.icon,
    required this.tag,
    required this.title,
    required this.description,
    required this.tip,
    this.actionLabel,
    this.targetKey,
    this.requiredSection,
    this.requiredLibraryTab,
  });

  final IconData icon;
  final String tag;
  final String title;
  final String description;
  final String tip;
  final String? actionLabel;
  final GlobalKey? targetKey;
  final NavSection? requiredSection;
  final int? requiredLibraryTab;
}

final _onboardingSteps = <_OnboardingStep>[
  _OnboardingStep(
    icon: Icons.auto_awesome_rounded,
    tag: tr('KHỞI ĐẦU', 'START'),
    title: tr('Chào mừng đến Spytify', 'Welcome to Spytify'),
    description: tr(
      'Kiến trúc lai giữa giao diện Flutter mượt mà và lõi âm thanh Rust hiệu năng cao, tối ưu RAM/CPU/GPU.',
      'A smooth interface on a fast Rust audio core, light on memory, CPU and GPU.',
    ),
    tip: Platform.isAndroid || Platform.isIOS
        ? tr(
            'Chạm vào thanh tiến trình bên trên để nhảy nhanh tới bất kỳ bước nào.',
            'Tap the progress bar above to jump to any step.',
          )
        : tr(
            'Dùng phím mũi tên ← / → hoặc nhấn vào thanh tiến trình bên trên để nhảy nhanh tới bất kỳ bước nào.',
            'Use the ← / → arrow keys or click the progress bar above to jump to any step.',
          ),
  ),
  _OnboardingStep(
    icon: Icons.headphones_rounded,
    tag: 'SMART DJ',
    title: tr('Trang chủ & Smart DJ', 'Home and Smart DJ'),
    description: tr(
      'Khám phá các bản Mix theo nghệ sĩ bạn hay nghe và danh sách gợi ý Smart DJ cùng thể loại.',
      'Find mixes from artists you play often and Smart DJ picks in the same genre.',
    ),
    tip: tr(
      'Bấm vào bài hát hoặc nghệ sĩ để phát và tự động tạo luồng gợi ý tiếp theo.',
      'Click a song or artist to play it and get the next suggestions.',
    ),
    actionLabel: tr('Thử Smart DJ ngay', 'Try Smart DJ'),
    targetKey: OnboardingTourTargets.mainContent,
    requiredSection: NavSection.home,
  ),
  _OnboardingStep(
    icon: Icons.search_rounded,
    tag: tr('ĐA NGUỒN', 'MANY SOURCES'),
    title: tr('Tìm kiếm đa nguồn', 'Search many sources'),
    description: tr(
      'Tìm kiếm và phát ngay từ YouTube Stream, SoundCloud, Audius Hi-Fi, Spytify Artist hoặc Bộ nhớ máy.',
      'Search and play from YouTube, SoundCloud, Audius Hi-Fi, Spytify Artist or this device.',
    ),
    tip: tr(
      'Bấm kính lúp trên thanh tiêu đề hoặc nhấn Ctrl + K để mở nhanh ô tìm kiếm.',
      'Click the magnifier in the title bar or press Ctrl + K to open search.',
    ),
    actionLabel: tr('Mở trang Tìm kiếm', 'Open Search'),
    targetKey: OnboardingTourTargets.topBar,
    requiredSection: NavSection.search,
  ),
  _OnboardingStep(
    icon: Icons.library_music_rounded,
    tag: tr('THƯ VIỆN', 'LIBRARY'),
    title: tr('Thư viện & Album cá nhân', 'Your library and albums'),
    description: tr(
      'Quản lý bài hát yêu thích, tạo Album riêng, nhập playlist từ URL ngoài hoặc lưu trực tiếp từ hàng đợi.',
      'Keep liked songs, create albums, import playlists from a link or save the queue.',
    ),
    tip: tr(
      'Dùng thanh bên trái để chuyển nhanh giữa Yêu thích, Album và các nguồn nhạc.',
      'Use the left menu to switch between Liked songs, Albums and music sources.',
    ),
    actionLabel: tr('Mở Album của bạn', 'Open your albums'),
    targetKey: OnboardingTourTargets.sidebar,
    requiredSection: NavSection.library,
    requiredLibraryTab: 1,
  ),
  _OnboardingStep(
    icon: Icons.album_rounded,
    tag: 'LOSSLESS',
    title: tr('Nhạc Lossless & Bộ nhớ máy', 'Lossless and local music'),
    description: tr(
      'Quét thư mục nhạc FLAC/WAV/MP3/MP4 trên máy, hỗ trợ tải nhạc offline (.m4a) và video MP4 theo độ phân giải.',
      'Scan FLAC/WAV/MP3/MP4 folders, and download music (.m4a) or MP4 video at the quality you choose.',
    ),
    tip: tr(
      'Nhấn vào tick xanh trên bài local để tải lại MP4 ở độ phân giải khác.',
      'Click the check mark on a local song to download the MP4 at another quality.',
    ),
    actionLabel: tr('Mở nhạc trên máy', 'Open local music'),
    targetKey: OnboardingTourTargets.mainContent,
    requiredSection: NavSection.library,
    requiredLibraryTab: 2,
  ),
  _OnboardingStep(
    icon: Icons.graphic_eq_rounded,
    tag: tr('ÂM THANH DSP', 'DSP AUDIO'),
    title: 'Equalizer 10-band & Crossfade DSP',
    description: tr(
      'Tinh chỉnh 10 dải tần (32Hz–16kHz), Bass Boost, âm thanh 3D, Crossfade 0–12s và Hẹn giờ tắt nhạc.',
      'Adjust 10 bands (32Hz–16kHz), bass boost, 3D audio, 0–12s crossfade and a sleep timer.',
    ),
    tip: tr(
      'Biểu tượng EQ trên thanh phát nhạc bên dưới hiển thị luôn số giây Crossfade đang bật.',
      'The EQ icon in the player bar also shows the crossfade seconds.',
    ),
    actionLabel: tr('Mở Equalizer', 'Open Equalizer'),
    targetKey: OnboardingTourTargets.playerBar,
  ),
  _OnboardingStep(
    icon: Icons.lyrics_rounded,
    tag: 'KARAOKE',
    title: tr('Karaoke & Lời bài hát đồng bộ', 'Karaoke and synced lyrics'),
    description: tr(
      'Tự động tải lời đồng bộ từ LRCLIB, hỗ trợ tách giọng ca sĩ (Vocal Cut) và Chế độ Rạp hát (Theater).',
      'Loads synced lyrics from LRCLIB, with vocal removal and a theatre mode.',
    ),
    tip: tr(
      'Nhấn nút micro Karaoke trên thanh phát nhạc để mở sân khấu lời bài hát.',
      'Press the Karaoke microphone in the player bar to open the lyrics stage.',
    ),
    actionLabel: tr('Bật Karaoke ngay', 'Turn on Karaoke'),
    targetKey: OnboardingTourTargets.playerBar,
  ),
  _OnboardingStep(
    icon: Icons.phonelink_rounded,
    tag: 'LAN REMOTE',
    title: tr(
      'Spytify Remote qua mạng LAN',
      'Spytify Remote over your network',
    ),
    description: tr(
      'Điều khiển phát/tạm dừng, chuyển bài, tua, âm lượng và hàng chờ từ app Spytify trên điện thoại trong cùng Wi-Fi.',
      'Play, pause, skip, seek, change volume and edit the queue from the Spytify app on a phone on the same Wi-Fi.',
    ),
    tip: tr(
      'Nhấn nút Remote trên thanh tiêu đề để lấy mã ghép đôi cho điện thoại.',
      'Press Remote in the title bar to get a pairing code for your phone.',
    ),
    actionLabel: tr('Mở LAN Remote', 'Open LAN Remote'),
    targetKey: OnboardingTourTargets.topBar,
  ),
  _OnboardingStep(
    icon: Icons.groups_rounded,
    tag: 'SPY JAM',
    title: tr('Phòng nghe chung Spy Jam', 'Listen together in Spy Jam'),
    description: tr(
      'Tham gia máy chủ cộng đồng, trò chuyện trong kênh chat, xem thành viên trực tuyến và nghe nhạc đồng bộ.',
      'Join community servers, chat in channels, see who is online and listen in sync.',
    ),
    tip: tr(
      'Bấm biểu tượng Spy Jam bên thanh trái để chuyển sang không gian cộng đồng.',
      'Click the Spy Jam icon on the left to enter the community.',
    ),
    actionLabel: tr('Mở Spy Jam', 'Open Spy Jam'),
    targetKey: OnboardingTourTargets.sidebar,
    requiredSection: NavSection.spyjam,
  ),
  _OnboardingStep(
    icon: Icons.forum_rounded,
    tag: 'DM & LIVEKIT',
    title: tr(
      'Trò chuyện riêng & Phòng thoại LiveKit',
      'Private messages and voice rooms',
    ),
    description: tr(
      'Nhắn tin riêng (DM) với bạn bè và tham gia phòng thoại độ trễ thấp tích hợp sẵn ngay trong Spy Jam.',
      'Message friends privately and join low-latency voice rooms inside Spy Jam.',
    ),
    tip: tr(
      'Khi rời Spy Jam quá 60s, ứng dụng tự giải phóng dữ liệu nặng và vẫn giữ trạng thái nghe nhạc.',
      'After 60s away from Spy Jam, the app frees heavy data and keeps your music playing.',
    ),
    actionLabel: tr('Vào Spy Jam', 'Enter Spy Jam'),
    targetKey: OnboardingTourTargets.mainContent,
    requiredSection: NavSection.spyjam,
  ),
  _OnboardingStep(
    icon: Icons.palette_rounded,
    tag: tr('CÁ NHÂN HÓA', 'MAKE IT YOURS'),
    title: tr('Hồ sơ, nền và màu nhấn', 'Profile, background and accent color'),
    description: tr(
      'Tùy chỉnh ảnh bìa, ảnh đại diện, nền Đen, Trắng hoặc Giáng sinh và màu nhấn riêng của bạn.',
      'Choose your cover, picture, a Black, White or Christmas background and your own accent color.',
    ),
    tip: tr(
      'Mọi thay đổi hồ sơ & ngôn ngữ tự động đồng bộ ngược lên tài khoản Spytify Cloud.',
      'Profile and language changes sync to your Spytify Cloud account.',
    ),
    targetKey: OnboardingTourTargets.mainContent,
    requiredSection: NavSection.settings,
  ),
  _OnboardingStep(
    icon: Icons.celebration_rounded,
    tag: tr('HOÀN TẤT', 'DONE'),
    title: tr('Sẵn sàng thưởng thức âm nhạc!', 'Ready to listen!'),
    description: tr(
      'Mọi tính năng đã sẵn sàng. Chúc bạn có những giờ phút nghe nhạc tuyệt vời cùng Spytify.',
      'Everything is ready. Enjoy your music with Spytify.',
    ),
    tip: tr(
      'Bạn có thể mở lại hướng dẫn này bất kỳ lúc nào trong Cài đặt → Hỗ trợ & Liên hệ.',
      'You can open this guide again in Settings → Help.',
    ),
  ),
];

class _OnboardingDialog extends StatefulWidget {
  const _OnboardingDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_OnboardingDialog> createState() => _OnboardingDialogState();
}

class _OnboardingDialogState extends State<_OnboardingDialog> {
  int _stepIndex = 0;
  Rect? _spotlightRect;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _applyStepPreview(_stepIndex);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Đổi cỡ cửa sổ thì vị trí mục tiêu cũng đổi.
    MediaQuery.sizeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureSpotlight());
  }

  void _applyStepPreview(int idx) {
    final c = widget.controller;
    final step = _onboardingSteps[idx];
    if (step.requiredSection != null) {
      c.setSection(step.requiredSection!);
    }
    if (step.requiredLibraryTab != null) {
      c.setLibraryTab(step.requiredLibraryTab!);
    }
    if (idx == 0 || idx == _onboardingSteps.length - 1) {
      c.setSection(NavSection.home);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureSpotlight());
  }

  void _measureSpotlight() {
    if (!mounted) return;
    final step = _onboardingSteps[_stepIndex];
    final key = step.targetKey;
    if (key == null) {
      if (_spotlightRect != null) {
        setState(() => _spotlightRect = null);
      }
      return;
    }

    final renderObj = key.currentContext?.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize) {
      if (_spotlightRect != null) {
        setState(() => _spotlightRect = null);
      }
      return;
    }

    final topLeft = renderObj.localToGlobal(Offset.zero);
    final rawSize = renderObj.size;
    if (rawSize.width <= 4 || rawSize.height <= 4) {
      if (_spotlightRect != null) {
        setState(() => _spotlightRect = null);
      }
      return;
    }

    // Vành sáng luôn nằm trọn trong cửa sổ, kể cả khi mục tiêu sát mép.
    final rect = (topLeft & rawSize)
        .inflate(6)
        .intersect((Offset.zero & MediaQuery.sizeOf(context)).deflate(5));

    if (_spotlightRect != rect) {
      setState(() => _spotlightRect = rect);
    }
  }

  void _goToStep(int next) {
    final clamped = next.clamp(0, _onboardingSteps.length - 1);
    if (clamped == _stepIndex) return;
    setState(() => _stepIndex = clamped);
    _applyStepPreview(clamped);
  }

  void _runStepAction(int idx) {
    final c = widget.controller;
    final nav = Navigator.of(context, rootNavigator: true);
    final rootCtx = nav.context;
    switch (idx) {
      case 1:
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        c.setSection(NavSection.home);
        c.loadSmartDjForCurrentTrack(force: true);
      case 2:
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        c.setSection(NavSection.search);
      case 3:
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        c.setLibraryTab(1);
      case 4:
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        c.setLibraryTab(2);
      case 5:
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (rootCtx.mounted) showEqualizerModal(rootCtx, c);
        });
      case 6:
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        c.toggleKaraokeOverlay();
      case 7:
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (rootCtx.mounted) showRemoteModal(rootCtx, c);
        });
      case 8:
      case 9:
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        c.setSection(NavSection.spyjam);
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final step = _onboardingSteps[_stepIndex];
        final total = _onboardingSteps.length;
        final isLast = _stepIndex == total - 1;
        final viewport = MediaQuery.sizeOf(context);
        final cardWidth = (viewport.width - 32).clamp(280.0, 440.0);
        final spotlight = _spotlightRect;

        final card = _buildCard(
          c: c,
          p: p,
          step: step,
          total: total,
          isLast: isLast,
          width: cardWidth,
        );

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowRight): () {
              if (!isLast) _goToStep(_stepIndex + 1);
            },
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
              if (_stepIndex > 0) _goToStep(_stepIndex - 1);
            },
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).pop(),
          },
          child: Focus(
            autofocus: true,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).pop(),
                    child: CustomPaint(
                      painter: _SpotlightScrimPainter(
                        spotlightRect: spotlight,
                        accent: p.accent,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: CustomSingleChildLayout(
                    delegate: _TourCardLayout(spotlight),
                    child: card,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCard({
    required FerrumController c,
    required SpyPalette p,
    required _OnboardingStep step,
    required int total,
    required bool isLast,
    required double width,
  }) {
    final bg = p.dialogSurface;
    final innerBg = p.surfaceElevated;

    return Material(
      color: bg,
      elevation: 18,
      shadowColor: Colors.black.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(28),
      child: Container(
        width: width,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: p.isLight ? p.border : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header: Step badge + Skip
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: p.accent.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    tr(
                      'Bước ${_stepIndex + 1}/$total • ${step.tag}',
                      'Step ${_stepIndex + 1}/$total • ${step.tag}',
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                      color: p.accent,
                    ),
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: p.textSecondary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    tr('Bỏ qua', 'Skip'),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Clickable 12-segment progress bar
            Row(
              children: List.generate(total, (i) {
                final active = i == _stepIndex;
                final done = i < _stepIndex;
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _goToStep(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: active ? 4.5 : 3,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: active
                              ? p.accent
                              : (done
                                    ? p.accent.withValues(alpha: 0.45)
                                    : p.border),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 12),

            // Phần giữa tự cuộn khi cửa sổ thấp, nút chuyển bước luôn hiện.
            Flexible(
              child: SingleChildScrollView(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: innerBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: p.accent.withValues(alpha: 0.28),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(step.icon, size: 19, color: p.accent),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              step.title,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        step.description,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.lightbulb_outline_rounded,
                              size: 14,
                              color: p.accent,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                step.tip,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.38,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (step.actionLabel != null) ...[
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: () => _runStepAction(_stepIndex),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.accent,
                              side: BorderSide(
                                color: p.accent.withValues(alpha: 0.45),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              minimumSize: Size.zero,
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 14,
                            ),
                            label: Text(
                              step.actionLabel!,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Footer navigation
            Row(
              children: [
                OutlinedButton(
                  onPressed: _stepIndex > 0
                      ? () => _goToStep(_stepIndex - 1)
                      : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.textPrimary,
                    side: BorderSide(color: p.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                  child: Text(
                    tr('Quay lại', 'Back'),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: isLast
                      ? () => Navigator.of(context).pop()
                      : () => _goToStep(_stepIndex + 1),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                  ),
                  icon: Icon(
                    isLast ? Icons.check_rounded : Icons.arrow_forward_rounded,
                    size: 16,
                  ),
                  label: Text(
                    isLast
                        ? tr('Bắt đầu ngay', 'Start now')
                        : tr('Tiếp theo', 'Next'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Đặt thẻ hướng dẫn cạnh vùng được chiếu sáng, theo cỡ thật của thẻ.
class _TourCardLayout extends SingleChildLayoutDelegate {
  const _TourCardLayout(this.spotlight);

  static const double _gap = 18;
  static const double _edge = 16;

  final Rect? spotlight;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(_edge));

  @override
  Offset getPositionForChild(Size size, Size card) {
    final target = spotlight;
    if (target == null) {
      return Alignment.center.alongOffset(size - card as Offset);
    }
    final maxLeft = math.max(_edge, size.width - card.width - _edge);
    final maxTop = math.max(_edge, size.height - card.height - _edge);
    Offset at(double left, double top) =>
        Offset(left.clamp(_edge, maxLeft), top.clamp(_edge, maxTop));

    final centered = target.center.dx - card.width / 2;
    if (target.right + _gap + card.width + _edge <= size.width) {
      return at(target.right + _gap, target.top + 80);
    }
    if (target.top - _gap - card.height >= _edge) {
      return at(centered, target.top - _gap - card.height);
    }
    if (target.bottom + _gap + card.height + _edge <= size.height) {
      return at(centered, target.bottom + _gap);
    }
    // Vùng sáng chiếm gần hết cửa sổ: thẻ nằm gọn trong góc dưới bên phải.
    return at(target.right - card.width - 20, target.bottom - card.height - 20);
  }

  @override
  bool shouldRelayout(covariant _TourCardLayout oldDelegate) =>
      oldDelegate.spotlight != spotlight;
}

class _SpotlightScrimPainter extends CustomPainter {
  const _SpotlightScrimPainter({
    required this.spotlightRect,
    required this.accent,
  });

  final Rect? spotlightRect;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final scrimPaint = Paint()..color = Colors.black.withValues(alpha: 0.72);

    final rect = spotlightRect;
    if (rect == null) {
      canvas.drawPath(full, scrimPaint);
      return;
    }

    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));
    final hole = Path()..addRRect(rrect);
    final combined = Path.combine(PathOperation.difference, full, hole);
    canvas.drawPath(combined, scrimPaint);

    final glowPaint = Paint()
      ..color = accent.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawRRect(rrect, glowPaint);

    final borderPaint = Paint()
      ..color = accent.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(rrect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightScrimPainter oldDelegate) {
    return oldDelegate.spotlightRect != spotlightRect ||
        oldDelegate.accent != accent;
  }
}
