import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Những chỗ trong app mà hướng dẫn có thể chiếu sáng.
enum TourSpot {
  play,
  wave,
  search,
  trackActions,
  karaoke,
  queue,
  library,
  albumActions,
  spyJam,
  rooms,
  appearance,
  remote,
}

/// Đánh dấu [child] là chỗ chiếu sáng của hướng dẫn, không đổi bố cục.
class TourTarget extends StatefulWidget {
  const TourTarget({super.key, required this.spot, required this.child});

  final TourSpot spot;
  final Widget child;

  static final Map<TourSpot, Set<_TourTargetState>> _mounted = {};

  /// Khung của [spot] trong cửa sổ, null khi chỗ đó không có trên màn hình.
  static Rect? rectOf(TourSpot spot) {
    for (final state in _mounted[spot] ?? const <_TourTargetState>{}) {
      final box = state.context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      if (box.size.isEmpty || !_onstage(state.context)) continue;
      return MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
    }
    return null;
  }

  /// Cuộn để thấy [spot] nếu nó nằm trong một danh sách.
  static void reveal(TourSpot spot) {
    for (final state in _mounted[spot] ?? const <_TourTargetState>{}) {
      if (_onstage(state.context)) {
        Scrollable.ensureVisible(
          state.context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    }
  }

  static bool _onstage(BuildContext context) {
    var visible = true;
    context.visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) visible = false;
      return visible;
    });
    return visible;
  }

  @override
  State<TourTarget> createState() => _TourTargetState();
}

class _TourTargetState extends State<TourTarget> {
  @override
  void initState() {
    super.initState();
    _add(widget.spot);
  }

  @override
  void didUpdateWidget(covariant TourTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spot == widget.spot) return;
    TourTarget._mounted[oldWidget.spot]?.remove(this);
    _add(widget.spot);
  }

  void _add(TourSpot spot) =>
      TourTarget._mounted.putIfAbsent(spot, () => {}).add(this);

  @override
  void dispose() {
    TourTarget._mounted[widget.spot]?.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
