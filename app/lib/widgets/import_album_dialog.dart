import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

Future<void> showImportAlbumDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _ImportAlbumDialog(controller: controller),
);

/// Dịch vụ nhạc nhập được playlist hoặc album bằng link.
enum ImportService {
  youTubeMusic('YouTube Music', 'youtube-music', ['youtube.com', 'youtu.be']),
  soundCloud('SoundCloud', 'soundcloud', ['soundcloud.com']),
  spotify('Spotify', 'spotify', [
    'spotify.com',
    'spotify.link',
    'spoti.fi',
  ], needsMatch: true),
  deezer('Deezer', 'deezer', [
    'deezer.com',
    'deezer.page.link',
  ], needsMatch: true),
  audius('Audius', 'audius', ['audius.co']);

  const ImportService(
    this.label,
    this._logo,
    this._hosts, {
    this.needsMatch = false,
  });

  final String label;
  final String _logo;
  final List<String> _hosts;

  /// Không phát được trực tiếp, phải tìm bài đó ở nguồn khác.
  final bool needsMatch;

  String get asset => 'assets/icons/logo-$_logo.png';

  /// Dịch vụ của một đường link, hoặc null khi chưa hỗ trợ.
  static ImportService? ofLink(String link) {
    final text = link.trim();
    final host = Uri.tryParse(text.contains('://') ? text : 'https://$text')
        ?.host
        .toLowerCase();
    if (host == null || host.isEmpty) return null;
    for (final service in values) {
      if (service._hosts.any((h) => host == h || host.endsWith('.$h'))) {
        return service;
      }
    }
    return null;
  }
}

class ServiceLogo extends StatelessWidget {
  const ServiceLogo(this.service, {super.key, this.size = 24});

  final ImportService service;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    service.asset,
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    semanticLabel: service.label,
  );
}

/// Nút "Nhập từ" kèm logo các dịch vụ hỗ trợ.
class ImportAlbumButton extends StatelessWidget {
  const ImportAlbumButton({
    super.key,
    required this.palette,
    required this.onTap,
    this.compact = false,
  });

  final SpyPalette palette;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final h = compact ? 42.0 : 48.0;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('Nhập từ', 'Import'),
          style: TextStyle(
            fontFamily: kSpyTextFont,
            fontSize: compact ? 14 : 16,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        SizedBox(width: compact ? 2 : 4),
        for (final service in ImportService.values)
          Padding(
            padding: EdgeInsets.only(left: compact ? 5 : 9),
            child: compact
                ? Transform.scale(scale: 0.86, child: ServiceLogo(service))
                : ServiceLogo(service),
          ),
      ],
    );
    if (p.isLiquidGlass) {
      return Semantics(
        button: true,
        child: SpyGlassPill(
          palette: p,
          radius: h / 2,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: h),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 22),
                  child: Center(widthFactor: 1.0, child: content),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: p.surfaceElevated,
        foregroundColor: p.textPrimary,
        minimumSize: Size(0, h),
        padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 22),
        shape: const StadiumBorder(),
        textStyle: TextStyle(
          fontFamily: kSpyTextFont,
          fontSize: compact ? 14 : 16,
          fontWeight: FontWeight.w700,
        ),
      ),
      child: content,
    );
  }
}

class _ImportAlbumDialog extends StatefulWidget {
  const _ImportAlbumDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_ImportAlbumDialog> createState() => _ImportAlbumDialogState();
}

class _ImportAlbumDialogState extends State<_ImportAlbumDialog> {
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  ImportService? _picked;
  bool _importing = false;
  (int, int)? _progress;
  String? _error;
  AlbumImport? _result;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final url = _urlCtrl.text.trim();
    if (_importing || ImportService.ofLink(url) == null) return;
    setState(() {
      _importing = true;
      _progress = null;
      _error = null;
    });
    try {
      final result = await widget.controller.importPlaylistUrl(
        url,
        name: _nameCtrl.text.trim(),
        cancelled: () => !mounted,
        onProgress: (done, total) => setState(() => _progress = (done, total)),
      );
      if (!mounted || result == null) return;
      if (result.added >= result.total) {
        Navigator.of(context).pop();
      } else {
        setState(() => _result = result);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final result = _result;
    if (result != null) return _buildResult(p, result);
    final typed = _urlCtrl.text.trim().isNotEmpty;
    final detected = ImportService.ofLink(_urlCtrl.text);
    return SpyDialog(
      palette: p,
      title: tr('Nhập album', 'Import an album'),
      subtitle: tr(
        'Dán link playlist hoặc album công khai. Spytify tự lấy tên, ảnh bìa '
            'và các bài hát.',
        'Paste a public playlist or album link. Spytify gets the name, cover '
            'and songs for you.',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final service in ImportService.values)
                Expanded(
                  child: _ServiceTile(
                    palette: p,
                    service: service,
                    selected: service == (typed ? detected : _picked),
                    onTap: typed
                        ? null
                        : () => setState(() => _picked = service),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _urlCtrl,
            label: tr('Link playlist hoặc album', 'Playlist or album link'),
            hint: tr('Dán link vào đây', 'Paste the link here'),
            autofocus: true,
            enabled: !_importing,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _import(),
          ),
          const SizedBox(height: 8),
          Text(
            _error ?? _hint(typed, detected),
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: _error != null ? p.danger : p.textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _nameCtrl,
            label: tr('Tên album (không bắt buộc)', 'Album name (optional)'),
            hint: tr(
              'Để trống để giữ tên gốc',
              'Leave empty to keep the original name',
            ),
            enabled: !_importing,
          ),
          if (_importing) ...[const SizedBox(height: 18), _buildProgress(p)],
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          height: 44,
          onTap: () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: _importing
              ? tr('Đang nhập', 'Importing')
              : tr('Nhập album', 'Import album'),
          primary: true,
          busy: _importing,
          height: 44,
          onTap: detected != null ? _import : null,
        ),
      ],
    );
  }

  String _hint(bool typed, ImportService? detected) {
    if (typed && detected == null) {
      return tr('Link này chưa được hỗ trợ.', "This link isn't supported yet.");
    }
    final service = detected ?? _picked;
    if (service == null) {
      return tr(
        'Bấm vào một logo để xem cách lấy link.',
        'Tap a logo to see how to get the link.',
      );
    }
    var match = tr(
      'Spytify sẽ tìm từng bài trên YouTube, SoundCloud và Audius để bạn nghe được.',
      'Spytify finds each song on YouTube, SoundCloud and Audius so it can '
          'play.',
    );
    if (service == ImportService.spotify) {
      match +=
          ' ${tr('Spotify chỉ cho đọc 100 bài đầu.', 'Spotify only shares the first 100 songs.')}';
    }
    if (detected != null) {
      final found = tr(
        'Đã nhận ra link ${service.label}.',
        '${service.label} link recognized.',
      );
      return service.needsMatch ? '$found $match' : found;
    }
    final steps = tr(
      'Trong ${service.label}, mở playlist hoặc album, bấm Chia sẻ rồi sao '
          'chép link.',
      'In ${service.label}, open the playlist or album, choose Share, then '
          'copy the link.',
    );
    return service.needsMatch ? '$steps $match' : steps;
  }

  Widget _buildProgress(SpyPalette p) {
    final progress = _progress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress == null ? null : progress.$1 / progress.$2,
            minHeight: 6,
            color: p.accent,
            backgroundColor: p.surfaceElevated,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          progress == null
              ? tr('Đang đọc danh sách bài', 'Reading the song list')
              : tr(
                  'Đã tìm ${progress.$1}/${progress.$2} bài',
                  'Searched ${progress.$1} of ${progress.$2} songs',
                ),
          style: TextStyle(fontSize: 14, color: p.textSecondary),
        ),
      ],
    );
  }

  Widget _buildResult(SpyPalette p, AlbumImport result) => SpyDialog(
    palette: p,
    title: tr(
      'Đã nhập ${result.added}/${result.total} bài',
      'Imported ${result.added} of ${result.total} songs',
    ),
    subtitle: result.missing.isEmpty
        ? tr(
            'Các bài còn lại bị trùng, đã bị gỡ hoặc vượt quá 500 bài.',
            'The rest are duplicates, were removed, or go past 500 songs.',
          )
        : tr(
            'Không tìm được bản nghe được của những bài này:',
            "Couldn't find a playable version of these songs:",
          ),
    body: result.missing.isEmpty
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final song in result.missing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    song,
                    style: TextStyle(fontSize: 15, color: p.textPrimary),
                  ),
                ),
            ],
          ),
    actions: [
      SpyPillButton(
        palette: p,
        label: tr('Mở album', 'Open album'),
        primary: true,
        height: 44,
        onTap: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.palette,
    required this.service,
    required this.selected,
    required this.onTap,
  });

  final SpyPalette palette;
  final ImportService service;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: service.label,
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: p.surfaceElevated,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: selected ? p.accent : Colors.transparent,
                width: 2,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                height: 60,
                child: Center(child: ServiceLogo(service, size: 30)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
