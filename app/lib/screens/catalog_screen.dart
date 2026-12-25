import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/widgets/album_dialogs.dart';
import 'package:spytify_ferrum/src/rust/catalog.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/album_detail.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/hover_impact.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

class _CatalogLoadingView extends StatefulWidget {
  const _CatalogLoadingView({required this.palette});

  final SpyPalette palette;

  @override
  State<_CatalogLoadingView> createState() => _CatalogLoadingViewState();
}

class _CatalogLoadingViewState extends State<_CatalogLoadingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return ColoredBox(
      color: p.background,
      child: Center(
        child: AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (_, _) {
            final t = Curves.easeInOut.transform(_pulseCtrl.value);
            final scale = 0.96 + (0.06 * t);
            final glowAlpha = 0.18 + (0.18 * t);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.42),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: p.accent.withValues(alpha: glowAlpha),
                          blurRadius: 28 + (10 * t),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: SpyIcon('spytify_mark', size: 34, color: p.accent),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Spytify Artist',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: p.textPrimary,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _artistNameCtrl = TextEditingController();
  final TextEditingController _artistAvatarCtrl = TextEditingController();
  final TextEditingController _artistBioCtrl = TextEditingController();
  String _query = '';
  String? _artistFilter;
  bool _showArtistForm = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller.catalogOverview == null &&
        !widget.controller.catalogLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.controller.loadCatalog();
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _artistNameCtrl.dispose();
    _artistAvatarCtrl.dispose();
    _artistBioCtrl.dispose();
    super.dispose();
  }

  Future<void> _openArtistTicketDialog(SpyPalette p) async {
    final c = widget.controller;
    final emailCtrl = TextEditingController(
      text: c.authSession.authenticated ? c.authSession.email : '',
    );
    final titleCtrl = TextEditingController(
      text: tr('Hỗ trợ Spytify Artist', 'Spytify Artist support'),
    );
    final descCtrl = TextEditingController();
    var sending = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
            tr('Gửi ticket hỗ trợ Artist', 'Send an Artist support ticket'),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: emailCtrl,
                  style: TextStyle(fontSize: 13, color: p.textPrimary),
                  decoration: InputDecoration(
                    labelText: tr('Email liên hệ', 'Contact email'),
                    isDense: true,
                    filled: true,
                    fillColor: p.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtrl,
                  style: TextStyle(fontSize: 13, color: p.textPrimary),
                  decoration: InputDecoration(
                    labelText: tr('Tiêu đề', 'Subject'),
                    isDense: true,
                    filled: true,
                    fillColor: p.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  minLines: 3,
                  maxLines: 5,
                  style: TextStyle(fontSize: 13, color: p.textPrimary),
                  decoration: InputDecoration(
                    labelText: tr(
                      'Nội dung cần hỗ trợ',
                      'What do you need help with?',
                    ),
                    hintText: tr(
                      'Mô tả vấn đề hoặc yêu cầu xét duyệt Artist...',
                      'Describe the problem or your Artist review request...',
                    ),
                    filled: true,
                    fillColor: p.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.of(ctx).pop(),
              child: Text(
                tr('Hủy', 'Cancel'),
                style: TextStyle(color: p.textSecondary),
              ),
            ),
            FilledButton(
              onPressed: sending
                  ? null
                  : () async {
                      final email = emailCtrl.text.trim();
                      final desc = descCtrl.text.trim();
                      if (email.isEmpty || desc.isEmpty) {
                        _notice(
                          tr(
                            'Vui lòng nhập đầy đủ Email và Nội dung.',
                            'Enter both your email and a message.',
                          ),
                        );
                        return;
                      }
                      setDlg(() => sending = true);
                      final id = await c.submitSupportTicket(
                        email: email,
                        category: 'artist',
                        title: titleCtrl.text.trim().isEmpty
                            ? tr(
                                'Hỗ trợ Spytify Artist',
                                'Spytify Artist support',
                              )
                            : titleCtrl.text.trim(),
                        description: desc,
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (mounted) {
                        _notice(
                          id != null
                              ? tr(
                                  'Đã gửi ticket hỗ trợ thành công ($id).',
                                  'Support ticket sent ($id).',
                                )
                              : tr(
                                  'Gửi ticket thất bại. Vui lòng thử lại.',
                                  "Couldn't send the ticket. Try again.",
                                ),
                        );
                      }
                    },
              style: FilledButton.styleFrom(
                backgroundColor: p.accent,
                foregroundColor: p.onAccent,
              ),
              child: Text(
                sending
                    ? tr('Đang gửi...', 'Sending...')
                    : tr('Gửi ticket', 'Send ticket'),
              ),
            ),
          ],
        ),
      ),
    );
    emailCtrl.dispose();
    titleCtrl.dispose();
    descCtrl.dispose();
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 13)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _cover(
    SpyPalette p,
    String title, {
    double radius = 16,
    String? imageUrl,
  }) {
    final asset = refArtFor(title);
    final fallback = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            p.accent.withValues(alpha: 0.65),
            Color.lerp(p.accent, Colors.black, 0.65)!,
          ],
        ),
      ),
      alignment: Alignment.center,
      child: SpyIcon('music', size: 42, color: Colors.white70),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SpyCoverImage(url: imageUrl, assetPath: asset, fallback: fallback),
    );
  }

  Widget _fieldLabel(SpyPalette p, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: p.textSecondary,
        ),
      ),
    );
  }

  Widget _artistForm(SpyPalette p) {
    final nameReady = _artistNameCtrl.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.isGlass ? p.surface.withValues(alpha: 0.5) : p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.accent.withValues(alpha: 0.25)),
                ),
                alignment: Alignment.center,
                child: SpyIcon('user', size: 17, color: p.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Hồ sơ Artist', 'Artist profile'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: tr('Đóng hồ sơ Artist', 'Close artist profile'),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                iconSize: 15,
                color: p.textMuted,
                onPressed: () => setState(() => _showArtistForm = false),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel(p, tr('Tên nghệ sĩ *', 'Artist name *')),
                    SizedBox(
                      height: 38,
                      child: TextField(
                        controller: _artistNameCtrl,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(fontSize: 13, color: p.textPrimary),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: p.surface,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: p.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: p.accent),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel(p, tr('Ảnh đại diện', 'Profile picture')),
                    Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.surfaceElevated,
                            border: Border.all(color: p.border),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.person_outline_rounded,
                            size: 18,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SizedBox(
                            height: 38,
                            child: TextField(
                              controller: _artistAvatarCtrl,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.textPrimary,
                              ),
                              decoration: InputDecoration(
                                hintText: 'https://...',
                                hintStyle: TextStyle(
                                  fontSize: 13,
                                  color: p.textMuted,
                                ),
                                filled: true,
                                fillColor: p.surface,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: p.border),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: p.accent),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final path = await Win32Bridge.pickImageFile();
                        if (path != null && mounted) {
                          setState(() => _artistAvatarCtrl.text = path);
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.border),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                      icon: Icon(
                        Icons.upload_rounded,
                        size: 13,
                        color: p.textSecondary,
                      ),
                      label: Text(
                        tr('Chọn ảnh từ máy', 'Choose from this device'),
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _fieldLabel(p, tr('Giới thiệu', 'About')),
          TextField(
            controller: _artistBioCtrl,
            maxLines: 3,
            minLines: 2,
            style: TextStyle(fontSize: 13, color: p.textPrimary),
            decoration: InputDecoration(
              filled: true,
              fillColor: p.surface,
              isDense: true,
              contentPadding: const EdgeInsets.all(10),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: p.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: p.accent),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => setState(() {
                  _showArtistForm = false;
                  _artistNameCtrl.clear();
                  _artistAvatarCtrl.clear();
                  _artistBioCtrl.clear();
                }),
                style: TextButton.styleFrom(
                  backgroundColor: p.surfaceElevated,
                  foregroundColor: p.textPrimary,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                ),
                child: Text(
                  tr('Hủy', 'Cancel'),
                  style: TextStyle(fontSize: 13),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: nameReady
                    ? () async {
                        final err = await widget.controller.submitArtistProfile(
                          stageName: _artistNameCtrl.text.trim(),
                          bio: _artistBioCtrl.text.trim(),
                          avatarPathOrUrl: _artistAvatarCtrl.text.trim(),
                        );
                        if (!mounted) return;
                        if (err != null) {
                          _notice(err);
                          return;
                        }
                        _notice(
                          tr(
                            'Đã gửi hồ sơ Artist "${_artistNameCtrl.text.trim()}" lên Spytify Cloud chờ duyệt!',
                            'Artist profile "${_artistNameCtrl.text.trim()}" sent to Spytify Cloud for review!',
                          ),
                        );
                        setState(() {
                          _showArtistForm = false;
                          _artistNameCtrl.clear();
                          _artistAvatarCtrl.clear();
                          _artistBioCtrl.clear();
                        });
                      }
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.onAccent,
                  disabledBackgroundColor: p.accent.withValues(alpha: 0.35),
                  disabledForegroundColor: p.onAccent.withValues(alpha: 0.7),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                ),
                icon: Icon(Icons.send_rounded, size: 13, color: p.onAccent),
                label: Text(
                  tr('Gửi hồ sơ', 'Send profile'),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final overview = c.catalogOverview;
    if (c.catalogLoading &&
        (overview == null ||
            (overview.artistsCount == 0 && overview.albums.isEmpty))) {
      return _CatalogLoadingView(palette: p);
    }
    if (overview == null) {
      return Center(
        child: Text(
          tr(
            'Chưa tải được kho nhạc Spytify Artist.',
            "Couldn't load the Spytify Artist catalog.",
          ),
          style: TextStyle(fontSize: 13, color: p.textSecondary),
        ),
      );
    }

    final q = _query.trim().toLowerCase();
    final albums = overview.albums;
    final allTracks = overview.tracks;
    final artists = <String, List<CatalogAlbumDto>>{};
    for (final a in albums) {
      artists.putIfAbsent(a.artist, () => []).add(a);
    }
    final artistNames = artists.keys.toList();
    final visibleArtists = artistNames
        .where(
          (name) =>
              (_artistFilter == null || _artistFilter == name) &&
              (q.isEmpty || name.toLowerCase().contains(q)),
        )
        .toList();
    final visibleAlbums = albums.where((a) {
      if (_artistFilter != null && a.artist != _artistFilter) return false;
      if (q.isEmpty) return true;
      return a.title.toLowerCase().contains(q) ||
          a.artist.toLowerCase().contains(q);
    }).toList();
    final selectedAlbum = c.selectedCatalogAlbumId == null
        ? null
        : albums.where((a) => a.id == c.selectedCatalogAlbumId).firstOrNull;
    final selectedTracks = selectedAlbum == null
        ? const <TrackItem>[]
        : allTracks
              .where(
                (t) =>
                    t.album == selectedAlbum.title ||
                    t.album == selectedAlbum.id,
              )
              .toList();
    final searchTracks = q.isEmpty
        ? const <TrackItem>[]
        : allTracks
              .where(
                (t) =>
                    t.title.toLowerCase().contains(q) ||
                    t.artist.toLowerCase().contains(q) ||
                    t.album.toLowerCase().contains(q),
              )
              .toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(28, 0, 28, selectedAlbum == null ? 24 : 0),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: p.isGlass ? p.surface.withValues(alpha: 0.55) : p.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.accent.withValues(alpha: 0.28)),
                ),
                alignment: Alignment.center,
                child: SpyIcon('spytify_mark', size: 26, color: p.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Spytify Artist',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.6,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            tr(
                              '${overview.artistsCount} nghệ sĩ · ${albums.length} album · ${allTracks.length} bài',
                              '${overview.artistsCount} artists · ${albums.length} albums · ${allTracks.length} songs',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Kho nhạc độc quyền từ các nghệ sĩ của Spytify',
                        'Exclusive music from Spytify artists',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              SizedBox(
                width: 210,
                height: 36,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  style: TextStyle(fontSize: 13, color: p.textPrimary),
                  decoration: InputDecoration(
                    hintText: tr(
                      'Tìm bài, album, ca sĩ...',
                      'Search songs, albums, artists...',
                    ),
                    hintStyle: TextStyle(fontSize: 13, color: p.textMuted),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(10),
                      child: SpyIcon('search', size: 13, color: p.textMuted),
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    filled: true,
                    fillColor: p.surface,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(color: p.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(color: p.accent),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SpyHoverImpact(
                scale: 1.04,
                glowColor: p.accent,
                glowAlpha: 0.22,
                glowBlur: 12,
                borderRadius: BorderRadius.circular(999),
                child: OutlinedButton.icon(
                  onPressed: () =>
                      setState(() => _showArtistForm = !_showArtistForm),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.textPrimary,
                    side: BorderSide(color: p.border),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                  icon: SpyIcon('user', size: 14, color: p.textPrimary),
                  label: Text(
                    tr('Đăng ký Artist', 'Become an Artist'),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_showArtistForm)
          _artistForm(p)
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: p.isGlass ? p.surface.withValues(alpha: 0.45) : p.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.accent.withValues(alpha: 0.25)),
                  ),
                  alignment: Alignment.center,
                  child: SpyIcon('user', size: 17, color: p.accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Đăng ký Artist', 'Become an Artist'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr(
                          'Gửi hồ sơ để admin xét duyệt quyền đăng nhạc.',
                          'Send your profile so an admin can approve you to publish music.',
                        ),
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                SpyHoverImpact(
                  scale: 1.04,
                  glowColor: p.accent,
                  glowAlpha: 0.32,
                  glowBlur: 14,
                  borderRadius: BorderRadius.circular(999),
                  child: FilledButton.icon(
                    onPressed: () => setState(() => _showArtistForm = true),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: Text(
                      tr('Đăng ký ngay', 'Apply now'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SpyHoverImpact(
                  scale: 1.04,
                  glowColor: p.accent,
                  glowAlpha: 0.22,
                  glowBlur: 12,
                  borderRadius: BorderRadius.circular(999),
                  child: OutlinedButton.icon(
                    onPressed: () => _openArtistTicketDialog(p),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    icon: Icon(
                      Icons.send_rounded,
                      size: 13,
                      color: p.textSecondary,
                    ),
                    label: Text(
                      tr('Gửi ticket', 'Send ticket'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 24),
        if (selectedAlbum == null) ...[
          Row(
            children: [
              SpyIcon('spytify_mark', size: 15, color: p.accent),
              const SizedBox(width: 8),
              Text(
                tr('Nghệ sĩ Spytify', 'Spytify artists'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              if (_artistFilter != null)
                SpyHoverImpact(
                  scale: 1.05,
                  glowColor: p.accent,
                  glowAlpha: 0.22,
                  glowBlur: 12,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    onTap: () => setState(() => _artistFilter = null),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.close_rounded,
                            size: 12,
                            color: p.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            tr('Bỏ lọc', 'Clear filter'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (visibleArtists.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: p.surface.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Text(
                allTracks.isEmpty
                    ? tr(
                        'Chưa có nghệ sĩ nào đăng ký trên Spytify Artist. Hãy bấm "Đăng ký ngay" ở trên để gửi hồ sơ từ đầu.',
                        'No artists on Spytify Artist yet. Press "Apply now" above to send your profile.',
                      )
                    : tr(
                        'Không tìm thấy nghệ sĩ phù hợp.',
                        'No matching artists.',
                      ),
                style: TextStyle(fontSize: 13, color: p.textSecondary),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 900 ? 4 : 2;
                const spacing = 16.0;
                final w = (constraints.maxWidth - spacing * (cols - 1)) / cols;
                final avatar = w * 0.72;
                return Wrap(
                  spacing: spacing,
                  runSpacing: 18,
                  children: visibleArtists.map((name) {
                    final list = artists[name]!;
                    final trackCount = allTracks
                        .where((t) => t.artist == name)
                        .length;
                    final selected = _artistFilter == name;
                    return SizedBox(
                      width: w,
                      child: SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.06,
                        glowBlur: 8,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          onTap: () => setState(
                            () => _artistFilter = selected ? null : name,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: EdgeInsets.all(selected ? 10 : 0),
                            decoration: selected
                                ? BoxDecoration(
                                    color: p.surfaceElevated.withValues(
                                      alpha: 0.4,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: p.border),
                                  )
                                : null,
                            child: Column(
                              children: [
                                Stack(
                                  children: [
                                    Container(
                                      width: avatar,
                                      height: avatar,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: selected ? p.accent : p.border,
                                          width: selected ? 2 : 1,
                                        ),
                                      ),
                                      child: ClipOval(
                                        child: _cover(
                                          p,
                                          name,
                                          radius: avatar,
                                          imageUrl: albums
                                              .where(
                                                (a) =>
                                                    a.artist == name &&
                                                    a.coverUrl != null &&
                                                    a.coverUrl!.isNotEmpty,
                                              )
                                              .firstOrNull
                                              ?.coverUrl,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: avatar * 0.06,
                                      bottom: avatar * 0.06,
                                      child: Container(
                                        width: 22,
                                        height: 22,
                                        decoration: BoxDecoration(
                                          color: p.success,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: p.chrome,
                                            width: 2,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: const Icon(
                                          Icons.check_rounded,
                                          size: 12,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.check_circle_rounded,
                                      size: 14,
                                      color: p.success,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tr(
                                    '${list.length} album · $trackCount bài',
                                    '${list.length} albums · $trackCount songs',
                                  ),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          const SizedBox(height: 26),
          Row(
            children: [
              SpyIcon('spytify_mark', size: 15, color: p.accent),
              const SizedBox(width: 8),
              Text(
                _artistFilter == null
                    ? 'Spytify Album (${visibleAlbums.length})'
                    : tr(
                        'Album của $_artistFilter (${visibleAlbums.length})',
                        'Albums by $_artistFilter (${visibleAlbums.length})',
                      ),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                  color: p.textPrimary,
                ),
              ),
              if (_artistFilter != null) ...[
                const SizedBox(width: 6),
                Icon(Icons.check_circle_rounded, size: 14, color: p.success),
                const Spacer(),
                SpyHoverImpact(
                  scale: 1.05,
                  glowColor: p.accent,
                  glowAlpha: 0.22,
                  glowBlur: 12,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    onTap: () => setState(() => _artistFilter = null),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.close_rounded,
                            size: 12,
                            color: p.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            tr('Tất cả album', 'All albums'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ] else ...[
                const Spacer(),
                IconButton(
                  tooltip: tr(
                    'Làm mới Spytify Artist',
                    'Refresh Spytify Artist',
                  ),
                  onPressed: c.catalogLoading ? null : c.loadCatalog,
                  iconSize: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  color: p.textSecondary,
                  icon: c.catalogLoading
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: p.accent,
                          ),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          if (visibleAlbums.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: p.surface.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Text(
                albums.isEmpty
                    ? (!c.authSession.authenticated && c.rustReady
                          ? tr(
                              'Vui lòng đăng nhập tài khoản Spytify để tải danh sách nghệ sĩ và album từ Cloud.',
                              'Sign in to Spytify to load artists and albums from the Cloud.',
                            )
                          : tr(
                              'Chưa có album độc quyền nào. Nghệ sĩ sau khi được duyệt có thể phát hành album tại đây.',
                              'No exclusive albums yet. Approved artists can release albums here.',
                            ))
                    : tr(
                        'Không tìm thấy album phù hợp.',
                        'No matching albums.',
                      ),
                style: TextStyle(fontSize: 13, color: p.textSecondary),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                const spacing = 16.0;
                final cols = (constraints.maxWidth / 176).floor().clamp(2, 6);
                final w = ((constraints.maxWidth - spacing * (cols - 1)) / cols)
                    .clamp(140.0, 176.0);
                return Wrap(
                  spacing: spacing,
                  runSpacing: 20,
                  children: visibleAlbums.map((album) {
                    final selected = selectedAlbum?.id == album.id;
                    return SizedBox(
                      width: w,
                      child: SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.10,
                        glowBlur: 10,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          onTap: () =>
                              c.selectCatalogAlbum(selected ? null : album.id),
                          borderRadius: BorderRadius.circular(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AspectRatio(
                                aspectRatio: 1,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    _cover(
                                      p,
                                      album.title,
                                      radius: 16,
                                      imageUrl: album.coverUrl,
                                    ),
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: selected ? p.accent : p.border,
                                          width: selected ? 2 : 1,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 14,
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 6,
                                            height: 26,
                                            color: Colors.white,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 4,
                                                  ),
                                              color: const Color(0xDB0D0D12),
                                              child: Text(
                                                album.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                album.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tr(
                                  '${album.artist} • ${album.trackCount} bài',
                                  '${album.artist} • ${album.trackCount} songs',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
        ],
        if (selectedAlbum != null)
          SpyAlbumDetail(
            controller: c,
            title: selectedAlbum.title,
            artist: selectedAlbum.artist,
            description: selectedAlbum.description,
            coverLabel: selectedAlbum.title,
            coverUrl: selectedAlbum.coverUrl,
            tracks: selectedTracks,
            onBack: () => c.selectCatalogAlbum(null),
            onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
            onAddTrack: () => _notice(
              tr(
                'Cần kết nối Spytify Cloud để thêm bài hát.',
                'Connect to Spytify Cloud to add songs.',
              ),
            ),
            onEditAlbum: () => _notice(
              tr(
                'Cần kết nối Spytify Cloud để sửa album.',
                'Connect to Spytify Cloud to edit albums.',
              ),
            ),
          ),
        if (_query.trim().isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(
            tr(
              'Kết quả tìm kiếm (${searchTracks.length})',
              'Search results (${searchTracks.length})',
            ),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          SpyTrackTable(
            palette: p,
            tracks: searchTracks,
            activeTrackId: c.snapshot.trackId,
            favoriteIds: c.favoriteIds,
            emptyMessage: tr(
              'Không tìm thấy bài hát phù hợp.',
              'No matching songs.',
            ),
            onPlay: (t, _) => c.playTrack(t, queue: searchTracks),
            onToggleFavorite: c.toggleFavorite,
            onDownloadOffline: (t) => showDownloadOptionsModal(context, c, t),
            onAddToAlbum: (t) => showAddToAlbumDialog(context, c, t),
          ),
        ],
      ],
    );
  }
}
