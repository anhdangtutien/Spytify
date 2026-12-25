import 'package:material_ui/material_ui.dart' as material;
import 'package:spytify_ferrum/widgets/spy_icon_codes.dart';

export 'package:material_ui/material_ui.dart'
    hide AlertDialog, Dialog, Icon, showDialog;
export 'package:spytify_ferrum/widgets/spy_popup.dart'
    show AlertDialog, Dialog, showDialog;

/// Ba bộ icon người dùng chọn được trong phần Giao diện.
enum SpyIconSet {
  solid('Khối đặc', 'Solid'),
  glass('Hai lớp kính', 'Two-layer glass'),
  pixel('Hạt pixel', 'Pixel grains');

  const SpyIconSet(this.label, this.labelEn);

  final String label;
  final String labelEn;

  static SpyIconSet fromName(Object? name) =>
      values.where((set) => set.name == name).firstOrNull ?? solid;
}

/// Bộ icon áp dụng cho mọi [Icon] bên dưới.
class SpyIconTheme extends material.InheritedWidget {
  const SpyIconTheme({super.key, required this.set, required super.child});

  final SpyIconSet set;

  static SpyIconSet of(material.BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SpyIconTheme>()?.set ??
      SpyIconSet.solid;

  @override
  bool updateShouldNotify(SpyIconTheme old) => old.set != set;
}

/// Thay cho Icon của Material trong toàn app: cùng cách dùng, nhưng hình lấy từ
/// bộ icon đang chọn. Icon chưa có trong bộ thì vẽ bằng Material Icons.
class Icon extends material.Icon {
  const Icon(
    super.icon, {
    super.key,
    super.size,
    super.color,
    super.shadows,
    super.semanticLabel,
  });

  static const double _pixelGrid = 12;

  @override
  material.Widget build(material.BuildContext context) {
    final data = icon;
    if (data == null ||
        data.fontFamily != 'MaterialIcons' ||
        !kSpyIconCodes.contains(data.codePoint)) {
      return super.build(context);
    }
    final theme = material.IconTheme.of(context);
    final side = size ?? theme.size ?? 24;
    final base = color ?? theme.color ?? const material.Color(0xFFFFFFFF);
    final tint = base.withValues(alpha: base.a * (theme.opacity ?? 1));

    material.Widget layer(String family, material.Color color) =>
        material.RichText(
          textDirection: material.TextDirection.ltr,
          overflow: material.TextOverflow.visible,
          text: material.TextSpan(
            text: String.fromCharCode(data.codePoint),
            style: material.TextStyle(
              inherit: false,
              fontFamily: family,
              fontSize: side,
              height: 1,
              color: color,
              shadows: shadows ?? theme.shadows,
            ),
          ),
        );

    final glyph = switch (SpyIconTheme.of(context)) {
      SpyIconSet.solid => layer('SpyIconsSolid', tint),
      SpyIconSet.pixel => material.Transform.scale(
        scale: _pixelScale(
          side,
          material.MediaQuery.devicePixelRatioOf(context),
        ),
        child: layer('SpyIconsPixel', tint),
      ),
      SpyIconSet.glass => material.Stack(
        children: [
          if (kSpyIconFills.contains(data.codePoint))
            layer('SpyIconsGlassFill', tint.withValues(alpha: tint.a * 0.32)),
          layer('SpyIconsGlass', tint),
        ],
      ),
    };
    return material.Semantics(
      label: semanticLabel,
      child: material.ExcludeSemantics(
        child: material.SizedBox.square(
          dimension: side,
          child: material.Center(child: glyph),
        ),
      ),
    );
  }

  /// Làm tròn để mỗi hạt chiếm số điểm ảnh nguyên, nếu lệch không quá 20%.
  static double _pixelScale(double side, double pixelRatio) {
    final cell = side * pixelRatio / _pixelGrid;
    final scale = cell.round() / cell;
    return (scale - 1).abs() <= 0.2 ? scale : 1;
  }
}
