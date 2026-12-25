part of '../spyjam_screen.dart';

class _BotLiveScreenShareView extends StatefulWidget {
  const _BotLiveScreenShareView({
    required this.controller,
    required this.palette,
    required this.onStopShare,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final VoidCallback onStopShare;

  @override
  State<_BotLiveScreenShareView> createState() =>
      _BotLiveScreenShareViewState();
}

class _BotLiveScreenShareViewState extends State<_BotLiveScreenShareView> {
  WebviewController? _webview;
  bool _webviewReady = false;
  String? _loadedVideoId;
  String? _errorMsg;

  bool get _supportsWebview =>
      !kIsWeb && Platform.isWindows && widget.controller.rustReady;

  String? get _videoId => YoutubeVideoResolver.extractVideoId(
    widget.controller.activeRadioStreamUrl ?? '',
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    if (_supportsWebview) {
      _initWebview();
    }
  }

  Future<void> _initWebview() async {
    final wv = WebviewController();
    _webview = wv;
    try {
      await wv.initialize();
      await wv.setBackgroundColor(const Color(0xFF000000));
      await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      if (!mounted) {
        unawaited(wv.dispose());
        return;
      }
      setState(() => _webviewReady = true);
      await _loadActiveStream();
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = 'Không thể khởi tạo WebView2: $e');
      }
    }
  }

  void _onControllerChanged() {
    if (!_supportsWebview || !_webviewReady || !mounted) return;
    if (_videoId != _loadedVideoId) {
      unawaited(_loadActiveStream());
    }
  }

  Future<void> _loadActiveStream() async {
    final vid = _videoId;
    final wv = _webview;
    if (wv == null || !_webviewReady) return;
    _loadedVideoId = vid;
    if (vid == null) {
      if (mounted) {
        setState(
          () => _errorMsg = 'Nguồn phát hiện tại không phải YouTube Live.',
        );
      }
      return;
    }
    if (mounted && _errorMsg != null) {
      setState(() => _errorMsg = null);
    }
    try {
      final url = await YoutubeEmbedServer.instance.embedUrl(
        videoId: vid,
        startSec: 0,
        muted: true,
        showControls: false,
      );
      if (!mounted || _loadedVideoId != vid) return;
      await wv.loadUrl(url);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = 'Lỗi tải hình ảnh luồng live: $e');
      }
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    final wv = _webview;
    _webview = null;
    if (wv != null) {
      unawaited(wv.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final c = widget.controller;
    final botName = c.activeRadioBotName ?? 'DJ Bot';
    final streamTitle = c.activeRadioStreamTitle ?? 'Radio 24/7';
    final wv = _webview;

    return _LiveFrame(
      palette: p,
      label: '$botName đang chia sẻ',
      stopLabel: 'Tắt chia sẻ',
      onStop: widget.onStopShare,
      child:
          _supportsWebview &&
              _webviewReady &&
              wv != null &&
              _loadedVideoId != null &&
              _errorMsg == null
          ? Webview(wv)
          : _LiveNotice(
              icon: Icons.live_tv_rounded,
              message: _errorMsg ?? streamTitle,
            ),
    );
  }
}

class _LiveScreenShareView extends StatefulWidget {
  const _LiveScreenShareView({
    required this.controller,
    required this.palette,
    required this.onStopShare,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final VoidCallback onStopShare;

  @override
  State<_LiveScreenShareView> createState() => _LiveScreenShareViewState();
}

class _LiveScreenShareViewState extends State<_LiveScreenShareView> {
  Timer? _timer;
  Uint8List? _frameBytes;
  String? _errorMessage;
  bool _inFlight = false;
  int _activeFps = 30;
  String _activeSourceId = 'screen:0';
  String _activeResolution = '1080p';

  @override
  void initState() {
    super.initState();
    _syncConfigAndRestart();
  }

  @override
  void didUpdateWidget(covariant _LiveScreenShareView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final c = widget.controller;
    if (c.screenShareFps != _activeFps ||
        c.screenShareSourceId != _activeSourceId ||
        c.screenShareResolution != _activeResolution) {
      _syncConfigAndRestart();
    }
  }

  void _syncConfigAndRestart() {
    _timer?.cancel();
    _timer = null;
    final c = widget.controller;
    _activeFps = c.screenShareFps;
    _activeSourceId = c.screenShareSourceId;
    _activeResolution = c.screenShareResolution;
    if (!c.rustReady || kIsWeb || !Platform.isWindows) {
      _errorMessage =
          'Chia sẻ màn hình chỉ hỗ trợ trên Windows (cần nạp lõi Rust).';
      return;
    }
    final intervalMs = (1000 / _activeFps).round().clamp(16, 120);
    _captureOnce();
    _timer = Timer.periodic(
      Duration(milliseconds: intervalMs),
      (_) => _captureOnce(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  Future<void> _captureOnce() async {
    if (_inFlight || !mounted || !widget.controller.rustReady) return;
    final c = widget.controller;
    if (c.screenShareFps != _activeFps ||
        c.screenShareSourceId != _activeSourceId ||
        c.screenShareResolution != _activeResolution) {
      _syncConfigAndRestart();
      return;
    }
    _inFlight = true;
    try {
      final maxWidth = _activeResolution == '720p' ? 1280 : 1920;
      final bytes = await rust.captureScreenFrame(
        maxWidth: maxWidth,
        sourceId: _activeSourceId,
      );
      if (!mounted) return;
      setState(() {
        _frameBytes = bytes;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      _inFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final c = widget.controller;
    final frame = _frameBytes;
    final error = _errorMessage;
    return _LiveFrame(
      palette: p,
      label: 'Bạn đang chia sẻ',
      stopLabel: 'Dừng chia sẻ',
      onStop: widget.onStopShare,
      caption:
          '${c.screenShareSourceTitle}, ${c.screenShareResolution}, ${c.screenShareFps} fps',
      child: frame != null
          ? Image.memory(frame, fit: BoxFit.contain, gaplessPlayback: true)
          : _LiveNotice(
              icon: error == null
                  ? null
                  : Icons.desktop_access_disabled_rounded,
              message: error ?? 'Đang khởi tạo chia sẻ màn hình...',
            ),
    );
  }
}

class _WatchPartyPlayerCard extends StatefulWidget {
  const _WatchPartyPlayerCard({
    required this.controller,
    required this.palette,
    required this.onClose,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final VoidCallback onClose;

  @override
  State<_WatchPartyPlayerCard> createState() => _WatchPartyPlayerCardState();
}

class _WatchPartyPlayerCardState extends State<_WatchPartyPlayerCard> {
  final TextEditingController _urlCtrl = TextEditingController();
  WebviewController? _webview;
  bool _webviewReady = false;
  bool _loading = false;
  String? _videoId;
  String? _statusMsg;

  bool get _supportsWebview =>
      !kIsWeb && Platform.isWindows && widget.controller.rustReady;

  @override
  void initState() {
    super.initState();
    _videoId = _currentTrackVideoId();
    if (_supportsWebview) {
      unawaited(_initWebview());
    }
  }

  Future<void> _initWebview() async {
    final wv = WebviewController();
    _webview = wv;
    try {
      await wv.initialize();
      await wv.setBackgroundColor(Colors.black);
      await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      if (!mounted) {
        await wv.dispose();
        return;
      }
      setState(() => _webviewReady = true);
      if (_videoId != null) {
        await _loadVideo(_videoId!);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusMsg = 'Không khởi tạo được WebView2: $e');
      }
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    final wv = _webview;
    _webview = null;
    if (wv != null) {
      unawaited(wv.dispose());
    }
    super.dispose();
  }

  String? _currentTrackVideoId() {
    final c = widget.controller;
    final s = c.snapshot;
    if (!s.hasTrack || s.source.toLowerCase() != 'youtube') return null;
    return YoutubeVideoResolver.extractVideoId(s.trackId) ??
        (s.coverArt != null
            ? YoutubeVideoResolver.extractVideoId(s.coverArt!)
            : null);
  }

  Future<void> _loadVideo(String vid) async {
    setState(() {
      _videoId = vid;
      _loading = true;
      _statusMsg = null;
    });
    final wv = _webview;
    if (wv == null || !_webviewReady) {
      setState(() => _loading = false);
      return;
    }
    try {
      final url = await YoutubeEmbedServer.instance.embedUrl(
        videoId: vid,
        startSec: 0,
        muted: false,
        showControls: true,
      );
      await wv.loadUrl(url);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = 'Đang phát video ($vid)';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = 'Lỗi tải video: $e';
      });
    }
  }

  void _submitUrl() {
    final raw = _urlCtrl.text.trim();
    final vid = YoutubeVideoResolver.extractVideoId(raw);
    if (vid == null) {
      setState(
        () => _statusMsg = 'Link hoặc ID YouTube không hợp lệ (ví dụ: https://youtu.be/dQw4w9WgXcQ).',
      );
      return;
    }
    unawaited(_loadVideo(vid));
  }

  Future<void> _pickTag(String query) async {
    setState(() {
      _loading = true;
      _statusMsg = 'Đang tìm "$query" trên YouTube...';
    });
    await widget.controller.search(query);
    if (!mounted) return;
    for (final t in widget.controller.searchResults) {
      final vid =
          YoutubeVideoResolver.extractVideoId(t.id) ??
          YoutubeVideoResolver.extractVideoId(t.pathOrUrl) ??
          YoutubeVideoResolver.extractVideoId(t.coverArt ?? '');
      if (vid != null) {
        _urlCtrl.text = 'https://www.youtube.com/watch?v=$vid';
        await _loadVideo(vid);
        return;
      }
    }
    setState(() {
      _loading = false;
      _statusMsg = 'Không tìm thấy video YouTube cho "$query".';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final trackVid = _currentTrackVideoId();
    final showWebview =
        _supportsWebview &&
        _webviewReady &&
        _videoId != null &&
        _webview != null;

    final status = _statusMsg;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _GlassField(
                controller: widget.controller,
                palette: p,
                height: 56,
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextField(
                        controller: _urlCtrl,
                        onSubmitted: (_) => _submitUrl(),
                        style: TextStyle(fontSize: 16, color: p.textPrimary),
                        decoration: _bareInput(p, 'Dán link YouTube để xem'),
                      ),
                    ),
                    _RoundButton(
                      palette: p,
                      icon: Icons.arrow_forward_rounded,
                      tooltip: 'Phát video',
                      filled: false,
                      onTap: _submitUrl,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            _RoundButton(
              palette: p,
              icon: Icons.close_rounded,
              tooltip: 'Đóng xem chung',
              onTap: widget.onClose,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: ColoredBox(
                  color: Colors.black,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (showWebview)
                        Webview(_webview!)
                      else
                        _LiveNotice(
                          icon: Icons.ondemand_video_rounded,
                          message: _videoId != null ? 'Video đã sẵn sàng' : 'Dán link YouTube hoặc chọn một chủ đề bên dưới',
                        ),
                      if (_loading)
                        ColoredBox(
                          color: const Color(0x73000000),
                          child: Center(
                            child: CircularProgressIndicator(color: p.accent),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              status,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: p.textSecondary),
            ),
          ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (trackVid != null)
                SpyChoicePill(
                  palette: p,
                  label: 'Bài đang phát',
                  selected: _videoId == trackVid,
                  onTap: () {
                    _urlCtrl.text = 'https://www.youtube.com/watch?v=$trackVid';
                    unawaited(_loadVideo(trackVid));
                  },
                ),
              for (final tag in const [
                'Lofi Chill',
                'MV Vpop',
                'EDM Remix',
                'Anime OST',
                'Podcast',
              ])
                SpyChoicePill(
                  palette: p,
                  label: tag,
                  selected: false,
                  onTap: () => unawaited(_pickTag(tag)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Khung hình trực tiếp 16:9, nền luôn đen nên nhãn dùng màu cố định.
class _LiveFrame extends StatelessWidget {
  const _LiveFrame({
    required this.palette,
    required this.label,
    required this.stopLabel,
    required this.onStop,
    required this.child,
    this.caption,
  });

  final SpyPalette palette;
  final String label;
  final String stopLabel;
  final VoidCallback onStop;
  final Widget child;
  final String? caption;

  Widget _tag(String text, {Widget? leading}) => DecoratedBox(
    decoration: const ShapeDecoration(
      color: Color(0xC7000000),
      shape: StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading, const SizedBox(width: 8)],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final note = caption;
    return Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                child,
                Positioned(
                  left: 14,
                  right: 14,
                  top: 14,
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _tag(
                            label,
                            leading: Icon(
                              Icons.circle,
                              size: 10,
                              color: p.accent,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SpyPillButton(
                        palette: p,
                        label: stopLabel,
                        primary: true,
                        height: 44,
                        onTap: onStop,
                      ),
                    ],
                  ),
                ),
                if (note != null)
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 14,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _tag(note),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Thông báo giữa khung hình đen; không có [icon] nghĩa là đang chờ.
class _LiveNotice extends StatelessWidget {
  const _LiveNotice({required this.icon, required this.message});

  final IconData? icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          width: math.max(280, box.maxWidth),
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              if (icon != null)
                Icon(icon, size: 40, color: Colors.white70)
              else
                const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
