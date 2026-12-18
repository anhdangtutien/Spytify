import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
    bool captions = false,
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
        'start': '$safeStart',
        'muted': muted ? '1' : '0',
        'controls': showControls ? '1' : '0',
        'cc': captions ? '1' : '0',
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
      ).timeout(const Duration(seconds: 6));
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
      if (req.uri.path == '/video') {
        await _handleVideoProxy(req);
        return;
      }

      if (req.uri.path == '/embed') {
        final rawId = req.uri.queryParameters['v'] ?? '';
        final videoId = _videoIdRegex.hasMatch(rawId) ? rawId : '';
        final start =
            (int.tryParse(req.uri.queryParameters['start'] ?? '0') ?? 0)
                .clamp(0, 86400);
        final muted = req.uri.queryParameters['muted'] != '0';
        final showControls = req.uri.queryParameters['controls'] == '1';
        final captions = req.uri.queryParameters['cc'] == '1';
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
              captions: captions,
              hasDirectMp4: mp4Url != null,
            ),
          );
        await req.response.close();
        return;
      }

      req.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.text
        ..write('Spytify Ferrum YouTube Bridge');
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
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
    bool captions = false,
    bool hasDirectMp4 = false,
  }) {
    final vidJson = jsonEncode(videoId);
    final muteFlag = muted ? 1 : 0;
    final controlsFlag = showControls ? 1 : 0;
    final ccFlag = captions ? 1 : 0;
    final disableKbFlag = showControls ? 0 : 1;
    final gestureDisplay = showControls ? 'none' : 'block';
    final preferDirect = hasDirectMp4 ? 'true' : 'false';
    final videoMutedAttr = muted ? 'muted' : '';
    final videoControlsAttr = showControls ? 'controls' : '';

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
    #direct-video, #player {
      position: fixed;
      inset: 0;
      width: 100%;
      height: 100%;
      border: 0;
      background: #000;
      object-fit: contain;
    }
    #player { display: none; }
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
  <video id="direct-video" autoplay playsinline $videoMutedAttr $videoControlsAttr preload="auto"></video>
  <div id="player"></div>
  <div id="gesture-layer" tabindex="0"></div>
  <div id="flash-left" class="seek-flash left">-5s</div>
  <div id="flash-right" class="seek-flash right">+5s</div>
  <script>
    const VIDEO_ID = $vidJson;
    const START_SEC = $startSec;
    const PREFER_DIRECT = $preferDirect;
    const SHOULD_MUTE = $muteFlag === 1;
    const SHOW_CAPTIONS = $ccFlag === 1;
    let captionsEnabled = SHOW_CAPTIONS;
    let usingDirect = false;
    let player = null;
    let playerReady = false;
    let pendingSync = null;
    let leftTimer = null;
    let rightTimer = null;
    let iframeStarted = false;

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

    function applyCaptions(on) {
      if (!player || !playerReady) return;
      try {
        if (on) {
          if (typeof player.loadModule === 'function') {
            player.loadModule('captions');
            player.loadModule('cc');
          }
        } else {
          if (typeof player.setOption === 'function') {
            player.setOption('captions', 'track', {});
            player.setOption('cc', 'track', {});
          }
          if (typeof player.unloadModule === 'function') {
            player.unloadModule('captions');
            player.unloadModule('cc');
          }
        }
      } catch (_) {}
    }

    window.__ferrumSetCaptions = function(on) {
      captionsEnabled = !!on;
      applyCaptions(captionsEnabled);
    };

    window.__ferrumSync = function(shouldPlay, targetPos, allowSeek) {
      if (usingDirect) {
        const v = document.getElementById('direct-video');
        if (!v) return;
        if (SHOULD_MUTE) {
          v.muted = true;
          v.volume = 0;
        }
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
        return;
      }

      if (!player || !playerReady) {
        pendingSync = { shouldPlay, targetPos, allowSeek };
        return;
      }
      try {
        if (SHOULD_MUTE) {
          if (typeof player.mute === 'function') player.mute();
          if (typeof player.setVolume === 'function') player.setVolume(0);
        }
        const state = typeof player.getPlayerState === 'function' ? player.getPlayerState() : -1;
        if (shouldPlay) {
          if (state !== 1 && state !== 3 && typeof player.playVideo === 'function') {
            player.playVideo();
          }
        } else {
          if (state === 1 && typeof player.pauseVideo === 'function') {
            player.pauseVideo();
          }
        }
        if (allowSeek && targetPos > 0 && typeof player.getCurrentTime === 'function' && typeof player.seekTo === 'function') {
          const cur = Number(player.getCurrentTime() || 0);
          if (Math.abs(cur - targetPos) > 1.25) {
            player.seekTo(targetPos, true);
          }
        }
      } catch (_) {}
    };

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
            cc_load_policy: $ccFlag,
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
              applyCaptions(captionsEnabled);
              postToHost({ type: 'ready' });
              if (pendingSync) {
                const s = pendingSync;
                pendingSync = null;
                window.__ferrumSync(s.shouldPlay, s.targetPos, s.allowSeek);
              }
            },
            onStateChange: function(e) {
              if (e && (e.data === 1 || e.data === 3)) {
                applyCaptions(captionsEnabled);
              }
            },
            onApiChange: function() {
              applyCaptions(captionsEnabled);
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
      v.addEventListener('error', function() {
        loadIframeFallback();
      });
      v.src = '/video?v=' + encodeURIComponent(VIDEO_ID);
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
