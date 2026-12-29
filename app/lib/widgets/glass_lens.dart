import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Shader bẻ cong mép kính, chỉ nạp một lần cho cả app.
class _LensProgram {
  static ui.FragmentProgram? program;
  static Future<void>? _loading;

  static Future<void> load() =>
      _loading ??= ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag')
          .then((p) => program = p, onError: (Object _) => program = null);
}

/// Lọc phần nền phía sau một tấm kính lỏng.
///
/// Thanh mỏng thì mép kính bẻ cong hình phía sau bằng shader. Bảng lớn, hoặc máy
/// không chạy được shader, thì chỉ làm mờ. Cả hai đều làm tối nền để chữ trắng dễ đọc.
class GlassLens extends StatefulWidget {
  const GlassLens({super.key, required this.radius, required this.child});

  /// Cạnh ngắn không quá mức này thì coi là thanh mỏng.
  static const double thinSide = 120;

  final double radius;
  final Widget child;

  @override
  State<GlassLens> createState() => _GlassLensState();
}

class _GlassLensState extends State<GlassLens> {
  @override
  void initState() {
    super.initState();
    if (_LensProgram.program == null &&
        ui.ImageFilter.isShaderFilterSupported) {
      unawaited(
        _LensProgram.load().then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(widget.radius),
    child: _LensFilter(
      radius: widget.radius,
      scale: MediaQuery.devicePixelRatioOf(context),
      program: _LensProgram.program,
      backdropKey: BackdropGroup.of(context)?.backdropKey,
      child: widget.child,
    ),
  );
}

class _LensFilter extends SingleChildRenderObjectWidget {
  const _LensFilter({
    required this.radius,
    required this.scale,
    required this.program,
    required this.backdropKey,
    required super.child,
  });

  final double radius;
  final double scale;
  final ui.FragmentProgram? program;
  final BackdropKey? backdropKey;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLensFilter(this);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderLensFilter renderObject,
  ) => renderObject.config = this;
}

class _RenderLensFilter extends RenderProxyBox {
  _RenderLensFilter(this._config);

  _LensFilter _config;
  set config(_LensFilter value) {
    final old = _config;
    _config = value;
    if (old.radius != value.radius ||
        old.scale != value.scale ||
        old.program != value.program ||
        old.backdropKey != value.backdropKey) {
      markNeedsPaint();
    }
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final program = _config.program;
    final lens = program != null && size.shortestSide <= GlassLens.thinSide;
    final BackdropFilterLayer next;
    if (lens) {
      next = (layer is _LensLayer ? layer! as _LensLayer : _LensLayer(program))
        ..rect = offset & size
        ..radius = _config.radius
        ..scale = _config.scale;
    } else {
      next = layer is BackdropFilterLayer && layer is! _LensLayer
          ? layer! as BackdropFilterLayer
          : BackdropFilterLayer();
      next.filter = _blurFilter;
    }
    next.backdropKey = _config.backdropKey;
    context.pushLayer(next, super.paint, offset);
    layer = next;
  }
}

/// Giảm độ sáng và tăng độ rực giống phần cuối của shader.
final ui.ImageFilter _blurFilter = () {
  const dim = 0.56;
  const sat = 1.55;
  const r = 0.2126 * (1 - sat) * dim;
  const g = 0.7152 * (1 - sat) * dim;
  const b = 0.0722 * (1 - sat) * dim;
  const s = sat * dim;
  return ui.ImageFilter.compose(
    outer: const ColorFilter.matrix([
      r + s, g, b, 0, 0, //
      r, g + s, b, 0, 0,
      r, g, b + s, 0, 0,
      0, 0, 0, 1, 0,
    ]),
    inner: ui.ImageFilter.blur(
      sigmaX: 24,
      sigmaY: 24,
      tileMode: TileMode.mirror,
    ),
  );
}();

/// Lớp lọc tự tính vị trí thật trên màn hình mỗi khung hình, vì shader nhận cả
/// màn hình chứ không chỉ phần nằm sau tấm kính.
class _LensLayer extends BackdropFilterLayer {
  _LensLayer(ui.FragmentProgram program) : _shader = program.fragmentShader();

  static const double _dim = 0.6;

  final ui.FragmentShader _shader;
  Rect rect = Rect.zero;
  double radius = 0;
  double scale = 1;

  @override
  void updateSubtreeNeedsAddToScene() {
    // Tấm kính có thể trượt theo lớp cha mà bản thân không vẽ lại.
    markNeedsAddToScene();
    super.updateSubtreeNeedsAddToScene();
  }

  @override
  ui.ImageFilter? get filter {
    final toScreen = Matrix4.identity();
    final chain = <ContainerLayer>[];
    for (ContainerLayer? l = parent; l != null; l = l.parent) {
      chain.add(l);
    }
    for (var i = chain.length - 1; i >= 0; i--) {
      chain[i].applyTransform(i == 0 ? this : chain[i - 1], toScreen);
    }
    final box = MatrixUtils.transformRect(toScreen, rect);
    final zoom = rect.width > 0 ? box.width / rect.width : scale;
    _shader
      ..setFloat(2, box.left)
      ..setFloat(3, box.top)
      ..setFloat(4, box.width)
      ..setFloat(5, box.height)
      ..setFloat(6, radius * zoom)
      ..setFloat(7, zoom)
      ..setFloat(8, _dim);
    return ui.ImageFilter.shader(_shader);
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }
}
