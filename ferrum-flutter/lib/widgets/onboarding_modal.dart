import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/equalizer_modal.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';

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
    barrierLabel: 'Đóng hướng dẫn',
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
    this.maxSpotlightHeight,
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
  final double? maxSpotlightHeight;
}

final _onboardingSteps = <_OnboardingStep>[
  const _OnboardingStep(
    icon: Icons.auto_awesome_rounded,
    tag: 'KHỞI ĐẦU',
    title: 'Chào mừng đến Spytify Ferrum',
    description:
        'Kiến trúc lai giữa giao diện Flutter mượt mà và lõi âm thanh Rust hiệu năng cao, tối ưu RAM/CPU/GPU.',
    tip: 'Dùng phím mũi tên ← / → hoặc nhấn vào thanh tiến trình bên trên để nhảy nhanh tới bất kỳ bước nào.',
  ),
  _OnboardingStep(
    icon: Icons.headphones_rounded,
    tag: 'SMART DJ',
    title: 'Trang chủ & Smart DJ',
    description:
        'Khám phá các bản Mix theo nghệ sĩ bạn hay nghe và danh sách gợi ý Smart DJ cùng thể loại.',
    tip: 'Bấm vào bài hát hoặc nghệ sĩ để phát và tự động tạo luồng gợi ý tiếp theo.',
    actionLabel: 'Thử Smart DJ ngay',
    targetKey: OnboardingTourTargets.mainContent,
    requiredSection: NavSection.home,
    maxSpotlightHeight: 330,
  ),
  _OnboardingStep(
    icon: Icons.search_rounded,
    tag: 'ĐA NGUỒN',
    title: 'Tìm kiếm đa nguồn',
    description:
        'Tìm kiếm và phát ngay từ YouTube Stream, SoundCloud, Audius Hi-Fi, Spytify Artist hoặc Bộ nhớ máy.',
    tip: 'Bấm kính lúp trên thanh tiêu đề hoặc nhấn Ctrl + K để mở nhanh ô tìm kiếm.',
    actionLabel: 'Mở trang Tìm kiếm',
    targetKey: OnboardingTourTargets.topBar,
    requiredSection: NavSection.search,
  ),
  _OnboardingStep(
    icon: Icons.library_music_rounded,
    tag: 'THƯ VIỆN',
    title: 'Thư viện & Album cá nhân',
    description:
        'Quản lý bài hát yêu thích, tạo Album riêng, nhập playlist từ URL ngoài hoặc lưu trực tiếp từ hàng đợi.',
    tip: 'Dùng thanh bên trái để chuyển nhanh giữa Yêu thích, Album và các nguồn nhạc.',
    actionLabel: 'Mở Album của bạn',
    targetKey: OnboardingTourTargets.sidebar,
    requiredSection: NavSection.library,
    requiredLibraryTab: 1,
  ),
  _OnboardingStep(
    icon: Icons.album_rounded,
    tag: 'LOSSLESS',
    title: 'Nhạc Lossless & Bộ nhớ máy',
    description:
        'Quét thư mục nhạc FLAC/WAV/MP3/MP4 trên máy, hỗ trợ tải nhạc offline (.m4a) và video MP4 theo độ phân giải.',
    tip: 'Nhấn vào tick xanh trên bài local để tải lại MP4 ở độ phân giải khác.',
    actionLabel: 'Mở nhạc trên máy',
    targetKey: OnboardingTourTargets.mainContent,
    requiredSection: NavSection.library,
    requiredLibraryTab: 2,
    maxSpotlightHeight: 320,
  ),
  _OnboardingStep(
    icon: Icons.graphic_eq_rounded,
    tag: 'ÂM THANH DSP',
    title: 'Equalizer 10-band & Crossfade DSP',
    description:
        'Tinh chỉnh 10 dải tần (32Hz–16kHz), Bass Boost, âm thanh 3D, Crossfade 0–12s và Hẹn giờ tắt nhạc.',
    tip: 'Biểu tượng EQ trên thanh phát nhạc bên dưới hiển thị luôn số giây Crossfade đang bật.',
    actionLabel: 'Mở Equalizer',
    targetKey: OnboardingTourTargets.playerBar,
  ),
  _OnboardingStep(
    icon: Icons.lyrics_rounded,
    tag: 'KARAOKE',
    title: 'Karaoke & Lời bài hát đồng bộ',
    description:
        'Tự động tải lời đồng bộ từ LRCLIB, hỗ trợ tách giọng ca sĩ (Vocal Cut) và Chế độ Rạp hát (Theater).',
    tip: 'Nhấn nút micro Karaoke trên thanh phát nhạc để mở sân khấu lời bài hát.',
    actionLabel: 'Bật Karaoke ngay',
    targetKey: OnboardingTourTargets.playerBar,
  ),
  _OnboardingStep(
    icon: Icons.phonelink_rounded,
    tag: 'LAN REMOTE',
    title: 'Spytify Remote qua mạng LAN',
    description:
        'Điều khiển phát/tạm dừng, chuyển bài, âm lượng trực tiếp từ trình duyệt điện thoại trong cùng Wi-Fi.',
    tip: 'Nhấn nút Remote trên thanh tiêu đề để sao chép địa chỉ LAN và mã PIN.',
    actionLabel: 'Mở LAN Remote',
    targetKey: OnboardingTourTargets.topBar,
  ),
  _OnboardingStep(
    icon: Icons.groups_rounded,
    tag: 'SPY JAM',
    title: 'Phòng nghe chung Spy Jam',
    description:
        'Tham gia máy chủ cộng đồng, trò chuyện trong kênh chat, xem thành viên trực tuyến và nghe nhạc đồng bộ.',
    tip: 'Bấm biểu tượng Spy Jam bên thanh trái để chuyển sang không gian cộng đồng.',
    actionLabel: 'Mở Spy Jam',
    targetKey: OnboardingTourTargets.sidebar,
    requiredSection: NavSection.spyjam,
  ),
  _OnboardingStep(
    icon: Icons.forum_rounded,
    tag: 'DM & LIVEKIT',
    title: 'Trò chuyện riêng & Phòng thoại LiveKit',
    description:
        'Nhắn tin riêng (DM) với bạn bè và tham gia phòng thoại độ trễ thấp tích hợp sẵn ngay trong Spy Jam.',
    tip: 'Khi rời Spy Jam quá 60s, ứng dụng tự giải phóng dữ liệu nặng và vẫn giữ trạng thái nghe nhạc.',
    actionLabel: 'Vào Spy Jam',
    targetKey: OnboardingTourTargets.mainContent,
    requiredSection: NavSection.spyjam,
    maxSpotlightHeight: 320,
  ),
  _OnboardingStep(
    icon: Icons.palette_rounded,
    tag: 'CÁ NHÂN HÓA',
    title: 'Hồ sơ, Sáng/Tối & Giáng sinh',
    description:
        'Tùy chỉnh ảnh bìa, ảnh đại diện, chủ đề Kính tối / Tối / Sáng và hiệu ứng tuyết rơi Giáng sinh.',
    tip: 'Mọi thay đổi hồ sơ & ngôn ngữ tự động đồng bộ ngược lên tài khoản Spytify Cloud.',
    targetKey: OnboardingTourTargets.mainContent,
    requiredSection: NavSection.settings,
    maxSpotlightHeight: 320,
  ),
  const _OnboardingStep(
    icon: Icons.celebration_rounded,
    tag: 'HOÀN TẤT',
    title: 'Sẵn sàng thưởng thức âm nhạc!',
    description:
        'Mọi tính năng đã sẵn sàng. Chúc bạn có những giờ phút nghe nhạc tuyệt vời cùng Spytify Ferrum.',
    tip: 'Bạn có thể mở lại hướng dẫn này bất kỳ lúc nào trong Cài đặt → Hỗ trợ & Liên hệ.',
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

    final clampedHeight = step.maxSpotlightHeight != null
        ? rawSize.height.clamp(0.0, step.maxSpotlightHeight!)
        : rawSize.height;
    final screen = MediaQuery.sizeOf(context);
    const pad = 6.0;
    final rect = Rect.fromLTWH(
      (topLeft.dx - pad).clamp(4.0, screen.width - 8.0),
      (topLeft.dy - pad).clamp(4.0, screen.height - 8.0),
      (rawSize.width + pad * 2).clamp(16.0, screen.width - 8.0),
      (clampedHeight + pad * 2).clamp(16.0, screen.height - 8.0),
    );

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

  Offset? _computeCardPosition(Rect rect, Size viewport, double cardWidth) {
    const gap = 18.0;
    const edge = 16.0;
    const estHeight = 310.0;

    // Sidebar / left-anchored target -> place to the right.
    if (rect.width < viewport.width * 0.35 &&
        rect.left < viewport.width * 0.2) {
      final left = (rect.right + gap).clamp(
        edge,
        viewport.width - cardWidth - edge,
      );
      final top = (rect.top + 80).clamp(
        edge,
        viewport.height - estHeight - edge,
      );
      return Offset(left, top);
    }

    // Bottom target (PlayerBar) -> place above.
    if (rect.center.dy > viewport.height * 0.65) {
      final left = (rect.center.dx - cardWidth / 2).clamp(
        edge,
        viewport.width - cardWidth - edge,
      );
      final top = (rect.top - estHeight - gap).clamp(
        edge,
        viewport.height - estHeight - edge,
      );
      return Offset(left, top);
    }

    // Top / upper-content target -> place below.
    final spaceBelow = viewport.height - rect.bottom - edge;
    if (spaceBelow >= estHeight * 0.8) {
      final left = (rect.center.dx - cardWidth / 2).clamp(
        edge,
        viewport.width - cardWidth - edge,
      );
      final top = (rect.bottom + gap).clamp(
        edge,
        viewport.height - estHeight - edge,
      );
      return Offset(left, top);
    }

    // Fallback: overlap gently on the right side.
    final left = (viewport.width - cardWidth - 36).clamp(
      edge,
      viewport.width - cardWidth - edge,
    );
    final top = (viewport.height / 2 - estHeight / 2).clamp(
      edge,
      viewport.height - estHeight - edge,
    );
    return Offset(left, top);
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
        final cardPos = spotlight != null
            ? _computeCardPosition(spotlight, viewport, cardWidth)
            : null;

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
                if (cardPos != null)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    left: cardPos.dx,
                    top: cardPos.dy,
                    child: card,
                  )
                else
                  Align(alignment: Alignment.center, child: card),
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
    final bg = p.isLight ? Colors.white : const Color(0xFF12131B);
    final innerBg = p.isLight
        ? const Color(0xFFF6F7F9)
        : const Color(0xFF191B24);

    return Material(
      color: bg,
      elevation: 18,
      shadowColor: Colors.black.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: width,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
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
                    'Bước ${_stepIndex + 1}/$total • ${step.tag}',
                    style: TextStyle(
                      fontSize: 10.5,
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
                  child: const Text(
                    'Bỏ qua',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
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

            // Content panel
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: innerBg,
                borderRadius: BorderRadius.circular(14),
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
                          borderRadius: BorderRadius.circular(10),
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
                            fontSize: 15.5,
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
                      fontSize: 12.5,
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
                      borderRadius: BorderRadius.circular(10),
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
                              fontSize: 11.5,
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
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 14),
                        label: Text(
                          step.actionLabel!,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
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
                  child: const Text(
                    'Quay lại',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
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
                    isLast ? 'Bắt đầu ngay' : 'Tiếp theo',
                    style: const TextStyle(
                      fontSize: 12.5,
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
