import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:spytify_ferrum/services/media_decode_cache.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Số ngẫu nhiên cố định cho từng ô, để hạt không nhảy khi vẽ lại.
double _noise(int x, int y) {
  final v = math.sin(x * 127.1 + y * 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// Chân dung ghép từ hạt pixel: hạt giữ màu của ảnh và tan dần ở rìa.
/// Chưa có ảnh, hoặc ảnh không tải được, thì hiện logo Spytify bằng hạt.
class SpyPixelPortrait extends StatefulWidget {
  const SpyPixelPortrait({
    super.key,
    required this.controller,
    required this.size,
    this.source,
    this.assetPath,
    this.cell = 4,
  });

  final FerrumController controller;
  final double size;

  /// Link ảnh hoặc đường dẫn file trên máy.
  final String? source;

  /// Ảnh có sẵn trong app, dùng khi không có [source].
  final String? assetPath;

  /// Khoảng cách giữa hai hạt.
  final double cell;

  @override
  State<SpyPixelPortrait> createState() => _SpyPixelPortraitState();
}

class _SpyPixelPortraitState extends State<SpyPixelPortrait> {
  ui.Image? _portrait;
  bool _failed = false;

  /// Những gì ảnh đang vẽ phụ thuộc vào; đổi thì phải vẽ lại.
  Object? _key;
  int _request = 0;

  bool get _hasSource =>
      (widget.source?.trim().isNotEmpty ?? false) || widget.assetPath != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant SpyPixelPortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    _refresh();
  }

  @override
  void dispose() {
    _request++;
    _portrait?.dispose();
    super.dispose();
  }

  void _refresh() {
    final isLight = widget.controller.palette.isLight;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final key = (
      widget.source,
      widget.assetPath,
      widget.size,
      widget.cell,
      isLight,
      ratio,
    );
    if (key == _key) return;
    _key = key;
    final request = ++_request;
    _failed = false;
    if (!_hasSource) {
      _portrait?.dispose();
      _portrait = null;
      return;
    }
    unawaited(_load(request, isLight: isLight, ratio: ratio));
  }

  Future<void> _load(
    int request, {
    required bool isLight,
    required double ratio,
  }) async {
    ui.Image? result;
    try {
      final bytes = await _readBytes();
      if (bytes != null && request == _request) {
        result = await _render(
          bytes,
          size: widget.size,
          cell: widget.cell,
          isLight: isLight,
          ratio: ratio,
        );
      }
    } catch (_) {
      // Ảnh hỏng hoặc mất mạng: hiện logo thay thế.
    }
    if (!mounted || request != _request) {
      result?.dispose();
      return;
    }
    setState(() {
      _portrait?.dispose();
      _portrait = result;
      _failed = result == null;
    });
  }

  Future<Uint8List?> _readBytes() async {
    final source = widget.source?.trim() ?? '';
    if (source.startsWith('http://') || source.startsWith('https://')) {
      final request = await MediaDecodeCache.sharedHttpClient.getUrl(
        Uri.parse(source),
      );
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await response.forEach(builder.add);
      return builder.takeBytes();
    }
    if (source.isNotEmpty) return File(source).readAsBytes();
    final data = await DefaultAssetBundle.of(context).load(widget.assetPath!);
    return Uint8List.sublistView(data);
  }

  @override
  Widget build(BuildContext context) {
    final portrait = _portrait;
    final Widget? child = !_hasSource || _failed
        ? Center(
            child: SpyGrainLogo(
              controller: widget.controller,
              width: widget.size,
            ),
          )
        : portrait == null
        ? null
        : RawImage(image: portrait, fit: BoxFit.contain);
    return SizedBox.square(dimension: widget.size, child: child);
  }
}

/// Thu ảnh về lưới ô vuông rồi vẽ mỗi ô thành một hạt.
Future<ui.Image> _render(
  Uint8List bytes, {
  required double size,
  required double cell,
  required bool isLight,
  required double ratio,
}) async {
  final n = math.max(8, size ~/ cell);
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: n * 4,
    allowUpscaling: false,
  );
  final source = (await codec.getNextFrame()).image;
  codec.dispose();
  final side = math.min(source.width, source.height).toDouble();
  final gridRecorder = ui.PictureRecorder();
  Canvas(gridRecorder).drawImageRect(
    source,
    Rect.fromLTWH(
      (source.width - side) / 2,
      // Ảnh dọc thường có mặt ở nửa trên.
      (source.height - side) * 0.35,
      side,
      side,
    ),
    Rect.fromLTWH(0, 0, n.toDouble(), n.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final gridPicture = gridRecorder.endRecording();
  final grid = await gridPicture.toImage(n, n);
  gridPicture.dispose();
  source.dispose();
  final data = await grid.toByteData();
  grid.dispose();
  final rgba = data!.buffer.asUint8List();

  double luma(int i) =>
      (rgba[i] * 0.3 + rgba[i + 1] * 0.59 + rgba[i + 2] * 0.11) / 255;

  // Ảnh quá tối sẽ chìm vào nền đen nên được nâng sáng lên.
  var lift = 1.0;
  if (!isLight) {
    var sum = 0.0;
    for (var i = 0; i < rgba.length; i += 4) {
      sum += luma(i);
    }
    lift = (0.34 / math.max(0.01, sum / (n * n))).clamp(1.0, 1.9);
  }

  final pixels = (size * ratio).round();
  final pitch = pixels / n;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint();
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final i = (y * n + x) * 4;
      if (rgba[i + 3] < 16) continue;
      final dx = x + 0.5 - n / 2, dy = y + 0.5 - n / 2;
      final edge = 1.01 - math.sqrt(dx * dx + dy * dy) / (n / 2);
      final fade = (edge * 4.5).clamp(0.0, 1.0);
      final light = math.min(1.0, luma(i) * lift);
      final grain =
          (0.66 + 0.34 * (isLight ? 1 - light : light)) * fade -
          (1 - fade) * 0.3 * _noise(x, y);
      if (grain < 0.12) continue;
      final edgeLength = math.min(1.0, grain) * pitch;
      final inset = (pitch - edgeLength) / 2;
      int channel(int c) => math.min(255, (rgba[i + c] * lift).round());
      paint.color = Color.fromARGB(255, channel(0), channel(1), channel(2));
      canvas.drawRect(
        Rect.fromLTWH(
          x * pitch + inset,
          y * pitch + inset,
          edgeLength,
          edgeLength,
        ),
        paint,
      );
    }
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(pixels, pixels);
  picture.dispose();
  return image;
}

/// Bìa cho album chưa có ảnh: họa tiết hạt riêng theo tên, kèm tên album.
class SpyTitleCover extends StatelessWidget {
  const SpyTitleCover({super.key, required this.palette, required this.title});

  final SpyPalette palette;
  final String title;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        return ColoredBox(
          color: Color.alphaBlend(p.surfaceElevated, p.canvas),
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _TitleCoverPainter(
                title: title,
                color: p.textPrimary.withValues(alpha: p.isLight ? 0.24 : 0.34),
              ),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.all(side * 0.08),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.noScaling,
                    style: spyDisplayStyle(p, size: side * 0.17),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TitleCoverPainter extends CustomPainter {
  const _TitleCoverPainter({required this.title, required this.color});

  final String title;
  final Color color;

  static const int _columns = 30;
  static const int _rows = 19;

  @override
  void paint(Canvas canvas, Size size) {
    final seed = title.codeUnits.fold(0, (k, unit) => (k * 31 + unit) & 0xFFFF);
    final phase = seed % 7 / 2;
    final pitch = size.width / _columns;
    final paint = Paint()..color = color;

    double wave(int x, int y) {
      final crest = 9 + 5.5 * math.sin(x / _columns * 3.1 + phase);
      return 1 - (y - crest).abs() / (3.8 + 2.2 * math.sin(x / 6 + phase));
    }

    double rings(int x, int y) {
      final center = 6 + seed % 18;
      final d = math.sqrt((x - center) * (x - center) + (y - 9) * (y - 9));
      return 1 - (d % 6.4 - 3.2).abs() / 2;
    }

    double bars(int x, int y) =>
        _noise(x, seed % 997) * _rows < y - 1 ? 0.9 : 0;

    final pattern = [rings, wave, bars][seed % 3];
    for (var y = 0; y < _rows; y++) {
      for (var x = 0; x < _columns; x++) {
        final grain = pattern(x, y) - _noise(x + seed % 997, y) * 0.4;
        if (grain <= 0.08) continue;
        final edge = math.min(0.85, grain) * pitch;
        canvas.drawRect(Rect.fromLTWH(x * pitch, y * pitch, edge, edge), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TitleCoverPainter oldDelegate) =>
      oldDelegate.title != title || oldDelegate.color != color;
}
