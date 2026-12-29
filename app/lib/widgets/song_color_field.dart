import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Màu dùng khi chưa có bài hát hoặc không đọc được ảnh bìa.
const List<Color> kIdleFieldColors = [
  Color(0xFF6B4FA3),
  Color(0xFF2F6690),
  Color(0xFF9A4C78),
  Color(0xFF3C7C86),
  Color(0xFF7A4FA0),
];

/// Nền kính lỏng: các vùng màu mềm lấy từ ảnh bìa bài đang phát.
///
/// Mỗi bài chỉ tính một ảnh nhỏ rồi phóng to, nên lúc đứng yên gần như không tốn
/// GPU. Đổi bài thì hai nền hòa vào nhau.
class SongColorField extends StatefulWidget {
  const SongColorField({super.key, required this.controller, this.bottomFade});

  final FerrumController controller;

  /// Chỉ vẽ dải cao chừng này ở đáy, hiện dần từ trên xuống. Dùng để che nội dung
  /// cuộn phía sau các thanh kính mà vẫn giữ đúng màu nền.
  final double? bottomFade;

  @override
  State<SongColorField> createState() => _SongColorFieldState();
}

class _SongColorFieldState extends State<SongColorField>
    with SingleTickerProviderStateMixin {
  static const int _sample = 64;

  /// Nền của bài gần nhất, để màn hình mới mở có màu ngay từ khung hình đầu.
  static ((String, String?), ui.Image)? _shared;

  /// Điểm ảnh của bài gần nhất, để hai nơi cùng vẽ một bài chỉ phải tính một lần.
  static ((String, String?), Uint8List)? _pixels;

  late final AnimationController _fade =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 900),
      )..addStatusListener((status) {
        if (status.isCompleted) _dropOld();
      });

  ui.Image? _old;
  ui.Image? _now;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  (String, String?)? _source;
  int _request = 0;

  void _dropOld() {
    final old = _old;
    if (old == null) return;
    setState(() => _old = null);
    old.dispose();
  }

  void _sync() {
    final s = widget.controller.snapshot;
    final source = s.hasTrack
        ? (s.coverArt?.trim() ?? '', refArtFor(s.title) ?? refArtFor(s.artist))
        : ('', null);
    if (source == _source) return;
    _source = source;
    final shared = _shared;
    if (_now == null && shared != null && shared.$1 == source) {
      _now = shared.$2.clone();
      return;
    }
    _load(source.$1, source.$2);
  }

  void _load(String url, String? asset) {
    final request = ++_request;
    _stopListening();
    final ImageProvider provider;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      provider = NetworkImage(url);
    } else if (url.isNotEmpty) {
      provider = FileImage(File(url));
    } else if (asset != null) {
      provider = AssetImage(asset);
    } else {
      unawaited(_show(() => kIdleFieldColors, request));
      return;
    }
    final listener = ImageStreamListener((info, _) async {
      try {
        final data = await info.image.toByteData();
        if (request != _request) return;
        await _show(
          () => data == null ? kIdleFieldColors : coverFieldColors(data),
          request,
        );
      } finally {
        info.dispose();
      }
    }, onError: (_, _) => unawaited(_show(() => kIdleFieldColors, request)));
    _listener = listener;
    _stream = ResizeImage(
      provider,
      width: _sample,
      height: _sample,
    ).resolve(createLocalImageConfiguration(context))..addListener(listener);
  }

  Future<void> _show(List<Color> Function() colors, int request) async {
    final source = _source!;
    final ready = _pixels;
    final pixels = ready != null && ready.$1 == source
        ? ready.$2
        : paintColorField(colors(), _fieldWidth, _fieldHeight);
    _pixels = (source, pixels);
    final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: _fieldWidth,
      height: _fieldHeight,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    if (!mounted || request != _request) {
      image.dispose();
      return;
    }
    _shared?.$2.dispose();
    _shared = (source, image.clone());
    final still =
        widget.controller.profile.lowPowerEffects ||
        MediaQuery.disableAnimationsOf(context) ||
        _now == null;
    _old?.dispose();
    setState(() {
      _old = _now;
      _now = image;
    });
    if (still) {
      _fade.value = 1;
      _dropOld();
    } else {
      unawaited(_fade.forward(from: 0));
    }
  }

  void _stopListening() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SongColorField oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _request++;
    _stopListening();
    _fade.dispose();
    _old?.dispose();
    _now?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _FieldPainter(_old, _now, _fade, widget.bottomFade),
    ),
  );
}

class _FieldPainter extends CustomPainter {
  _FieldPainter(this.old, this.now, this.fade, this.bottomFade)
    : super(repaint: fade);

  final ui.Image? old;
  final ui.Image? now;
  final Animation<double> fade;
  final double? bottomFade;

  @override
  void paint(Canvas canvas, Size size) {
    final band = bottomFade;
    if (band == null) return _paintField(canvas, size);
    final area = Rect.fromLTRB(0, size.height - band, size.width, size.height);
    canvas
      ..save()
      ..clipRect(area)
      ..saveLayer(area, Paint());
    _paintField(canvas, size);
    canvas
      ..drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, 0.45, 1],
            colors: [Color(0x00000000), Color(0xEB000000), Color(0xFF000000)],
          ).createShader(area),
      )
      ..restore()
      ..restore();
  }

  void _paintField(Canvas canvas, Size size) {
    void draw(ui.Image? image, double opacity) {
      if (image == null) return;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width + 0.0, image.height + 0.0),
        Offset.zero & size,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, opacity),
      );
    }

    draw(old, 1);
    draw(now, old == null ? 1 : Curves.easeInOut.transform(fade.value));
  }

  @override
  bool shouldRepaint(_FieldPainter oldDelegate) =>
      oldDelegate.old != old ||
      oldDelegate.now != now ||
      oldDelegate.bottomFade != bottomFade;
}

const int _fieldWidth = 384;
const int _fieldHeight = 240;

/// Năm màu chính của ảnh RGBA, màu chiếm nhiều chỗ và rực nhất đứng đầu.
List<Color> coverFieldColors(ByteData rgba) {
  final count = rgba.lengthInBytes ~/ 4;
  if (count == 0) return kIdleFieldColors;
  final px = Float64List(count * 3);
  final weight = Float64List(count);
  var total = 0.0;
  for (var i = 0; i < count; i++) {
    var high = 0.0;
    var low = 1.0;
    for (var k = 0; k < 3; k++) {
      final v = rgba.getUint8(i * 4 + k) / 255;
      px[i * 3 + k] = v;
      high = math.max(high, v);
      low = math.min(low, v);
    }
    total += weight[i] = high - low + 0.03;
  }

  const n = 5;
  final centers = Float64List(n * 3);
  final random = math.Random(3);
  final near = Float64List(count)..fillRange(0, count, 1);
  // Mỗi tâm mới ưu tiên điểm ảnh còn xa các tâm đã chọn.
  var spread = total;
  for (var c = 0; c < n; c++) {
    var pick = random.nextDouble() * spread;
    var at = count - 1;
    for (var i = 0; i < count; i++) {
      pick -= weight[i] * near[i];
      if (pick <= 0) {
        at = i;
        break;
      }
    }
    centers.setRange(c * 3, c * 3 + 3, px, at * 3);
    spread = 0;
    for (var i = 0; i < count; i++) {
      final d = _distance(px, i, centers, c);
      near[i] = c == 0 ? d : math.min(near[i], d);
      spread += weight[i] * near[i];
    }
  }

  final mass = Float64List(n);
  final sums = Float64List(n * 3);
  for (var round = 0; round < 10; round++) {
    mass.fillRange(0, n, 0);
    sums.fillRange(0, n * 3, 0);
    for (var i = 0; i < count; i++) {
      var best = 0;
      var bestDistance = double.infinity;
      for (var c = 0; c < n; c++) {
        final d = _distance(px, i, centers, c);
        if (d < bestDistance) {
          bestDistance = d;
          best = c;
        }
      }
      final w = weight[i];
      mass[best] += w;
      for (var k = 0; k < 3; k++) {
        sums[best * 3 + k] += px[i * 3 + k] * w;
      }
    }
    for (var c = 0; c < n; c++) {
      if (mass[c] == 0) continue;
      for (var k = 0; k < 3; k++) {
        centers[c * 3 + k] = sums[c * 3 + k] / mass[c];
      }
    }
  }

  final order = [for (var c = 0; c < n; c++) c]
    ..sort((a, b) => mass[b].compareTo(mass[a]));
  return [
    for (final c in order)
      () {
        final hsv = HSVColor.fromColor(
          Color.from(
            alpha: 1,
            red: centers[c * 3],
            green: centers[c * 3 + 1],
            blue: centers[c * 3 + 2],
          ),
        );
        // Ảnh gần như đen trắng thì giữ dịu, không bịa ra màu rực.
        return hsv
            .withSaturation(
              hsv.saturation > 0.06
                  ? (hsv.saturation * 1.4).clamp(0.56, 0.84)
                  : 0.1,
            )
            .toColor();
      }(),
  ];
}

double _distance(Float64List px, int i, Float64List centers, int c) {
  final r = px[i * 3] - centers[c * 3];
  final g = px[i * 3 + 1] - centers[c * 3 + 1];
  final b = px[i * 3 + 2] - centers[c * 3 + 2];
  return r * r + g * g + b * b;
}

/// Đưa [color] về đúng độ sáng [luminance] mà giữ sắc, để chữ trắng luôn đọc được.
Color _atLuminance(Color color, double luminance) {
  var low = 0.0;
  var high = 24.0;
  final base = color.computeLuminance() < 0.002
      ? const Color(0xFF55545C)
      : color;
  Color scaled(double k) => Color.from(
    alpha: 1,
    red: (base.r * k).clamp(0, 1),
    green: (base.g * k).clamp(0, 1),
    blue: (base.b * k).clamp(0, 1),
  );
  for (var i = 0; i < 24; i++) {
    final mid = (low + high) / 2;
    if (scaled(mid).computeLuminance() < luminance) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return scaled(low);
}

/// Vẽ nền màu thành điểm ảnh RGBA từ năm màu trong [colors].
Uint8List paintColorField(List<Color> colors, int width, int height) {
  // Tâm, bán kính (theo tỉ lệ khung) và độ sáng của từng vùng màu.
  const blobs = [
    (0.80, 0.10, 0.42, 0.50, 0.17),
    (0.08, 0.30, 0.34, 0.55, 0.10),
    (0.55, 0.62, 0.36, 0.36, 0.13),
    (1.00, 0.85, 0.34, 0.45, 0.14),
    (0.22, 1.00, 0.42, 0.36, 0.15),
  ];
  Float64List bell(int length, double center, double reach) =>
      Float64List(length)..setAll(0, [
        for (var i = 0; i < length; i++)
          math.exp(-1.6 * math.pow((i / length - center) / reach, 2)),
      ]);

  final base = _atLuminance(colors.first, 0.022);
  final red = Float64List(width * height)..fillRange(0, width * height, base.r);
  final green = Float64List(width * height)
    ..fillRange(0, width * height, base.g);
  final blue = Float64List(width * height)
    ..fillRange(0, width * height, base.b);
  for (final (index, (cx, cy, rx, ry, luminance)) in blobs.indexed) {
    final color = _atLuminance(colors[index % colors.length], luminance);
    final across = bell(width, cx, rx);
    final down = bell(height, cy, ry);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = y * width + x;
        final m = across[x] * down[y];
        red[i] += (color.r - red[i]) * m;
        green[i] += (color.g - green[i]) * m;
        blue[i] += (color.b - blue[i]) * m;
      }
    }
  }

  // Nhiễu rất nhẹ để dải chuyển màu không hiện thành vệt.
  final random = math.Random(1);
  final out = Uint8List(width * height * 4);
  for (var i = 0; i < width * height; i++) {
    final noise = (random.nextDouble() - 0.5) * 1.8;
    out[i * 4] = (red[i] * 255 + noise).round().clamp(0, 255);
    out[i * 4 + 1] = (green[i] * 255 + noise).round().clamp(0, 255);
    out[i * 4 + 2] = (blue[i] * 255 + noise).round().clamp(0, 255);
    out[i * 4 + 3] = 255;
  }
  return out;
}
