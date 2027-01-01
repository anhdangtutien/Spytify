import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/app_paths.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/artist_avatar_service.dart';
import 'package:spytify_ferrum/src/rust/playback_extras.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/lunar_petals_overlay.dart';
import 'package:spytify_ferrum/widgets/onboarding_modal.dart';
import 'package:spytify_ferrum/widgets/recap_grains.dart';
import 'package:spytify_ferrum/widgets/recap_lunar.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spy_popup.dart' show SpyPopupRoute;
import 'package:spytify_ferrum/widgets/spy_swipe_close.dart';
import 'package:spytify_ferrum/widgets/theater_modal.dart';
import 'package:spytify_ferrum/widgets/vesper_panel.dart';
import 'package:spytify_ferrum/widgets/window_controls.dart';

enum _Page { hello, artist, hours, look, news, empty }

/// Ít hơn chừng này lượt nghe thì chưa có gì đáng tổng kết.
const int _minPlays = 5;

bool _hasStats(RecapSummaryDto? recap) =>
    recap != null &&
    recap.totalPlays >= _minPlays &&
    recap.topArtists.isNotEmpty;

/// Recap hiện một lần sau khi cài hoặc cập nhật: lời chào, nhạc đã nghe, chọn
/// giao diện và tính năng mới.
///
/// [firstLaunch] là lần đầu mở app mới, tức vừa cài hoặc vừa lên từ bản 1.5.9.
Future<void> showUpdateRecap(
  BuildContext context,
  FerrumController controller, {
  required bool firstLaunch,
}) => _open(context, controller, firstLaunch: firstLaunch, [
  _Page.hello,
  if (_hasStats(controller.recap)) ...[_Page.artist, _Page.hours],
  _Page.look,
  _Page.news,
]);

/// Phần tổng kết nhạc đã nghe, mở từ Cài đặt.
Future<void> showListeningRecap(
  BuildContext context,
  FerrumController controller,
) async {
  await controller.loadRecap();
  if (!context.mounted) return;
  await _open(
    context,
    controller,
    firstLaunch: false,
    _hasStats(controller.recap) ? [_Page.artist, _Page.hours] : [_Page.empty],
  );
}

Future<void> _open(
  BuildContext context,
  FerrumController controller,
  List<_Page> pages, {
  required bool firstLaunch,
}) {
  final screen = _RecapScreen(
    controller: controller,
    pages: pages,
    firstLaunch: firstLaunch,
  );
  final label = tr('Đóng Recap', 'Close Recap');
  if (!spyPopupSlides(context)) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: label,
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => screen,
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }
  late final SpyPopupRoute<void> route;
  route = SpyPopupRoute<void>(
    still: MediaQuery.disableAnimationsOf(context),
    slides: true,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    barrierDismissible: true,
    barrierLabel: label,
    pageBuilder: (_, animation, _) => SpySlideOut(
      route: route,
      builder: (_, sliding) => FadeTransition(
        opacity: sliding ? kAlwaysCompleteAnimation : animation,
        child: SpySwipeClose(route: route, child: screen),
      ),
    ),
  );
  return Navigator.of(context, rootNavigator: true).push(route);
}

String _number(int value) {
  final digits = '$value';
  final separator = tr('.', ',');
  return digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => separator);
}

String _plays(int count) =>
    tr('$count lượt', count == 1 ? '1 play' : '$count plays');

int _peakHour(RecapSummaryDto recap) =>
    recap.playsByHour.indexOf(recap.playsByHour.reduce(math.max));

String _habit(int hour) => switch (hour) {
  >= 22 || < 5 => tr('Cú đêm', 'Night owl'),
  < 12 => tr('Chim sớm', 'Early bird'),
  < 18 => tr('Nắng chiều', 'Afternoon groover'),
  _ => tr('Giờ vàng', 'Prime time'),
};

String _peakText(int hour) => tr(
  'Bạn nghe nhiều nhất lúc $hour giờ.',
  'You listen most around ${hour % 12 == 0 ? 12 : hour % 12} ${hour < 12 ? 'AM' : 'PM'}.',
);

List<(String, String)> _totals(RecapSummaryDto recap) => [
  (_number(recap.totalPlays), tr('lượt nghe', 'plays')),
  (_number(recap.estimatedMinutes), tr('phút nghe', 'minutes')),
  (_number(recap.favoritesCount), tr('bài yêu thích', 'liked songs')),
];

RecapLunarArt _lunarArt(SpyPalette p) => RecapLunarArt(
  logo: p.isLight ? p.festiveRed : p.accent,
  red: p.festiveRed,
  gold: p.festiveGold,
  petal: p.blossom,
);

/// Biểu đồ giờ nghe. Với theme Tết, giờ nghe nhiều nhất nở một bông hoa.
FutureOr<RecapGrains> _hours(
  Rect box,
  RecapSummaryDto recap,
  SpyPalette p,
  double ratio,
) {
  if (!p.isLunar) {
    return RecapGrains.hours(
      box,
      recap.playsByHour,
      p.textPrimary,
      p.accent,
      ratio,
    );
  }
  final slot = box.width / 24;
  final flower = (slot * 1.7).clamp(34.0, 84.0);
  final bars = Rect.fromLTRB(
    box.left,
    box.top + flower * 0.96,
    box.right,
    box.bottom,
  );
  final center = Offset(
    math.min(
      box.left + (_peakHour(recap) + 0.42) * slot,
      box.right - flower / 2,
    ),
    box.top + flower / 2,
  );
  return RecapGrains.picture(
    Rect.fromCenter(center: center, width: flower, height: flower),
    RecapLunarArt.size,
    _lunarArt(p).flower,
    ratio,
    columns: (flower / 3.8).round(),
  ).then(
    (bloom) => RecapGrains.hours(
      bars,
      recap.playsByHour,
      p.textPrimary,
      p.festiveRed,
      ratio,
    )..addAll(bloom),
  );
}

class _Feature {
  const _Feature(this.icon, this.title, this.note, this.open);

  final IconData icon;
  final String title;
  final String note;
  final void Function(BuildContext context, FerrumController controller) open;
}

List<_Feature> _features({required bool phone}) => [
  _Feature(
    Icons.auto_awesome_rounded,
    'Vesper-07 beta',
    phone
        ? tr(
            'Kể tâm trạng, Vesper chọn nhạc.',
            'Say your mood, Vesper picks the music.',
          )
        : tr(
            'Kể tâm trạng, Vesper chọn cả album cho bạn.',
            'Say how you feel and Vesper builds an album.',
          ),
    showVesperPanel,
  ),
  _Feature(
    Icons.mic_none_rounded,
    'Karaoke',
    phone
        ? tr(
            'Lời chạy theo nhạc cỡ lớn.',
            'Large lyrics in time with the song.',
          )
        : tr(
            'Lời chạy theo nhạc cỡ lớn, tắt được giọng ca sĩ.',
            'Large synced lyrics, with the vocals turned down if you like.',
          ),
    (context, c) =>
        phone ? showTheaterModal(context, c) : c.openKaraokeOverlay(),
  ),
  _Feature(
    Icons.forum_outlined,
    'Spy Jam',
    phone
        ? tr(
            'Nhắn tin và tham gia cộng đồng.',
            'Message friends and join communities.',
          )
        : tr(
            'Phòng thoại, nhắn tin riêng, nghe chung với bạn bè.',
            'Voice rooms, private messages and listening with friends.',
          ),
    (_, c) => c.setSection(NavSection.spyjam),
  ),
  _Feature(
    Icons.phonelink_rounded,
    'Remote',
    phone
        ? tr(
            'Điều khiển Spytify trên máy tính.',
            'Control Spytify on your computer.',
          )
        : tr(
            'Điều khiển máy tính bằng điện thoại cùng Wi-Fi.',
            'Control this computer from a phone on the same Wi-Fi.',
          ),
    showRemoteModal,
  ),
];

class _RecapScreen extends StatefulWidget {
  const _RecapScreen({
    required this.controller,
    required this.pages,
    required this.firstLaunch,
  });

  final FerrumController controller;
  final List<_Page> pages;
  final bool firstLaunch;

  @override
  State<_RecapScreen> createState() => _RecapScreenState();
}

class _RecapScreenState extends State<_RecapScreen> {
  int _index = 0;
  int _feature = 0;
  ui.Image? _portrait;
  ui.Image? _vesper;
  bool _saving = false;
  String? _saved;

  FerrumController get c => widget.controller;
  _Page get _page => widget.pages[_index];
  bool get _isLast => _index == widget.pages.length - 1;
  bool get _afterUpdate => widget.pages.contains(_Page.news);

  @override
  void initState() {
    super.initState();
    if (widget.pages.contains(_Page.artist)) unawaited(_loadPortrait());
    if (_afterUpdate) unawaited(_loadVesper());
  }

  Future<void> _loadVesper() async {
    final data = await rootBundle.load('assets/vesper/face.webp');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    if (!mounted) return image.dispose();
    setState(() => _vesper = image);
  }

  Future<void> _loadPortrait() async {
    final artist = c.recap!.topArtists.first;
    final avatar = await ArtistAvatarService.fetch(artist.name)
        .timeout(const Duration(seconds: 4), onTimeout: () => null);
    for (final source in [avatar, artist.coverArt]) {
      if (source == null || source.isEmpty) continue;
      final image = await loadRecapImage(source);
      if (image == null) continue;
      if (!mounted) return image.dispose();
      setState(() => _portrait = image);
      return;
    }
  }

  @override
  void dispose() {
    _portrait?.dispose();
    _vesper?.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  void _go(int index) {
    if (index < 0) return;
    if (index >= widget.pages.length) return _close();
    setState(() => _index = index);
  }

  /// Người đã quen app mới chỉ cần xem các bước mới.
  void _openGuide(BuildContext context, FerrumController c) =>
      showOnboardingModal(context, c, whatsNew: !widget.firstLaunch);

  /// Đóng Recap rồi mở thứ khác bằng context của khung app phía dưới.
  void _leaveTo(void Function(BuildContext, FerrumController) open) {
    final navigator = Navigator.of(context);
    navigator.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator.mounted) open(navigator.context, c);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    String? message;
    try {
      final dir = AppPaths.userFilesDir;
      if (dir == null) throw const FileSystemException('No folder');
      final now = DateTime.now().toIso8601String().substring(0, 10);
      final file = File('$dir${Platform.pathSeparator}Spytify Recap $now.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(await renderRecapImage(c.recap!, c.palette));
      message = Platform.isIOS || Platform.isAndroid
          ? tr('Đã lưu vào thư mục Spytify', 'Saved to the Spytify folder')
          : tr('Đã lưu vào Downloads', 'Saved to Downloads');
    } catch (_) {
      message = tr('Chưa lưu được, thử lại', "Couldn't save, try again");
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = message;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) => CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (!_isLast) _go(_index + 1);
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _go(_index - 1),
        const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: c.palette.canvas,
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _layout(context, constraints.biggest),
          ),
        ),
      ),
    ),
  );

  Widget _layout(BuildContext context, Size size) {
    final p = c.palette;
    final phone = size.width < 760;
    final safe = MediaQuery.paddingOf(context);
    final margin = phone ? 20.0 : (size.width * 0.05).clamp(32.0, 72.0);
    final footer = phone ? 104.0 + safe.bottom : 120.0;

    final Rect art;
    double contentTop = 0;
    if (phone) {
      final top = safe.top + 56;
      final share = switch (_page) {
        _Page.hello || _Page.empty || _Page.hours => 0.46,
        _Page.look => 0.4,
        _ => 0.37,
      };
      contentTop = math.max(top + 90, size.height * share);
      final side = math.min(size.width * 0.77, contentTop - top - 12);
      art = _page == _Page.hours
          ? Rect.fromLTRB(margin, top, size.width - margin, contentTop - 34)
          : Rect.fromLTWH((size.width - side) / 2, top, side, side);
    } else if (_page == _Page.hours) {
      art = Rect.fromLTRB(
        margin,
        size.height * 0.46,
        size.width - margin,
        // Chừa chỗ cho nhãn giờ nằm trên hàng nút.
        math.min(size.height * 0.825, size.height - 142),
      );
    } else {
      final side = math.min(size.width * 0.42, size.height * 0.67);
      art = Rect.fromCenter(
        center: Offset(size.width - margin - side / 2, size.height * 0.46),
        width: side,
        height: side,
      );
    }

    final content = KeyedSubtree(
      key: ValueKey(_page),
      child: _content(phone: phone, size: size),
    );
    return Stack(
      children: [
        if (p.isGlass || p.isLunar)
          Positioned.fill(child: SpyGrainWave(controller: c)),
        Positioned.fill(
          child: Semantics(
            image: _page == _Page.hours,
            label: _page == _Page.hours
                ? tr('Biểu đồ giờ nghe', 'Listening hours chart')
                : null,
            child: RecapGrainView(
              shape: (
                _page,
                _page == _Page.news ? _feature : 0,
                _portrait,
                _vesper,
                p.isLunar,
              ),
              style: (size, p.mode, p.accent),
              build: () => _grains(art, MediaQuery.devicePixelRatioOf(context)),
            ),
          ),
        ),
        // Cánh hoa bay sau chữ để chữ luôn dễ đọc.
        if (p.isLunar)
          Positioned.fill(
            child: IgnorePointer(child: LunarPetalsOverlay(controller: c)),
          ),
        if (_page == _Page.hours)
          for (final hour in const [0, 6, 12, 18, 23])
            Positioned(
              left: art.left + (hour + 0.45) * art.width / 24 - 24,
              top: art.bottom + 8,
              width: 48,
              child: Text(
                '${hour}h',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
            ),
        Positioned(
          left: phone ? 0 : margin,
          right: phone || _page == _Page.hours
              ? (phone ? 0 : margin)
              : size.width - art.left + 32,
          top: phone ? contentTop : 84,
          bottom: footer,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 420),
            reverseDuration: Duration.zero,
            switchInCurve: Curves.easeOutCubic,
            layoutBuilder: (current, _) => current ?? const SizedBox(),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.04),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: content,
          ),
        ),
        // Vùng kéo cửa sổ, thay cho thanh tiêu đề đang bị che.
        if (!phone && Win32Bridge.drawsWindowFrame)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 68,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => Win32Bridge.dragWindow(),
              onDoubleTap: toggleWindowMaximized,
            ),
          ),
        Positioned(
          right: phone ? 8 : 16,
          top: phone ? safe.top + 4 : 16,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_isLast)
                _quietButton(tr('Bỏ qua', 'Skip'), _close)
              else if (phone && _afterUpdate)
                _quietButton(
                  tr('Xem hướng dẫn', 'Open the guide'),
                  () => _leaveTo(_openGuide),
                ),
              if (!phone && Win32Bridge.drawsWindowFrame) ...[
                const SizedBox(width: 12),
                SpyGlass(
                  palette: p,
                  blurEnabled: !c.profile.lowPowerEffects,
                  child: SpyWindowControls(controller: c),
                ),
              ],
            ],
          ),
        ),
        Positioned(
          left: margin,
          right: margin,
          bottom: phone ? 24 + safe.bottom : 44,
          child: _footer(phone: phone),
        ),
      ],
    );
  }

  FutureOr<RecapGrains> _grains(Rect art, double ratio) {
    final p = c.palette;
    final lunar = p.isLunar ? _lunarArt(p) : null;
    Future<RecapGrains> tet(void Function(Canvas) draw) =>
        RecapGrains.picture(art, RecapLunarArt.size, draw, ratio);
    Future<RecapGrains> portrait(ui.Image image) => RecapGrains.portrait(
      art,
      image,
      isLight: p.isLight,
      ratio: ratio,
      units: RecapLunarArt.size,
      frame: lunar?.wreath,
    );

    switch (_page) {
      case _Page.hello:
        return lunar == null
            ? RecapGrains.mark(art, p.accent, ratio)
            : tet(lunar.hat);
      case _Page.empty:
        return lunar == null
            ? RecapGrains.mark(art, p.accent, ratio)
            : tet(lunar.envelope);
      case _Page.artist:
        final image = _portrait;
        if (image != null) return portrait(image);
        return lunar == null
            ? RecapGrains.mark(art, p.accent, ratio)
            : tet(lunar.hat);
      case _Page.hours:
        return _hours(art, c.recap!, p, ratio);
      case _Page.look:
        return lunar == null
            ? RecapGrains.record(art, p.textPrimary, p.accent, ratio)
            : tet(lunar.lantern);
      case _Page.news:
        final vesper = _vesper;
        if (_feature == 0 && vesper != null) return portrait(vesper);
        return RecapGrains.icon(
          art,
          _features(phone: false)[_feature].icon,
          p.accent,
          ratio,
        );
    }
  }

  Widget _quietButton(String label, VoidCallback onTap) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: c.palette.textPrimary,
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      textStyle: const TextStyle(
        fontFamily: kSpyTextFont,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
    child: Text(label),
  );

  Widget _footer({required bool phone}) {
    final p = c.palette;
    final count = widget.pages.length;
    return Row(
      children: [
        if (count > 1)
          for (var i = 0; i < count; i++)
            Semantics(
              button: true,
              selected: i == _index,
              label: tr(
                'Trang ${i + 1} trên $count',
                'Page ${i + 1} of $count',
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _go(i),
                child: SizedBox(
                  width: phone ? 21 : 50,
                  height: 48,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: phone ? 17 : 44,
                      height: 6,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        color: i == _index ? p.textPrimary : p.borderStrong,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        const Spacer(),
        if (!phone && _index > 0) ...[
          SpyPillButton(
            palette: p,
            height: 54,
            label: tr('Quay lại', 'Back'),
            onTap: () => _go(_index - 1),
          ),
          const SizedBox(width: 10),
        ],
        if (!phone && _isLast && _afterUpdate) ...[
          SpyPillButton(
            palette: p,
            height: 54,
            label: tr('Xem hướng dẫn', 'Open the guide'),
            onTap: () => _leaveTo(_openGuide),
          ),
          const SizedBox(width: 10),
        ],
        SpyPillButton(
          palette: p,
          height: 54,
          primary: true,
          icon: _isLast && _afterUpdate ? Icons.play_arrow_rounded : null,
          label: !_isLast
              ? tr('Tiếp', 'Next')
              : _afterUpdate
              ? tr('Bắt đầu nghe', 'Start listening')
              : tr('Đóng', 'Close'),
          onTap: () => _go(_index + 1),
        ),
      ],
    );
  }

  Widget _content({required bool phone, required Size size}) {
    final p = c.palette;
    final titleSize = phone
        ? math.min(54.0, size.width * 0.138)
        : math.min(size.width * 0.07, size.height * 0.115).clamp(52.0, 104.0);
    final short = phone || size.height < 760;
    final gap = phone ? 14.0 : (short ? 18.0 : 28.0);

    Widget title(String text, {bool oneLine = false}) {
      final style = spyDisplayStyle(
        p,
        size: titleSize,
        weight: FontWeight.w800,
      ).copyWith(height: 1.04);
      final label = Text(text.toUpperCase(), style: style);
      return Semantics(
        header: true,
        label: text,
        excludeSemantics: true,
        child: oneLine
            ? FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: label,
              )
            : label,
      );
    }

    Widget lead(String text) => Text(
      text,
      style: TextStyle(
        fontSize: phone ? 16 : 20,
        height: 1.5,
        fontWeight: FontWeight.w500,
        color: p.textSecondary,
      ),
    );

    final children = switch (_page) {
      _Page.hello => [
        title(_helloTitle),
        SizedBox(height: gap),
        lead(_helloText),
      ],
      _Page.empty => [
        title(tr('Chưa có gì để tổng kết', 'Nothing to recap yet')),
        SizedBox(height: gap),
        lead(
          tr(
            'Nghe thêm vài bài rồi quay lại đây nhé.',
            'Play a few more songs, then come back.',
          ),
        ),
      ],
      _Page.artist => [
        title(c.recap!.topArtists.first.name, oneLine: true),
        const SizedBox(height: 8),
        lead(
          tr(
            'Nghệ sĩ bạn nghe nhiều nhất, ${_plays(c.recap!.topArtists.first.plays)}.',
            'Your top artist, ${_plays(c.recap!.topArtists.first.plays)}.',
          ),
        ),
        SizedBox(height: gap),
        for (final (index, track) in c.recap!.topTracks.indexed) ...[
          if (index > 0) Divider(height: 1, thickness: 1, color: p.border),
          _TopTrack(palette: p, track: track, compact: short),
        ],
      ],
      _Page.hours => [
        title(_habit(_peakHour(c.recap!)), oneLine: true),
        const SizedBox(height: 8),
        lead(_peakText(_peakHour(c.recap!))),
        SizedBox(height: phone ? 16 : math.min(gap, size.height * 0.02)),
        Wrap(
          spacing: phone ? 24 : 56,
          runSpacing: 12,
          children: [
            for (final (value, label) in _totals(c.recap!))
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: spyDisplayStyle(
                      p,
                      size: phone ? 38 : math.min(60, size.height * 0.066),
                      weight: FontWeight.w800,
                    ).copyWith(height: 1),
                  ),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: phone ? 14 : 16,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
          ],
        ),
        if (phone) ...[const SizedBox(height: 18), _saveButton()],
      ],
      _Page.look => [
        title(tr('Chọn áo cho\u00A0app', 'Pick a look')),
        SizedBox(height: gap),
        _LookPicker(controller: c, compact: short),
      ],
      _Page.news => [
        title(
          short
              ? tr('Có gì mới', "What's new")
              : tr('Thử mấy thứ\u00A0mới', 'Try something new'),
        ),
        SizedBox(height: phone ? 8 : 20),
        for (final (index, feature) in _features(phone: phone).indexed)
          _FeatureRow(
            palette: p,
            feature: feature,
            selected: index == _feature,
            onSelect: () => setState(() => _feature = index),
            onOpen: () => _leaveTo(feature.open),
          ),
      ],
    };

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    if (!phone && _page == _Page.hours) {
      return Stack(
        children: [
          Positioned(left: 0, right: 260, top: 8, child: column),
          Positioned(right: 0, top: 8, child: _saveButton()),
        ],
      );
    }
    return Align(
      alignment: phone ? Alignment.topLeft : Alignment.centerLeft,
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: phone ? 20 : 0),
        child: column,
      ),
    );
  }

  Widget _saveButton() => Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    heightFactor: 1,
    child: SpyPillButton(
      palette: c.palette,
      height: 54,
      icon: Icons.download_rounded,
      busy: _saving,
      label: _saved ?? tr('Lưu ảnh Recap', 'Save Recap image'),
      onTap: _save,
    ),
  );

  /// Vừa cài, chưa có nhạc cũ nào.
  bool get _isNew =>
      widget.firstLaunch &&
      (c.recap?.totalPlays ?? 0) == 0 &&
      c.favorites.isEmpty;

  String get _helloTitle => c.palette.isLunar
      ? tr('Chúc mừng năm\u00A0mới', 'Happy Lunar New\u00A0Year')
      : _isNew
      ? tr('Chào mừng đến Spytify', 'Welcome to Spytify')
      : tr('Spytify vừa có\u00A0áo\u00A0mới', 'Spytify has a new\u00A0look');

  String get _helloText {
    if (_isNew) {
      return tr(
        'Chọn giao diện, xem qua vài tính năng rồi nghe nhạc thôi.',
        'Pick a look, see a few features, then play some music.',
      );
    }
    // Chỉ bản 1.5.9 trên Windows có thư viện cũ để chép sang.
    if (widget.firstLaunch && Platform.isWindows) {
      final liked = c.favorites.length;
      return tr(
        'App được làm lại từ đầu. $liked bài yêu thích và lịch sử nghe từ bản 1.5.9 đã được chuyển sang.',
        'The app was rebuilt from scratch. Your $liked liked songs and listening history from 1.5.9 came along.',
      );
    }
    return tr(
      'Bản $kSpytifyVersionLabel có thêm giao diện Tết, và Vesper-07 chọn nhạc theo tâm trạng của bạn.',
      'Version $kSpytifyVersionLabel adds a Lunar New Year look, and Vesper-07 picks music for your mood.',
    );
  }
}

class _TopTrack extends StatelessWidget {
  const _TopTrack({
    required this.palette,
    required this.track,
    required this.compact,
  });

  final SpyPalette palette;
  final RecapTrackDto track;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return SizedBox(
      height: compact ? 56 : 66,
      child: Row(
        children: [
          SizedBox.square(
            dimension: compact ? 42 : 48,
            child: SpyArt(palette: p, url: track.coverArt, label: track.artist),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            _plays(track.plays),
            style: TextStyle(fontSize: 15, color: p.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _LookPicker extends StatelessWidget {
  const _LookPicker({required this.controller, required this.compact});

  final FerrumController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final gap = compact ? 8.0 : 12.0;
            final width = (constraints.maxWidth - gap * 2) / 3;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final (mode, label) in [
                  (SpyThemeMode.lunar, tr('Tết', 'Lunar')),
                  (SpyThemeMode.lunarLight, tr('Tết sáng', 'Lunar light')),
                  (SpyThemeMode.liquidGlass, 'Liquid Glass'),
                  (SpyThemeMode.dark, tr('Đen', 'Black')),
                  (SpyThemeMode.light, tr('Trắng', 'White')),
                  (SpyThemeMode.christmas, tr('Giáng sinh', 'Christmas')),
                ])
                  if (c.isThemeOffered(mode))
                    SizedBox(width: width, child: _tile(mode, label)),
              ],
            );
          },
        ),
        SizedBox(height: compact ? 14 : 24),
        Wrap(
          spacing: compact ? 0 : 8,
          runSpacing: 4,
          children: [for (final preset in kSpyAccentPresets) _swatch(preset)],
        ),
        if (!compact) ...[
          const SizedBox(height: 20),
          Text(
            tr(
              'Đổi lại lúc nào cũng được trong mục Giao diện.',
              'You can change this any time in Theme.',
            ),
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        ],
      ],
    );
  }

  Widget _tile(SpyThemeMode mode, String label) {
    final c = controller;
    final p = c.palette;
    final preview = SpyPalette.of(mode, p.accent);
    final selected = c.themeMode == mode;
    final shape = BorderRadius.circular(compact ? 22 : 28);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: preview.isGlass ? preview.canvas : preview.surface,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => c.setThemeMode(mode),
          child: Ink(
            child: CustomPaint(
              painter: preview.isLunar ? _TileBloom(_lunarArt(preview)) : null,
              child: Container(
                height: compact ? 72 : 96,
                padding: EdgeInsets.all(compact ? 12 : 16),
                alignment: Alignment.bottomLeft,
                decoration: BoxDecoration(
                  borderRadius: shape,
                  border: Border.all(
                    color: selected ? p.accent : p.borderStrong,
                    width: selected ? 3 : 1,
                  ),
                ),
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 14 : 16,
                    fontWeight: FontWeight.w700,
                    color: preview.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _swatch(SpyAccentPreset preset) {
    final c = controller;
    final p = c.palette;
    final color = preset.resolve(isLight: p.isLight);
    final selected = c.accentPreset.id == preset.id;
    return Semantics(
      button: true,
      selected: selected,
      label: tr(preset.label, preset.labelEn),
      child: InkResponse(
        onTap: () => c.setAccentPreset(preset),
        radius: 28,
        child: SizedBox.square(
          dimension: compact ? 40 : 52,
          child: Padding(
            padding: EdgeInsets.all(compact ? 3 : 2),
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 24,
                      color: SpyPalette.of(p.mode, color).onAccent,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Nhành hoa ở góc ô chọn theme Tết.
class _TileBloom extends CustomPainter {
  const _TileBloom(this.art);

  final RecapLunarArt art;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(1.0, size.width / 150);
    canvas
      ..saveLayer(Offset.zero & size, Paint())
      ..translate(size.width, 0)
      ..scale(scale);
    art
      ..blossom(canvas, const Offset(-20, 18), 17, 0.2)
      ..blossom(canvas, const Offset(-46, 14), 10, 0.8)
      ..blossom(canvas, const Offset(-13, 43), 8, 0.4);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TileBloom old) =>
      old.art.petal != art.petal || old.art.red != art.red;
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.palette,
    required this.feature,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
  });

  final SpyPalette palette;
  final _Feature feature;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final shape = BorderRadius.circular(26);
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? p.surfaceElevated : Colors.transparent,
        borderRadius: shape,
        child: InkWell(
          borderRadius: shape,
          onTap: selected ? onOpen : onSelect,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
            child: Row(
              children: [
                Icon(feature.icon, size: 26, color: p.textPrimary),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        feature.title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        feature.note,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Visibility.maintain(
                  visible: selected,
                  child: Text(
                    tr('Mở', 'Open'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ảnh PNG 1080 x 1350 để lưu hoặc gửi bạn bè.
Future<Uint8List> renderRecapImage(RecapSummaryDto recap, SpyPalette p) async {
  const width = 1080.0, height = 1350.0, margin = 76.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(
      const Rect.fromLTWH(0, 0, width, height),
      Paint()..color = p.canvas,
    );

  /// Viết một dòng tại [x], [y] rồi trả về bề ngang của nó.
  double write(
    String text,
    double x,
    double y,
    TextStyle style, {
    double maxWidth = width - margin * 2,
    bool alignRight = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, Offset(alignRight ? x - painter.width : x, y));
    final used = painter.width;
    painter.dispose();
    return used;
  }

  TextStyle display(double size) =>
      spyDisplayStyle(p, size: size, weight: FontWeight.w800);
  TextStyle body(double size, {bool bold = false}) => TextStyle(
    fontFamily: kSpyTextFont,
    fontSize: size,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
    color: bold ? p.textPrimary : p.textSecondary,
  );

  final peak = _peakHour(recap);
  write('Spytify Recap', margin, 70, body(32, bold: true));
  write(_habit(peak).toUpperCase(), margin, 124, display(140));
  write(_peakText(peak), margin, 288, body(32));
  const corner = Rect.fromLTWH(width - margin - 216, 56, 216, 216);
  paintRecapGrains(
    canvas,
    p.isLunar
        ? await RecapGrains.picture(
            corner,
            RecapLunarArt.size,
            _lunarArt(p).hat,
            1,
            columns: 72,
          )
        : RecapGrains.mark(corner.deflate(13), p.accent, 1),
  );

  var x = margin;
  for (final (value, label) in _totals(recap)) {
    final a = write(value, x, 366, display(76));
    final b = write(label, x, 452, body(26));
    x += math.max(a, b) + 72;
  }

  const chart = Rect.fromLTRB(margin, 530, width - margin, 790);
  paintRecapGrains(canvas, await _hours(chart, recap, p, 1));
  for (final hour in const [0, 6, 12, 18]) {
    write('${hour}h', chart.left + hour * chart.width / 24, 802, body(24));
  }

  write(
    recap.topArtists.first.name.toUpperCase(),
    margin,
    872,
    display(64),
    maxWidth: 620,
  );
  write(
    _plays(recap.topArtists.first.plays),
    width - margin,
    896,
    body(28),
    alignRight: true,
  );
  for (final (index, track) in recap.topTracks.indexed) {
    final y = 966.0 + index * 66;
    write('${track.title}  ', margin, y, body(30, bold: true), maxWidth: 480);
    write(track.artist, margin + 500, y + 2, body(27), maxWidth: 260);
    write(
      _plays(track.plays),
      width - margin,
      y + 2,
      body(27),
      alignRight: true,
    );
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(width.toInt(), height.toInt());
  picture.dispose();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}
