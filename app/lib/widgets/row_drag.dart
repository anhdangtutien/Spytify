import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Kéo cả dòng để đổi thứ tự.
///
/// Ngón tay phải giữ một lúc, vì vuốt ngay là cuộn danh sách. Chuột thì kéo là
/// ăn luôn: `ReorderableDelayedDragStartListener` của Flutter bỏ cú kéo khi
/// chuột nhích quá 1 điểm ảnh lúc đang giữ, nên bằng chuột gần như không kéo
/// được.
class SpyRowDragListener extends ReorderableDragStartListener {
  const SpyRowDragListener({
    super.key,
    required super.child,
    required super.index,
    super.enabled,
  });

  @override
  MultiDragGestureRecognizer createRecognizer() =>
      _RowDragRecognizer(debugOwner: this);
}

class _RowDragRecognizer extends MultiDragGestureRecognizer {
  _RowDragRecognizer({super.debugOwner});

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _RowDragState(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'row drag';
}

class _RowDragState extends MultiDragPointerState {
  _RowDragState(super.initialPosition, super.kind, super.gestureSettings) {
    _hold = Timer(kLongPressTimeout, _begin);
  }

  /// Chuột phải đi quá chừng này mới tính là kéo, để bấm hơi rung tay vẫn là bấm.
  static const double _mouseSlop = 6;

  Timer? _hold;
  GestureMultiDragStartCallback? _starter;

  void _begin() {
    _hold?.cancel();
    _hold = null;
    final starter = _starter;
    _starter = null;
    if (starter != null) {
      starter(initialPosition);
    } else {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    if (_hold == null) {
      starter(initialPosition);
    } else {
      _starter = starter;
    }
  }

  @override
  void checkForResolutionAfterMove() {
    if (_hold == null) return;
    final moved = pendingDelta!.distance;
    if (kind == PointerDeviceKind.mouse) {
      if (moved > _mouseSlop) _begin();
    } else if (moved > computeHitSlop(kind, gestureSettings)) {
      _hold?.cancel();
      _hold = null;
      resolve(GestureDisposition.rejected);
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    _hold = null;
    super.dispose();
  }
}
