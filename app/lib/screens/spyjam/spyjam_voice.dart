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
        setState(
          () => _errorMsg = tr(
            'Không thể khởi tạo WebView2: $e',
            "Couldn't start WebView2: $e",
          ),
        );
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
          () => _errorMsg = tr(
            'Nguồn phát hiện tại không phải YouTube Live.',
            'The current source is not a YouTube Live stream.',
          ),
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
        setState(
          () => _errorMsg = tr(
            'Lỗi tải hình ảnh luồng live: $e',
            "Couldn't load the live video: $e",
          ),
        );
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
      label: tr('$botName đang chia sẻ', '$botName is sharing'),
      stopLabel: tr('Tắt chia sẻ', 'Stop sharing'),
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

Future<void> _toggleScreenShare(
  BuildContext context,
  FerrumController c,
  SpyPalette p,
) async {
  if (c.screenSharing) {
    c.setScreenSharing(false);
    return;
  }
  if (voiceRunsInBrowser) {
    if (c.setScreenSharing(true)) {
      c.voiceRoomFailed(
        tr(
          'Sang tab phòng thoại trong trình duyệt để chọn màn hình.',
          'Go to the voice tab in your browser to choose what to share.',
        ),
      );
    }
    return;
  }
  if (await showScreenSharePickerDialog(context, c)) {
    c.setScreenSharing(true);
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
  StreamSubscription<dynamic>? _webMsgSub;
  bool _webviewReady = false;
  bool _loading = false;
  String? _videoId;
  String? _statusMsg;

  double _positionSec = 0;
  double _durationSec = 0;
  double? _scrubSec;
  bool _isPlaying = true;
  bool _isMuted = false;

  /// Đang mở ô dán link để đổi video.
  bool _picking = false;
  bool _hudVisible = true;
  Timer? _hudTimer;

  bool get _supportsWebview =>
      !kIsWeb && Platform.isWindows && widget.controller.rustReady;

  void _pokeHud() {
    if (!mounted) return;
    if (!_hudVisible) setState(() => _hudVisible = true);
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 3500), () {
      if (!mounted) return;
      if (_isPlaying && _scrubSec == null) {
        setState(() => _hudVisible = false);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    final synced = widget.controller.watchPartySync.value;
    _videoId = synced?.videoId ?? _currentTrackVideoId();
    if (synced != null) {
      final elapsed = synced.playing == true
          ? DateTime.now().difference(synced.at).inMilliseconds / 1000.0
          : 0.0;
      _positionSec = (synced.positionSec ?? 0.0) + elapsed;
      _isPlaying = synced.playing ?? true;
    }
    widget.controller.watchPartySync.addListener(_onWatchPartySync);
    if (_supportsWebview) {
      unawaited(_initWebview());
    }
  }

  void _onWatchPartySync() {
    if (!mounted) return;
    final sync = widget.controller.watchPartySync.value;
    if (sync == null || sync.videoId.isEmpty) return;
    if (sync.by == widget.controller.effectivePresenceUserId) return;
    final elapsed = sync.playing == true
        ? DateTime.now().difference(sync.at).inMilliseconds / 1000.0
        : 0.0;
    final targetPos = sync.positionSec != null
        ? (sync.positionSec! + elapsed).clamp(0.0, 86400.0)
        : null;
    if (sync.videoId != _videoId) {
      unawaited(
        _loadVideo(
          sync.videoId,
          broadcast: false,
          startSec: targetPos?.round() ?? 0,
        ),
      );
      return;
    }
    setState(() {
      if (sync.playing != null) _isPlaying = sync.playing!;
      if (targetPos != null && _scrubSec == null) _positionSec = targetPos;
    });
    _applyLocalSync(
      playing: sync.playing ?? _isPlaying,
      positionSec: targetPos ?? _positionSec,
      forceSeek: targetPos != null,
    );
  }

  void _applyLocalSync({
    required bool playing,
    required double positionSec,
    bool forceSeek = false,
  }) {
    final wv = _webview;
    if (wv == null || !_webviewReady) return;
    final posStr = positionSec.toStringAsFixed(2);
    final js = forceSeek
        ? 'if (window.__ferrumSeek) window.__ferrumSeek($posStr); '
              'if (window.__ferrumSync) window.__ferrumSync($playing, $posStr, true);'
        : 'if (window.__ferrumSync) window.__ferrumSync($playing, $posStr, false);';
    unawaited(wv.executeScript(js));
  }

  void _handleWebMessage(dynamic msg) {
    if (!mounted) return;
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
      case 'progress':
        final pos = (data['position'] as num?)?.toDouble();
        final dur = (data['duration'] as num?)?.toDouble();
        final playing = data['playing'] is bool
            ? data['playing'] as bool
            : null;
        final muted = data['muted'] is bool ? data['muted'] as bool : null;
        if (_scrubSec == null) {
          setState(() {
            if (pos != null && pos.isFinite) _positionSec = pos;
            if (dur != null && dur.isFinite && dur > 0) _durationSec = dur;
            if (playing != null) _isPlaying = playing;
            if (muted != null) _isMuted = muted;
          });
        }
        break;
      case 'seekDelta':
        final delta = (data['delta'] as num?)?.toDouble() ?? 0;
        if (delta != 0) _seekAndBroadcast(_positionSec + delta);
        break;
      case 'togglePause':
        _togglePlayAndBroadcast();
        break;
      case 'ready':
        if (_loading) setState(() => _loading = false);
        break;
    }
  }

  void _togglePlayAndBroadcast() {
    final vid = _videoId;
    if (vid == null) return;
    final nextPlaying = !_isPlaying;
    setState(() => _isPlaying = nextPlaying);
    _pokeHud();
    _applyLocalSync(playing: nextPlaying, positionSec: _positionSec);
    widget.controller.broadcastWatchPartyState(
      videoId: vid,
      playing: nextPlaying,
      positionSec: _positionSec,
    );
  }

  void _seekAndBroadcast(double targetSec) {
    final vid = _videoId;
    if (vid == null) return;
    final maxSec = _durationSec > 0 ? _durationSec : 86400.0;
    final clamped = targetSec.clamp(0.0, maxSec);
    setState(() {
      _positionSec = clamped;
      _scrubSec = null;
    });
    _pokeHud();
    _applyLocalSync(playing: _isPlaying, positionSec: clamped, forceSeek: true);
    widget.controller.broadcastWatchPartyState(
      videoId: vid,
      playing: _isPlaying,
      positionSec: clamped,
    );
  }

  void _toggleMuteLocal() {
    final nextMuted = !_isMuted;
    setState(() => _isMuted = nextMuted);
    final wv = _webview;
    if (wv != null && _webviewReady) {
      unawaited(
        wv.executeScript(
          'if (window.__ferrumSetAudio) window.__ferrumSetAudio(${nextMuted ? 0 : 100}, $nextMuted);',
        ),
      );
    }
  }

  Future<void> _initWebview() async {
    final wv = WebviewController();
    _webview = wv;
    try {
      await wv.initialize();
      await wv.setBackgroundColor(Colors.black);
      await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      _webMsgSub = wv.webMessage.listen(_handleWebMessage);
      if (!mounted) {
        await _webMsgSub?.cancel();
        await wv.dispose();
        return;
      }
      setState(() => _webviewReady = true);
      if (_videoId != null) {
        await _loadVideo(
          _videoId!,
          broadcast: false,
          startSec: _positionSec.round(),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _statusMsg = tr(
            'Không khởi tạo được WebView2: $e',
            "Couldn't start WebView2: $e",
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    widget.controller.watchPartySync.removeListener(_onWatchPartySync);
    unawaited(_webMsgSub?.cancel());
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

  Future<void> _loadVideo(
    String vid, {
    bool broadcast = true,
    int startSec = 0,
  }) async {
    setState(() {
      _videoId = vid;
      _picking = false;
      _loading = true;
      _statusMsg = null;
      _positionSec = startSec.toDouble();
      _durationSec = 0;
      _scrubSec = null;
      _isPlaying = true;
    });
    if (broadcast) {
      widget.controller.broadcastWatchPartyState(
        videoId: vid,
        playing: true,
        positionSec: startSec.toDouble(),
      );
    }
    if (!_supportsWebview) {
      await openVideoInBrowser(widget.controller, vid);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = tr(
          'Đã mở video trong trình duyệt.',
          'The video opened in your browser.',
        );
      });
      return;
    }
    final wv = _webview;
    if (wv == null || !_webviewReady) {
      setState(() => _loading = false);
      return;
    }
    try {
      final url = await YoutubeEmbedServer.instance.embedUrl(
        videoId: vid,
        startSec: startSec,
        muted: _isMuted,
        showControls: false,
      );
      await wv.loadUrl(url);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = null;
      });
      _pokeHud();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = tr('Lỗi tải video: $e', "Couldn't load the video: $e");
      });
    }
  }

  static String _fmtTime(double sec) {
    final s = sec.isFinite ? sec.clamp(0, 86400).round() : 0;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final rem = s % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = rem.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$m:$ss';
  }

  Widget _buildFloatingHud(SpyPalette p) {
    final maxSec = _durationSec > 0 ? _durationSec : 1.0;
    final shownSec = (_scrubSec ?? _positionSec).clamp(0.0, maxSec);
    final show = _hudVisible || !_isPlaying || _scrubSec != null;

    final fg = p.isLiquidGlass ? p.textPrimary : Colors.white;
    final mutedFg = p.isLiquidGlass
        ? p.textSecondary
        : Colors.white.withValues(alpha: 0.78);

    Widget sliderBar() => Row(
      children: [
        Text(
          _fmtTime(shownSec),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: fg,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: p.accent,
              inactiveTrackColor: fg.withValues(alpha: 0.22),
              thumbColor: p.accent,
              overlayColor: p.accent.withValues(alpha: 0.18),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: shownSec,
              min: 0,
              max: maxSec,
              onChangeStart: (v) {
                _hudTimer?.cancel();
                setState(() => _scrubSec = v);
              },
              onChanged: (v) => setState(() => _scrubSec = v),
              onChangeEnd: _seekAndBroadcast,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          _durationSec > 0 ? _fmtTime(_durationSec) : '--:--',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: mutedFg,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );

    final playBtn = Material(
      color: p.accent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _togglePlayAndBroadcast,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(
            _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: 20,
            color: p.onAccent,
          ),
        ),
      ),
    );

    final back10 = IconButton(
      tooltip: tr('Lùi 10 giây (đồng bộ)', 'Back 10s (sync)'),
      onPressed: () => _seekAndBroadcast(_positionSec - 10),
      iconSize: 19,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      color: fg,
      icon: const Icon(Icons.replay_10_rounded),
    );

    final fwd10 = IconButton(
      tooltip: tr('Tua 10 giây (đồng bộ)', 'Forward 10s (sync)'),
      onPressed: () => _seekAndBroadcast(_positionSec + 10),
      iconSize: 19,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      color: fg,
      icon: const Icon(Icons.forward_10_rounded),
    );

    final muteBtn = IconButton(
      tooltip: _isMuted ? tr('Bật tiếng', 'Unmute') : tr('Tắt tiếng', 'Mute'),
      onPressed: () {
        _pokeHud();
        _toggleMuteLocal();
      },
      iconSize: 19,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      color: _isMuted ? p.danger : fg,
      icon: Icon(_isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
    );

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: IgnorePointer(
        ignoring: !show,
        child: AnimatedOpacity(
          opacity: show ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0xB3000000)],
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final singleRow = constraints.maxWidth >= 460;
                final radius = singleRow ? 28.0 : 22.0;
                final inner = singleRow
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            back10,
                            const SizedBox(width: 2),
                            playBtn,
                            const SizedBox(width: 2),
                            fwd10,
                            const SizedBox(width: 10),
                            Expanded(child: sliderBar()),
                            const SizedBox(width: 6),
                            muteBtn,
                          ],
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            sliderBar(),
                            Row(
                              children: [
                                back10,
                                const SizedBox(width: 4),
                                playBtn,
                                const SizedBox(width: 4),
                                fwd10,
                                const Spacer(),
                                muteBtn,
                              ],
                            ),
                          ],
                        ),
                      );
                if (p.isLiquidGlass) {
                  return SpyGlass(
                    palette: p,
                    radius: radius,
                    rim: singleRow ? 5 : 4,
                    child: Material(
                      type: MaterialType.transparency,
                      child: inner,
                    ),
                  );
                }
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.dialogSurface.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(color: p.borderStrong),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: inner,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  void _submitUrl() {
    final raw = _urlCtrl.text.trim();
    final vid = YoutubeVideoResolver.extractVideoId(raw);
    if (vid == null) {
      setState(
        () => _statusMsg = tr(
          'Link hoặc ID YouTube không hợp lệ (ví dụ: https://youtu.be/dQw4w9WgXcQ).',
          'That YouTube link or ID is not valid (for example: https://youtu.be/dQw4w9WgXcQ).',
        ),
      );
      return;
    }
    unawaited(_loadVideo(vid));
  }

  Future<void> _pickTag(String query) async {
    setState(() {
      _loading = true;
      _statusMsg = tr(
        'Đang tìm "$query" trên YouTube...',
        'Searching YouTube for "$query"...',
      );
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
      _statusMsg = tr(
        'Không tìm thấy video YouTube cho "$query".',
        'No YouTube video found for "$query".',
      );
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
    final choosing = _picking || _videoId == null;

    return Column(
      children: [
        Row(
          children: [
            if (!choosing) ...[
              Expanded(
                child: Text(
                  tr('Cả phòng đang xem cùng lúc', 'The room watches together'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: p.textSecondary),
                ),
              ),
              const SizedBox(width: 10),
              SpyPillButton(
                palette: p,
                label: tr('Đổi video', 'Change video'),
                icon: Icons.ondemand_video_rounded,
                height: 44,
                onTap: () => setState(() => _picking = true),
              ),
            ] else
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
                          decoration: _bareInput(
                            p,
                            tr(
                              'Dán link YouTube để xem',
                              'Paste a YouTube link to watch',
                            ),
                          ),
                        ),
                      ),
                      _RoundButton(
                        palette: p,
                        icon: Icons.arrow_forward_rounded,
                        tooltip: tr('Phát video', 'Play video'),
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
              tooltip: tr('Đóng xem chung', 'Stop watching together'),
              onTap: widget.onClose,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: MouseRegion(
            onEnter: (_) => _pokeHud(),
            onHover: (_) => _pokeHud(),
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _pokeHud(),
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: p.isLiquidGlass
                        ? Colors.white.withValues(alpha: 0.24)
                        : p.border,
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(23),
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
                            message: _videoId != null
                                ? tr('Video đã sẵn sàng', 'Video ready')
                                : tr(
                                    'Dán link YouTube hoặc chọn một chủ đề bên dưới',
                                    'Paste a YouTube link or pick a topic below',
                                  ),
                          ),
                        if (_videoId != null) _buildFloatingHud(p),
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
        if (choosing) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (trackVid != null)
                  SpyChoicePill(
                    palette: p,
                    label: tr('Bài đang phát', 'Current song'),
                    selected: _videoId == trackVid,
                    onTap: () {
                      _urlCtrl.text =
                          'https://www.youtube.com/watch?v=$trackVid';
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
  });

  final SpyPalette palette;
  final String label;
  final String stopLabel;
  final VoidCallback onStop;
  final Widget child;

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
