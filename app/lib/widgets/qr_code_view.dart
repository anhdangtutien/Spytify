import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// Mã QR vẽ từ các ô do Rust tạo. Luôn đen trên nền trắng, có viền trắng ít nhất 4 ô
/// để máy quét đọc được ở mọi giao diện.
class QrCodeView extends StatelessWidget {
  const QrCodeView({
    super.key,
    required this.modulesPerSide,
    required this.modules,
    required this.semanticLabel,
    this.size = 240,
  });

  final int modulesPerSide;

  /// Các ô theo từng hàng, 1 là ô đen.
  final Uint8List modules;
  final String semanticLabel;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: semanticLabel,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: CustomPaint(
        size: Size.square(size),
        painter: _QrPainter(modulesPerSide, modules),
      ),
    ),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.modulesPerSide, this.modules);

  static const int _quietZone = 4;

  final int modulesPerSide;
  final Uint8List modules;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    // Ô tròn điểm ảnh để mọi ô đều bằng nhau, phần dư dồn vào viền trắng.
    final cell = (size.width / (modulesPerSide + _quietZone * 2))
        .floorToDouble();
    final start = ((size.width - cell * modulesPerSide) / 2).floorToDouble();
    // Tắt khử răng cưa để không lộ khe sáng giữa các ô cạnh nhau.
    final ink = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < modulesPerSide; y++) {
      for (var x = 0; x < modulesPerSide; x++) {
        if (modules[y * modulesPerSide + x] == 0) continue;
        canvas.drawRect(
          Rect.fromLTWH(start + x * cell, start + y * cell, cell, cell),
          ink,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) =>
      old.modulesPerSide != modulesPerSide || old.modules != modules;
}
