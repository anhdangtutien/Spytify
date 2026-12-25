import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/services/media_decode_cache.dart';

/// Measures baked-in dark bars around square cover art and returns a zoom
/// factor so the artwork can be cropped tightly, mirroring the official
/// `applyCoverAutoZoom` behaviour without browser CORS restrictions.
class SpyCoverAutoZoom {
  static const int _size = 64;
  static const double _cacheLimit = 512;
  static final Map<String, double> _cache = {};
  static final Map<String, Future<double>> _inflight = {};

  static Future<double> scaleFor({String? assetPath, String? url}) async {
    final key = (url != null && url.isNotEmpty) ? url : assetPath;
    if (key == null || key.isEmpty) return 1;
    final cached = _cache[key];
    if (cached != null) return cached;
    final running = _inflight[key];
    if (running != null) return running;
    final future = _measure(assetPath: assetPath, url: url)
        .then((value) {
          _cache[key] = value;
          _inflight.remove(key);
          if (_cache.length > _cacheLimit) {
            _cache.remove(_cache.keys.first);
          }
          return value;
        })
        .catchError((Object _) {
          _cache[key] = 1;
          _inflight.remove(key);
          return 1.0;
        });
    _inflight[key] = future;
    return future;
  }

  static Future<Uint8List?> _bytesFor({String? assetPath, String? url}) async {
    if (url != null &&
        (url.startsWith('http://') || url.startsWith('https://'))) {
      try {
        final request = await MediaDecodeCache.sharedHttpClient.getUrl(
          Uri.parse(url),
        );
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          return null;
        }
        return await consolidateHttpClientResponseBytes(response);
      } catch (_) {
        return null;
      }
    }
    if (assetPath != null && assetPath.isNotEmpty) {
      final data = await rootBundle.load(assetPath);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    return null;
  }

  static double _fallbackForRatio(double ratio) {
    if (ratio >= 1.22 && ratio <= 1.45) return 1.38;
    if (ratio > 1.45 || ratio < 0.82) return 1.08;
    return 1.0;
  }

  static double? _detectBars(Uint8List rgba) {
    const size = _size;
    const sampleStart = 12; // floor(size * 0.2)
    const sampleEnd = 52; // ceil(size * 0.8)
    const sampleCount = sampleEnd - sampleStart;
    const maxScan = 15; // floor(size * 0.24)

    bool isUniformBar(bool horizontal, int lineIdx) {
      var minR = 255, minG = 255, minB = 255;
      var maxR = 0, maxG = 0, maxB = 0;
      var sumLum = 0.0;
      for (var i = sampleStart; i < sampleEnd; i++) {
        final x = horizontal ? i : lineIdx;
        final y = horizontal ? lineIdx : i;
        final off = (y * size + x) * 4;
        if (off + 3 >= rgba.length) return false;
        final a = rgba[off + 3];
        if (a < 220) return false;
        final r = rgba[off];
        final g = rgba[off + 1];
        final b = rgba[off + 2];
        if (r < minR) minR = r;
        if (g < minG) minG = g;
        if (b < minB) minB = b;
        if (r > maxR) maxR = r;
        if (g > maxG) maxG = g;
        if (b > maxB) maxB = b;
        sumLum += 0.299 * r + 0.587 * g + 0.114 * b;
      }
      final maxSpread = [
        maxR - minR,
        maxG - minG,
        maxB - minB,
      ].reduce((a, b) => a > b ? a : b);
      final meanLum = sumLum / sampleCount;
      return maxSpread <= 18 && meanLum < 78;
    }

    var topBars = 0;
    while (topBars < maxScan && isUniformBar(true, topBars)) {
      topBars++;
    }
    var bottomBars = 0;
    while (bottomBars < maxScan && isUniformBar(true, size - 1 - bottomBars)) {
      bottomBars++;
    }
    var leftBars = 0;
    while (leftBars < maxScan && isUniformBar(false, leftBars)) {
      leftBars++;
    }
    var rightBars = 0;
    while (rightBars < maxScan && isUniformBar(false, size - 1 - rightBars)) {
      rightBars++;
    }
    final inset =
        [
          topBars,
          bottomBars,
          leftBars,
          rightBars,
        ].reduce((a, b) => a > b ? a : b) /
        size;
    if (inset < 0.035 || inset >= 0.4) return null;
    final scale = (1 / (1 - 2 * inset) + 0.02).clamp(1.0, 1.55).toDouble();
    return scale;
  }

  static Future<double> _measure({String? assetPath, String? url}) async {
    final bytes = await _bytesFor(assetPath: assetPath, url: url);
    if (bytes == null) return 1;
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 256,
      allowUpscaling: false,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final w = image.width;
    final h = image.height;
    if (w <= 0 || h <= 0) {
      image.dispose();
      codec.dispose();
      return 1;
    }
    final ratio = w / h;
    final fallback = _fallbackForRatio(ratio);
    if (ratio < 0.85 || ratio > 1.2) {
      image.dispose();
      codec.dispose();
      return fallback;
    }
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Rect.fromLTWH(0, 0, _size.toDouble(), _size.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final small = await picture.toImage(_size, _size);
      final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
      final detected = data == null
          ? null
          : _detectBars(data.buffer.asUint8List());
      small.dispose();
      picture.dispose();
      return detected ?? fallback;
    } finally {
      image.dispose();
      codec.dispose();
    }
  }
}

/// Cover artwork widget that automatically trims baked dark borders by
/// applying the measured zoom transform.
class SpyCoverImage extends StatefulWidget {
  const SpyCoverImage({
    super.key,
    this.assetPath,
    this.url,
    this.filePath,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fallback,
  });

  final String? assetPath;
  final String? url;
  final String? filePath;
  final BoxFit fit;
  final Alignment alignment;
  final Widget? fallback;

  @override
  State<SpyCoverImage> createState() => _SpyCoverImageState();
}

class _SpyCoverImageState extends State<SpyCoverImage> {
  double _scale = 1;

  void _onFileResolved() {
    if (mounted) setState(() {});
  }

  bool _fileExists(String path) {
    return MediaDecodeCache.fileExistsCached(
          path,
          onResolved: _onFileResolved,
        ) ??
        false;
  }

  String? get _key {
    final file = widget.filePath;
    if (file != null && file.isNotEmpty && _fileExists(file)) {
      return file;
    }
    final url = widget.url;
    if (url != null && url.isNotEmpty) return url;
    return widget.assetPath;
  }

  bool _isLocalFileUrl(String? value) {
    if (value == null || value.isEmpty) return false;
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return false;
    }
    return _fileExists(value);
  }

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant SpyCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    String? oldKey;
    if (oldWidget.filePath != null &&
        oldWidget.filePath!.isNotEmpty &&
        _fileExists(oldWidget.filePath!)) {
      oldKey = oldWidget.filePath;
    } else if (oldWidget.url != null && oldWidget.url!.isNotEmpty) {
      oldKey = oldWidget.url;
    } else {
      oldKey = oldWidget.assetPath;
    }
    if (oldKey != _key) {
      _scale = 1;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final key = _key;
    if (key == null || key.isEmpty) return;
    if (widget.filePath != null &&
        widget.filePath!.isNotEmpty &&
        _fileExists(widget.filePath!)) {
      if (_scale != 1) setState(() => _scale = 1);
      return;
    }
    if (_isLocalFileUrl(widget.url)) {
      if (_scale != 1) setState(() => _scale = 1);
      return;
    }
    final scale = await SpyCoverAutoZoom.scaleFor(
      assetPath: widget.assetPath,
      url: widget.url,
    );
    if (!mounted || key != _key) return;
    if ((scale - _scale).abs() > 0.001) {
      setState(() => _scale = scale);
    }
  }

  /// Bìa trên mạng có thể tới 3000 px; giải mã nguyên cỡ tốn vài chục MB mỗi ảnh.
  static ImageProvider _sized(ImageProvider source) => ResizeImage(
    source,
    width: 720,
    height: 720,
    policy: ResizeImagePolicy.fit,
  );

  @override
  Widget build(BuildContext context) {
    final fallback = widget.fallback ?? const SizedBox.shrink();
    final url = widget.url;
    final filePath = widget.filePath;
    final hasFile =
        filePath != null && filePath.isNotEmpty && _fileExists(filePath);
    final hasUrl =
        url != null &&
        (url.startsWith('http://') || url.startsWith('https://'));
    final hasLocalUrl = !hasFile && _isLocalFileUrl(url);
    Widget? image;
    if (hasFile) {
      image = Image(
        image: _sized(FileImage(File(filePath))),
        fit: widget.fit,
        alignment: widget.alignment,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (hasLocalUrl) {
      image = Image(
        image: _sized(FileImage(File(url!))),
        fit: widget.fit,
        alignment: widget.alignment,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (hasUrl) {
      image = Image(
        image: _sized(NetworkImage(url)),
        fit: widget.fit,
        alignment: widget.alignment,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (widget.assetPath != null && widget.assetPath!.isNotEmpty) {
      image = Image(
        image: _sized(AssetImage(widget.assetPath!)),
        fit: widget.fit,
        alignment: widget.alignment,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    if (image == null) return fallback;
    final scaled = _scale == 1
        ? image
        : Transform.scale(
            scale: _scale,
            alignment: Alignment.center,
            child: image,
          );
    return ClipRect(child: scaled);
  }
}
