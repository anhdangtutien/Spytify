import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/screen_capture.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';

/// Chọn màn hình hoặc cửa sổ để chia sẻ. `true` khi bấm bắt đầu.
Future<bool> showScreenSharePickerDialog(
  BuildContext context,
  FerrumController controller,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _ScreenShareDialog(controller: controller),
    ) ??
    false;

/// Độ nét và độ mượt khi chia sẻ màn hình.
class ScreenShareQuality extends StatefulWidget {
  const ScreenShareQuality({
    super.key,
    required this.palette,
    required this.resolution,
    required this.fps,
    required this.canShare1080p,
    required this.maxFps,
    required this.onChanged,
  });

  final SpyPalette palette;
  final String resolution;
  final int fps;

  /// Tài khoản Free vẫn thấy 1080p nhưng không chọn được.
  final bool canShare1080p;
  final int maxFps;
  final void Function(String resolution, int fps) onChanged;

  @override
  State<ScreenShareQuality> createState() => _ScreenShareQualityState();
}

class _ScreenShareQualityState extends State<ScreenShareQuality> {
  bool _showPremiumNote = false;

  void _pick(String value) {
    final locked = value == '1080p' && !widget.canShare1080p;
    setState(() => _showPremiumNote = locked);
    if (!locked) widget.onChanged(value, widget.fps);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final resolution = widget.canShare1080p ? widget.resolution : '720p';
    final fps = widget.fps;
    final choices = Wrap(
      spacing: 32,
      runSpacing: 16,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpyFieldLabel(palette: p, label: tr('Độ nét', 'Quality')),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SpyChoicePill(
                  palette: p,
                  label: '720p',
                  selected: resolution == '720p',
                  onTap: () => _pick('720p'),
                ),
                Opacity(
                  opacity: widget.canShare1080p ? 1 : 0.6,
                  child: SpyChoicePill(
                    palette: p,
                    label: widget.canShare1080p ? '1080p' : '1080p Premium',
                    selected: resolution == '1080p',
                    onTap: () => _pick('1080p'),
                  ),
                ),
              ],
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpyFieldLabel(
              palette: p,
              label: tr('Số hình mỗi giây', 'Frames per second'),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final value in const [30, 60])
                  if (value <= widget.maxFps)
                    SpyChoicePill(
                      palette: p,
                      label: '$value',
                      selected: fps == value,
                      onTap: () => widget.onChanged(resolution, value),
                    ),
              ],
            ),
          ],
        ),
      ],
    );
    if (!_showPremiumNote || widget.canShare1080p) return choices;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        choices,
        const SizedBox(height: 10),
        Text(
          tr(
            'Chia sẻ 1080p dành cho tài khoản Premium. Bạn vẫn dùng được 720p.',
            '1080p sharing is for Premium accounts. You can still use 720p.',
          ),
          style: TextStyle(fontSize: 15, height: 1.4, color: p.textSecondary),
        ),
      ],
    );
  }
}

class _ScreenShareDialog extends StatefulWidget {
  const _ScreenShareDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_ScreenShareDialog> createState() => _ScreenShareDialogState();
}

class _ScreenShareDialogState extends State<_ScreenShareDialog> {
  late String _id = widget.controller.screenShareSourceId;
  late String _resolution = widget.controller.screenShareResolution;
  late int _fps = widget.controller.screenShareFps;
  bool _windows = false;
  List<ScreenShareSourceDto>? _sources;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var found = [
      ScreenShareSourceDto(
        id: 'screen:0',
        title: tr('Màn hình chính', 'Main display'),
        kind: 'screen',
      ),
    ];
    if (widget.controller.rustReady) {
      try {
        final list = await rust.listScreenShareSources();
        if (list.isNotEmpty) found = list;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _sources = found;
      final chosen = found.where((s) => s.id == _id).firstOrNull;
      _id = (chosen ?? found.first).id;
      _windows = chosen?.kind == 'window';
    });
  }

  void _start(ScreenShareSourceDto source) {
    widget.controller.updateScreenShareConfig(
      sourceId: source.id,
      sourceTitle: source.title,
      resolution: _resolution,
      fps: _fps,
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final kind = _windows ? 'window' : 'screen';
    final shown = [
      for (final source in _sources ?? const <ScreenShareSourceDto>[])
        if (source.kind == kind) source,
    ];
    final chosen = shown.where((s) => s.id == _id).firstOrNull;
    return SpyDialog(
      palette: p,
      title: tr('Chia sẻ màn hình', 'Share screen'),
      width: 560,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyOptionPair(
            left: SpyOptionCard(
              palette: p,
              icon: Icons.desktop_windows_outlined,
              title: tr('Cả màn hình', 'Whole screen'),
              selected: !_windows,
              onTap: () => setState(() => _windows = false),
            ),
            right: SpyOptionCard(
              palette: p,
              icon: Icons.web_asset_rounded,
              title: tr('Một cửa sổ', 'One window'),
              selected: _windows,
              onTap: () => setState(() => _windows = true),
            ),
          ),
          const SizedBox(height: 16),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                _sources == null
                    ? tr(
                        'Đang tìm màn hình và cửa sổ...',
                        'Looking for screens and windows...',
                      )
                    : tr(
                        'Không thấy cửa sổ nào đang mở.',
                        'No open windows found.',
                      ),
                style: TextStyle(fontSize: 15, color: p.textSecondary),
              ),
            ),
          for (final source in shown)
            _SourceRow(
              palette: p,
              title: source.title,
              selected: source.id == _id,
              onTap: () => setState(() => _id = source.id),
            ),
          const SizedBox(height: 20),
          ScreenShareQuality(
            palette: p,
            resolution: _resolution,
            fps: _fps,
            canShare1080p: widget.controller.canShare1080p,
            maxFps: widget.controller.maxScreenShareFps,
            onChanged: (resolution, fps) => setState(() {
              _resolution = resolution;
              _fps = fps;
            }),
          ),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Bắt đầu chia sẻ', 'Start sharing'),
          primary: true,
          onTap: chosen == null ? null : () => _start(chosen),
        ),
      ],
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.palette,
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final SpyPalette palette;
  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? p.surfaceElevated : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, color: p.textPrimary),
                  ),
                ),
                if (selected)
                  Icon(Icons.check_rounded, size: 22, color: p.textPrimary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
