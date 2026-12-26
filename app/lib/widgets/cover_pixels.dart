import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Hạt pixel mang màu của ảnh bìa, đậm ở góc phải trên và tan dần vào trong.
///
/// Chỉ vẽ lại khi đổi bài hoặc đổi nền, không chạy hoạt ảnh liên tục. Chưa có màu từ ảnh bìa thì
/// dùng [fallback].
class CoverCornerPixels extends StatefulWidget {
  const CoverCornerPixels({
    super.key,
    required this.url,
    required this.assetPath,
    required this.fallback,
    required this.isLight,
  });

  /// Địa chỉ mạng hoặc đường dẫn tệp trên máy.
  final String? url;

  /// Ảnh đi kèm app, dùng khi không có [url].
  final String? assetPath;
  final Color fallback;
  final bool isLight;

  @override
  State<CoverCornerPixels> createState() => _CoverCornerPixelsState();
}

class _CoverCornerPixelsState extends State<CoverCornerPixels> {
  /// Ảnh được thu nhỏ về cỡ này trước khi lấy màu.
  static const int _sample = 32;

  List<Color> _colors = const [];
  ImageStream? _stream;
  ImageStreamListener? _listener;
  int _request = 0;

  ImageProvider? get _provider {
    final url = widget.url ?? '';
    final ImageProvider source;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      source = NetworkImage(url);
    } else if (url.isNotEmpty) {
      source = FileImage(File(url));
    } else if (widget.assetPath case final asset?) {
      source = AssetImage(asset);
    } else {
      return null;
    }
    return ResizeImage(source, width: _sample, height: _sample);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _load();
  }

  @override
  void didUpdateWidget(CoverCornerPixels old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url || old.assetPath != widget.assetPath) _load();
  }

  void _load() {
    final request = ++_request;
    _stopListening();
    final provider = _provider;
    if (provider == null) {
      _colors = const [];
      return;
    }
    final listener = ImageStreamListener(
      (info, _) async {
        try {
          final data = await info.image.toByteData();
          if (data == null || !mounted || request != _request) return;
          setState(() => _colors = vividCoverColors(data));
        } finally {
          info.dispose();
        }
      },
      onError: (_, _) {
        if (mounted && request == _request) setState(() => _colors = const []);
      },
    );
    _listener = listener;
    _stream = provider.resolve(createLocalImageConfiguration(context))
      ..addListener(listener);
  }

  void _stopListening() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _request++;
    _stopListening();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _CornerPixelsPainter(
        colors: _colors.isEmpty ? [widget.fallback] : _colors,
        isLight: widget.isLight,
      ),
    ),
  );
}

/// Những màu rực nhất trong ảnh RGBA, rực trước. Ảnh đen trắng thì trả về các mức xám của nó.
List<Color> vividCoverColors(ByteData rgba) {
  final ranked = <(double, Color)>[];
  for (var i = 0; i + 3 < rgba.lengthInBytes; i += 4) {
    final r = rgba.getUint8(i);
    final g = rgba.getUint8(i + 1);
    final b = rgba.getUint8(i + 2);
    final high = math.max(r, math.max(g, b));
    final low = math.min(r, math.min(g, b));
    ranked.add((
      (high - low) * math.pow(high / 255, 0.3).toDouble(),
      Color.fromARGB(255, r, g, b),
    ));
  }
  ranked.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final entry in ranked.take(ranked.length ~/ 6)) entry.$2];
}

class _CornerPixelsPainter extends CustomPainter {
  const _CornerPixelsPainter({required this.colors, required this.isLight});

  static const double _cell = 4;

  /// Khoảng cách từ góc mà hạt còn thấy, theo chiều ngang và chiều dọc.
  static const double _reachX = 190;
  static const double _reachY = 108;

  /// Ma trận Bayer 4x4, làm vùng tan rã thành hạt đều thay vì mờ dần.
  static const List<int> _bayer = [
    0, 8, 2, 10, //
    12, 4, 14, 6,
    3, 11, 1, 9,
    15, 7, 13, 5,
  ];

  final List<Color> colors;
  final bool isLight;

  /// Tăng độ rực và độ sáng để hạt nổi trên nền.
  Color _boost(Color color) {
    final r = color.r;
    final g = color.g;
    final b = color.b;
    final mean = (r + g + b) / 3;
    final high = math.max(0.01, math.max(r, math.max(g, b)));
    final gain = math.max(1.0, (isLight ? 0.67 : 0.8) / high);
    double lift(double v) =>
        ((mean + (v - mean) * 1.55) * gain).clamp(0.0, 1.0);
    return Color.from(alpha: 1, red: lift(r), green: lift(g), blue: lift(b));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final boosted = [for (final color in colors) _boost(color)];
    final paint = Paint()..isAntiAlias = false;
    final columns = (_reachX * 1.05 / _cell).ceil();
    final rows = (math.min(size.height, _reachY * 1.05) / _cell).ceil();
    for (var column = 1; column <= columns; column++) {
      final x = size.width - column * _cell;
      if (x < 0) break;
      for (var row = 0; row < rows; row++) {
        final y = row * _cell;
        final dx = (size.width - x) / _reachX;
        final dy = y / _reachY;
        final strength = 1.05 - math.sqrt(dx * dx + dy * dy);
        final threshold = (_bayer[(row & 3) * 4 + (column & 3)] + 0.5) / 16;
        if (strength <= threshold * 0.8) continue;
        final hash = ((column * 73856093) ^ (row * 19349663)) & 0x7fffffff;
        final side = math.max(
          1.0,
          _cell * math.min(0.78, 0.2 + strength * 0.75),
        );
        paint.color = boosted[hash % boosted.length].withValues(
          alpha: math.min(0.9, 0.25 + strength * 0.8),
        );
        canvas.drawRect(Rect.fromLTWH(x, y, side, side), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_CornerPixelsPainter old) =>
      old.colors != colors || old.isLight != isLight;
}
