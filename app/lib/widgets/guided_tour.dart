import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/guide_steps.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';

OverlayEntry? _running;

/// Chạy lần lượt các bước [ids]: phần còn lại của app chìm xuống, chỉ chỗ cần
/// bấm là sáng và bấm được thật. [onEnd] nhận true khi đi hết các bước.
void startGuidedTour(
  NavigatorState navigator,
  FerrumController controller, {
  required String title,
  required List<String> ids,
  required ValueChanged<bool> onEnd,
}) {
  if (_running != null || ids.isEmpty) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _GuidedTour(
      navigator: navigator,
      controller: controller,
      title: title,
      ids: ids,
      onEnd: (finished) {
        entry.remove();
        onEnd(finished);
      },
    ),
  );
  _running = entry;
  navigator.overlay!.insert(entry);
}

class _GuidedTour extends StatefulWidget {
  const _GuidedTour({
    required this.navigator,
    required this.controller,
    required this.title,
    required this.ids,
    required this.onEnd,
  });

  final NavigatorState navigator;
  final FerrumController controller;
  final String title;
  final List<String> ids;
  final ValueChanged<bool> onEnd;

  @override
  State<_GuidedTour> createState() => _GuidedTourState();
}

/// [waiting]: đã bấm, app đang mở menu hoặc chờ gõ nên trả lại toàn bộ thao tác.
enum _Phase { asking, waiting, done }

class _GuidedTourState extends State<_GuidedTour>
    with TickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );
  late final AnimationController _nudge = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  late final Animation<double> _eased = CurvedAnimation(
    parent: _move,
    curve: Curves.easeOutCubic,
  );
  late final Timer _watch;
  final _CardSpot _card = _CardSpot();

  int _index = 0;
  _Phase _phase = _Phase.asking;
  bool _ending = false;

  /// Khung đang sáng và khung ngay trước đó, để vùng sáng trượt qua.
  Rect? _spot;
  Rect? _from;
  double _dimFrom = 0;
  double _dimTo = 0;
  Rect? _burstAt;
  Offset? _pressedAt;

  FerrumController get _c => widget.controller;
  bool get _phone => MediaQuery.sizeOf(context).width < 760;

  GuideStep get _step {
    final id = widget.ids[_index];
    // Tìm cả ở bản máy tính phòng khi cửa sổ vừa bị thu nhỏ giữa chừng.
    return [
      for (final phone in {_phone, false})
        for (final chapter in guideChapters(_c, phone: phone)) ...chapter.steps,
    ].firstWhere((step) => step.id == id);
  }

  double get _dim => _dimFrom + (_dimTo - _dimFrom) * _eased.value;
  Rect? get _shownSpot => Rect.lerp(_from ?? _spot, _spot, _eased.value);

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
    _c.addListener(_check);
    // Trang, menu và trình phát còn đang trượt vào chỗ nên phải đo lại đều.
    _watch = Timer.periodic(const Duration(milliseconds: 120), (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _enter();
    });
  }

  @override
  void dispose() {
    _running = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _c.removeListener(_check);
    _watch.cancel();
    _move.dispose();
    _burst.dispose();
    _nudge.dispose();
    super.dispose();
  }

  /// Dọn các cửa sổ đang mở và chuyển tới trang của bước hiện tại.
  void _enter() {
    widget.navigator.popUntil((route) => route.isFirst);
    _c.closeKaraokeOverlay();
    _c.closeMiniTheatre();
    final step = _step;
    if (step.section == NavSection.library) {
      _c.closeAlbum();
      _c.setLibraryTab(3);
    } else {
      _c.setSection(step.section);
    }
    setState(() => _phase = _Phase.asking);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      TourTarget.reveal(step.spot);
      _tick();
    });
  }

  void _tick() {
    if (!mounted || _ending) return;
    _check();
    if (_phase != _Phase.asking) return;
    final window = Offset.zero & MediaQuery.sizeOf(context);
    final found = TourTarget.rectOf(_step.spot)
        ?.inflate(6)
        .intersect(window.deflate(5));
    final next = found == null || found.width < 12 || found.height < 12
        ? null
        : found;
    if (next == _spot && _dimTo == (next == null ? 0 : 1)) return;
    _slide(next ?? _spot, dim: next == null ? 0 : 1);
    if (next == null) setState(() => _spot = null);
  }

  void _slide(Rect? to, {required double dim}) {
    final from = _shownSpot;
    final dimFrom = _dim;
    setState(() {
      _from = from ?? to;
      _spot = to;
      _dimFrom = dimFrom;
      _dimTo = dim;
      _card.start();
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _move.value = 1;
    } else {
      _move.forward(from: 0);
    }
  }

  void _onPointer(PointerEvent event) {
    if (_phase != _Phase.asking || _step.already != null) return;
    if (event is PointerDownEvent) {
      final inside = _spot?.contains(event.position) ?? false;
      _pressedAt = inside && !_card.rect.contains(event.position)
          ? event.position
          : null;
    } else if (event is PointerUpEvent) {
      final from = _pressedAt;
      _pressedAt = null;
      if (from == null || (event.position - from).distance > kTouchSlop) return;
      // Để nút bên dưới nhận lượt bấm này trước.
      scheduleMicrotask(() {
        if (!mounted || _phase != _Phase.asking) return;
        if (_step.goal == GuideGoal.tap) {
          _finishStep();
        } else {
          setState(() => _phase = _Phase.waiting);
          _slide(_spot, dim: 0);
        }
      });
    }
  }

  /// Esc thoát hướng dẫn, trừ khi nó đang có việc khác là đóng cửa sổ.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        _phase != _Phase.asking) {
      return false;
    }
    _end(false);
    return true;
  }

  void _check() {
    if (!mounted || _ending || _phase == _Phase.done) return;
    final step = _step;
    final reached = switch (step.goal) {
      GuideGoal.tap => false,
      GuideGoal.window => _phase == _Phase.waiting && widget.navigator.canPop(),
      GuideGoal.state => step.reached!(_c),
    };
    if (reached) _finishStep();
  }

  void _finishStep() {
    _burstAt = _spot;
    setState(() => _phase = _Phase.done);
    _slide(_spot, dim: 0);
    if (!MediaQuery.disableAnimationsOf(context)) _burst.forward(from: 0);
    _c.markGuideStepDone(_step.id);
  }

  void _next() {
    if (_phase == _Phase.done || _step.already != null) {
      _c.markGuideStepDone(_step.id);
    }
    if (_index == widget.ids.length - 1) {
      _end(true);
      return;
    }
    _index++;
    _enter();
  }

  void _end(bool finished) {
    if (_ending) return;
    _ending = true;
    widget.navigator.popUntil((route) => route.isFirst);
    _c.closeKaraokeOverlay();
    widget.onEnd(finished);
  }

  @override
  Widget build(BuildContext context) {
    final p = _c.palette;
    final step = _step;
    final still = MediaQuery.disableAnimationsOf(context);
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _TourShield(
            // Không có chỗ để chiếu thì cả app vẫn bấm được.
            hole: _phase == _Phase.asking ? _spot : null,
            onBlocked: () {
              if (!still) _nudge.forward(from: 0);
            },
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _move,
                builder: (_, _) => CustomPaint(
                  painter: _ScrimPainter(
                    spot: _shownSpot,
                    dim: _dim,
                    canvasColor: p.canvas,
                    accent: p.accent,
                  ),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: CustomPaint(
              painter: _BurstPainter(
                animation: _burst,
                from: _burstAt,
                accent: p.accent,
                ink: p.textPrimary,
              ),
            ),
          ),
          CustomSingleChildLayout(
            delegate: _CardLayout(
              card: _card,
              animation: _eased,
              spot: _spot,
              step: step.spot,
              aside: _phase != _Phase.asking && step.goal != GuideGoal.tap,
              phone: _phone,
              safe: MediaQuery.paddingOf(context),
            ),
            child: AnimatedBuilder(
              animation: _nudge,
              builder: (_, child) => Transform.translate(
                offset: Offset(
                  math.sin(_nudge.value * math.pi * 3) * 7 * (1 - _nudge.value),
                  0,
                ),
                child: child,
              ),
              child: _buildCard(p, step),
            ),
          ),
        ],
      ),
    );
  }

  Widget _nextButton(SpyPalette p, bool last) => SpyPillButton(
    palette: p,
    primary: true,
    height: 46,
    label: last ? tr('Hoàn tất', 'Finish') : tr('Tiếp', 'Next'),
    onTap: _next,
  );

  Widget _buildCard(SpyPalette p, GuideStep step) {
    final done = _phase == _Phase.done;
    final missing = _phase == _Phase.asking && _spot == null;
    final canGoOn = done || missing || step.already != null;
    final last = _index == widget.ids.length - 1;
    // Cửa sổ vừa mở chiếm gần hết điện thoại, thẻ chỉ còn một hàng.
    // Cửa sổ app hẹp thì thẻ thu gọn để không đè lên hộp thoại vừa mở.
    final narrow = MediaQuery.sizeOf(context).width < 1240;
    final slim = narrow && done && widget.navigator.canPop();
    final buttonOnly = slim && !_phone;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        width: _phone
            ? double.infinity
            : slim
            ? 160
            : 348,
        padding: buttonOnly
            ? const EdgeInsets.all(8)
            : EdgeInsets.fromLTRB(
                20,
                slim ? 10 : 14,
                slim ? 12 : 20,
                slim ? 10 : 18,
              ),
        decoration: BoxDecoration(
          color: p.dialogSurface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: p.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isLight ? 0.16 : 0.5),
              blurRadius: 40,
              offset: const Offset(0, 16),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!slim) ...[
                Row(
                  children: [
                    GuideProgress(
                      palette: p,
                      done: done ? _index + 1 : _index,
                      total: widget.ids.length,
                      current: _index,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(10, 0),
                      child: IconButton(
                        tooltip: tr('Thoát hướng dẫn', 'Leave the guide'),
                        onPressed: () => _end(false),
                        color: p.textSecondary,
                        iconSize: 20,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(step.title, style: spyDisplayStyle(p, size: 27)),
                const SizedBox(height: 7),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    done
                        ? step.result
                        : missing
                        ? step.missing
                        : step.body,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: p.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (buttonOnly)
                _nextButton(p, last)
              else
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        done
                            ? tr('Xong.', 'Done.')
                            : missing
                            ? ''
                            : step.already ?? step.action,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (canGoOn)
                      _nextButton(p, last)
                    else
                      TextButton(
                        onPressed: _next,
                        style: TextButton.styleFrom(
                          foregroundColor: p.textSecondary,
                          minimumSize: const Size(44, 46),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: Text(
                          tr('Bỏ qua', 'Skip'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dãy ô vuông đếm bước, giống hạt pixel của app.
class GuideProgress extends StatelessWidget {
  const GuideProgress({
    super.key,
    required this.palette,
    required this.done,
    required this.total,
    this.current,
  });

  final SpyPalette palette;
  final int done;
  final int total;
  final int? current;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Xong $done trong $total bước', '$done of $total steps done'),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < total; i++)
          Container(
            width: 10,
            height: 10,
            margin: EdgeInsets.only(left: i == 0 ? 0 : 5),
            color: i < done
                ? palette.accent
                : i == current
                ? palette.textPrimary
                : palette.borderStrong,
          ),
      ],
    ),
  );
}

/// Chặn mọi lượt bấm ngoài [hole]. [hole] null thì không chặn gì.
class _TourShield extends SingleChildRenderObjectWidget {
  const _TourShield({
    required this.hole,
    required this.onBlocked,
    required super.child,
  });

  final Rect? hole;
  final VoidCallback onBlocked;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTourShield(hole, onBlocked);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderTourShield renderObject,
  ) => renderObject
    ..hole = hole
    ..onBlocked = onBlocked;
}

class _RenderTourShield extends RenderProxyBox {
  _RenderTourShield(this.hole, this.onBlocked);

  Rect? hole;
  VoidCallback onBlocked;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final open = hole;
    if (open == null || open.contains(position)) return false;
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  @override
  void handleEvent(PointerEvent event, covariant BoxHitTestEntry entry) {
    if (event is PointerDownEvent) onBlocked();
  }
}

/// Nhớ thẻ đang ở đâu để lần sau trượt đi từ đó.
class _CardSpot {
  Rect rect = Rect.zero;
  Offset? from;

  void start() => from = rect == Rect.zero ? null : rect.topLeft;
}

class _CardLayout extends SingleChildLayoutDelegate {
  _CardLayout({
    required this.card,
    required this.animation,
    required this.spot,
    required this.step,
    required this.aside,
    required this.phone,
    required this.safe,
  }) : super(relayout: animation);

  final _CardSpot card;
  final Animation<double> animation;
  final Rect? spot;
  final TourSpot step;

  /// Bước đã mở một trang hoặc cửa sổ: thẻ lui về góc để không che.
  final bool aside;
  final bool phone;
  final EdgeInsets safe;

  static const double _edge = 16;
  static const double _playerSpace = 108;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: constraints.maxWidth - (phone ? 24 : _edge * 2),
        maxHeight: constraints.maxHeight - safe.vertical - _edge * 2,
      );

  Offset _target(Size size, Size box) {
    Offset at(double left, double top) => Offset(
      left.clamp(_edge, math.max(_edge, size.width - box.width - _edge)),
      top.clamp(
        safe.top + _edge,
        math.max(
          safe.top + _edge,
          size.height - safe.bottom - box.height - _edge,
        ),
      ),
    );
    final s = spot;
    if (phone) {
      const left = 12.0;
      final low = size.height - safe.bottom - box.height - _edge;
      if (aside) return Offset(left, low);
      if (s == null) return Offset(left, low - 160);
      return Offset(
        left,
        s.center.dy > size.height / 2
            ? at(0, s.top - box.height - 20).dy
            : at(0, s.bottom + 20).dy,
      );
    }
    if (aside) {
      // Hàng chờ trượt ra ở mép phải nên thẻ đứng bên trái.
      final left = step == TourSpot.queue ? 136.0 : size.width;
      return at(left, size.height - box.height - _playerSpace);
    }
    if (s == null) return Alignment.center.alongOffset(size - box as Offset);
    if (step == TourSpot.wave) return at(136, s.bottom - 30);
    // Mục ở menu trái: thẻ nằm bên phải, ngang tầm mắt với nó.
    if (s.left < 60 || (s.right < size.width * 0.4 && s.height > 40)) {
      if (s.bottom < size.height - _playerSpace || s.left < 60) {
        return at(s.right + 28, s.center.dy - 60);
      }
    }
    if (s.top > size.height / 2) {
      return at(s.center.dx - box.width / 2, s.top - box.height - 32);
    }
    return at(s.left, s.bottom + 26);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final target = _target(size, childSize);
    final shown = Offset.lerp(card.from ?? target, target, animation.value)!;
    card.rect = shown & childSize;
    return shown;
  }

  @override
  bool shouldRelayout(covariant _CardLayout old) =>
      old.spot != spot ||
      old.aside != aside ||
      old.step != step ||
      old.phone != phone ||
      old.safe != safe;
}

/// Phần còn lại chìm vào màu nền; quanh chỗ sáng nó tan dần thành hạt pixel.
class _ScrimPainter extends CustomPainter {
  const _ScrimPainter({
    required this.spot,
    required this.dim,
    required this.canvasColor,
    required this.accent,
  });

  final Rect? spot;
  final double dim;
  final Color canvasColor;
  final Color accent;

  static const double _cell = 6;
  static const double _band = 66;
  static const double _strength = 0.82;
  static const int _levels = 6;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = spot;
    if (rect == null || dim <= 0.01) return;
    final radius = math.min(30.0, rect.shortestSide / 2);
    final hole = RRect.fromRectAndRadius(rect, Radius.circular(radius));

    double snap(double v) => (v / _cell).floorToDouble() * _cell;
    final area = Rect.fromLTRB(
      snap(math.max(0, rect.left - _band)),
      snap(math.max(0, rect.top - _band)),
      snap(math.min(size.width + _cell, rect.right + _band + _cell)),
      snap(math.min(size.height + _cell, rect.bottom + _band + _cell)),
    );
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRect(area),
      Paint()..color = canvasColor.withValues(alpha: _strength * dim),
    );

    // Mỗi mức đậm nhạt một lệnh vẽ.
    final groups = List.generate(_levels, (_) => <Offset>[]);
    final inner = rect.deflate(radius);
    for (var y = area.top + _cell / 2; y < area.bottom; y += _cell) {
      for (var x = area.left + _cell / 2; x < area.right; x += _cell) {
        final dx = math.max(0.0, math.max(inner.left - x, x - inner.right));
        final dy = math.max(0.0, math.max(inner.top - y, y - inner.bottom));
        final away = math.sqrt(dx * dx + dy * dy) - radius;
        if (away < 0) continue;
        final depth = math.min(1.0, away / _band);
        if (depth < 0.97 && _noise(x, y) > depth * 1.5 + 0.25) continue;
        groups[math.min(_levels - 1, (depth * _levels).floor())].add(
          Offset(x, y),
        );
      }
    }
    for (final (level, points) in groups.indexed) {
      if (points.isEmpty) continue;
      final depth = (level + 1) / _levels;
      canvas.drawPoints(
        PointMode.points,
        points,
        Paint()
          ..strokeWidth = depth == 1 ? _cell : _cell * (0.35 + 0.6 * depth)
          ..isAntiAlias = false
          ..color = canvasColor.withValues(
            alpha: (0.3 + (_strength - 0.3) * depth) * dim,
          ),
      );
    }

    final dots = <Offset>[];
    for (final metric in (Path()..addRRect(hole)).computeMetrics()) {
      final count = (metric.length / 12).round();
      for (var i = 0; i < count; i++) {
        dots.add(
          metric.getTangentForOffset(metric.length * i / count)!.position,
        );
      }
    }
    canvas.drawPoints(
      PointMode.points,
      dots,
      Paint()
        ..strokeWidth = 5
        ..color = accent.withValues(alpha: dim),
    );
  }

  @override
  bool shouldRepaint(covariant _ScrimPainter old) =>
      old.spot != spot ||
      old.dim != dim ||
      old.canvasColor != canvasColor ||
      old.accent != accent;
}

double _noise(double x, double y) {
  final v = math.sin(x * 127.1 + y * 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// Hạt pixel bắn ra từ chỗ vừa bấm đúng.
class _BurstPainter extends CustomPainter {
  _BurstPainter({
    required this.animation,
    required this.from,
    required this.accent,
    required this.ink,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Rect? from;
  final Color accent;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = from;
    final t = animation.value;
    if (rect == null || t <= 0 || t >= 1) return;
    final reachX = math.min(rect.width / 2, 60);
    final reachY = math.min(rect.height / 2, 60);
    for (var i = 0; i < 70; i++) {
      final n = i.toDouble();
      final angle = _noise(n, 1) * math.pi * 2;
      final speed = 60 + 190 * _noise(n, 2);
      final x = rect.center.dx + math.cos(angle) * (reachX + speed * t);
      final y =
          rect.center.dy +
          math.sin(angle) * (reachY + speed * t) -
          60 * t +
          130 * t * t;
      final side = (3 + 5 * _noise(n, 3)) * (1 - t * 0.5);
      canvas.drawRect(
        Rect.fromLTWH(
          (x / 6).roundToDouble() * 6,
          (y / 6).roundToDouble() * 6,
          side,
          side,
        ),
        Paint()..color = (i % 4 == 0 ? ink : accent).withValues(alpha: 1 - t),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BurstPainter old) =>
      old.from != from || old.accent != accent || old.ink != ink;
}
