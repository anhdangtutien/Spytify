part of '../spyjam_screen.dart';

class _MiniIcon extends StatelessWidget {
  const _MiniIcon({
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
  });

  final SpyPalette palette;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return spyJamGlassTooltip(
      palette: p,
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: selected ? p.surfaceElevated : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: selected ? p.border : Colors.transparent),
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 15,
            color: selected ? p.textPrimary : p.textMuted,
          ),
        ),
      ),
    );
  }
}

class _VoiceDockCircle extends StatelessWidget {
  const _VoiceDockCircle({
    required this.palette,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  final SpyPalette palette;
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final bg = danger
        ? p.danger.withValues(alpha: 0.18)
        : (active ? p.accent.withValues(alpha: 0.18) : p.surfaceElevated);
    final fg = danger ? p.danger : (active ? p.accent : p.textPrimary);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: Border.all(
              color: danger
                  ? p.danger.withValues(alpha: 0.4)
                  : (active ? p.accent.withValues(alpha: 0.4) : p.border),
            ),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 17, color: fg),
        ),
      ),
    );
  }
}

Widget _buildSelfVoiceCard(
  SpyPalette p,
  FerrumController c,
  String selfName,
) {
  return AspectRatio(
    aspectRatio: 16 / 9,
    child: Container(
      decoration: BoxDecoration(
        color: p.isLight ? p.surface : const Color(0xFF20222A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: c.micMuted ? p.border : p.accent.withValues(alpha: 0.35),
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: Container(
              width: 88,
              height: 88,
              decoration: const BoxDecoration(shape: BoxShape.circle),
              clipBehavior: Clip.antiAlias,
              child: _buildSpyJamAvatarImage(
                c.profileAvatarPath,
                size: 88,
                fallback: ColoredBox(
                  color: p.accent.withValues(alpha: 0.22),
                  child: Center(
                    child: Text(
                      selfName.substring(0, 1).toUpperCase(),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: p.accent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$selfName (Bạn)',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  if (c.micMuted) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.mic_off_rounded, size: 12, color: p.danger),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _RadioBotVoiceCard extends StatelessWidget {
  const _RadioBotVoiceCard({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final botName = c.activeRadioBotName ?? 'DJ Bot';
    final streamTitle = c.activeRadioStreamTitle ?? 'Radio 24/24';
    final avatar = c.activeRadioBotAvatar;
    final vol = c.radioBotMuted ? 0.0 : c.radioBotVolume;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (d) => _showDiscordEntityContextMenu(
        context,
        globalPosition: d.globalPosition,
        controller: c,
        palette: p,
        id: c.activeRadioChannelId ?? 'bot_radio',
        displayName: botName,
        isBot: true,
        inVoice: true,
        isStationBot: c.activeRadioIsStation,
      ),
      child: AspectRatio(
        aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: p.isLight ? p.surface : const Color(0xFF171A24),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: c.radioBotMuted
                ? p.border
                : const Color(0xFF10B981).withValues(alpha: 0.55),
            width: 1.5,
          ),
        ),
        child: Stack(
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 70,
                      height: 70,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: c.radioBotMuted
                              ? p.borderStrong
                              : const Color(0xFF10B981),
                          width: 2.2,
                        ),
                      ),
                      child: ClipOval(
                        child: _buildSpyJamAvatarImage(
                          avatar,
                          size: 64,
                          fallback: ColoredBox(
                            color: const Color(0xFF10B981).withValues(
                              alpha: 0.18,
                            ),
                            child: const Icon(
                              Icons.graphic_eq_rounded,
                              size: 28,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text(
                        streamTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        botName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'DJ',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF34D399),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Tooltip(
                      message: c.radioBotScreenSharing
                          ? 'Tắt chia sẻ màn hình Bot'
                          : 'Yêu cầu Bot chia sẻ màn hình',
                      child: InkWell(
                        onTap: c.toggleRadioBotScreenShare,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            c.radioBotScreenSharing
                                ? Icons.stop_screen_share_outlined
                                : Icons.screen_share_outlined,
                            size: 14,
                            color: c.radioBotScreenSharing
                                ? const Color(0xFFF87171)
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: c.toggleRadioBotMute,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          c.radioBotMuted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 14,
                          color: c.radioBotMuted
                              ? p.danger
                              : const Color(0xFF34D399),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 66,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 5,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 9,
                          ),
                        ),
                        child: Slider(
                          value: vol,
                          min: 0,
                          max: 1,
                          activeColor: const Color(0xFF10B981),
                          inactiveColor: Colors.white24,
                          onChanged: c.setRadioBotVolume,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

Widget _buildAudienceStrip(
  SpyPalette p,
  FerrumController c,
  String selfName, {
  bool botSharing = false,
}) {
  final botActive = c.isRadioBotActive;
  final botName = c.activeRadioBotName ?? 'DJ Bot';
  return SizedBox(
    height: 76,
    child: Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 168,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.isLight ? p.surface : const Color(0xFF1A1D27),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: botSharing
                      ? p.border
                      : const Color(0xFFDC2626).withValues(alpha: 0.6),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: ClipOval(
                      child: _buildSpyJamAvatarImage(
                        c.profileAvatarPath,
                        size: 36,
                        fallback: ColoredBox(
                          color: p.accent.withValues(alpha: 0.2),
                          child: Center(
                            child: Text(
                              selfName.substring(0, 1).toUpperCase(),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: p.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selfName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        if (!botSharing)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'LIVE',
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          )
                        else
                          Text(
                            'Đang xem',
                            style: TextStyle(
                              fontSize: 9.5,
                              color: p.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (botActive) ...[
              const SizedBox(width: 10),
              Container(
                width: 184,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: p.isLight ? p.surface : const Color(0xFF171A24),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: botSharing
                        ? const Color(0xFFDC2626).withValues(alpha: 0.65)
                        : (c.radioBotMuted
                              ? p.border
                              : const Color(0xFF10B981).withValues(alpha: 0.5)),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: ClipOval(
                        child: _buildSpyJamAvatarImage(
                          c.activeRadioBotAvatar,
                          size: 36,
                          fallback: ColoredBox(
                            color: const Color(
                              0xFF10B981,
                            ).withValues(alpha: 0.18),
                            child: const Icon(
                              Icons.graphic_eq_rounded,
                              size: 16,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            botName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'DJ',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF34D399),
                                ),
                              ),
                              if (botSharing) ...[
                                const SizedBox(width: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDC2626),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'LIVE',
                                    style: TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: c.radioBotMuted
                          ? 'Bật tiếng bot'
                          : 'Tắt tiếng bot',
                      onPressed: c.toggleRadioBotMute,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      iconSize: 15,
                      color: c.radioBotMuted
                          ? p.danger
                          : const Color(0xFF34D399),
                      icon: Icon(
                        c.radioBotMuted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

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
        setState(() => _errorMsg = 'Nguồn phát hiện tại không phải YouTube Live.');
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

    return Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0B0C10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.55),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.48),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              if (_supportsWebview &&
                  _webviewReady &&
                  wv != null &&
                  _loadedVideoId != null &&
                  _errorMsg == null)
                Positioned.fill(child: Webview(wv))
              else
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF10B981),
                            width: 2,
                          ),
                        ),
                        child: ClipOval(
                          child: _buildSpyJamAvatarImage(
                            c.activeRadioBotAvatar,
                            size: 66,
                            fallback: ColoredBox(
                              color: const Color(0xFF10B981).withValues(
                                alpha: 0.16,
                              ),
                              child: const Icon(
                                Icons.graphic_eq_rounded,
                                size: 30,
                                color: Color(0xFF34D399),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _errorMsg ?? streamTitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              Positioned(
                left: 12,
                top: 12,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.circle,
                            size: 7,
                            color: Colors.white,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'LIVE',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.68),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Text(
                        '$botName · $streamTitle',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 12,
                top: 12,
                child: InkWell(
                  onTap: widget.onStopShare,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626).withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.stop_screen_share_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Tắt chia sẻ',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveScreenShareView extends StatefulWidget {
  const _LiveScreenShareView({
    required this.controller,
    required this.palette,
    required this.selfName,
    required this.onStopShare,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String selfName;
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
    return Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0B0C10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.danger.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.48),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
              children: [
                if (_frameBytes != null)
                  Positioned.fill(
                    child: Image.memory(
                      _frameBytes!,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  )
                else if (_errorMessage != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.desktop_access_disabled_rounded,
                            size: 36,
                            color: p.danger,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: p.accent,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Đang khởi tạo chia sẻ màn hình...',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                Positioned(
                  left: 12,
                  top: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.fiber_manual_record,
                          size: 9,
                          color: Colors.white,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'LIVE · Đang chia sẻ màn hình',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: FilledButton.icon(
                    onPressed: widget.onStopShare,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.black.withValues(alpha: 0.72),
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.stop_screen_share_rounded, size: 14),
                    label: const Text(
                      'Dừng chia sẻ',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '${c.screenShareSourceTitle} · ${c.screenShareResolution} · ${c.screenShareFps}fps',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (c.micMuted) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.mic_off_rounded,
                            size: 12,
                            color: p.danger,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 92),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.dialogSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.borderStrong),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: p.danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.tv_rounded, size: 16, color: p.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      'Watch Party',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    if (trackVid != null)
                      TextButton.icon(
                        onPressed: () {
                          _urlCtrl.text =
                              'https://www.youtube.com/watch?v=$trackVid';
                          unawaited(_loadVideo(trackVid));
                        },
                        icon: Icon(
                          Icons.music_note_rounded,
                          size: 14,
                          color: p.accent,
                        ),
                        label: Text(
                          'Bài đang phát',
                          style: TextStyle(fontSize: 11.5, color: p.accent),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Đóng Watch Party',
                      onPressed: widget.onClose,
                      iconSize: 16,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(Icons.close_rounded, color: p.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _urlCtrl,
                        onSubmitted: (_) => _submitUrl(),
                        style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText:
                              'Dán link YouTube hoặc Video ID (11 ký tự)...',
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: p.textMuted,
                          ),
                          filled: true,
                          fillColor: p.surfaceElevated,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.border),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _submitUrl,
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                      ),
                      child: const Text(
                        'Phát',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.borderStrong),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (showWebview)
                          Webview(_webview!)
                        else
                          Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.ondemand_video_rounded,
                                  size: 40,
                                  color: p.textMuted,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _videoId != null
                                      ? 'Sẵn sàng phát YouTube ($_videoId)'
                                      : 'Dán link YouTube hoặc chọn chủ đề bên dưới để xem cùng nhau',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_loading)
                          Container(
                            color: Colors.black.withValues(alpha: 0.45),
                            alignment: Alignment.center,
                            child: CircularProgressIndicator(color: p.accent),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_statusMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _statusMsg!,
                    style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final tag in const [
                      'Lofi Chill',
                      'MV Vpop',
                      'EDM Remix',
                      'Anime OST',
                      'Podcast',
                    ])
                      OutlinedButton(
                        onPressed: () => unawaited(_pickTag(tag)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textSecondary,
                          side: BorderSide(color: p.border),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: Text(tag, style: const TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
