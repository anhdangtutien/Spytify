import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spy_swipe_close.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

Future<String?> showAvatarCropDialog(
  BuildContext context,
  String filePath, {
  required SpyPalette palette,
  String? title,
  double aspectRatio = 1.0,
}) {
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (_) => _AvatarCropDialog(
      filePath: filePath,
      palette: palette,
      title: title ?? tr('Cắt ảnh đại diện', 'Crop profile picture'),
      aspectRatio: aspectRatio,
    ),
  );
}

class _AvatarCropDialog extends StatefulWidget {
  const _AvatarCropDialog({
    required this.filePath,
    required this.palette,
    required this.title,
    required this.aspectRatio,
  });

  final String filePath;
  final SpyPalette palette;
  final String title;
  final double aspectRatio;

  @override
  State<_AvatarCropDialog> createState() => _AvatarCropDialogState();
}

class _AvatarCropDialogState extends State<_AvatarCropDialog> {
  double get _viewW => widget.aspectRatio > 1.0 ? 420.0 : 320.0;
  double get _viewH => _viewW / widget.aspectRatio;
  int get _outW => widget.aspectRatio > 1.0 ? 768 : 256;
  int get _outH => (_outW / widget.aspectRatio).round();

  final TransformationController _transform = TransformationController();
  Uint8List? _bytes;
  ui.Image? _image;
  double _imgW = 1;
  double _imgH = 1;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _transform.dispose();
    _image?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final bytes = await File(widget.filePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      if (!mounted) {
        image.dispose();
        codec.dispose();
        return;
      }
      setState(() {
        _bytes = bytes;
        _image = image;
        _imgW = image.width.toDouble();
        _imgH = image.height.toDouble();
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitCover());
      codec.dispose();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = tr(
          'Không đọc được ảnh đã chọn.',
          "Couldn't read the chosen image.",
        );
      });
    }
  }

  void _fitCover() {
    if (!mounted || _image == null) return;
    final scale = math.max(_viewW / _imgW, _viewH / _imgH);
    final tx = (_viewW - _imgW * scale) / 2;
    final ty = (_viewH - _imgH * scale) / 2;
    final matrix = Matrix4.identity();
    matrix.setEntry(0, 0, scale);
    matrix.setEntry(1, 1, scale);
    matrix.setEntry(0, 3, tx);
    matrix.setEntry(1, 3, ty);
    _transform.value = matrix;
  }

  Future<String?> _save() async {
    final image = _image;
    if (image == null || _saving) return null;
    setState(() => _saving = true);
    try {
      final inverse =
          Matrix4.tryInvert(_transform.value.clone()) ?? Matrix4.identity();
      final p1 = MatrixUtils.transformPoint(inverse, Offset.zero);
      final p2 = MatrixUtils.transformPoint(inverse, Offset(_viewW, _viewH));
      final left = p1.dx.clamp(0.0, _imgW).toDouble();
      final top = p1.dy.clamp(0.0, _imgH).toDouble();
      final right = p2.dx.clamp(0.0, _imgW).toDouble();
      final bottom = p2.dy.clamp(0.0, _imgH).toDouble();
      if (right - left < 8 || bottom - top < 8) return null;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        image,
        Rect.fromLTRB(left, top, right, bottom),
        Rect.fromLTWH(0, 0, _outW.toDouble(), _outH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final out = await picture.toImage(_outW, _outH);
      final data = await out.toByteData(format: ui.ImageByteFormat.png);
      out.dispose();
      picture.dispose();
      if (data == null) return null;
      final dir = await Directory.systemTemp.createTemp('spytify_crop_');
      final file = File('${dir.path}${Platform.pathSeparator}cropped.png');
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      return file.path;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return AlertDialog(
      title: Text(
        widget.title,
        style: TextStyle(fontSize: 15, color: p.textPrimary),
      ),
      content: SizedBox(
        width: _viewW,
        child: _loading
            ? SizedBox(
                height: _viewH,
                child: const Center(child: CircularProgressIndicator()),
              )
            : _error != null
            ? SizedBox(
                height: _viewH,
                child: Center(
                  child: Text(
                    _error!,
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: _viewW,
                      height: _viewH,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: p.surfaceElevated),
                          SpyNoSwipe(
                            child: InteractiveViewer(
                              transformationController: _transform,
                              constrained: false,
                              minScale: 0.2,
                              maxScale: 8,
                              boundaryMargin: const EdgeInsets.all(400),
                              child: SizedBox(
                                width: _imgW,
                                height: _imgH,
                                child: Image.memory(
                                  _bytes!,
                                  fit: BoxFit.fill,
                                  gaplessPlayback: true,
                                ),
                              ),
                            ),
                          ),
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: p.border, width: 1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    tr(
                      'Kéo để di chuyển • Cuộn để phóng to',
                      'Drag to move • Scroll to zoom',
                    ),
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(
            tr('Hủy', 'Cancel'),
            style: TextStyle(color: p.textSecondary),
          ),
        ),
        FilledButton(
          onPressed: _loading || _error != null || _saving
              ? null
              : () async {
                  final path = await _save();
                  if (!context.mounted) return;
                  if (path != null) Navigator.of(context).pop(path);
                },
          style: FilledButton.styleFrom(
            backgroundColor: p.accent,
            foregroundColor: p.onAccent,
          ),
          child: Text(
            _saving ? tr('Đang lưu...', 'Saving...') : tr('Lưu', 'Save'),
          ),
        ),
      ],
    );
  }
}
