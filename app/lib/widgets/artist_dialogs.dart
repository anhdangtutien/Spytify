import 'dart:async';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/catalog.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/pixel_portrait.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Gửi hồ sơ nghệ sĩ để admin duyệt.
Future<void> showArtistApplyDialog(
  BuildContext context,
  FerrumController controller,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _ArtistApplyDialog(controller: controller),
  );
  if (name == null) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        tr(
          'Đã gửi hồ sơ "$name", chờ admin duyệt.',
          'Sent the "$name" profile. An admin will review it.',
        ),
      ),
    ),
  );
}

/// Gửi câu hỏi hoặc báo lỗi về Spytify Artist cho admin.
Future<void> showArtistTicketDialog(
  BuildContext context,
  FerrumController controller,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final id = await showDialog<String>(
    context: context,
    builder: (_) => _ArtistTicketDialog(controller: controller),
  );
  if (id == null) return;
  messenger.showSnackBar(
    SnackBar(content: Text(tr('Đã gửi ticket ($id).', 'Ticket sent ($id).'))),
  );
}

class _FormError extends StatelessWidget {
  const _FormError({required this.palette, required this.message});

  final SpyPalette palette;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(fontSize: 14, color: palette.danger),
      ),
    ),
  );
}

class _ArtistApplyDialog extends StatefulWidget {
  const _ArtistApplyDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_ArtistApplyDialog> createState() => _ArtistApplyDialogState();
}

class _ArtistApplyDialogState extends State<_ArtistApplyDialog> {
  final _name = TextEditingController();
  final _avatar = TextEditingController();
  final _bio = TextEditingController();
  Timer? _previewTimer;
  String _preview = '';
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _previewTimer?.cancel();
    _name.dispose();
    _avatar.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    _previewTimer?.cancel();
    setState(() {
      _avatar.text = path;
      _preview = path;
    });
  }

  /// Đợi gõ xong link rồi mới tải ảnh xem trước.
  void _onAvatarChanged(String value) {
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _preview = value.trim());
    });
  }

  Future<void> _submit() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final name = _name.text.trim();
    String? error;
    try {
      error = await widget.controller.submitArtistProfile(
        stageName: name,
        bio: _bio.text.trim(),
        avatarPathOrUrl: _avatar.text.trim(),
      );
    } catch (_) {
      error = tr(
        'Chưa gửi được hồ sơ. Kiểm tra mạng rồi thử lại.',
        "Couldn't send your profile. Check your connection and try again.",
      );
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(name);
      return;
    }
    setState(() {
      _sending = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final phone = MediaQuery.sizeOf(context).width < 760;
    final ready = _name.text.trim().length >= 2;

    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SpyField(
          palette: p,
          controller: _name,
          label: tr('Tên nghệ sĩ', 'Artist name'),
          enabled: !_sending,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        SpyFieldLabel(palette: p, label: tr('Ảnh đại diện', 'Profile picture')),
        Row(
          children: [
            SpyPillButton(
              palette: p,
              label: tr('Chọn ảnh', 'Choose'),
              icon: Icons.upload_rounded,
              onTap: _sending ? null : _pickAvatar,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SpyField(
                palette: p,
                controller: _avatar,
                hint: phone
                    ? tr('Hoặc link', 'Or a link')
                    : tr('Hoặc dán link ảnh', 'Or paste a picture link'),
                enabled: !_sending,
                keyboardType: TextInputType.url,
                onChanged: _onAvatarChanged,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SpyField(
          palette: p,
          controller: _bio,
          label: tr('Giới thiệu', 'About'),
          hint: tr(
            'Bạn làm thể loại nào, đã phát hành gì...',
            'Your genre, what you have released...',
          ),
          enabled: !_sending,
          maxLines: 4,
        ),
        if (_error != null) _FormError(palette: p, message: _error!),
      ],
    );
    final preview = _ArtistPreview(
      controller: c,
      name: _name.text.trim(),
      picture: _preview,
      portraitSize: phone ? 120 : 224,
    );

    return SpyDialog(
      palette: p,
      width: 760,
      dismissible: !_sending,
      title: tr('Đăng ký Artist', 'Become an Artist'),
      subtitle: tr(
        'Admin duyệt hồ sơ xong là bạn đăng được nhạc lên Spytify.',
        'Once an admin approves your profile, you can publish music on Spytify.',
      ),
      body: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [preview, const SizedBox(height: 16), form],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: form),
                const SizedBox(width: 24),
                SizedBox(width: 264, child: preview),
              ],
            ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          onTap: _sending ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: tr('Gửi hồ sơ', 'Send profile'),
          primary: true,
          busy: _sending,
          onTap: ready ? _submit : null,
        ),
      ],
    );
  }
}

/// Cho thấy trang nghệ sĩ sẽ trông ra sao với tên và ảnh vừa nhập.
class _ArtistPreview extends StatelessWidget {
  const _ArtistPreview({
    required this.controller,
    required this.name,
    required this.picture,
    required this.portraitSize,
  });

  final FerrumController controller;
  final String name;
  final String picture;
  final double portraitSize;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.canvas,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: SpyPixelPortrait(
                controller: controller,
                size: portraitSize,
                source: picture,
                cell: portraitSize < 160 ? 3 : 4,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              name.isEmpty ? tr('Tên của bạn', 'Your name') : name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: spyDisplayStyle(p, size: 30, weight: FontWeight.w800),
            ),
            Text(
              tr('Xem trước trang của bạn', 'Preview of your page'),
              style: TextStyle(fontSize: 14, color: p.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistTicketDialog extends StatefulWidget {
  const _ArtistTicketDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_ArtistTicketDialog> createState() => _ArtistTicketDialogState();
}

class _ArtistTicketDialogState extends State<_ArtistTicketDialog> {
  late final _email = TextEditingController(
    text: widget.controller.authSession.authenticated
        ? widget.controller.authSession.email
        : '',
  );
  final _title = TextEditingController(
    text: tr('Hỗ trợ Spytify Artist', 'Spytify Artist support'),
  );
  final _message = TextEditingController();
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _email.dispose();
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final title = _title.text.trim();
    String? id;
    try {
      id = await widget.controller.submitSupportTicket(
        email: _email.text.trim(),
        category: 'artist',
        title: title.isEmpty
            ? tr('Hỗ trợ Spytify Artist', 'Spytify Artist support')
            : title,
        description: _message.text.trim(),
      );
    } catch (_) {
      // Báo lỗi bên dưới, giữ nguyên nội dung đã viết.
    }
    if (!mounted) return;
    if (id != null) {
      Navigator.of(context).pop(id);
      return;
    }
    setState(() {
      _sending = false;
      _error = tr(
        'Chưa gửi được ticket. Kiểm tra mạng rồi thử lại.',
        "Couldn't send the ticket. Check your connection and try again.",
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final ready =
        _email.text.trim().isNotEmpty && _message.text.trim().isNotEmpty;
    return SpyDialog(
      palette: p,
      width: 480,
      dismissible: !_sending,
      title: tr('Gửi ticket', 'Send a ticket'),
      subtitle: tr(
        'Hỏi về hồ sơ Artist hoặc báo lỗi khi đăng nhạc. Để lại email để admin liên hệ lại.',
        'Ask about your Artist profile or report a publishing problem. Leave an email so an admin can reach you.',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyField(
            palette: p,
            controller: _email,
            label: 'Email',
            enabled: !_sending,
            keyboardType: TextInputType.emailAddress,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          SpyField(
            palette: p,
            controller: _title,
            label: tr('Tiêu đề', 'Subject'),
            enabled: !_sending,
          ),
          const SizedBox(height: 16),
          SpyField(
            palette: p,
            controller: _message,
            label: tr('Nội dung', 'Message'),
            hint: tr('Bạn đang gặp chuyện gì?', 'What do you need help with?'),
            enabled: !_sending,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
          ),
          if (_error != null) _FormError(palette: p, message: _error!),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          onTap: _sending ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: tr('Gửi ticket', 'Send ticket'),
          primary: true,
          busy: _sending,
          onTap: ready ? _submit : null,
        ),
      ],
    );
  }
}

/// Bảng duyệt hồ sơ Artist & bài hát chờ duyệt dành cho tài khoản Admin.
Future<void> showAdminArtistReviewDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _AdminArtistReviewDialog(controller: controller),
);

class _AdminArtistReviewDialog extends StatefulWidget {
  const _AdminArtistReviewDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_AdminArtistReviewDialog> createState() =>
      _AdminArtistReviewDialogState();
}

class _AdminArtistReviewDialogState extends State<_AdminArtistReviewDialog> {
  int _tab = 0; // 0: Hồ sơ Artist, 1: Bài hát chờ duyệt
  bool _loading = true;
  String? _error;
  String? _busyId;
  List<Map<String, dynamic>> _artists = const [];
  List<Map<String, dynamic>> _tracks = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await widget.controller.fetchAdminCatalogRequests();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = res.error;
      _artists = res.artistSubmissions;
      _tracks = res.pendingTracks;
    });
  }

  Future<void> _reviewArtist(String id, String decision) async {
    setState(() {
      _busyId = id;
      _error = null;
    });
    final err = await widget.controller.reviewArtistSubmission(
      artistId: id,
      decision: decision,
    );
    if (!mounted) return;
    setState(() => _busyId = null);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    await _load();
  }

  Future<void> _reviewTrack(String id, String decision) async {
    setState(() {
      _busyId = id;
      _error = null;
    });
    final err = await widget.controller.reviewCatalogTrack(
      trackId: id,
      decision: decision,
    );
    if (!mounted) return;
    setState(() => _busyId = null);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    await _load();
  }

  String _statusLabel(String raw) => switch (raw.toLowerCase()) {
    'approved' || 'published' || 'ready' => tr('Đã duyệt', 'Approved'),
    'rejected' => tr('Từ chối', 'Rejected'),
    'changes_requested' => tr('Cần sửa', 'Changes requested'),
    _ => tr('Chờ duyệt', 'Pending'),
  };

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final pendingArtists = _artists
        .where((a) => (a['status']?.toString().toLowerCase() ?? '') == 'pending')
        .length;
    return SpyDialog(
      palette: p,
      width: 580,
      title: tr('Duyệt Artist (Admin)', 'Admin Review'),
      subtitle: tr(
        'Xem và xét duyệt hồ sơ đăng ký nghệ sĩ và bài hát gửi lên Spytify.',
        'Review and approve Artist applications and submitted tracks.',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SpyChoicePill(
                palette: p,
                label: tr(
                  'Hồ sơ Artist ($pendingArtists chờ)',
                  'Artists ($pendingArtists pending)',
                ),
                selected: _tab == 0,
                onTap: () => setState(() => _tab = 0),
              ),
              const SizedBox(width: 8),
              SpyChoicePill(
                palette: p,
                label: tr(
                  'Bài hát (${_tracks.length})',
                  'Tracks (${_tracks.length})',
                ),
                selected: _tab == 1,
                onTap: () => setState(() => _tab = 1),
              ),
              const Spacer(),
              IconButton(
                tooltip: tr('Tải lại', 'Refresh'),
                onPressed: _loading ? null : _load,
                color: p.textSecondary,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_error != null) _FormError(palette: p, message: _error!),
          if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: p.accent,
                  ),
                ),
              ),
            )
          else if (_tab == 0)
            _buildArtistList(p)
          else
            _buildTrackList(p),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Đóng', 'Close'),
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildArtistList(SpyPalette p) {
    if (_artists.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Text(
          tr('Chưa có hồ sơ Artist nào.', 'No Artist submissions yet.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: p.textSecondary),
        ),
      );
    }
    return Column(
      children: [
        for (final item in _artists) _artistCard(p, item),
      ],
    );
  }

  Widget _artistCard(SpyPalette p, Map<String, dynamic> item) {
    final id = item['id']?.toString() ?? '';
    final name =
        (item['stageName'] ?? item['stage_name'] ?? 'Artist').toString();
    final bio = (item['bio'] ?? '').toString().trim();
    final status = (item['status'] ?? 'pending').toString().toLowerCase();
    final avatar =
        (item['avatarUrl'] ?? item['avatar_url'] ?? '').toString().trim();
    final busy = _busyId == id;
    final isApproved = status == 'approved';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: status == 'pending'
              ? p.accent.withValues(alpha: 0.45)
              : p.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: p.accent.withValues(alpha: 0.16),
                backgroundImage: avatar.startsWith('http')
                    ? NetworkImage(avatar)
                    : null,
                child: avatar.startsWith('http')
                    ? null
                    : Text(
                        name.isNotEmpty ? name[0].toUpperCase() : 'A',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: p.accent,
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
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      _statusLabel(status),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isApproved
                            ? p.success
                            : status == 'rejected'
                            ? p.danger
                            : p.accent,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isApproved) ...[
                SpyPillButton(
                  palette: p,
                  label: tr('Từ chối', 'Reject'),
                  height: 34,
                  danger: true,
                  onTap: busy ? null : () => _reviewArtist(id, 'rejected'),
                ),
                const SizedBox(width: 6),
                SpyPillButton(
                  palette: p,
                  label: tr('Duyệt', 'Approve'),
                  height: 34,
                  primary: true,
                  busy: busy,
                  onTap: busy ? null : () => _reviewArtist(id, 'approved'),
                ),
              ],
            ],
          ),
          if (bio.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              bio,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: p.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTrackList(SpyPalette p) {
    if (_tracks.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Text(
          tr('Không có bài hát nào đang chờ duyệt.', 'No pending tracks.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: p.textSecondary),
        ),
      );
    }
    return Column(
      children: [
        for (final item in _tracks) _trackCard(p, item),
      ],
    );
  }

  Widget _trackCard(SpyPalette p, Map<String, dynamic> item) {
    final id = item['id']?.toString() ?? '';
    final title = (item['title'] ?? 'Untitled').toString();
    final artist = (item['artist'] ?? '').toString();
    final album = (item['album'] ?? '').toString();
    final busy = _busyId == id;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  album.isNotEmpty ? '$artist · $album' : artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: p.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SpyPillButton(
            palette: p,
            label: tr('Từ chối', 'Reject'),
            height: 34,
            danger: true,
            onTap: busy ? null : () => _reviewTrack(id, 'rejected'),
          ),
          const SizedBox(width: 6),
          SpyPillButton(
            palette: p,
            label: tr('Duyệt', 'Approve'),
            height: 34,
            primary: true,
            busy: busy,
            onTap: busy ? null : () => _reviewTrack(id, 'published'),
          ),
        ],
      ),
    );
  }
}

/// Xác nhận xóa bài hát khỏi Spytify Artist (chỉ dành cho Admin).
Future<bool> showAdminDeleteCatalogTrackConfirm(
  BuildContext context,
  FerrumController controller,
  TrackItem track,
) async {
  final ok = await showSpyConfirm(
    context,
    palette: controller.palette,
    title: tr('Xóa bài hát khỏi Spytify Artist?', 'Delete song from Spytify Artist?'),
    message: tr(
      'Bài "${track.title}" (${track.artist}) sẽ bị xóa vĩnh viễn khỏi kho nhạc và bộ nhớ lưu trữ.',
      '"${track.title}" (${track.artist}) will be permanently removed from the catalog and storage.',
    ),
    confirmLabel: tr('Xóa bài hát', 'Delete song'),
  );
  if (!ok || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  final err = await controller.deleteCatalogTrack(track.id);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          err ??
              tr(
                'Đã xóa bài "${track.title}".',
                'Deleted "${track.title}".',
              ),
        ),
      ),
    );
  return err == null;
}

/// Xác nhận xóa album khỏi Spytify Artist (chỉ dành cho Admin).
Future<bool> showAdminDeleteCatalogAlbumConfirm(
  BuildContext context,
  FerrumController controller,
  CatalogAlbumDto album,
) async {
  final ok = await showSpyConfirm(
    context,
    palette: controller.palette,
    title: tr('Xóa album khỏi Spytify Artist?', 'Delete album from Spytify Artist?'),
    message: tr(
      'Album "${album.title}" (${album.artist}) và các tệp nhạc thuộc album này sẽ bị xóa vĩnh viễn.',
      'Album "${album.title}" (${album.artist}) and its audio files will be permanently deleted.',
    ),
    confirmLabel: tr('Xóa album', 'Delete album'),
  );
  if (!ok || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  final err = await controller.deleteCatalogAlbum(album.id);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          err ??
              tr(
                'Đã xóa album "${album.title}".',
                'Deleted album "${album.title}".',
              ),
        ),
      ),
    );
  return err == null;
}

/// Hộp thoại quản trị bài hát trên Spytify Artist:
/// yêu cầu nghệ sĩ sửa nội dung, sửa trực tiếp thông tin, hoặc xóa bài hát.
Future<void> showAdminCatalogTrackDialog(
  BuildContext context,
  FerrumController controller,
  TrackItem track,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await showDialog<String>(
    context: context,
    builder: (_) => _AdminCatalogTrackDialog(
      controller: controller,
      track: track,
    ),
  );
  if (result == null || result.isEmpty) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(result)));
}

class _AdminCatalogTrackDialog extends StatefulWidget {
  const _AdminCatalogTrackDialog({
    required this.controller,
    required this.track,
  });

  final FerrumController controller;
  final TrackItem track;

  @override
  State<_AdminCatalogTrackDialog> createState() =>
      _AdminCatalogTrackDialogState();
}

class _AdminCatalogTrackDialogState extends State<_AdminCatalogTrackDialog> {
  late final TextEditingController _noteCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  late final TextEditingController _albumCtrl;
  int _tab = 0; // 0 = Yêu cầu sửa nội dung, 1 = Sửa trực tiếp
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _noteCtrl = TextEditingController();
    _titleCtrl = TextEditingController(text: widget.track.title);
    _artistCtrl = TextEditingController(text: widget.track.artist);
    final albumTitle = widget.controller.catalogOverview?.albums
            .where((a) => a.id == widget.track.album)
            .firstOrNull
            ?.title ??
        widget.track.album;
    _albumCtrl = TextEditingController(text: albumTitle);
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitRevisionRequest() async {
    final note = _noteCtrl.text.trim();
    if (note.isEmpty) {
      setState(
        () => _error = tr(
          'Vui lòng nhập nội dung cần nghệ sĩ chỉnh sửa.',
          'Please enter what the artist needs to revise.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.controller.reviewCatalogTrack(
      trackId: widget.track.id,
      decision: 'changes_requested',
      note: note,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop(
      tr(
        'Đã gửi yêu cầu sửa nội dung cho "${widget.track.title}".',
        'Requested changes for "${widget.track.title}".',
      ),
    );
  }

  Future<void> _submitDirectEdit() async {
    final title = _titleCtrl.text.trim();
    final artist = _artistCtrl.text.trim();
    final album = _albumCtrl.text.trim();
    if (title.isEmpty) {
      setState(
        () => _error = tr(
          'Tên bài hát không được để trống.',
          'Song title cannot be empty.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.controller.updateCatalogTrack(
      trackId: widget.track.id,
      title: title,
      artist: artist.isEmpty ? null : artist,
      album: album.isEmpty ? null : album,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop(
      tr(
        'Đã cập nhật bài "$title".',
        'Updated "$title".',
      ),
    );
  }

  Future<void> _deleteFromDialog() async {
    final ok = await showSpyConfirm(
      context,
      palette: widget.controller.palette,
      title: tr('Xóa bài hát khỏi Spytify Artist?', 'Delete song from Spytify Artist?'),
      message: tr(
        'Bài "${widget.track.title}" sẽ bị xóa vĩnh viễn và không thể hoàn tác.',
        '"${widget.track.title}" will be permanently deleted and cannot be undone.',
      ),
      confirmLabel: tr('Xóa bài hát', 'Delete song'),
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.controller.deleteCatalogTrack(widget.track.id);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop(
      tr(
        'Đã xóa bài "${widget.track.title}".',
        'Deleted "${widget.track.title}".',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final presets = [
      tr('Sai tên bài hát / nghệ sĩ', 'Wrong title or artist name'),
      tr('Chất lượng âm thanh chưa đạt', 'Audio quality issue'),
      tr('Vi phạm bản quyền / nội dung', 'Copyright or content policy'),
      tr('Thiếu ảnh bìa / thông tin album', 'Missing cover or album info'),
    ];

    return SpyDialog(
      palette: p,
      width: 540,
      dismissible: !_busy,
      title: tr('Quản trị bài hát', 'Manage song (Admin)'),
      subtitle: '${widget.track.title} · ${widget.track.artist}',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SpyChoicePill(
                palette: p,
                label: tr('Yêu cầu sửa nội dung', 'Request changes'),
                selected: _tab == 0,
                onTap: () {
                  if (_busy) return;
                  setState(() {
                    _tab = 0;
                    _error = null;
                  });
                },
              ),
              SpyChoicePill(
                palette: p,
                label: tr('Sửa trực tiếp', 'Edit directly'),
                selected: _tab == 1,
                onTap: () {
                  if (_busy) return;
                  setState(() {
                    _tab = 1;
                    _error = null;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_tab == 0) ...[
            Text(
              tr(
                'Bài hát sẽ tạm ẩn khỏi danh mục công khai và chuyển sang trạng thái "Cần sửa" kèm ghi chú gửi cho nghệ sĩ.',
                'The song will be temporarily hidden from public catalog and marked "Changes requested" with your note.',
              ),
              style: TextStyle(fontSize: 13.5, height: 1.45, color: p.textSecondary),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final preset in presets)
                  ActionChip(
                    label: Text(
                      preset,
                      style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                    ),
                    backgroundColor: p.surfaceElevated,
                    side: BorderSide(color: p.border),
                    shape: const StadiumBorder(),
                    onPressed: _busy
                        ? null
                        : () {
                            final current = _noteCtrl.text.trim();
                            _noteCtrl.text = current.isEmpty
                                ? preset
                                : '$current\n• $preset';
                            setState(() => _error = null);
                          },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SpyField(
              palette: p,
              controller: _noteCtrl,
              label: tr('Ghi chú yêu cầu chỉnh sửa', 'Revision note'),
              hint: tr(
                'Nhập chi tiết phần cần sửa (tên bài, nghệ sĩ, âm thanh, bản quyền...)',
                'Describe what needs to be changed...',
              ),
              enabled: !_busy,
              maxLines: 4,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
          ] else ...[
            SpyField(
              palette: p,
              controller: _titleCtrl,
              label: tr('Tên bài hát', 'Song title'),
              enabled: !_busy,
            ),
            const SizedBox(height: 12),
            SpyField(
              palette: p,
              controller: _artistCtrl,
              label: tr('Nghệ sĩ', 'Artist'),
              enabled: !_busy,
            ),
            const SizedBox(height: 12),
            SpyField(
              palette: p,
              controller: _albumCtrl,
              label: 'Album',
              enabled: !_busy,
            ),
          ],
          if (_error != null) _FormError(palette: p, message: _error!),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Xóa bài hát', 'Delete song'),
          icon: Icons.delete_outline_rounded,
          danger: true,
          onTap: _busy ? null : _deleteFromDialog,
        ),
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          onTap: _busy ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: _tab == 0
              ? tr('Gửi yêu cầu sửa', 'Send request')
              : tr('Lưu thay đổi', 'Save changes'),
          primary: true,
          busy: _busy,
          onTap: _busy
              ? null
              : (_tab == 0 ? _submitRevisionRequest : _submitDirectEdit),
        ),
      ],
    );
  }
}
