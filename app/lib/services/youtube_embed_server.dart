import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:spytify_ferrum/services/youtube_video_resolver.dart';

/// Loopback HTTP bridge serving YouTube playback at `http://localhost:<port>`.
///
/// Strategy:
/// 1. Prefer direct muxed MP4 stream resolved via [YoutubeVideoResolver] and
///    proxied through `/video?v=<id>` with HTTP `Range` support inside a native
///    HTML5 `<video>` tag. This completely avoids YouTube embed restrictions
///    ("Error 153" and "This video is unavailable on embedded players").
/// 2. If MP4 resolution fails or `<video>` errors, seamlessly fall back to
///    YouTube's IFrame Player API served from `http://localhost:<port>`.
class YoutubeEmbedServer {
  YoutubeEmbedServer._();

  static final YoutubeEmbedServer instance = YoutubeEmbedServer._();

  static final RegExp _videoIdRegex = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static void dispatchWebMessage(
    dynamic msg, {
    required void Function(int deltaSec) onSeekDelta,
    required void Function() onTogglePause,
    void Function()? onCloseOverlay,
    void Function()? onReady,
    void Function(int code)? onError,
  }) {
    Map<String, dynamic>? data;
    try {
      if (msg is String) {
        final decoded = jsonDecode(msg);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      } else if (msg is Map) {
        data = Map<String, dynamic>.from(msg);
      }
    } catch (_) {
      return;
    }
    if (data == null) return;
    switch (data['type']) {
      case 'seekDelta':
        final delta = (data['delta'] as num?)?.toInt();
        if (delta != null && delta != 0) onSeekDelta(delta);
        break;
      case 'togglePause':
        onTogglePause();
        break;
      case 'closeOverlay':
        onCloseOverlay?.call();
        break;
      case 'ready':
        onReady?.call();
        break;
      case 'error':
        final code = (data['code'] as num?)?.toInt() ?? -1;
        onError?.call(code);
        break;
    }
  }

  int? _port;
  Future<int>? _starting;
  final Map<String, ({String url, DateTime expiresAt})> _mp4Cache = {};
  final Map<String, String> _localFiles = {};
  final Map<String, String> _localFileTokens = {};
  late final String _key = _randomHex(16);

  static String _randomHex(int bytes) {
    final rng = Random.secure();
    final buf = StringBuffer();
    for (var i = 0; i < bytes; i++) {
      buf.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  static bool _constantTimeEq(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  bool _validSessionKey(HttpRequest req) {
    final supplied = req.uri.queryParameters['key'] ?? '';
    return supplied.isNotEmpty && _constantTimeEq(supplied, _key);
  }

  bool _sameOriginIfPresent(HttpRequest req) {
    final origin = req.headers.value('origin');
    if (origin == null || origin.isEmpty || origin == 'null') return true;
    final port = _port;
    if (port == null) return false;
    return origin == 'http://localhost:$port' ||
        origin == 'http://127.0.0.1:$port';
  }

  String _registerLocalFile(String filePath) {
    final existing = _localFileTokens[filePath];
    if (existing != null) return existing;
    final token = _randomHex(16);
    _localFiles[token] = filePath;
    _localFileTokens[filePath] = token;
    return token;
  }

  Future<String> localVideoEmbedUrl({
    required String filePath,
    int startSec = 0,
    bool muted = true,
    bool showControls = false,
  }) async {
    final port = await _ensureStarted();
    final token = _registerLocalFile(filePath);
    final safeStart = startSec.clamp(0, 86400);
    return Uri(
      scheme: 'http',
      host: 'localhost',
      port: port,
      path: '/local-embed',
      queryParameters: {
        'f': token,
        'key': _key,
        'start': '$safeStart',
        'muted': muted ? '1' : '0',
        'controls': showControls ? '1' : '0',
      },
    ).toString();
  }

  Future<int> _ensureStarted() async {
    if (_port != null) return _port!;
    final inflight = _starting;
    if (inflight != null) return inflight;

    final completer = Completer<int>();
    _starting = completer.future;
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _port = server.port;
      server.listen(_handleRequest, onError: (_) {});
      completer.complete(server.port);
      return server.port;
    } catch (e) {
      _starting = null;
      rethrow;
    }
  }

  Future<String> embedUrl({
    required String videoId,
    int startSec = 0,
    bool muted = true,
    bool showControls = false,
  }) async {
    final port = await _ensureStarted();
    final safeStart = startSec.clamp(0, 86400);
    return Uri(
      scheme: 'http',
      host: 'localhost',
      port: port,
      path: '/embed',
      queryParameters: {
        'v': videoId,
        'key': _key,
        'start': '$safeStart',
        'muted': muted ? '1' : '0',
        'controls': showControls ? '1' : '0',
      },
    ).toString();
  }

  Future<String?> _resolveCachedMp4(String videoId) async {
    final now = DateTime.now();
    final cached = _mp4Cache[videoId];
    if (cached != null && cached.expiresAt.isAfter(now)) {
      return cached.url;
    }
    try {
      final resolved = await YoutubeVideoResolver.resolveMp4DownloadUrl(
        videoId,
        maxHeight: 720,
      ).timeout(const Duration(seconds: 9));
      if (resolved != null && resolved.isNotEmpty) {
        _mp4Cache[videoId] = (
          url: resolved,
          expiresAt: now.add(const Duration(minutes: 20)),
        );
        return resolved;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      if (req.uri.path == '/local-video') {
        if (!_validSessionKey(req) || !_sameOriginIfPresent(req)) {
          req.response
            ..statusCode = HttpStatus.forbidden
            ..write('Forbidden');
          await req.response.close();
          return;
        }
        await _handleLocalVideo(req);
        return;
      }

      if (req.uri.path == '/local-embed') {
        if (!_validSessionKey(req)) {
          req.response
            ..statusCode = HttpStatus.forbidden
            ..write('Forbidden');
          await req.response.close();
          return;
        }
        final token = req.uri.queryParameters['f'] ?? '';
        final filePath = _localFiles[token];
        if (filePath == null || !File(filePath).existsSync()) {
          req.response
            ..statusCode = HttpStatus.notFound
            ..write('Local video not found');
          await req.response.close();
          return;
        }
        final start =
            (int.tryParse(req.uri.queryParameters['start'] ?? '0') ?? 0).clamp(
              0,
              86400,
            );
        final muted = req.uri.queryParameters['muted'] != '0';
        final showControls = req.uri.queryParameters['controls'] == '1';
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.html
          ..headers.set('Cache-Control', 'no-store')
          ..write(
            _buildLocalVideoHtml(
              token: token,
              startSec: start,
              muted: muted,
              showControls: showControls,
            ),
          );
        await req.response.close();
        return;
      }

      if (req.uri.path == '/video') {
        if (!_validSessionKey(req) || !_sameOriginIfPresent(req)) {
          req.response
            ..statusCode = HttpStatus.forbidden
            ..write('Forbidden');
          await req.response.close();
          return;
        }
        await _handleVideoProxy(req);
        return;
      }

      if (req.uri.path == '/embed') {
        if (!_validSessionKey(req)) {
          req.response
            ..statusCode = HttpStatus.forbidden
            ..write('Forbidden');
          await req.response.close();
          return;
        }
        final rawId = req.uri.queryParameters['v'] ?? '';
        final videoId = _videoIdRegex.hasMatch(rawId) ? rawId : '';
        final start =
            (int.tryParse(req.uri.queryParameters['start'] ?? '0') ?? 0).clamp(
              0,
              86400,
            );
        final muted = req.uri.queryParameters['muted'] != '0';
        final showControls = req.uri.queryParameters['controls'] == '1';
        if (videoId.isEmpty) {
          req.response
            ..statusCode = HttpStatus.badRequest
            ..write('Invalid video ID');
          await req.response.close();
          return;
        }
        final mp4Url = await _resolveCachedMp4(videoId);
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.html
          ..headers.set('Cache-Control', 'no-store')
          ..write(
            _buildHtml(
              videoId: videoId,
              startSec: start,
              muted: muted,
              showControls: showControls,
              hasDirectMp4: mp4Url != null,
            ),
          );
        await req.response.close();
        return;
      }

      req.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.text
        ..write('Spytify YouTube Bridge');
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  String _mimeTypeForLocalVideo(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.m4v')) return 'video/x-m4v';
    return 'video/mp4';
  }

  Future<void> _handleLocalVideo(HttpRequest req) async {
    final token = req.uri.queryParameters['f'] ?? '';
    final filePath = _localFiles[token];
    if (filePath == null) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    final file = File(filePath);
    if (!await file.exists()) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }

    final totalLength = await file.length();
    final contentType = _mimeTypeForLocalVideo(filePath);
    req.response.headers.set(HttpHeaders.contentTypeHeader, contentType);
    req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    req.response.headers.set('Cache-Control', 'no-store');

    final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
    int start = 0;
    int end = totalLength > 0 ? totalLength - 1 : 0;

    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final spec = rangeHeader
          .substring('bytes='.length)
          .split(',')
          .first
          .trim();
      final parts = spec.split('-');
      final startStr = parts.isNotEmpty ? parts[0].trim() : '';
      final endStr = parts.length > 1 ? parts[1].trim() : '';

      if (startStr.isEmpty && endStr.isNotEmpty) {
        final suffix = int.tryParse(endStr) ?? 0;
        start = (totalLength - suffix).clamp(0, totalLength);
      } else {
        start = (int.tryParse(startStr) ?? 0).clamp(0, totalLength);
        if (endStr.isNotEmpty) {
          end = (int.tryParse(endStr) ?? end).clamp(start, totalLength - 1);
        }
      }

      if (start >= totalLength) {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes */$totalLength',
        );
        await req.response.close();
        return;
      }

      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$totalLength',
      );
    } else {
      req.response.statusCode = HttpStatus.ok;
    }

    final chunkLength = totalLength == 0 ? 0 : (end - start + 1);
    req.response.headers.set(HttpHeaders.contentLengthHeader, '$chunkLength');

    try {
      if (req.method != 'HEAD' && chunkLength > 0) {
        await file.openRead(start, end + 1).pipe(req.response);
      } else {
        await req.response.close();
      }
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  String _buildLocalVideoHtml({
    required String token,
    required int startSec,
    bool muted = true,
    bool showControls = false,
  }) {
    final muteFlag = muted ? 1 : 0;
    final gestureDisplay = showControls ? 'none' : 'block';
    final videoMutedAttr = muted ? 'muted' : '';
    final videoControlsAttr = showControls ? 'controls' : '';
    final hideVideoControlsCss = showControls
        ? ''
        : '''
    #direct-video::-webkit-media-controls,
    #direct-video::-webkit-media-controls-enclosure,
    #direct-video::-webkit-media-controls-panel,
    #direct-video::-webkit-media-controls-overlay-play-button,
    #direct-video::-webkit-media-controls-start-playback-button {
      display: none !important;
      opacity: 0 !important;
      -webkit-appearance: none !important;
    }''';
    final tokenJson = jsonEncode(token);

    return '''<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body {
      width: 100%;
      height: 100%;
      overflow: hidden;
      background: #000;
      user-select: none;
      font-family: system-ui, -apple-system, sans-serif;
    }
    #direct-video {
      position: fixed;
      inset: 0;
      width: 100%;
      height: 100%;
      border: 0;
      background: #000;
      object-fit: cover;
    }
$hideVideoControlsCss
    #gesture-layer {
      position: fixed;
      inset: 0;
      z-index: 20;
      background: transparent;
      cursor: pointer;
      display: $gestureDisplay;
    }
    .seek-flash {
      position: fixed;
      top: 50%;
      transform: translateY(-50%) scale(0.92);
      z-index: 30;
      padding: 8px 14px;
      border-radius: 999px;
      background: rgba(10, 10, 14, 0.78);
      border: 1px solid rgba(255, 255, 255, 0.2);
      color: #fff;
      font-size: 13px;
      font-weight: 800;
      letter-spacing: 0.3px;
      pointer-events: none;
      opacity: 0;
      transition: opacity 0.16s ease, transform 0.16s ease;
    }
    .seek-flash.left { left: 16%; }
    .seek-flash.right { right: 16%; }
    .seek-flash.visible {
      opacity: 1;
      transform: translateY(-50%) scale(1);
    }
  </style>
</head>
<body>
  <video id="direct-video" autoplay playsinline disablepictureinpicture controlslist="nodownload noplaybackrate noremoteplayback" $videoMutedAttr $videoControlsAttr preload="auto"></video>
  <div id="gesture-layer" tabindex="0"></div>
  <div id="flash-left" class="seek-flash left">-5s</div>
  <div id="flash-right" class="seek-flash right">+5s</div>
  <script>
    const TOKEN = $tokenJson;
    const START_SEC = $startSec;
    const SHOULD_MUTE = $muteFlag === 1;
    let leftTimer = null;
    let rightTimer = null;

    function postToHost(payload) {
      try {
        if (window.chrome && window.chrome.webview) {
          window.chrome.webview.postMessage(JSON.stringify(payload));
        }
      } catch (_) {}
    }

    function flashSeek(delta) {
      const el = document.getElementById(delta < 0 ? 'flash-left' : 'flash-right');
      if (!el) return;
      el.classList.add('visible');
      if (delta < 0) {
        clearTimeout(leftTimer);
        leftTimer = setTimeout(() => el.classList.remove('visible'), 550);
      } else {
        clearTimeout(rightTimer);
        rightTimer = setTimeout(() => el.classList.remove('visible'), 550);
      }
    }

    window.__ferrumSync = function(shouldPlay, targetPos, allowSeek, rate = 1) {
      const v = document.getElementById('direct-video');
      if (!v) return;
      if (SHOULD_MUTE) {
        v.muted = true;
        v.volume = 0;
      }
      if (v.playbackRate !== rate) v.playbackRate = rate;
      if (shouldPlay) {
        if (v.paused) v.play().catch(() => {});
      } else {
        if (!v.paused) v.pause();
      }
      if (allowSeek && targetPos > 0 && isFinite(v.duration) && v.duration > 0) {
        if (Math.abs(v.currentTime - targetPos) > 1.25) {
          try { v.currentTime = targetPos; } catch (_) {}
        }
      }
    };

    const v = document.getElementById('direct-video');
    if (SHOULD_MUTE) {
      v.muted = true;
      v.volume = 0;
    }
    v.addEventListener('loadedmetadata', function() {
      if (START_SEC > 0 && isFinite(v.duration) && START_SEC < v.duration) {
        try { v.currentTime = START_SEC; } catch (_) {}
      }
    });
    v.addEventListener('loadeddata', function() {
      postToHost({ type: 'ready' });
      v.play().catch(() => {});
    });
    v.addEventListener('error', function() {
      postToHost({ type: 'error', code: -2 });
    });
    v.src = '/local-video?f=' + encodeURIComponent(TOKEN) + '&key=' + encodeURIComponent('$_key');

    const layer = document.getElementById('gesture-layer');
    layer.addEventListener('dblclick', function(e) {
      e.preventDefault();
      e.stopPropagation();
      const delta = e.clientX < (window.innerWidth / 2) ? -5 : 5;
      flashSeek(delta);
      postToHost({ type: 'seekDelta', delta: delta });
    });

    function handleKey(e) {
      if (e.key === 'ArrowLeft') {
        e.preventDefault();
        flashSeek(-5);
        postToHost({ type: 'seekDelta', delta: -5 });
      } else if (e.key === 'ArrowRight') {
        e.preventDefault();
        flashSeek(5);
        postToHost({ type: 'seekDelta', delta: 5 });
      } else if (e.code === 'Space' || e.key === ' ') {
        e.preventDefault();
        postToHost({ type: 'togglePause' });
      } else if (e.key === 'Escape') {
        e.preventDefault();
        postToHost({ type: 'closeOverlay' });
      }
    }

    layer.addEventListener('keydown', handleKey);
    window.addEventListener('keydown', handleKey);
  </script>
</body>
</html>''';
  }

  Future<void> _handleVideoProxy(HttpRequest req) async {
    final rawId = req.uri.queryParameters['v'] ?? '';
    if (!_videoIdRegex.hasMatch(rawId)) {
      req.response.statusCode = HttpStatus.badRequest;
      await req.response.close();
      return;
    }

    final mp4Url = await _resolveCachedMp4(rawId);
    if (mp4Url == null) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final upstreamUri = Uri.parse(mp4Url);
      final upstreamReq = await client.getUrl(upstreamUri);
      upstreamReq.headers.set('User-Agent', YoutubeVideoResolver.userAgent);
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      if (rangeHeader != null && rangeHeader.isNotEmpty) {
        upstreamReq.headers.set(HttpHeaders.rangeHeader, rangeHeader);
      }

      final upstreamRes = await upstreamReq.close().timeout(
        const Duration(seconds: 12),
      );
      req.response.statusCode = upstreamRes.statusCode;
      req.response.headers.set(
        HttpHeaders.contentTypeHeader,
        upstreamRes.headers.value(HttpHeaders.contentTypeHeader) ?? 'video/mp4',
      );
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

      final contentLen = upstreamRes.headers.value(
        HttpHeaders.contentLengthHeader,
      );
      if (contentLen != null) {
        req.response.headers.set(HttpHeaders.contentLengthHeader, contentLen);
      }
      final contentRange = upstreamRes.headers.value(
        HttpHeaders.contentRangeHeader,
      );
      if (contentRange != null) {
        req.response.headers.set(HttpHeaders.contentRangeHeader, contentRange);
      }

      await upstreamRes.pipe(req.response);
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
      } catch (_) {}
    } finally {
      client.close(force: false);
    }
  }

  String _buildHtml({
    required String videoId,
    required int startSec,
    bool muted = true,
    bool showControls = false,
    bool hasDirectMp4 = false,
  }) {
    final vidJson = jsonEncode(videoId);
    final muteFlag = muted ? 1 : 0;
    final controlsFlag = showControls ? 1 : 0;
    final disableKbFlag = showControls ? 0 : 1;
    final gestureDisplay = showControls ? 'none' : 'block';
    final preferDirect = hasDirectMp4 ? 'true' : 'false';
    final videoMutedAttr = muted ? 'muted' : '';
    final videoControlsAttr = showControls ? 'controls' : '';
    final hideVideoControlsCss = showControls
        ? ''
        : '''
    #direct-video::-webkit-media-controls,
    #direct-video::-webkit-media-controls-enclosure,
    #direct-video::-webkit-media-controls-panel,
    #direct-video::-webkit-media-controls-overlay-play-button,
    #direct-video::-webkit-media-controls-start-playback-button {
      display: none !important;
      opacity: 0 !important;
      -webkit-appearance: none !important;
    }''';
    final playerFrameCss = showControls
        ? 'top: 0; left: 0; width: 100%; height: 100%;'
        : 'top: -64px; left: 0; width: 100%; height: calc(100% + 128px); pointer-events: none;';

    return '''<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <meta name="referrer" content="strict-origin-when-cross-origin" />
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body {
      width: 100%;
      height: 100%;
      overflow: hidden;
      background: #000;
      user-select: none;
      font-family: system-ui, -apple-system, sans-serif;
    }
    #direct-video {
      position: fixed;
      inset: 0;
      width: 100%;
      height: 100%;
      border: 0;
      background: #000;
      object-fit: cover;
    }
$hideVideoControlsCss
    #player {
      position: fixed;
      $playerFrameCss
      border: 0;
      background: #000;
      display: none;
    }
    #gesture-layer {
      position: fixed;
      inset: 0;
      z-index: 20;
      background: transparent;
      cursor: pointer;
      display: $gestureDisplay;
    }
    #captions {
      position: fixed;
      left: 50%;
      bottom: 6%;
      transform: translateX(-50%);
      z-index: 15;
      max-width: 88%;
      padding: 0.2em 0.6em;
      border-radius: 0.4em;
      background: rgba(0, 0, 0, 0.72);
      color: #fff;
      font-size: clamp(14px, 3.2vw, 34px);
      font-weight: 600;
      line-height: 1.35;
      text-align: center;
      white-space: pre-line;
      pointer-events: none;
    }
    #captions:empty { display: none; }
    .seek-flash {
      position: fixed;
      top: 50%;
      transform: translateY(-50%) scale(0.92);
      z-index: 30;
      padding: 8px 14px;
      border-radius: 999px;
      background: rgba(10, 10, 14, 0.78);
      border: 1px solid rgba(255, 255, 255, 0.2);
      color: #fff;
      font-size: 13px;
      font-weight: 800;
      letter-spacing: 0.3px;
      pointer-events: none;
      opacity: 0;
      transition: opacity 0.16s ease, transform 0.16s ease;
    }
    .seek-flash.left { left: 16%; }
    .seek-flash.right { right: 16%; }
    .seek-flash.visible {
      opacity: 1;
      transform: translateY(-50%) scale(1);
    }
  </style>
</head>
<body>
  <video id="direct-video" autoplay playsinline disablepictureinpicture controlslist="nodownload noplaybackrate noremoteplayback" $videoMutedAttr $videoControlsAttr preload="auto"></video>
  <div id="player"></div>
  <div id="captions"></div>
  <div id="gesture-layer" tabindex="0"></div>
  <div id="flash-left" class="seek-flash left">-5s</div>
  <div id="flash-right" class="seek-flash right">+5s</div>
  <script>
    const VIDEO_ID = $vidJson;
    const START_SEC = $startSec;
    const PREFER_DIRECT = $preferDirect;
    const SHOULD_MUTE = $muteFlag === 1;
    let usingDirect = false;
    let player = null;
    let playerReady = false;
    let pendingSync = null;
    let lastSyncPlayState = null;
    let lastSyncRate = 1;
    let leftTimer = null;
    let rightTimer = null;
    let iframeStarted = false;

    function postToHost(payload) {
      try {
        if (window.chrome && window.chrome.webview) {
          window.chrome.webview.postMessage(JSON.stringify(payload));
        } else if (window.parent !== window) {
          // Radio chạy trong tab phòng thoại trên macOS và Linux.
          window.parent.postMessage(payload, '*');
        }
      } catch (_) {}
    }

    function flashSeek(delta) {
      const el = document.getElementById(delta < 0 ? 'flash-left' : 'flash-right');
      if (!el) return;
      el.classList.add('visible');
      if (delta < 0) {
        clearTimeout(leftTimer);
        leftTimer = setTimeout(() => el.classList.remove('visible'), 550);
      } else {
        clearTimeout(rightTimer);
        rightTimer = setTimeout(() => el.classList.remove('visible'), 550);
      }
    }

    // App tự hiện phụ đề, nên tắt phụ đề sẵn có của trình phát YouTube.
    function hidePlayerCaptions() {
      try { player.unloadModule('captions'); } catch (_) {}
    }

    let captionCues = [];

    function drawCaptions() {
      const v = document.getElementById('direct-video');
      let at = -1;
      if (usingDirect) {
        at = v ? v.currentTime : -1;
      } else if (player && playerReady) {
        try { at = Number(player.getCurrentTime() || 0); } catch (_) {}
      }
      const text = captionCues
        .filter((c) => at >= c.start && at < c.end)
        .map((c) => c.text)
        .join('\\n');
      const el = document.getElementById('captions');
      if (el.textContent !== text) el.textContent = text;
    }

    window.__ferrumSetCaptions = function(cues) {
      captionCues = cues || [];
      drawCaptions();
    };
    setInterval(drawCaptions, 150);

    window.__ferrumSync = function(shouldPlay, targetPos, allowSeek, rate = 1) {
      if (usingDirect) {
        const v = document.getElementById('direct-video');
        if (!v) return;
        if (SHOULD_MUTE) {
          v.muted = true;
          v.volume = 0;
        }
        if (v.playbackRate !== rate) v.playbackRate = rate;
        if (shouldPlay) {
          if (v.paused) v.play().catch(() => {});
        } else {
          if (!v.paused) v.pause();
        }
        if (allowSeek && targetPos >= 0 && isFinite(v.duration) && v.duration > 0) {
          if (Math.abs(v.currentTime - targetPos) > 1.25) {
            try { v.currentTime = targetPos; } catch (_) {}
          }
        }
        return;
      }

      if (!player || !playerReady) {
        pendingSync = { shouldPlay, targetPos, allowSeek, rate };
        return;
      }
      try {
        if (SHOULD_MUTE) {
          if (typeof player.mute === 'function') player.mute();
          if (typeof player.setVolume === 'function') player.setVolume(0);
        }
        // YouTube chỉ có vài mức tốc độ, phần lệch còn lại được bù khi tua.
        if (lastSyncRate !== rate && typeof player.setPlaybackRate === 'function') {
          player.setPlaybackRate(rate);
          lastSyncRate = rate;
        }
        const state = typeof player.getPlayerState === 'function' ? player.getPlayerState() : -1;
        if (shouldPlay) {
          if (lastSyncPlayState !== true || (state !== 1 && state !== 3 && state !== -1)) {
            if (state !== 1 && state !== 3 && typeof player.playVideo === 'function') {
              player.playVideo();
            }
            lastSyncPlayState = true;
          }
        } else {
          if (lastSyncPlayState !== false && state === 1 && typeof player.pauseVideo === 'function') {
            player.pauseVideo();
            lastSyncPlayState = false;
          }
        }
        if (allowSeek && targetPos >= 0 && typeof player.getCurrentTime === 'function' && typeof player.seekTo === 'function') {
          const cur = Number(player.getCurrentTime() || 0);
          if (Math.abs(cur - targetPos) > 1.25) {
            player.seekTo(targetPos, true);
          }
        }
      } catch (_) {}
    };

    window.__ferrumSeek = function(targetPos) {
      const pos = Math.max(0, Number(targetPos) || 0);
      if (usingDirect) {
        const v = document.getElementById('direct-video');
        if (v && isFinite(v.duration) && v.duration > 0) {
          try { v.currentTime = Math.min(pos, v.duration); } catch (_) {}
        }
        return;
      }
      if (player && playerReady && typeof player.seekTo === 'function') {
        try { player.seekTo(pos, true); } catch (_) {}
      }
    };

    setInterval(function() {
      if (usingDirect) {
        const v = document.getElementById('direct-video');
        if (!v || !isFinite(v.duration) || v.duration <= 0) return;
        postToHost({
          type: 'progress',
          position: Number(v.currentTime || 0),
          duration: Number(v.duration || 0),
          playing: !v.paused && !v.ended,
          muted: Boolean(v.muted || v.volume === 0),
        });
        return;
      }
      if (player && playerReady) {
        try {
          const cur = Number(player.getCurrentTime ? player.getCurrentTime() : 0) || 0;
          const dur = Number(player.getDuration ? player.getDuration() : 0) || 0;
          const st = player.getPlayerState ? player.getPlayerState() : -1;
          const muted = player.isMuted ? Boolean(player.isMuted()) : false;
          postToHost({
            type: 'progress',
            position: cur,
            duration: dur,
            playing: st === 1 || st === 3,
            muted: muted,
          });
        } catch (_) {}
      }
    }, 300);

    window.__ferrumSetAudio = function(volPct, muted) {
      const v = Math.max(0, Math.min(100, Number(volPct) || 0));
      const m = Boolean(muted);
      if (usingDirect) {
        const el = document.getElementById('direct-video');
        if (el) { el.muted = m; el.volume = m ? 0 : (v / 100); }
        return;
      }
      if (player && playerReady) {
        try {
          if (m) { if (player.mute) player.mute(); }
          else { if (player.unMute) player.unMute(); if (player.setVolume) player.setVolume(v); }
        } catch (_) {}
      }
    };

    window.addEventListener('message', function(e) {
      if (e.source === window.parent && window.parent !== window && e.data && e.data.type === 'audio') {
        window.__ferrumSetAudio(e.data.volume, e.data.muted);
      } else if (e.source === window.parent && window.parent !== window && e.data && e.data.type === 'sync') {
        window.__ferrumSync(e.data.playing, e.data.position, true);
      }
    });

    function loadIframeFallback() {
      if (iframeStarted) return;
      iframeStarted = true;
      usingDirect = false;
      const v = document.getElementById('direct-video');
      if (v) {
        try { v.pause(); v.removeAttribute('src'); } catch (_) {}
        v.style.display = 'none';
      }
      const p = document.getElementById('player');
      if (p) p.style.display = 'block';

      window.onYouTubeIframeAPIReady = function() {
        player = new YT.Player('player', {
          width: '100%',
          height: '100%',
          videoId: VIDEO_ID,
          playerVars: {
            autoplay: 1,
            mute: $muteFlag,
            controls: $controlsFlag,
            rel: 0,
            playsinline: 1,
            modestbranding: 1,
            iv_load_policy: 3,
            disablekb: $disableKbFlag,
            start: START_SEC,
            origin: window.location.origin
          },
          events: {
            onReady: function(e) {
              playerReady = true;
              try {
                if (SHOULD_MUTE) {
                  e.target.mute();
                  if (typeof e.target.setVolume === 'function') e.target.setVolume(0);
                }
                e.target.playVideo();
              } catch (_) {}
              hidePlayerCaptions();
              postToHost({ type: 'ready' });
              if (pendingSync) {
                const s = pendingSync;
                pendingSync = null;
                window.__ferrumSync(s.shouldPlay, s.targetPos, s.allowSeek, s.rate);
              }
            },
            onStateChange: function(e) {
              if (e && (e.data === 1 || e.data === 3)) {
                hidePlayerCaptions();
              } else if (e && e.data === 0) {
                postToHost({ type: 'ended' });
              }
            },
            onApiChange: function() {
              hidePlayerCaptions();
            },
            onError: function(e) {
              postToHost({ type: 'error', code: e && e.data != null ? e.data : -1 });
            }
          }
        });
        const mountedIframe = document.querySelector('iframe#player, #player iframe');
        if (mountedIframe) {
          mountedIframe.setAttribute('allow', 'autoplay; encrypted-media; fullscreen; picture-in-picture');
          mountedIframe.setAttribute('referrerpolicy', 'strict-origin-when-cross-origin');
        }
      };

      const tag = document.createElement('script');
      tag.src = 'https://www.youtube.com/iframe_api';
      document.head.appendChild(tag);
    }

    if (PREFER_DIRECT) {
      usingDirect = true;
      const v = document.getElementById('direct-video');
      if (SHOULD_MUTE) {
        v.muted = true;
        v.volume = 0;
      }
      v.addEventListener('loadedmetadata', function() {
        if (START_SEC > 0 && isFinite(v.duration) && START_SEC < v.duration) {
          try { v.currentTime = START_SEC; } catch (_) {}
        }
      });
      v.addEventListener('loadeddata', function() {
        postToHost({ type: 'ready' });
        v.play().catch(() => {});
      });
      v.addEventListener('ended', function() {
        postToHost({ type: 'ended' });
      });
      v.addEventListener('error', function() {
        loadIframeFallback();
      });
      v.src = '/video?v=' + encodeURIComponent(VIDEO_ID) + '&key=' + encodeURIComponent('$_key');
    } else {
      loadIframeFallback();
    }

    const layer = document.getElementById('gesture-layer');
    layer.addEventListener('dblclick', function(e) {
      e.preventDefault();
      e.stopPropagation();
      const delta = e.clientX < (window.innerWidth / 2) ? -5 : 5;
      flashSeek(delta);
      postToHost({ type: 'seekDelta', delta: delta });
    });

    function handleKey(e) {
      if (e.key === 'ArrowLeft') {
        e.preventDefault();
        flashSeek(-5);
        postToHost({ type: 'seekDelta', delta: -5 });
      } else if (e.key === 'ArrowRight') {
        e.preventDefault();
        flashSeek(5);
        postToHost({ type: 'seekDelta', delta: 5 });
      } else if (e.code === 'Space' || e.key === ' ') {
        e.preventDefault();
        postToHost({ type: 'togglePause' });
      } else if (e.key === 'Escape') {
        e.preventDefault();
        postToHost({ type: 'closeOverlay' });
      }
    }

    layer.addEventListener('keydown', handleKey);
    window.addEventListener('keydown', handleKey);
  </script>
</body>
</html>''';
  }
}
