import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Thời gian trượt hết màn hình khi đóng popup trên điện thoại.
const Duration kSlideOut = Duration(milliseconds: 280);

/// Điện thoại thật. Cửa sổ máy tính thu hẹp vẫn đóng bằng hiệu ứng hạt.
bool spyPopupSlides(BuildContext context) =>
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) &&
    MediaQuery.sizeOf(context).shortestSide < 600;

/// Route đóng bằng cách trượt xuống. Khi kéo, độ mở của route chạy theo ngón
/// tay nên lớp tối phía sau cũng nhạt dần theo.
mixin SpySlideRoute<T> on TransitionRoute<T> {
  bool get slides;

  bool _sliding = false;
  double? _closedFrom;
  double _startShift = 0;

  /// Từ lúc này popup chỉ trượt, không vẽ hạt nữa.
  bool get sliding => _sliding;

  /// Quãng đã trượt: 0 là đứng yên, 1 là ra khỏi màn hình.
  double get shift {
    if (!_sliding) return 0;
    final value = controller!.value;
    final from = _closedFrom;
    if (from == null) return 1 - value;
    if (from <= 0) return 1;
    final done = Curves.easeOutCubic.transform(
      (1 - value / from).clamp(0.0, 1.0),
    );
    return _startShift + (1 - _startShift) * done;
  }

  void _dragBy(double fraction) {
    if (_closedFrom != null) return;
    final next = (controller!.value - fraction).clamp(0.01, 1.0);
    _sliding = true;
    controller!.value = next;
  }

  void _settle() {
    if (_closedFrom != null || !_sliding) return;
    controller!.animateTo(
      1,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  bool didPop(T? result) {
    final value = controller!.value;
    // Đóng khi hạt còn đang kết thì để hạt tan ngược lại.
    if (slides && (_sliding || value == 1)) {
      _sliding = true;
      _startShift = 1 - value;
      _closedFrom = value;
    }
    return super.didPop(result);
  }
}

/// Kéo [child] xuống để đóng popup. Danh sách bên trong vẫn cuộn bình thường,
/// chỉ khi nó đang ở đầu lúc đặt ngón tay thì kéo xuống mới là đóng. Thanh
/// trượt, sắp xếp bài và các cử chỉ dọc khác bên trong luôn được ưu tiên.
class SpySwipeClose extends StatefulWidget {
  const SpySwipeClose({
    super.key,
    required this.route,
    required this.child,
    this.enabled = true,
  });

  final SpySlideRoute<dynamic> route;

  /// Tắt khi popup đang lưu hoặc gửi.
  final bool enabled;
  final Widget child;

  @override
  State<SpySwipeClose> createState() => _SpySwipeCloseState();
}

class _SpySwipeCloseState extends State<SpySwipeClose> {
  int? _pointer;
  VelocityTracker? _speed;
  bool _blocked = false;
  double _pulled = 0;

  /// Danh sách đang cuộn có ở đầu khi bắt đầu kéo không.
  bool? _listAtTop;

  void _down(PointerDownEvent event) {
    final blocked = _blocked;
    _blocked = false;
    if (_pointer != null ||
        blocked ||
        !widget.enabled ||
        !widget.route.isCurrent ||
        // Đang hiện ra thì chưa kéo được, kẻo popup nhảy một đoạn.
        !(widget.route.sliding || widget.route.animation!.isCompleted) ||
        event.kind != PointerDeviceKind.touch) {
      return;
    }
    _pointer = event.pointer;
    _speed = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
    _pulled = 0;
    _listAtTop = null;
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer == _pointer) {
      _speed!.addPosition(event.timeStamp, event.position);
    }
  }

  void _up(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    if (!widget.route.sliding) return;
    final pulled = _pulled;
    final speed = _speed!.getVelocity().pixelsPerSecond.dy;
    final height = MediaQuery.sizeOf(context).height;
    final far = pulled > math.min(140, height * 0.2) && speed > -300;
    if (event is PointerUpEvent &&
        widget.enabled &&
        widget.route.isCurrent &&
        pulled > 0 &&
        (far || speed > 700)) {
      Navigator.of(context).maybePop();
    }
    // Đã đóng thì lệnh này không làm gì, còn không thì popup về chỗ cũ.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.route._settle();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _pull(double dy) {
    if (_pointer == null) return;
    // Bàn phím đang mở thì cú kéo đầu chỉ cất bàn phím, tránh mất chữ đang gõ.
    if (_pulled == 0 && View.of(context).viewInsets.bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      _pointer = null;
      return;
    }
    final next = math.max(0.0, _pulled + dy);
    final height = MediaQuery.sizeOf(context).height;
    widget.route._dragBy((next - _pulled) / height);
    _pulled = next;
  }

  /// Nhận quãng kéo của danh sách, trả lại phần để danh sách tự cuộn.
  double _fromList(ScrollMetrics list, double dy) {
    if (_pointer == null || list.axisDirection != AxisDirection.down) return dy;
    _listAtTop ??= list.pixels <= list.minScrollExtent + 0.5;
    if (!_listAtTop!) return dy;
    if (dy > 0) {
      if (list.pixels > list.minScrollExtent + 0.5) return dy;
      _pull(dy);
      return 0;
    }
    if (_pulled <= 0) return dy;
    final back = math.max(dy, -_pulled);
    _pull(back);
    return dy - back;
  }

  @override
  Widget build(BuildContext context) => _SwipeScope(
    block: () => _blocked = true,
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        physics: _SwipePhysics(
          this,
          parent: ScrollConfiguration.of(context).getScrollPhysics(context),
        ),
      ),
      child: Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: RawGestureDetector(
          excludeFromSemantics: true,
          gestures: {
            _DownDrag: GestureRecognizerFactoryWithHandlers<_DownDrag>(
              () => _DownDrag(supportedDevices: {PointerDeviceKind.touch}),
              (drag) => drag
                ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
                ..onUpdate = (details) => _pull(details.delta.dy),
            ),
          },
          child: widget.child,
        ),
      ),
    ),
  );
}

/// Dịch cả popup theo [SpySlideRoute.shift]. [builder] nhận `true` khi popup
/// đang trượt, lúc đó không được mờ hay vẽ hạt nữa.
class SpySlideOut extends StatelessWidget {
  const SpySlideOut({super.key, required this.route, required this.builder});

  final SpySlideRoute<dynamic> route;
  final Widget Function(BuildContext context, bool sliding) builder;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return AnimatedBuilder(
      animation: route.animation!,
      builder: (context, _) => Transform.translate(
        offset: Offset(0, route.shift * height),
        child: builder(context, route.sliding),
      ),
    );
  }
}

/// Vùng cần kéo tự do, ví dụ khung cắt ảnh: kéo ở đây không đóng popup.
class SpyNoSwipe extends StatelessWidget {
  const SpyNoSwipe({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) =>
        context.getInheritedWidgetOfExactType<_SwipeScope>()?.block(),
    child: child,
  );
}

class _SwipeScope extends InheritedWidget {
  const _SwipeScope({required this.block, required super.child});

  final VoidCallback block;

  @override
  bool updateShouldNotify(_SwipeScope old) => false;
}

/// Chỉ nhận cú kéo đi xuống, kéo lên thì nhường cho nội dung.
class _DownDrag extends VerticalDragGestureRecognizer {
  _DownDrag({super.supportedDevices});

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved > computeHitSlop(pointerDeviceKind, gestureSettings);
}

class _SwipePhysics extends ScrollPhysics {
  const _SwipePhysics(this.swipe, {super.parent});

  final _SpySwipeCloseState swipe;

  @override
  _SwipePhysics applyTo(ScrollPhysics? ancestor) =>
      _SwipePhysics(swipe, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    final rest = swipe._fromList(position, offset);
    return rest == 0 ? 0 : super.applyPhysicsToUserOffset(position, rest);
  }

  /// Thả tay sau khi kéo popup thì danh sách đứng yên.
  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => swipe._pulled > 0 && !position.outOfRange
      ? null
      : super.createBallisticSimulation(position, velocity);
}
