import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/l10n/app_strings.dart';
import 'package:spytify_ferrum/screens/catalog_screen.dart';
import 'package:spytify_ferrum/screens/home_screen.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/screens/search_screen.dart';
import 'package:spytify_ferrum/screens/settings_screen.dart';
import 'package:spytify_ferrum/screens/spyjam_screen.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/equalizer_modal.dart';
import 'package:spytify_ferrum/widgets/liquid_glass_slider.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';
import 'package:spytify_ferrum/widgets/song_color_field.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/theater_modal.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';
import 'package:spytify_ferrum/widgets/vesper_perch.dart';

/// Chừa chỗ cuối trang cho menu và trình phát nổi.
class SpyMobileShell extends StatelessWidget {
  const SpyMobileShell({super.key, required this.controller});

  final FerrumController controller;

  Widget _buildActiveNonSpyJam() {
    switch (controller.section) {
      case NavSection.home:
        return HomeScreen(controller: controller, compact: true);
      case NavSection.search:
        return SearchScreen(controller: controller, compact: true);
      case NavSection.library:
        return LibraryScreen(controller: controller, compact: true);
      case NavSection.settings:
        return SettingsScreen(controller: controller, compact: true);
      case NavSection.catalog:
        return CatalogScreen(controller: controller, compact: true);
      case NavSection.spyjam:
        return const SizedBox.shrink();
    }
  }

  Widget _buildBody() {
    final c = controller;
    final inSpyJam = c.section == NavSection.spyjam;
    if (!c.spyJamMounted && !inSpyJam) {
      return _buildActiveNonSpyJam();
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!inSpyJam) _buildActiveNonSpyJam(),
        Offstage(
          offstage: !inSpyJam,
          child: ExcludeSemantics(
            excluding: !inSpyJam,
            child: ExcludeFocus(
              excluding: !inSpyJam,
              child: SpyJamScreen(
                key: const ValueKey('mobile-spyjam-screen'),
                controller: c,
                compact: true,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, controller.downloads]),
    builder: (context, _) => _layout(context),
  );

  Widget _layout(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final snap = c.snapshot;
    final download = c.downloads.shown;
    final sess = c.authSession;
    final initial = sess.authenticated && sess.displayName.trim().isNotEmpty
        ? sess.displayName.trim()[0].toUpperCase()
        : 'S';

    final view = MediaQuery.of(context);
    // Bàn phím đang mở thì nhường chỗ, không để menu nổi đè lên ô nhập.
    final typing = view.viewInsets.bottom > 0;
    final edge = view.padding.bottom > 0 ? view.padding.bottom : 12.0;
    // Phòng nghe hoặc khung chat mobile chiếm trọn màn hình.
    final inRoom =
        c.inListeningRoom ||
        (c.section == NavSection.spyjam && c.spyJamMobileFullScreenChat);
    final dockHeight = typing
        ? 0.0
        : inRoom
        ? edge
        : edge +
              _navHeight +
              (snap.hasTrack ? _playerHeight + 8 : 0) +
              (download != null ? _downloadHeight + 8 : 0);

    return SafeArea(
      bottom: false,
      child: Stack(
        children: [
          Column(
            children: [
              if (!inRoom)
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                  child: SizedBox(
                    height: 56,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
                    child: Row(
                      children: [
                        SpyIcon('spytify_mark', size: 28, color: p.textPrimary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              text: 'Spytify',
                              style: spyDisplayStyle(p, size: 24),
                              children: [
                                TextSpan(
                                  text: '  $kSpytifyVersionLabel',
                                  style: TextStyle(
                                    fontFamily: kSpyTextFont,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w400,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (snap.hasTrack)
                          IconButton(
                            tooltip: tr('Màn hình chờ', 'Standby mode'),
                            onPressed: c.openStandby,
                            color: p.textPrimary,
                            iconSize: 21,
                            icon: const Icon(Icons.nights_stay_outlined),
                          ),
                        TourTarget(
                          spot: TourSpot.remote,
                          child: IconButton(
                            tooltip: 'Remote LAN',
                            onPressed: () => showRemoteModal(context, c),
                            color: p.textPrimary,
                            iconSize: 22,
                            icon: const Icon(Icons.phonelink_rounded),
                          ),
                        ),
                        TourTarget(
                          spot: TourSpot.appearance,
                          child: IconButton(
                            tooltip: tr('Giao diện', 'Appearance'),
                            onPressed: () => showAppearanceDialog(context, c),
                            color: p.textPrimary,
                            iconSize: 22,
                            icon: const Icon(Icons.palette_outlined),
                          ),
                        ),
                        IconButton(
                          tooltip: tr(
                            'Hồ sơ và cài đặt',
                            'Profile and settings',
                          ),
                          onPressed: () => _go(NavSection.settings),
                          icon: _buildProfileAvatar(p, initial),
                        ),
                      ],
                    ),
                  ),
                ),
                ),
              Expanded(
                child: MediaQuery(
                  data: view.copyWith(
                    padding: view.padding.copyWith(bottom: dockHeight),
                  ),
                  child: Builder(
                    builder: (context) => VesperPerch.reserve(
                      context,
                      c,
                      compact: true,
                      child: _buildBody(),
                    ),
                  ),
                ),
              ),
            ],
          ),
          // Nội dung chìm dần sau các thanh kính, chữ không lòi ra ở khe giữa.
          if (!typing && !inRoom && p.isLiquidGlass)
            Positioned.fill(
              child: IgnorePointer(
                child: SongColorField(
                  controller: c,
                  bottomFade: dockHeight + 28,
                ),
              ),
            ),
          if (!typing)
            Positioned(
              right: 4,
              bottom: dockHeight + 6,
              child: VesperPerch(controller: c, compact: true),
            ),
          if (!typing && !inRoom)
            Positioned(
              left: 12,
              right: 12,
              bottom: edge,
              child: BackdropGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (download != null) ...[
                      DownloadPill(
                        controller: c,
                        batch: download,
                        height: _downloadHeight,
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (snap.hasTrack) ...[
                      _MobilePlayer(controller: c, height: _playerHeight),
                      const SizedBox(height: 8),
                    ],
                    _buildNav(p),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  static const double _navHeight = 68;
  static const double _playerHeight = 64;
  static const double _downloadHeight = 44;

  void _go(NavSection next) {
    FocusManager.instance.primaryFocus?.unfocus();
    controller.setSection(next);
  }

  static final Map<String, Uint8List> _avatarDataUriCache = {};

  static Uint8List? _decodeAvatarDataUri(String raw) {
    final cached = _avatarDataUriCache[raw];
    if (cached != null) return cached;
    final comma = raw.indexOf(',');
    if (comma <= 0) return null;
    try {
      final bytes = base64Decode(raw.substring(comma + 1));
      if (_avatarDataUriCache.length > 16) {
        _avatarDataUriCache.remove(_avatarDataUriCache.keys.first);
      }
      _avatarDataUriCache[raw] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _buildProfileAvatar(SpyPalette p, String initial) {
    final c = controller;
    final selected = c.section == NavSection.settings;
    final fallback = CircleAvatar(
      radius: 16,
      backgroundColor: selected ? p.accent : p.surfaceElevated,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: selected ? p.onAccent : p.textPrimary,
        ),
      ),
    );
    Widget content = fallback;
    final raw = c.authSession.authenticated
        ? c.profileAvatarPath?.trim()
        : null;
    if (raw != null && raw.isNotEmpty) {
      if (raw.startsWith('data:image/')) {
        final bytes = _decodeAvatarDataUri(raw);
        if (bytes != null) {
          content = ClipOval(
            child: Image.memory(
              bytes,
              width: 32,
              height: 32,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => fallback,
              cacheWidth: 128,
            ),
          );
        }
      } else if (raw.startsWith('http://') || raw.startsWith('https://')) {
        content = ClipOval(
          child: Image.network(
            raw,
            width: 32,
            height: 32,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => fallback,
            cacheWidth: 128,
          ),
        );
      } else {
        final file = File(raw);
        if (file.existsSync()) {
          content = ClipOval(
            child: Image.file(
              file,
              width: 32,
              height: 32,
              gaplessPlayback: true,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
              cacheWidth: 128,
            ),
          );
        }
      }
    }
    if (!selected) return content;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: p.accent, width: 2),
      ),
      child: SizedBox(width: 28, height: 28, child: content),
    );
  }

  Widget _buildNav(SpyPalette p) {
    final c = controller;
    final s = AppStrings.of(c.locale);
    final useLiquid = p.isLiquidGlass && !c.profile.lowPowerEffects;
    final navSections = const [
      NavSection.home,
      NavSection.search,
      NavSection.library,
      NavSection.spyjam,
    ];
    final selectedIdx = switch (c.section) {
      NavSection.home => 0,
      NavSection.search => 1,
      NavSection.library || NavSection.catalog => 2,
      NavSection.spyjam => 3,
      NavSection.settings => -1,
    };
    final row = Row(
      children: [
        Expanded(
          child: _MobileNavTab(
            palette: p,
            label: s.homeShort,
            icon: Icons.graphic_eq_rounded,
            selected: c.section == NavSection.home,
            liquidMode: useLiquid,
            onTap: () => _go(NavSection.home),
          ),
        ),
        Expanded(
          child: TourTarget(
            spot: TourSpot.search,
            child: _MobileNavTab(
              palette: p,
              label: s.search,
              icon: Icons.search_rounded,
              selected: c.section == NavSection.search,
              liquidMode: useLiquid,
              onTap: () => _go(NavSection.search),
            ),
          ),
        ),
        Expanded(
          child: TourTarget(
            spot: TourSpot.library,
            child: _MobileNavTab(
              palette: p,
              label: s.libraryShort,
              icon: Icons.library_music_outlined,
              selected:
                  c.section == NavSection.library ||
                  c.section == NavSection.catalog,
              liquidMode: useLiquid,
              onTap: () => _go(NavSection.library),
            ),
          ),
        ),
        Expanded(
          child: TourTarget(
            spot: TourSpot.spyJam,
            child: _MobileNavTab(
              palette: p,
              label: s.spyjam,
              icon: Icons.forum_outlined,
              selected: c.section == NavSection.spyjam,
              live: c.inVoiceCall,
              badgeCount: c.unreadMessageCount,
              liquidMode: useLiquid,
              onTap: () => _go(NavSection.spyjam),
            ),
          ),
        ),
      ],
    );
    return SizedBox(
      height: _navHeight,
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: _navHeight / 2,
        rim: 6,
        child: useLiquid
            ? LiquidGlassSlidingBar(
                palette: p,
                itemCount: navSections.length,
                selectedIndex: selectedIdx,
                radius: (_navHeight - 12) / 2,
                inset: const EdgeInsets.all(2),
                enableDragScrub: true,
                onSelectIndex: (idx) => _go(navSections[idx]),
                child: row,
              )
            : row,
      ),
    );
  }
}

/// Trình phát thu gọn nổi trên menu, chạm vào để mở màn hình đang phát.
class _MobilePlayer extends StatelessWidget {
  const _MobilePlayer({required this.controller, required this.height});

  final FerrumController controller;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final snap = c.snapshot;
    return SizedBox(
      height: height,
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: height / 2,
        rim: 6,
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            children: [
              Expanded(
                child: TourTarget(
                  spot: TourSpot.karaoke,
                  child: InkWell(
                    onTap: () => showTheaterModal(context, c),
                    child: Row(
                      children: [
                        const SizedBox(width: 6),
                        buildTrackArtwork(
                          url: snap.coverArt,
                          palette: p,
                          size: 42,
                          radius: 18,
                          active: snap.isPlaying,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                snap.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                c.playbackFailed
                                    ? tr(
                                        'Không phát được, bấm phát để thử lại',
                                        'Could not play, press play to retry',
                                      )
                                    : c.nowPlayingCredit,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: tr('Equalizer & Âm thanh', 'Equalizer & Sound'),
                onPressed: () => showEqualizerModal(context, c),
                color: snap.eqEnabled ? p.accent : p.textPrimary,
                icon: const Icon(Icons.tune_rounded),
              ),
              TourTarget(
                spot: TourSpot.queue,
                child: IconButton(
                  tooltip: tr('Hàng đợi', 'Queue'),
                  onPressed: () => showQueueModal(context, c),
                  color: p.textPrimary,
                  icon: const Icon(Icons.queue_music_rounded),
                ),
              ),
              IconButton.filled(
                tooltip: snap.isPlaying
                    ? tr('Tạm dừng', 'Pause')
                    : tr('Phát', 'Play'),
                onPressed: c.togglePause,
                style: IconButton.styleFrom(
                  backgroundColor: p.playFill,
                  foregroundColor: p.onPlayFill,
                ),
                icon: Icon(
                  snap.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
              IconButton(
                tooltip: tr('Bài tiếp', 'Next'),
                onPressed: snap.queueLen > 1 ? c.nextTrack : null,
                color: p.textPrimary,
                icon: const Icon(Icons.skip_next_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileNavTab extends StatelessWidget {
  const _MobileNavTab({
    required this.palette,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.live = false,
    this.badgeCount = 0,
    this.liquidMode = false,
  });

  final SpyPalette palette;
  final String label;
  final IconData icon;
  final bool selected;
  final bool live;
  final int badgeCount;
  final bool liquidMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? (liquidMode ? palette.textPrimary : palette.onAccent)
        : palette.textPrimary;
    final shape = BorderRadius.circular(28);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: (selected && !liquidMode)
            ? palette.accent
            : Colors.transparent,
        borderRadius: shape,
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              badgeCount > 0
                  ? Badge.count(
                      count: badgeCount,
                      maxCount: 99,
                      backgroundColor: palette.danger,
                      textColor: Colors.white,
                      child: Icon(icon, size: 22, color: color),
                    )
                  : Badge(
                      isLabelVisible: live,
                      backgroundColor: palette.success,
                      smallSize: 8,
                      child: Icon(icon, size: 22, color: color),
                    ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
