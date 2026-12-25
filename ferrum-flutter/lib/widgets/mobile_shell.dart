import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/l10n/app_strings.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/onboarding_modal.dart';
import 'package:spytify_ferrum/widgets/queue_modal.dart';
import 'package:spytify_ferrum/widgets/recap_modal.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spyjam_dialogs.dart';
import 'package:spytify_ferrum/widgets/theater_modal.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

/// Chừa chỗ cuối trang cho menu và trình phát nổi.
EdgeInsets _bodyPadding(BuildContext context) =>
    EdgeInsets.fromLTRB(14, 14, 14, 24 + MediaQuery.paddingOf(context).bottom);

class SpyMobileShell extends StatelessWidget {
  const SpyMobileShell({super.key, required this.controller});

  final FerrumController controller;

  Widget _buildBody() {
    switch (controller.section) {
      case NavSection.home:
        return _MobileHomeBody(controller: controller);
      case NavSection.search:
        return _MobileSearchBody(controller: controller);
      case NavSection.library:
        return _MobileLibraryBody(controller: controller);
      case NavSection.spyjam:
        return _MobileSpyJamBody(controller: controller);
      case NavSection.settings:
        return _MobileProfileBody(controller: controller);
      case NavSection.catalog:
        return _MobileCatalogBody(controller: controller);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final snap = c.snapshot;
    final sess = c.authSession;
    final initial = sess.authenticated && sess.displayName.trim().isNotEmpty
        ? sess.displayName.trim()[0].toUpperCase()
        : 'S';

    final view = MediaQuery.of(context);
    // Bàn phím đang mở thì nhường chỗ, không để menu nổi đè lên ô nhập.
    final typing = View.of(context).viewInsets.bottom > 0;
    final edge = view.padding.bottom > 0 ? view.padding.bottom : 12.0;
    final dockHeight = typing
        ? 0.0
        : edge + _navHeight + (snap.hasTrack ? _playerHeight + 8 : 0);

    return SafeArea(
      bottom: false,
      child: Stack(
        children: [
          Column(
            children: [
              SizedBox(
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
                                text: '  $kSpytifyFerrumMobileBadge',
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
                      IconButton(
                        tooltip: 'Remote LAN',
                        onPressed: () => showRemoteModal(context, c),
                        color: p.textPrimary,
                        iconSize: 22,
                        icon: const Icon(Icons.phonelink_rounded),
                      ),
                      IconButton(
                        tooltip: 'Giao diện',
                        onPressed: () => showAppearanceDialog(context, c),
                        color: p.textPrimary,
                        iconSize: 22,
                        icon: const Icon(Icons.palette_outlined),
                      ),
                      IconButton(
                        tooltip: 'Hồ sơ và cài đặt',
                        onPressed: () => c.setSection(NavSection.settings),
                        icon: CircleAvatar(
                          radius: 16,
                          backgroundColor: c.section == NavSection.settings
                              ? p.accent
                              : p.surfaceElevated,
                          child: Text(
                            initial,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: c.section == NavSection.settings
                                  ? p.onAccent
                                  : p.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: MediaQuery(
                  data: view.copyWith(
                    padding: view.padding.copyWith(bottom: dockHeight),
                  ),
                  child: _buildBody(),
                ),
              ),
            ],
          ),
          if (!typing)
            Positioned(
              left: 12,
              right: 12,
              bottom: edge,
              child: BackdropGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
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

  Widget _buildNav(SpyPalette p) {
    final c = controller;
    final s = AppStrings.of(c.locale);
    return SizedBox(
      height: _navHeight,
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: _navHeight / 2,
        rim: 6,
        child: Row(
          children: [
            _MobileNavTab(
              palette: p,
              label: s.homeShort,
              icon: Icons.graphic_eq_rounded,
              selected: c.section == NavSection.home,
              onTap: () => c.setSection(NavSection.home),
            ),
            _MobileNavTab(
              palette: p,
              label: s.search,
              icon: Icons.search_rounded,
              selected: c.section == NavSection.search,
              onTap: () => c.setSection(NavSection.search),
            ),
            _MobileNavTab(
              palette: p,
              label: s.libraryShort,
              icon: Icons.library_music_outlined,
              selected: c.section == NavSection.library,
              onTap: () => c.setSection(NavSection.library),
            ),
            _MobileNavTab(
              palette: p,
              label: s.spyjam,
              icon: Icons.forum_outlined,
              selected: c.section == NavSection.spyjam,
              live: c.inVoiceCall,
              onTap: () => c.setSection(NavSection.spyjam),
            ),
          ],
        ),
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
                              snap.artist,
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
              IconButton(
                tooltip: 'Hàng đợi',
                onPressed: () => showQueueModal(context, c),
                color: p.textPrimary,
                icon: const Icon(Icons.queue_music_rounded),
              ),
              IconButton.filled(
                tooltip: snap.isPlaying ? 'Tạm dừng' : 'Phát',
                onPressed: c.togglePause,
                style: IconButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.onAccent,
                ),
                icon: Icon(
                  snap.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
              IconButton(
                tooltip: 'Bài tiếp',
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

class _MobileHomeBody extends StatelessWidget {
  const _MobileHomeBody({required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final tracks = c.smartDjTracks;
    final artists = const [
      'Sơn Tùng M-TP',
      'Bruno Mars',
      'Billie Eilish',
      'Vũ.',
      'Taylor Swift',
    ];

    return ListView(
      padding: _bodyPadding(context),
      children: [
        Text(
          'Trang chủ & Smart DJ',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'ARTIST MIX · SMART DJ',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: p.accent,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Sơn Tùng M-TP',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tuyển tập giai điệu thịnh hành dành riêng cho bạn',
                style: TextStyle(fontSize: 11.5, color: p.textMuted),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: tracks.isNotEmpty
                    ? () => c.playTrack(tracks.first, queue: tracks)
                    : () => c.loadSmartDj(c.selectedMood),
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.onAccent,
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 17),
                label: const Text(
                  'Phát Album Mix',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Your Top Artists',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: artists.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, idx) {
              final name = artists[idx];
              return Container(
                width: 104,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  children: [
                    SizedBox(
                      width: 68,
                      height: 68,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SpyCoverImage(
                          assetPath: refArtFor(name),
                          fit: BoxFit.cover,
                          fallback: Container(
                            color: p.surfaceElevated,
                            alignment: Alignment.center,
                            child: Icon(Icons.person_rounded, color: p.accent),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        if (tracks.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            'Gợi ý Smart DJ',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          for (final t in tracks.take(8))
            _MobileTrackTile(controller: c, track: t, queue: tracks),
        ],
      ],
    );
  }
}

class _MobileSearchBody extends StatefulWidget {
  const _MobileSearchBody({required this.controller});

  final FerrumController controller;

  @override
  State<_MobileSearchBody> createState() => _MobileSearchBodyState();
}

class _MobileSearchBodyState extends State<_MobileSearchBody> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final list = c.searchFilter == 'local' ? c.localTracks : c.searchResults;

    return ListView(
      padding: _bodyPadding(context),
      children: [
        TextField(
          controller: _ctrl,
          onSubmitted: (q) => c.search(q),
          style: TextStyle(fontSize: 13, color: p.textPrimary),
          decoration: InputDecoration(
            hintText: 'Tìm bài hát, nghệ sĩ...',
            hintStyle: TextStyle(fontSize: 12.5, color: p.textMuted),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 18,
              color: p.textMuted,
            ),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in const [
                ('all', 'Tất cả'),
                ('youtube', 'YouTube'),
                ('soundcloud', 'SoundCloud'),
                ('audius', 'Audius'),
                ('local', 'Bộ nhớ máy'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(f.$2, style: const TextStyle(fontSize: 11)),
                    selected: c.searchFilter == f.$1,
                    onSelected: (_) => c.setSearchFilter(f.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                'Nhập từ khóa để tìm nhạc đa nguồn.',
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
            ),
          )
        else
          for (final t in list)
            _MobileTrackTile(controller: c, track: t, queue: list),
      ],
    );
  }
}

class _MobileLibraryBody extends StatelessWidget {
  const _MobileLibraryBody({required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final tracks = switch (c.libraryTab) {
      2 => c.localTracks,
      0 => c.favorites,
      _ => c.favorites.isNotEmpty ? c.favorites : c.smartDjTracks,
    };

    return ListView(
      padding: _bodyPadding(context),
      children: [
        Text(
          'Kho nhạc',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final tab in const [
                (3, 'Album của bạn'),
                (0, 'Yêu thích'),
                (2, 'Nhạc trên máy'),
                (4, 'YouTube'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(tab.$2, style: const TextStyle(fontSize: 11)),
                    selected: c.libraryTab == tab.$1,
                    onSelected: (_) => c.setLibraryTab(tab.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (c.libraryTab == 3 && c.albums.isNotEmpty)
          for (final alb in c.albums)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.album_rounded, color: p.accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          alb.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          '${alb.trackCount} bài hát',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
        else if (tracks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                'Chưa có bài hát trong mục này.',
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
            ),
          )
        else
          for (final t in tracks)
            _MobileTrackTile(controller: c, track: t, queue: tracks),
      ],
    );
  }
}

class _MobileSpyJamBody extends StatefulWidget {
  const _MobileSpyJamBody({required this.controller});

  final FerrumController controller;

  @override
  State<_MobileSpyJamBody> createState() => _MobileSpyJamBodyState();
}

class _MobileSpyJamBodyState extends State<_MobileSpyJamBody> {
  final TextEditingController _msgCtrl = TextEditingController();

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final servers = c.spyServers;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Spy Jam',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => c.toggleVoiceCall(roomName: 'Phòng Chill'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.inVoiceCall ? p.success : p.textPrimary,
                  side: BorderSide(color: c.inVoiceCall ? p.success : p.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                ),
                icon: const Icon(Icons.headphones_rounded, size: 14),
                label: Text(
                  c.inVoiceCall ? 'Đang thoại' : 'Vào thoại',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Cài đặt Thoại & Video',
                onPressed: () => showVoiceVideoSettingsDialog(context, c, p),
                iconSize: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                icon: Icon(Icons.tune_rounded, color: p.textSecondary),
              ),
            ],
          ),
        ),
        if (servers.isNotEmpty)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final s in servers)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(s.name, style: const TextStyle(fontSize: 11)),
                      selected: s.id == c.activeServerId,
                      onSelected: (_) => c.selectServer(s.id),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: c.spyMessages.isEmpty
              ? Center(
                  child: Text(
                    'Chưa có tin nhắn trong kênh.',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(14),
                  itemCount: c.spyMessages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final m = c.spyMessages[idx];
                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.senderName,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: p.accent,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            m.body,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            14,
            6,
            14,
            10 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _msgCtrl,
                  style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                  decoration: const InputDecoration(
                    hintText: 'Nhắn tin Spy Jam...',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  final text = _msgCtrl.text.trim();
                  if (text.isEmpty) return;
                  _msgCtrl.clear();
                  c.sendSpyJamMessage(text);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.onAccent,
                ),
                child: const Text('Gửi', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MobileProfileBody extends StatelessWidget {
  const _MobileProfileBody({required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final sess = c.authSession;
    final name = sess.authenticated && sess.displayName.trim().isNotEmpty
        ? sess.displayName.trim()
        : 'Khách';

    return ListView(
      padding: _bodyPadding(context),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: p.accent,
                child: Text(
                  name[0].toUpperCase(),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: p.onAccent,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      sess.authenticated ? sess.email : 'Chế độ cục bộ',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: () {
                  if (sess.authenticated) {
                    c.signOut();
                  } else {
                    showAuthModal(context, c);
                  }
                },
                child: Text(
                  sess.authenticated ? 'Đăng xuất' : 'Đăng nhập',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Giao diện & Chủ đề',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        SpyAppearancePicker(controller: c),
        const SizedBox(height: 16),
        Text(
          'Crossfade (${c.crossfadeSecs}s)',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final sec in const [0, 3, 5, 8, 12])
              ChoiceChip(
                label: Text('${sec}s', style: const TextStyle(fontSize: 11)),
                selected: c.crossfadeSecs == sec,
                onSelected: (_) => c.setCrossfadeSecs(sec),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => c.setLocale(c.locale == 'vi' ? 'en' : 'vi'),
              icon: const Icon(Icons.public_rounded, size: 15),
              label: Text(
                c.locale == 'vi' ? 'Tiếng Việt' : 'English',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => showRecapModal(context, c),
              icon: const Icon(Icons.auto_awesome_rounded, size: 15),
              label: const Text(
                'Spytify Recap',
                style: TextStyle(fontSize: 11.5),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => showOnboardingModal(context, c),
              icon: const Icon(Icons.explore_outlined, size: 15),
              label: const Text('Hướng dẫn', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
      ],
    );
  }
}

class _MobileCatalogBody extends StatelessWidget {
  const _MobileCatalogBody({required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final tracks = c.catalogOverview?.tracks ?? c.smartDjTracks;

    return ListView(
      padding: _bodyPadding(context),
      children: [
        Text(
          'Spytify Artist',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        for (final t in tracks)
          _MobileTrackTile(controller: c, track: t, queue: tracks),
      ],
    );
  }
}

class _MobileTrackTile extends StatelessWidget {
  const _MobileTrackTile({
    required this.controller,
    required this.track,
    required this.queue,
  });

  final FerrumController controller;
  final TrackItem track;
  final List<TrackItem> queue;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final isFav = controller.favoriteIds.contains(track.id);
    final isPlaying = controller.snapshot.trackId == track.id;
    final badgeColor = sourceBadgeColor(track.source, p);

    return InkWell(
      onTap: () => controller.playTrack(track, queue: queue),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isPlaying ? p.accent.withValues(alpha: 0.1) : p.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.border),
        ),
        child: Row(
          children: [
            buildTrackArtwork(
              url: track.coverArt,
              palette: p,
              size: 40,
              radius: 7,
              active: isPlaying,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: isPlaying ? p.accent : p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                sourceBadgeText(track.source, album: track.album),
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: badgeColor,
                ),
              ),
            ),
            IconButton(
              onPressed: () => controller.toggleFavorite(track),
              iconSize: 16,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: Icon(
                isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: isFav ? p.accent : p.textMuted,
              ),
            ),
          ],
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
  });

  final SpyPalette palette;
  final String label;
  final IconData icon;
  final bool selected;
  final bool live;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? palette.onAccent : palette.textPrimary;
    final shape = BorderRadius.circular(28);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? palette.accent : Colors.transparent,
          borderRadius: shape,
          child: InkWell(
            onTap: onTap,
            borderRadius: shape,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge(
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
      ),
    );
  }
}
