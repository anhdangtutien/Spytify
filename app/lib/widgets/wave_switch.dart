import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/listening_waves.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

bool _still(BuildContext context, FerrumController c) =>
    c.profile.lowPowerEffects || MediaQuery.disableAnimationsOf(context);

/// Sóng nền của app. Khi người dùng bấm đổi sóng, kiểu mới hiện dần trong một
/// vòng hạt pixel lan ra từ chỗ bấm.
class SwitchingWave extends StatefulWidget {
  const SwitchingWave({
    super.key,
    required this.controller,
    required this.prominent,
  });

  final FerrumController controller;
  final bool prominent;

  @override
  State<SwitchingWave> createState() => _SwitchingWaveState();
}

class _SwitchingWaveState extends State<SwitchingWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spread = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );
  late final Animation<double> _reach = CurvedAnimation(
    parent: _spread,
    curve: Curves.easeInOutCubic,
  );
  WaveSwitch? _switch;

  @override
  void initState() {
    super.initState();
    _switch = widget.controller.waveSwitch.value;
    widget.controller.waveSwitch.addListener(_start);
    _spread.addStatusListener((status) {
      if (status.isCompleted && mounted) setState(() {});
    });
  }

  void _start() {
    if (!mounted) return;
    setState(() => _switch = widget.controller.waveSwitch.value);
    if (_still(context, widget.controller)) {
      _spread.value = 1;
    } else {
      _spread.forward(from: 0);
    }
  }

  @override
  void dispose() {
    widget.controller.waveSwitch.removeListener(_start);
    _spread.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final change = _switch;
    final spreading = change != null && _spread.isAnimating;
    final selected = c.waves.selected;
    // Khóa theo kiểu sóng để lớp mới chạy tiếp, không bắt đầu lại khi lan xong.
    Widget layer(SpyWave wave, {required bool clipped}) => ClipPath(
      key: ValueKey(wave),
      clipper: clipped ? _SpreadClipper(change!.at, _reach) : null,
      clipBehavior: clipped ? Clip.hardEdge : Clip.none,
      child: SpyGrainWave(
        controller: c,
        prominent: widget.prominent,
        wave: wave,
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (spreading && change.from != selected)
          layer(change.from, clipped: false),
        layer(selected, clipped: spreading && change.from != selected),
        if (spreading)
          CustomPaint(
            painter: _SpreadRing(
              change.at,
              _reach,
              color: c.palette.textPrimary,
              front: c.palette.accent,
            ),
          ),
      ],
    );
  }
}

/// Khoảng cách từ chỗ bấm tới góc xa nhất, tức là lúc sóng mới phủ kín.
double _fullReach(Offset at, Size size) => math.sqrt(
  math.pow(math.max(at.dx, size.width - at.dx), 2) +
      math.pow(math.max(at.dy, size.height - at.dy), 2),
);

class _SpreadClipper extends CustomClipper<Path> {
  _SpreadClipper(this.at, this.reach) : super(reclip: reach);

  final Offset at;
  final Animation<double> reach;

  @override
  Path getClip(Size size) => Path()
    ..addOval(
      Rect.fromCircle(center: at, radius: reach.value * _fullReach(at, size)),
    );

  @override
  bool shouldReclip(covariant _SpreadClipper oldClipper) =>
      oldClipper.at != at || oldClipper.reach != reach;
}

/// Vành hạt pixel ở mép vùng đang lan, thưa dần về phía sau.
class _SpreadRing extends CustomPainter {
  _SpreadRing(this.at, this.reach, {required this.color, required this.front})
    : super(repaint: reach);

  static const _pitch = 9.0;
  static const _band = 74.0;

  final Offset at;
  final Animation<double> reach;
  final Color color;
  final Color front;

  @override
  void paint(Canvas canvas, Size size) {
    final t = reach.value;
    if (t <= 0 || t >= 1) return;
    final radius = t * _fullReach(at, size);
    final fade = 1 - t * t;
    final main = Paint()..color = color.withValues(alpha: 0.62 * fade);
    final lead = Paint()..color = front.withValues(alpha: fade);
    canvas.clipRect(Offset.zero & size);
    final top = math.max(0, ((at.dy - radius) / _pitch).floor());
    final bottom = math.min(
      (size.height / _pitch).ceil(),
      ((at.dy + radius) / _pitch).ceil(),
    );
    for (var gy = top; gy <= bottom; gy++) {
      final dy = (gy + 0.5) * _pitch - at.dy;
      if (dy.abs() >= radius) continue;
      final outer = math.sqrt(radius * radius - dy * dy);
      final hole = math.max(0.0, radius - _band);
      final inner = dy.abs() < hole ? math.sqrt(hole * hole - dy * dy) : 0.0;
      // Chỉ duyệt hai cung trái và phải của vành, bỏ qua phần ruột.
      for (final (from, to) in [(-outer, -inner), (inner, outer)]) {
        final last = ((at.dx + to) / _pitch).floor();
        for (var gx = ((at.dx + from) / _pitch).floor(); gx <= last; gx++) {
          final dx = (gx + 0.5) * _pitch - at.dx;
          final depth = (radius - math.sqrt(dx * dx + dy * dy)) / _band;
          if (depth < 0 || depth > 1) continue;
          final noise = ((gx * 73856093) ^ (gy * 19349663)) & 255;
          if (noise / 255 < depth) continue;
          final edge = _pitch * (1 - depth) * 0.72;
          canvas.drawRect(
            Rect.fromLTWH(gx * _pitch, gy * _pitch, edge, edge),
            depth < 0.2 && noise.isEven ? lead : main,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SpreadRing oldDelegate) =>
      oldDelegate.at != at ||
      oldDelegate.color != color ||
      oldDelegate.front != front;
}

/// Tên kiểu sóng vừa đổi, hiện một lúc rồi tự mờ đi.
class WaveNameTag extends StatefulWidget {
  const WaveNameTag({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<WaveNameTag> createState() => _WaveNameTagState();
}

class _WaveNameTagState extends State<WaveNameTag>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  late final Animation<double> _opacity = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 8),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 77),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 15),
  ]).animate(_shown);

  @override
  void initState() {
    super.initState();
    widget.controller.waveSwitch.addListener(_show);
  }

  void _show() {
    if (!mounted) return;
    setState(() {});
    _shown.forward(from: 0);
  }

  @override
  void dispose() {
    widget.controller.waveSwitch.removeListener(_show);
    _shown.dispose();
    super.dispose();
  }

  String _text(WaveSwitch change) {
    if (change.from != change.to) return change.to.label;
    final waves = widget.controller.waves;
    final next = waves.next;
    if (next == null) return change.to.label;
    final left = listeningTimeLabel(next.minutes - waves.minutes);
    return tr(
      'Nghe thêm $left để mở ${next.label}',
      'Listen $left more to unlock ${next.label}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final change = widget.controller.waveSwitch.value;
    if (change == null) return const SizedBox.shrink();
    final p = widget.controller.palette;
    return IgnorePointer(
      child: FadeTransition(
        opacity: _opacity,
        child: Semantics(
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(
              color: p.dialogSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: p.borderStrong),
            ),
            child: Text(
              _text(change),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
