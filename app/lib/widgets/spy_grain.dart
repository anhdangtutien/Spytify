import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/listening_waves.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_logo_grid.dart';
import 'package:spytify_ferrum/widgets/spy_wave_fields.dart';

/// Ngưỡng Bayer 4x4, làm hạt tan dần thay vì cắt thành mép cứng.
const List<int> _bayer = [
  0, 8, 2, 10, //
  12, 4, 14, 6,
  3, 11, 1, 9,
  15, 7, 13, 5,
];

/// Nhịp chung của các hiệu ứng hạt: thời gian đã trôi và lực bass hiện tại.
class SpyGrainClock extends ChangeNotifier {
  double time = 0;
  double bass = 0;

  void advance(double dt, {required bool playing, required double targetBass}) {
    time += dt * (playing ? 1 : 0.22);
    bass += (targetBass - bass) * (targetBass > bass ? 0.55 : 0.18);
    notifyListeners();
  }
}

/// Dùng [Timer] thay cho Ticker để app chỉ dựng lại khung hình khi hạt thật sự
/// di chuyển: 20 lần mỗi giây khi phát nhạc, 10 lần khi tạm dừng.
class _GrainPaint extends StatefulWidget {
  const _GrainPaint({
    required this.controller,
    required this.size,
    required this.painter,
  });

  final FerrumController controller;
  final Size size;
  final CustomPainter Function(SpyGrainClock clock) painter;

  @override
  State<_GrainPaint> createState() => _GrainPaintState();
}

class _GrainPaintState extends State<_GrainPaint> {
  static const _playingFrame = Duration(milliseconds: 50);
  static const _pausedFrame = Duration(milliseconds: 100);

  final SpyGrainClock _clock = SpyGrainClock();
  Timer? _timer;
  Duration? _frame;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncTimer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _GrainPaint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncTimer);
      widget.controller.addListener(_syncTimer);
    }
    _syncTimer();
  }

  void _syncTimer() {
    if (!mounted) return;
    final c = widget.controller;
    final animate =
        c.rustReady &&
        c.isAppVisible &&
        !c.profile.lowPowerEffects &&
        !MediaQuery.disableAnimationsOf(context);
    final next = !animate
        ? null
        : (c.snapshot.isPlaying ? _playingFrame : _pausedFrame);
    if (next == _frame) return;
    _frame = next;
    _timer?.cancel();
    _timer = next == null ? null : Timer.periodic(next, (_) => _tick(next));
  }

  void _tick(Duration frame) {
    final snap = widget.controller.snapshot;
    final bins = widget.controller.spectrumLevels;
    var bass = 0.0;
    if (snap.isPlaying && bins.isNotEmpty) {
      final count = math.min(8, bins.length);
      for (var i = 0; i < count; i++) {
        bass += bins[i].clamp(0.0, 1.0);
      }
      bass = (bass / count * 1.35).clamp(0.0, 1.0);
    }
    _clock.advance(
      frame.inMilliseconds / 1000,
      playing: snap.isPlaying,
      targetBass: bass,
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncTimer);
    _timer?.cancel();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(size: widget.size, painter: widget.painter(_clock)),
    );
  }
}

/// Gom hạt cùng màu và cùng cỡ vào một lệnh vẽ, giữ lại bộ nhớ giữa các khung.
class _GrainBatch {
  Float32List _points = Float32List(4096);
  int _length = 0;

  void add(double x, double y) {
    if (_length + 2 > _points.length) {
      _points = Float32List(_points.length * 2)..setAll(0, _points);
    }
    _points[_length++] = x;
    _points[_length++] = y;
  }

  void flush(Canvas canvas, Color color, double size) {
    if (_length > 0) {
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_points, 0, _length),
        Paint()
          ..color = color
          ..strokeWidth = size
          ..strokeCap = StrokeCap.square
          ..isAntiAlias = false,
      );
    }
    _length = 0;
  }
}

/// Sóng hạt pixel làm nền app.
///
/// [prominent] là bản đậm của trang chủ; các trang nhiều chữ dùng bản mờ hơn.
class SpyGrainWave extends StatelessWidget {
  const SpyGrainWave({
    super.key,
    required this.controller,
    this.prominent = false,
    this.wave,
    this.preview = false,
  });

  final FerrumController controller;
  final bool prominent;

  /// Kiểu sóng cần vẽ, null là kiểu người dùng đang chọn.
  final SpyWave? wave;

  /// Bản thu nhỏ trong thẻ chọn sóng: hạt nhỏ, đậm đều cả khung.
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final wave = this.wave ?? controller.waves.selected;
    return _GrainPaint(
      controller: controller,
      size: Size.infinite,
      painter: (clock) => wave == SpyWave.ribbon && !preview
          ? _WavePainter(
              clock: clock,
              color: p.textPrimary,
              isLight: p.isLight,
              prominent: prominent,
            )
          : _FieldPainter(
              clock: clock,
              wave: wave,
              color: p.textPrimary,
              isLight: p.isLight,
              prominent: prominent,
              preview: preview,
            ),
    );
  }
}

/// Vẽ các kiểu sóng mở khóa từ lưới độ đậm của [SpyWaveField].
class _FieldPainter extends CustomPainter {
  _FieldPainter({
    required this.clock,
    required this.wave,
    required this.color,
    required this.isLight,
    required this.prominent,
    required this.preview,
  }) : super(repaint: clock);

  /// Cỡ của bốn bậc hạt so với khoảng cách lưới.
  static const _grains = [0.34, 0.5, 0.67, 0.84];

  final SpyGrainClock clock;
  final SpyWave wave;
  final Color color;
  final bool isLight;
  final bool prominent;
  final bool preview;
  final List<_GrainBatch> _batches = List.generate(4, (_) => _GrainBatch());

  double get _alpha => switch ((preview, prominent)) {
    (true, _) => isLight ? 0.62 : 0.78,
    (_, true) => isLight ? 0.27 : 0.4,
    _ => isLight ? 0.1 : 0.13,
  };

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final pitch = preview ? 4.0 : 6.0;
    final field = SpyWaveField.of(wave, size.width, size.height, pitch)
      ..update(clock.time, clock.bass);
    final values = field.values;
    final phone = size.width < 600;
    for (var gx = 0; gx < field.columns; gx++) {
      // Trang chủ và karaoke chừa mép trái cho tiêu đề, điện thoại chừa phía trên.
      final column = !prominent || phone
          ? 1.0
          : 0.16 + 0.84 * ((field.u(gx) - 0.34) / 0.18).clamp(0.0, 1.0);
      for (var gy = 0; gy < field.rows; gy++) {
        var s = values[gy * field.columns + gx] * column;
        if (prominent && phone && field.v(gy) < 0.36) s *= 0.55;
        if (s < 0.07 + _bayer[(gy & 3) * 4 + (gx & 3)] / 30) continue;
        final level = s > 0.86
            ? 3
            : s > 0.62
            ? 2
            : s > 0.36
            ? 1
            : 0;
        _batches[level].add((gx + 0.5) * pitch, (gy + 0.5) * pitch);
      }
    }
    final ink = color.withValues(alpha: _alpha);
    for (var i = 0; i < _batches.length; i++) {
      // Làm tròn xuống để giữa hai hạt luôn còn khe, không dính thành mảng.
      _batches[i].flush(canvas, ink, (pitch * _grains[i]).floorToDouble());
    }
  }

  @override
  bool shouldRepaint(covariant _FieldPainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.wave != wave ||
      oldDelegate.color != color ||
      oldDelegate.isLight != isLight ||
      oldDelegate.prominent != prominent ||
      oldDelegate.preview != preview;
}

class _Ribbon {
  const _Ribbon({
    required this.y,
    required this.amplitude,
    required this.width,
    required this.frequency,
    required this.speed,
    required this.phase,
    required this.alpha,
    this.leftFade = 1,
  });

  final double y;
  final double amplitude;
  final double width;
  final double frequency;
  final double speed;
  final double phase;
  final double alpha;

  /// Độ đậm còn lại ở mép trái, chừa chỗ cho tiêu đề trang chủ.
  final double leftFade;
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.clock,
    required this.color,
    required this.isLight,
    required this.prominent,
  }) : super(repaint: clock);

  static const double _pitch = 6;

  final SpyGrainClock clock;
  final Color color;
  final bool isLight;
  final bool prominent;
  final List<_GrainBatch> _batches = List.generate(4, (_) => _GrainBatch());

  List<_Ribbon> _ribbons(bool phone) {
    if (!prominent) {
      return [
        _Ribbon(
          y: 0.3,
          amplitude: 0.09,
          width: 0.09,
          frequency: 1,
          speed: 0.4,
          phase: 1,
          alpha: isLight ? 0.075 : 0.10,
        ),
        _Ribbon(
          y: 0.88,
          amplitude: 0.06,
          width: 0.1,
          frequency: 1.3,
          speed: -0.45,
          phase: 2,
          alpha: isLight ? 0.12 : 0.16,
        ),
      ];
    }
    return [
      _Ribbon(
        y: phone ? 0.2 : 0.3,
        amplitude: phone ? 0.05 : 0.1,
        width: phone ? 0.07 : 0.115,
        frequency: 1.15,
        speed: 0.55,
        phase: 0.6,
        alpha: (isLight ? 0.3 : 0.42) * (phone ? 0.5 : 1),
        leftFade: phone ? 0.4 : 0.07,
      ),
      _Ribbon(
        y: 0.63,
        amplitude: 0.08,
        width: 0.09,
        frequency: 0.9,
        speed: -0.4,
        phase: 2.4,
        alpha: isLight ? 0.15 : 0.2,
      ),
      _Ribbon(
        y: 0.98,
        amplitude: 0.04,
        width: 0.08,
        frequency: 1.4,
        speed: 0.5,
        phase: 4.1,
        alpha: isLight ? 0.18 : 0.26,
      ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = clock.time;
    final columns = (size.width / _pitch).ceil();
    final rows = (size.height / _pitch).ceil();
    final swell = 1 + clock.bass * 0.35;

    for (final r in _ribbons(size.width < 600)) {
      for (var gx = 0; gx < columns; gx++) {
        final u = gx * _pitch / size.width;
        final th = math.pi * 2 * u * r.frequency;
        final mid =
            r.y +
            r.amplitude *
                (0.7 * math.sin(th + r.phase + t * r.speed) +
                    0.3 * math.sin(th * 2.6 - r.phase + t * r.speed * 1.7));
        final width =
            r.width *
            swell *
            (0.75 + 0.35 * math.sin(th * 1.7 - t * 0.8 + r.phase));
        final envelope =
            r.leftFade + (1 - r.leftFade) * ((u - 0.36) / 0.16).clamp(0.0, 1.0);
        final rippleX = 0.1 * math.sin(gx * 0.31 + t * 2.2);
        final first = math.max(
          0,
          ((mid - width * 2.1) * size.height / _pitch).floor(),
        );
        final last = math.min(
          rows,
          ((mid + width * 2.1) * size.height / _pitch).ceil(),
        );
        for (var gy = first; gy < last; gy++) {
          final d = (gy * _pitch / size.height - mid) / width;
          final s =
              (math.exp(-d * d * 1.5) * 1.12 +
                  rippleX * math.sin(gy * 0.37 - t * 1.6)) *
              envelope;
          if (s < 0.06 + _bayer[(gy & 3) * 4 + (gx & 3)] / 30) continue;
          final level = s > 0.86
              ? 3
              : s > 0.62
              ? 2
              : s > 0.36
              ? 1
              : 0;
          _batches[level].add((gx + 0.5) * _pitch, (gy + 0.5) * _pitch);
        }
      }
      final color = this.color.withValues(alpha: r.alpha);
      for (var i = 0; i < _batches.length; i++) {
        _batches[i].flush(canvas, color, i + 2);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.color != color ||
      oldDelegate.isLight != isLight ||
      oldDelegate.prominent != prominent;
}

class _LogoGrid {
  _LogoGrid(List<String> source, this.pad)
    : columns = source.first.length,
      rows = source.length,
      _coverage = [
        for (final row in source)
          for (var x = 0; x < row.length; x++)
            int.parse(row[x], radix: 16) / 15,
      ] {
    halo = Float32List(fullColumns * fullRows);
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < columns; x++) {
        final v = _coverage[y * columns + x];
        if (v < 0.5) continue;
        for (var j = -pad; j <= pad; j++) {
          for (var i = -pad; i <= pad; i++) {
            final cell = (y + pad + j) * fullColumns + x + pad + i;
            final f = v * math.max(0.0, 1 - math.sqrt(i * i + j * j) / pad);
            if (f > halo[cell]) halo[cell] = f;
          }
        }
      }
    }
  }

  static final small = _LogoGrid(kSpyLogoGridSmall, 8);
  static final large = _LogoGrid(kSpyLogoGridLarge, 12);

  final int columns;
  final int rows;

  /// Số ô chừa quanh logo cho hạt tan ra.
  final int pad;
  final List<double> _coverage;

  /// Độ gần với logo của từng ô, 1 ở trên nét và 0 khi cách [pad] ô.
  late final Float32List halo;

  int get fullColumns => columns + pad * 2;
  int get fullRows => rows + pad * 2;

  double at(int x, int y) => x < 0 || y < 0 || x >= columns || y >= rows
      ? 0
      : _coverage[y * columns + x];
}

/// Logo Spytify ghép từ hạt pixel, gợn sóng và nở theo tiếng bass.
class SpyGrainLogo extends StatelessWidget {
  const SpyGrainLogo({super.key, required this.controller, this.width = 240});

  final FerrumController controller;

  /// Bề ngang tính cả phần hạt tan ra quanh logo.
  final double width;

  static _LogoGrid _gridFor(double width) =>
      width < 300 ? _LogoGrid.small : _LogoGrid.large;

  /// Cỡ thật của logo khi được cho bề ngang [width].
  static Size sizeOf(BuildContext context, double width) {
    final grid = _gridFor(width);
    // Mỗi ô phải khớp trọn điểm ảnh, nếu lẻ thì có chỗ hạt dính thành mảng.
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final cell = math.max(1, (width / grid.fullColumns * ratio).floor());
    return Size(grid.fullColumns * cell / ratio, grid.fullRows * cell / ratio);
  }

  @override
  Widget build(BuildContext context) {
    final grid = _gridFor(width);
    final size = sizeOf(context, width);
    return Semantics(
      label: 'Spytify',
      image: true,
      child: _GrainPaint(
        controller: controller,
        size: size,
        painter: (clock) => _LogoPainter(
          clock: clock,
          color: controller.palette.isLiquidGlass
              ? controller.palette.textPrimary
              : controller.palette.accent,
          grid: grid,
          pixel: 1 / MediaQuery.devicePixelRatioOf(context),
        ),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  _LogoPainter({
    required this.clock,
    required this.color,
    required this.grid,
    required this.pixel,
  }) : super(repaint: clock);

  final SpyGrainClock clock;
  final Color color;
  final _LogoGrid grid;

  /// Bề rộng một điểm ảnh của màn hình.
  final double pixel;
  final List<_GrainBatch> _batches = List.generate(5, (_) => _GrainBatch());

  @override
  void paint(Canvas canvas, Size size) {
    final pitch = size.width / grid.fullColumns;
    final t = clock.time;
    final pad = grid.pad;
    for (var gx = 0; gx < grid.fullColumns; gx++) {
      final offset = 1.3 * math.sin(gx * 0.15 - t * 1.9);
      for (var gy = 0; gy < grid.fullRows; gy++) {
        final y = gy - pad + offset;
        final y0 = y.floor();
        final c =
            grid.at(gx - pad, y0) * (1 - y + y0) +
            grid.at(gx - pad, y0 + 1) * (y - y0);
        // Cỡ hạt theo năm bậc của khoảng cách lưới, bậc 0 là hạt nhỏ nhất.
        int? level;
        if (c > 0.3) {
          final grain =
              math.min(1.0, c * 1.15) *
              (0.86 +
                  0.24 * math.sin(gx * 0.19 + gy * 0.12 - t * 2.6) +
                  0.14 * clock.bass);
          level = (grain * 5).round().clamp(1, 5) - 1;
        } else {
          final halo = grid.halo[gy * grid.fullColumns + gx];
          final drift = 0.62 + 0.3 * math.sin(gx * 0.24 - gy * 0.17 - t * 2);
          if (halo < 0.86 &&
              halo * drift > 0.12 + _bayer[(gy & 3) * 4 + (gx & 3)] / 17) {
            level = 0;
          }
        }
        if (level != null) {
          _batches[level].add((gx + 0.5) * pitch, (gy + 0.5) * pitch);
        }
      }
    }
    for (var i = 0; i < _batches.length; i++) {
      // Chừa ít nhất một điểm ảnh giữa hai hạt để chúng không dính nhau.
      final grain = (pitch * (0.26 + i * 0.145) / pixel).round() * pixel;
      _batches[i].flush(
        canvas,
        color,
        math.max(pixel, math.min(grain, pitch - pixel)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LogoPainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.color != color ||
      oldDelegate.grid != grid ||
      oldDelegate.pixel != pixel;
}

/// Độ sáng của ảnh bìa sau khi thu về lưới vuông, đã kéo giãn tương phản.
class _CoverGrid {
  const _CoverGrid(this.columns, this.luminance);

  final int columns;
  final Float32List luminance;

  static Future<_CoverGrid> sample(
    ui.Image image,
    int columns, {
    double zoom = 1,
  }) async {
    final side = math.min(image.width, image.height) / zoom;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      Rect.fromCenter(
        center: Offset(image.width / 2, image.height / 2),
        width: side,
        height: side,
      ),
      Rect.fromLTWH(0, 0, columns.toDouble(), columns.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final small = await picture.toImage(columns, columns);
    picture.dispose();
    final data = await small.toByteData();
    small.dispose();

    final values = Float32List(columns * columns);
    if (data == null) return _CoverGrid(columns, values);
    for (var i = 0; i < values.length; i++) {
      values[i] =
          (0.299 * data.getUint8(i * 4) +
              0.587 * data.getUint8(i * 4 + 1) +
              0.114 * data.getUint8(i * 4 + 2)) /
          255;
    }
    // Bìa quá tối hoặc quá nhạt vẫn phải thấy hình, nên kéo giãn về đủ dải.
    final sorted = Float32List.fromList(values)..sort();
    final low = sorted[(sorted.length * 0.04).floor()];
    final high = sorted[(sorted.length * 0.96).floor()];
    final range = math.max(0.08, high - low);
    for (var i = 0; i < values.length; i++) {
      values[i] = ((values[i] - low) / range).clamp(0.0, 1.0);
    }
    return _CoverGrid(columns, values);
  }
}

/// Bìa bài hát hình tròn ghép từ hạt pixel, tan dần ở vành ngoài.
///
/// Không có bìa hoặc không tải được thì hiện logo hạt thay thế.
class SpyGrainCover extends StatefulWidget {
  const SpyGrainCover({
    super.key,
    required this.controller,
    required this.url,
    required this.size,
    this.assetPath,
  });

  final FerrumController controller;

  /// Địa chỉ mạng hoặc đường dẫn tệp trên máy.
  final String? url;

  /// Ảnh đi kèm app, dùng khi không có [url].
  final String? assetPath;
  final double size;

  @override
  State<SpyGrainCover> createState() => _SpyGrainCoverState();
}

class _SpyGrainCoverState extends State<SpyGrainCover> {
  _CoverGrid? _grid;
  String? _loadedKey;
  int _request = 0;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  bool get _isRemote {
    final url = widget.url ?? '';
    return url.startsWith('http://') || url.startsWith('https://');
  }

  ImageProvider? _provider() {
    final url = widget.url ?? '';
    if (_isRemote) return NetworkImage(url);
    if (url.isNotEmpty) return FileImage(File(url));
    final asset = widget.assetPath;
    return asset == null ? null : AssetImage(asset);
  }

  void _load(int columns) {
    final key = '${widget.url}|${widget.assetPath}|$columns';
    if (key == _loadedKey) return;
    _loadedKey = key;
    final request = ++_request;
    _stopListening();
    final provider = _provider();
    if (provider == null) {
      _grid = null;
      return;
    }
    final listener = ImageStreamListener(
      (info, _) async {
        final image = info.image;
        try {
          final zoom = await SpyCoverAutoZoom.scaleFor(
            url: _isRemote ? widget.url : null,
            assetPath: widget.assetPath,
          );
          if (request != _request) return;
          final grid = await _CoverGrid.sample(image, columns, zoom: zoom);
          if (mounted && request == _request) setState(() => _grid = grid);
        } finally {
          info.dispose();
        }
      },
      onError: (_, _) {
        if (mounted && request == _request) setState(() => _grid = null);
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
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final cell = math.max(2, ((widget.size >= 260 ? 5 : 3.2) * ratio).round());
    final columns = (widget.size * ratio / cell).floor();
    _load(columns);
    final grid = _grid;
    final p = widget.controller.palette;
    return SizedBox.square(
      dimension: widget.size,
      child: Center(
        child: grid == null
            ? SpyGrainLogo(
                controller: widget.controller,
                width: widget.size * 0.86,
              )
            : Semantics(
                label: tr('Bìa bài đang phát', 'Cover of the current song'),
                image: true,
                child: _GrainPaint(
                  controller: widget.controller,
                  size: Size.square(grid.columns * cell / ratio),
                  painter: (clock) => _CoverPainter(
                    clock: clock,
                    grid: grid,
                    color: p.textPrimary,
                    accent: p.accent,
                    inverted: p.isLight,
                    pixel: 1 / MediaQuery.devicePixelRatioOf(context),
                  ),
                ),
              ),
      ),
    );
  }
}

class _CoverPainter extends CustomPainter {
  _CoverPainter({
    required this.clock,
    required this.grid,
    required this.color,
    required this.accent,
    required this.inverted,
    required this.pixel,
  }) : super(repaint: clock);

  final SpyGrainClock clock;
  final _CoverGrid grid;
  final Color color;
  final Color accent;

  /// Nền trắng thì chỗ tối của bìa mới là hạt to.
  final bool inverted;
  final double pixel;
  final List<_GrainBatch> _batches = List.generate(5, (_) => _GrainBatch());
  final List<_GrainBatch> _accents = List.generate(5, (_) => _GrainBatch());

  @override
  void paint(Canvas canvas, Size size) {
    final n = grid.columns;
    final pitch = size.width / n;
    final t = clock.time;
    final half = n / 2;
    for (var gy = 0; gy < n; gy++) {
      for (var gx = 0; gx < n; gx++) {
        final dx = (gx + 0.5 - half) / half;
        final dy = (gy + 0.5 - half) / half;
        final r = math.sqrt(dx * dx + dy * dy);
        if (r > 1) continue;
        final raw = grid.luminance[gy * n + gx];
        final ink = inverted ? 1 - raw : raw;
        final threshold = _bayer[(gy & 3) * 4 + (gx & 3)] / 16;
        // Vành ngoài thưa dần theo ngưỡng Bayer thay vì cắt thành mép cứng.
        if (r > 0.8 && (1 - r) / 0.2 < threshold) continue;
        final ripple =
            0.88 +
            0.14 * math.sin(r * 9 - t * 2.4) +
            0.16 * clock.bass * (1 - r * 0.5);
        final grain = math.pow(ink, 1.25) * ripple;
        if (grain < 0.04 + threshold * 0.09) continue;
        final level = (grain * 5 + threshold * 0.6 - 0.3).round().clamp(1, 5);
        // Màu nhấn lấp lánh rải rác theo một dải sáng quét chậm qua bìa.
        final crest = math.sin(gx * 0.13 + gy * 0.07 - t * 0.7);
        final scatter = ((gx * 73856093) ^ (gy * 19349663)) % 100;
        final lit = ink > 0.45 && scatter < (crest - 0.3) * 40;
        (lit ? _accents : _batches)[level - 1].add(
          (gx + 0.5) * pitch,
          (gy + 0.5) * pitch,
        );
      }
    }
    for (var i = 0; i < _batches.length; i++) {
      final grain = (pitch * (0.2 + i * 0.16) / pixel).round() * pixel;
      final width = math.max(pixel, math.min(grain, pitch - pixel));
      _batches[i].flush(canvas, color, width);
      _accents[i].flush(canvas, accent, width);
    }
  }

  @override
  bool shouldRepaint(covariant _CoverPainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.grid != grid ||
      oldDelegate.color != color ||
      oldDelegate.accent != accent ||
      oldDelegate.inverted != inverted ||
      oldDelegate.pixel != pixel;
}
