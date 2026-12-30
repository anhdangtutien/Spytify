import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:spytify_ferrum/widgets/spy_logo_grid.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Số ngẫu nhiên cố định theo vị trí, để hình giống nhau ở mỗi lần dựng.
double _noise(num x, num y) {
  final v = math.sin(x * 127.1 + y * 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// Làm tròn về điểm ảnh thật của màn hình.
double _snap(double value, double ratio) => (value * ratio).round() / ratio;

/// Cỡ hạt khớp điểm ảnh và luôn chừa khe với hạt bên cạnh, nếu không khe chỗ có
/// chỗ mất, tạo thành sọc.
double _grainSize(double grain, double pitch, double ratio) => math.min(
  math.max(1 / ratio, _snap(grain * pitch, ratio)),
  pitch - 1 / ratio,
);

/// Lưới ô vuông khớp điểm ảnh, nằm giữa một khung.
class _Grid {
  _Grid._(Rect box, this.columns, int rows, this.pitch, this.ratio)
    : origin = Offset(
        _snap(box.center.dx - columns * pitch / 2, ratio),
        _snap(box.center.dy - rows * pitch / 2, ratio),
      );

  /// Khoảng [wanted] ô mỗi chiều, thêm bớt vài ô để phủ kín khung vuông.
  factory _Grid.square(Rect box, int wanted, double ratio) {
    final pitch = math.max(2 / ratio, _snap(box.width / wanted, ratio));
    final n = math.max(8, (box.width / pitch).floor());
    return _Grid._(box, n, n, pitch, ratio);
  }

  /// Đúng [columns] x [rows] ô, thu lại để nằm gọn trong khung.
  factory _Grid.fit(Rect box, int columns, int rows, double ratio) {
    final cell = math.min(box.width / columns, box.height / rows);
    final pitch = math.max(2, (cell * ratio).floor()) / ratio;
    return _Grid._(box, columns, rows, pitch, ratio);
  }

  final Offset origin;
  final double pitch;
  final int columns;
  final double ratio;

  /// Đặt hạt vào giữa ô, [grain] là tỉ lệ so với cỡ ô.
  void add(RecapGrains out, int x, int y, double grain, Color color) {
    if (grain < 0.14) return;
    final size = _grainSize(grain, pitch, ratio);
    final inset = ((pitch - size) * ratio / 2).floor() / ratio;
    out.add(
      origin.dx + x * pitch + inset,
      origin.dy + y * pitch + inset,
      size,
      color.toARGB32(),
    );
  }
}

/// Một hình ghép từ hạt vuông: vị trí góc trên trái, cỡ và màu của từng hạt.
class RecapGrains {
  final List<double> _x = [];
  final List<double> _y = [];
  final List<double> _size = [];
  final List<int> _color = [];

  /// Một lệnh vẽ dùng chỉ số 16 bit, mỗi hạt có 4 đỉnh.
  static const int _max = 65536 ~/ 4;

  int get length => _x.length;

  void add(double x, double y, double size, int color) {
    if (length >= _max) return;
    _x.add(x);
    _y.add(y);
    _size.add(size);
    _color.add(color);
  }

  /// Trộn thứ tự, để khi chuyển hình các hạt bay từ khắp nơi tới.
  RecapGrains shuffled() {
    final order = List.generate(length, (i) => i)..shuffle(math.Random(7));
    final out = RecapGrains();
    for (final i in order) {
      out.add(_x[i], _y[i], _size[i], _color[i]);
    }
    return out;
  }

  /// Hình ở giữa đường từ [from] sang [to].
  static RecapGrains between(RecapGrains from, RecapGrains to, double t) {
    if (from.length == 0) return to;
    if (to.length == 0) return from;
    final out = RecapGrains();
    final n = math.max(from.length, to.length);
    for (var i = 0; i < n; i++) {
      final a = i % from.length;
      final b = i % to.length;
      final local = (t * 1.35 - 0.35 * _noise(i, 3)).clamp(0.0, 1.0);
      final e = 1 - math.pow(1 - local, 4).toDouble();
      final drift = math.sin(e * math.pi) * 46 * (_noise(i, 7) - 0.5);
      // Bên nào ít hạt hơn thì hạt dư mọc thêm hoặc tan mất trên đường bay.
      final startSize = i >= from.length && local == 0 ? 0.0 : from._size[a];
      final endSize = i >= to.length ? 0.0 : to._size[b];
      final size = startSize + (endSize - startSize) * e;
      if (size < 0.2) continue;
      out.add(
        from._x[a] + (to._x[b] - from._x[a]) * e + drift,
        from._y[a] + (to._y[b] - from._y[a]) * e + drift * 0.6,
        size,
        e < 0.5 ? from._color[a] : to._color[b],
      );
    }
    return out;
  }

  ui.Vertices toVertices() {
    final n = length;
    final positions = Float32List(n * 8);
    final colors = Int32List(n * 4);
    final indices = Uint16List(n * 6);
    for (var i = 0; i < n; i++) {
      final left = _x[i], top = _y[i];
      final right = left + _size[i], bottom = top + _size[i];
      positions.setAll(i * 8, [
        left,
        top,
        right,
        top,
        right,
        bottom,
        left,
        bottom,
      ]);
      colors.fillRange(i * 4, i * 4 + 4, _color[i]);
      final v = i * 4;
      indices.setAll(i * 6, [v, v + 1, v + 2, v, v + 2, v + 3]);
    }
    return ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      colors: colors,
      indices: indices,
    );
  }

  /// Logo Spytify.
  static RecapGrains mark(Rect box, Color color, double ratio) {
    const rows = kSpyLogoGridLarge;
    final grid = _Grid.fit(box, rows.first.length, rows.length, ratio);
    final out = RecapGrains();
    for (final (y, row) in rows.indexed) {
      for (var x = 0; x < row.length; x++) {
        final cover = int.parse(row[x], radix: 16) / 15;
        grid.add(out, x, y, cover * (0.88 - 0.16 * _noise(x, y)), color);
      }
    }
    return out;
  }

  /// Đĩa than, nhãn đĩa mang màu nhấn.
  static RecapGrains record(Rect box, Color ink, Color accent, double ratio) {
    final grid = _Grid.square(box, 80, ratio);
    final n = grid.columns;
    final out = RecapGrains();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final dx = (x + 0.5) / n * 2 - 1, dy = (y + 0.5) / n * 2 - 1;
        final r = math.sqrt(dx * dx + dy * dy);
        if (r > 1 || r < 0.05 || (r > 0.34 && r < 0.39)) continue;
        final label = r <= 0.34;
        final shine = math.max(0.0, math.cos(2 * (math.atan2(dy, dx) + 0.8)));
        final grain = label
            ? 0.86
            : (0.47 + 0.17 * math.cos(r * 46) + 0.38 * math.pow(shine, 6)) *
                  math.min(1, (1 - r) * 14);
        grid.add(out, x, y, math.min(0.88, grain), label ? accent : ink);
      }
    }
    return out;
  }

  /// Biểu đồ 24 cột theo giờ, giờ nghe nhiều nhất mang màu nhấn.
  static RecapGrains hours(
    Rect box,
    List<int> plays,
    Color ink,
    Color accent,
    double ratio,
  ) {
    final out = RecapGrains();
    final slot = box.width / plays.length;
    final pitch = _snap(slot / math.max(4, (slot / 9).round()), ratio);
    final columns = math.max(1, (slot * 0.85 / pitch).floor());
    final bottom = _snap(box.bottom, ratio);
    final peak = plays.reduce(math.max);
    if (peak == 0) return out;
    for (final (hour, count) in plays.indexed) {
      if (count == 0) continue;
      final rows = math.max(1, (count / peak * box.height / pitch).round());
      final color = (count == peak ? accent : ink).toARGB32();
      for (var y = 0; y < rows; y++) {
        for (var x = 0; x < columns; x++) {
          final height = y / rows;
          final grain = 0.9 - 0.5 * _noise(hour * 9 + x, y) * height * height;
          out.add(
            _snap(box.left + hour * slot, ratio) + x * pitch,
            bottom - (y + 1) * pitch,
            _grainSize(grain, pitch, ratio),
            color,
          );
        }
      }
    }
    return out;
  }

  /// Hình vẽ nhiều màu trên khung vuông [units] đơn vị. Độ đục thành cỡ hạt.
  static Future<RecapGrains> picture(
    Rect box,
    double units,
    void Function(Canvas) draw,
    double ratio, {
    int columns = 80,
  }) async {
    final grid = _Grid.square(box, columns, ratio);
    final n = grid.columns;
    final data = await _raster(n, (canvas) {
      canvas.scale(n / units);
      draw(canvas);
    });
    final out = RecapGrains();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final i = (y * n + x) * 4;
        final cover = data[i + 3] / 255 * (0.88 - 0.16 * _noise(x, y));
        grid.add(out, x, y, cover, _colorAt(data, i));
      }
    }
    return out;
  }

  /// Màu của một điểm ảnh, bỏ phần đã nhân sẵn với độ đục.
  static Color _colorAt(Uint8List data, int i) {
    final alpha = math.max(1, data[i + 3]);
    int channel(int c) => math.min(255, data[i + c] * 255 ~/ alpha);
    return Color.fromARGB(255, channel(0), channel(1), channel(2));
  }

  void addAll(RecapGrains other) {
    for (var i = 0; i < other.length; i++) {
      add(other._x[i], other._y[i], other._size[i], other._color[i]);
    }
  }

  /// Một icon trong bộ khối đặc.
  static Future<RecapGrains> icon(
    Rect box,
    IconData icon,
    Color color,
    double ratio,
  ) async {
    final grid = _Grid.square(box, 72, ratio);
    final n = grid.columns;
    final data = await _raster(n, (canvas) {
      final text = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: 'SpyIconsSolid',
            fontSize: n * 0.94,
            height: 1,
            color: const Color(0xFFFFFFFF),
          ),
        ),
      )..layout();
      text.paint(canvas, Offset((n - text.width) / 2, (n - text.height) / 2));
      text.dispose();
    });
    final out = RecapGrains();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final cover = data[(y * n + x) * 4 + 3] / 255;
        grid.add(out, x, y, cover * (0.88 - 0.16 * _noise(x, y)), color);
      }
    }
    return out;
  }

  /// Chân dung tròn giữ màu của ảnh, tan dần ở rìa. [frame] vẽ trang trí đè lên
  /// trên, trên khung vuông [units] đơn vị.
  static Future<RecapGrains> portrait(
    Rect box,
    ui.Image image, {
    required bool isLight,
    required double ratio,
    double units = 1,
    void Function(Canvas)? frame,
  }) async {
    final wanted = math.min(110, (box.width / 3.4).floor());
    final grid = _Grid.square(box, wanted, ratio);
    final n = grid.columns;
    final side = math.min(image.width, image.height).toDouble();
    final data = await _raster(n, (canvas) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(
          (image.width - side) / 2,
          // Ảnh dọc thường có mặt ở nửa trên.
          (image.height - side) * 0.35,
          side,
          side,
        ),
        Rect.fromLTWH(0, 0, n.toDouble(), n.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
    });
    final front = frame == null
        ? null
        : await _raster(n, (canvas) {
            canvas.scale(n / units);
            frame(canvas);
          });
    final gamma = isLight ? 0.85 : 0.62;
    final out = RecapGrains();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final i = (y * n + x) * 4;
        if (front != null && front[i + 3] > 40) {
          final cover = front[i + 3] / 255 * (0.92 - 0.14 * _noise(x, y));
          grid.add(out, x, y, cover, _colorAt(front, i));
          continue;
        }
        final luma =
            (data[i] * 0.3 + data[i + 1] * 0.59 + data[i + 2] * 0.11) / 255;
        final dx = x + 0.5 - n / 2, dy = y + 0.5 - n / 2;
        final edge = 1.01 - math.sqrt(dx * dx + dy * dy) / (n / 2);
        final fade = (edge * 4.5).clamp(0.0, 1.0);
        final body = isLight
            ? 0.62 + 0.36 * (1 - luma)
            : 0.4 + 0.6 * math.min(1, luma * 1.7);
        final grain = body * fade - (1 - fade) * 0.3 * _noise(x, y);
        int channel(int c) =>
            (255 * math.pow(data[i + c] / 255, gamma)).round();
        final color = Color.fromARGB(255, channel(0), channel(1), channel(2));
        grid.add(out, x, y, math.min(0.92, grain), color);
      }
    }
    return out;
  }

  static Future<Uint8List> _raster(int n, void Function(Canvas) draw) async {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(n, n);
    picture.dispose();
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  }
}

/// Đọc ảnh từ mạng hoặc từ máy, null khi không đọc được.
Future<ui.Image?> loadRecapImage(String source) {
  final done = Completer<ui.Image?>();
  final remote = source.startsWith('http://') || source.startsWith('https://');
  final ImageProvider provider = remote
      ? NetworkImage(source)
      : FileImage(File(source));
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
      stream.removeListener(listener);
    },
    onError: (_, _) {
      if (!done.isCompleted) done.complete(null);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return done.future.timeout(const Duration(seconds: 8), onTimeout: () => null);
}

/// Hiện một hình hạt. Đổi [shape] thì hạt bay từ hình cũ sang hình mới; chỉ đổi
/// [style] như màu hay cỡ cửa sổ thì thay ngay.
class RecapGrainView extends StatefulWidget {
  const RecapGrainView({
    super.key,
    required this.shape,
    required this.style,
    required this.build,
  });

  final Object shape;
  final Object style;
  final FutureOr<RecapGrains> Function() build;

  @override
  State<RecapGrainView> createState() => _RecapGrainViewState();
}

class _RecapGrainViewState extends State<RecapGrainView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
    value: 1,
  );
  RecapGrains _from = RecapGrains();
  RecapGrains _to = RecapGrains();
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load(fly: false);
  }

  @override
  void didUpdateWidget(covariant RecapGrainView old) {
    super.didUpdateWidget(old);
    if (old.shape == widget.shape && old.style == widget.style) return;
    _load(fly: old.shape != widget.shape);
  }

  Future<void> _load({required bool fly}) async {
    final request = ++_request;
    final built = widget.build();
    final next = (built is Future<RecapGrains> ? await built : built)
        .shuffled();
    if (!mounted || request != _request) return;
    final animate =
        fly && _to.length > 0 && !MediaQuery.disableAnimationsOf(context);
    setState(() {
      _from = animate
          ? RecapGrains.between(_from, _to, _flight.value)
          : RecapGrains();
      _to = next;
    });
    if (animate) {
      unawaited(_flight.forward(from: 0));
    } else {
      _flight.value = 1;
    }
  }

  @override
  void dispose() {
    _request++;
    _flight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _GrainsPainter(_from, _to, _flight),
    ),
  );
}

class _GrainsPainter extends CustomPainter {
  _GrainsPainter(this.from, this.to, this.flight) : super(repaint: flight);

  final RecapGrains from;
  final RecapGrains to;
  final Animation<double> flight;

  @override
  void paint(Canvas canvas, Size size) {
    final shown = flight.value >= 1
        ? to
        : RecapGrains.between(from, to, flight.value);
    paintRecapGrains(canvas, shown);
  }

  @override
  bool shouldRepaint(covariant _GrainsPainter old) =>
      old.from != from || old.to != to;
}

void paintRecapGrains(Canvas canvas, RecapGrains grains) {
  if (grains.length == 0) return;
  final vertices = grains.toVertices();
  canvas.drawVertices(vertices, BlendMode.dst, Paint());
  vertices.dispose();
}
