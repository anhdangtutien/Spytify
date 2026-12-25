import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:spytify_ferrum/screens/catalog_screen.dart';
import 'package:spytify_ferrum/screens/home_screen.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/screens/search_screen.dart';
import 'package:spytify_ferrum/screens/settings_screen.dart';
import 'package:spytify_ferrum/screens/spyjam_screen.dart';
import 'package:spytify_ferrum/platform/ios_bridge.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/frb_generated.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/christmas_snow_overlay.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/idle_player.dart';
import 'package:spytify_ferrum/widgets/incoming_invite_overlay.dart';
import 'package:spytify_ferrum/widgets/karaoke_modal.dart';
import 'package:spytify_ferrum/widgets/liquid_backdrop.dart';
import 'package:spytify_ferrum/widgets/livekit_room_host.dart';
import 'package:spytify_ferrum/widgets/mini_theatre_overlay.dart';
import 'package:spytify_ferrum/widgets/mobile_shell.dart';
import 'package:spytify_ferrum/widgets/onboarding_modal.dart';
import 'package:spytify_ferrum/widgets/update_prompt.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/radio_bot_audio_host.dart';
import 'package:spytify_ferrum/widgets/sidebar.dart';
import 'package:spytify_ferrum/widgets/splash_screen.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/top_bar.dart';
import 'package:spytify_ferrum/widgets/visualizer_strip.dart';
import 'package:webview_windows/webview_windows.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Mặc định của Flutter là 100 MB, quá nhiều so với mốc 300 MB của app.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 48 << 20;
  var rustReady = false;
  String? initError;
  if (!kIsWeb && Platform.isWindows) {
    unawaited(_limitWebviewMemory());
    unawaited(Win32Bridge.registerSpytifyUriProtocol());
    try {
      await RustLib.init(
        externalLibrary: ExternalLibrary.open('spytify_core.dll'),
      );
      rustReady = true;
    } catch (e) {
      initError = e.toString();
    }
  }
  if (!rustReady) {
    try {
      await RustLib.init();
      rustReady = true;
      initError = null;
    } catch (e) {
      rustReady = false;
      initError ??= e.toString();
    }
  }

  final controller = FerrumController(
    rustReady: rustReady,
    initError: initError,
  );
  IosBridge.attach(controller);
  await controller.bootstrap();
  final link = args.map((arg) => arg.trim()).where(isSpytifyLink).firstOrNull;
  if (link != null) unawaited(controller.openExternalLink(link));
  controller.startUpdateChecks();
  runApp(SpytifyFerrumApp(controller: controller));
}

/// Trình duyệt nhúng chỉ phát video và phòng thoại nên không cần nhiều bộ nhớ.
/// Phải gọi trước khi mở trình duyệt đầu tiên.
Future<void> _limitWebviewMemory() async {
  try {
    await WebviewController.initializeEnvironment(
      additionalArguments:
          '--renderer-process-limit=1 '
          '--force-gpu-mem-available-mb=96 '
          '--js-flags=--max-old-space-size=128 '
          '--disk-cache-size=33554432 '
          '--disable-extensions '
          '--disable-background-networking '
          // Tiếng trong phòng thoại phải phát được khi chưa bấm vào trang.
          '--autoplay-policy=no-user-gesture-required',
    );
  } catch (_) {
    // Máy chưa có WebView2, các màn video tự báo khi mở.
  }
}

class SpytifyFerrumApp extends StatefulWidget {
  const SpytifyFerrumApp({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SpytifyFerrumApp> createState() => _SpytifyFerrumAppState();
}

class _SpytifyFerrumAppState extends State<SpytifyFerrumApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onGlobalKey);
    Win32Bridge.setTrayActionHandler((action) {
      switch (action) {
        case 'togglePause':
          widget.controller.togglePause();
        case 'prev':
          widget.controller.prevTrack();
        case 'next':
          widget.controller.nextTrack();
      }
    }, onOpenLink: widget.controller.openExternalLink);
    _lifecycle = AppLifecycleListener(
      onShow: () => widget.controller.setAppVisible(true),
      onResume: () => widget.controller.setAppVisible(true),
      onHide: () => widget.controller.setAppVisible(false),
      onInactive: () => widget.controller.setAppVisible(false),
      onPause: () => widget.controller.setAppVisible(false),
    );
  }

  bool _isTextInputFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText || ctx.widget is TextField) return true;
    if (ctx.findAncestorWidgetOfExactType<EditableText>() != null ||
        ctx.findAncestorWidgetOfExactType<TextField>() != null) {
      return true;
    }
    var hasEditable = false;
    void visit(Element el) {
      if (hasEditable) return;
      if (el.widget is EditableText || el.widget is TextField) {
        hasEditable = true;
        return;
      }
      el.visitChildren(visit);
    }

    if (ctx is Element) {
      ctx.visitChildren(visit);
    }
    return hasEditable;
  }

  bool _onGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (widget.controller.miniTheatreOpen) {
        widget.controller.closeMiniTheatre();
        return true;
      }
      if (widget.controller.karaokeOpen) {
        widget.controller.closeKaraokeOverlay();
        return true;
      }
      return false;
    }

    if (_isTextInputFocused()) return false;

    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (!ctrl && widget.controller.snapshot.hasTrack) {
      if (key == LogicalKeyboardKey.space) {
        widget.controller.togglePause();
        return true;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        widget.controller.seekRelative(-5);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowRight) {
        widget.controller.seekRelative(5);
        return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onGlobalKey);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final palette = widget.controller.palette;
        return MaterialApp(
          title: 'Spytify',
          debugShowCheckedModeBanner: false,
          theme: buildSpytifyThemeData(palette),
          builder: (context, child) =>
              SpyIconTheme(set: widget.controller.iconSet, child: child!),
          home: _FerrumShell(controller: widget.controller),
        );
      },
    );
  }
}

class _FerrumShell extends StatelessWidget {
  const _FerrumShell({required this.controller});

  static bool _startupOnboardingChecked = false;

  final FerrumController controller;

  void _maybeShowStartupOnboarding(BuildContext context) {
    if (_startupOnboardingChecked ||
        !controller.rustReady ||
        controller.isBootstrapping ||
        kIsWeb) {
      return;
    }
    _startupOnboardingChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      if (!controller.shouldShowStartupOnboarding()) return;
      controller.markOnboardingSeenForCurrentVersion();
      showOnboardingModal(context, controller);
    });
  }

  Future<void> _promptLocalFile(BuildContext context) async {
    final path = await Win32Bridge.pickAudioFile();
    if (path == null) return;
    await controller.playLocal(path: path);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx != null &&
        (ctx.widget is EditableText ||
            ctx.widget is TextField ||
            ctx.findAncestorWidgetOfExactType<EditableText>() != null ||
            ctx.findAncestorWidgetOfExactType<TextField>() != null)) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (ctrl && key == LogicalKeyboardKey.arrowRight) {
      controller.nextTrack();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.arrowLeft) {
      controller.prevTrack();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.arrowUp) {
      controller.setVolume((controller.snapshot.volume + 0.05).clamp(0.0, 1.0));
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.arrowDown) {
      controller.setVolume((controller.snapshot.volume - 0.05).clamp(0.0, 1.0));
      return KeyEventResult.handled;
    }
    if (!ctrl && key == LogicalKeyboardKey.keyM) {
      controller.toggleMute();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _pickFolder() async {
    final path = await Win32Bridge.pickFolder();
    if (path == null) return;
    await controller.scanLocalFolder(path);
    controller.setLibraryTab(2);
  }

  @override
  Widget build(BuildContext context) {
    _maybeShowStartupOnboarding(context);
    final p = controller.palette;
    if (controller.floatingMiniPlayer) {
      return _FloatingMiniPlayer(controller: controller);
    }
    final isMobile = MediaQuery.sizeOf(context).width < 760;
    final showPlayerBar =
        (controller.snapshot.hasTrack || controller.playerBarOpen) &&
        !controller.playerBarHidden &&
        !controller.inListeningRoom;
    // Spy Jam có bài đang phát trong bảng bên trái hoặc trong phòng nghe.
    final playerInPanel =
        !showPlayerBar &&
        controller.section == NavSection.spyjam &&
        (!controller.rustReady ||
            controller.inListeningRoom ||
            (controller.authSession.authenticated && controller.spyJamLoaded));
    final playerBarHeight = ShellMetrics.playerInset(open: showPlayerBar);
    return Focus(
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: p.canvas,
        body: MouseRegion(
          onExit: (_) => controller.setPlayerBarHovered(false),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerHover: (e) {
              final h = MediaQuery.sizeOf(context).height;
              controller.setPlayerBarHovered(
                e.position.dy >= h - playerBarHeight - 24,
              );
            },
            child: Stack(
              children: [
                LiquidBackdrop(controller: controller),
                if (isMobile)
                  SpyMobileShell(controller: controller)
                else
                  // Karaoke phủ kín cửa sổ nên phần còn lại chỉ ẩn đi, giữ nguyên
                  // trạng thái để quay về đúng chỗ.
                  SizedBox.expand(
                    child: Offstage(
                      offstage: controller.karaokeOpen,
                      child: BackdropGroup(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(
                                ShellMetrics.margin,
                              ),
                              child: KeyedSubtree(
                                key: OnboardingTourTargets.sidebar,
                                child: SpySidebar(
                                  controller: controller,
                                  onPickFolder: _pickFolder,
                                  onOpenAppearance: () =>
                                      showAppearanceDialog(context, controller),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                children: [
                                  KeyedSubtree(
                                    key: OnboardingTourTargets.topBar,
                                    child: SpyTopBar(controller: controller),
                                  ),
                                  if (controller.section ==
                                          NavSection.catalog &&
                                      !(controller.catalogLoading &&
                                          (controller.catalogOverview == null ||
                                              (controller
                                                          .catalogOverview!
                                                          .artistsCount ==
                                                      0 &&
                                                  controller
                                                      .catalogOverview!
                                                      .albums
                                                      .isEmpty))))
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        28,
                                        20,
                                        28,
                                        14,
                                      ),
                                      child: VisualizerStrip(
                                        controller: controller,
                                      ),
                                    ),
                                  Expanded(
                                    child: KeyedSubtree(
                                      key: OnboardingTourTargets.mainContent,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (controller.section !=
                                              NavSection.spyjam)
                                            _buildActiveSection(),
                                          if (controller.spyJamMounted ||
                                              controller.section ==
                                                  NavSection.spyjam)
                                            Offstage(
                                              offstage:
                                                  controller.section !=
                                                  NavSection.spyjam,
                                              child: Padding(
                                                padding: const EdgeInsets.only(
                                                  right: ShellMetrics.margin,
                                                ),
                                                child: SpyJamScreen(
                                                  key: const ValueKey(
                                                    'spyjam-screen',
                                                  ),
                                                  controller: controller,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      0,
                                      playerInPanel ? 0 : 12,
                                      ShellMetrics.margin,
                                      ShellMetrics.margin,
                                    ),
                                    child: KeyedSubtree(
                                      key: OnboardingTourTargets.playerBar,
                                      child: AnimatedSwitcher(
                                        duration: const Duration(
                                          milliseconds: 260,
                                        ),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        transitionBuilder: (child, animation) =>
                                            SizeTransition(
                                              sizeFactor: animation,
                                              alignment: Alignment.topCenter,
                                              child: SlideTransition(
                                                position: Tween<Offset>(
                                                  begin: const Offset(0, 1),
                                                  end: Offset.zero,
                                                ).animate(animation),
                                                child: FadeTransition(
                                                  opacity: animation,
                                                  child: child,
                                                ),
                                              ),
                                            ),
                                        child: showPlayerBar
                                            ? KeyedSubtree(
                                                key: const ValueKey(
                                                  'player-bar-open',
                                                ),
                                                child: PlayerBar(
                                                  controller: controller,
                                                  onOpenLocalPrompt: () =>
                                                      _promptLocalFile(context),
                                                ),
                                              )
                                            : playerInPanel
                                            ? const SizedBox(
                                                width: double.infinity,
                                              )
                                            : KeyedSubtree(
                                                key: const ValueKey(
                                                  'player-bar-hidden',
                                                ),
                                                child: IdlePlayer(
                                                  controller: controller,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (!isMobile && controller.karaokeOpen)
                  Positioned.fill(
                    child: KaraokeOverlay(controller: controller),
                  ),
                if (!isMobile &&
                    (controller.miniTheatreOpen || controller.isLiveStream))
                  MiniTheatreOverlay(
                    controller: controller,
                    playerBarHeight: playerBarHeight,
                    hidden: !controller.miniTheatreOpen,
                  ),
                if (controller.isRadioBotActive)
                  RadioBotAudioHost(controller: controller),
                if (controller.inVoiceCall &&
                    controller.livekitRoomToken != null)
                  LiveKitRoomHost(controller: controller),
                if (controller.pendingIncomingInvite != null)
                  IncomingInviteOverlay(
                    controller: controller,
                    playerBarHeight: playerBarHeight,
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: ChristmasSnowOverlay(controller: controller),
                  ),
                ),
                if (controller.updatePromptVisible)
                  UpdatePrompt(controller: controller),
                SplashScreen(controller: controller),
                if (!kIsWeb && Platform.isWindows && !isMobile)
                  const _WindowResizeBorders(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveSection() {
    switch (controller.section) {
      case NavSection.home:
        return HomeScreen(controller: controller);
      case NavSection.catalog:
        return CatalogScreen(controller: controller);
      case NavSection.settings:
        return SettingsScreen(controller: controller);
      case NavSection.search:
        return SearchScreen(controller: controller);
      case NavSection.library:
        return LibraryScreen(controller: controller);
      case NavSection.spyjam:
        return const SizedBox.shrink();
    }
  }
}

class _WindowResizeBorders extends StatelessWidget {
  const _WindowResizeBorders();

  static const double _edge = 6.0;
  static const double _corner = 12.0;

  @override
  Widget build(BuildContext context) {
    Widget handle({
      required String edge,
      required MouseCursor cursor,
      double? left,
      double? right,
      double? top,
      double? bottom,
      double? width,
      double? height,
    }) {
      return Positioned(
        left: left,
        right: right,
        top: top,
        bottom: bottom,
        width: width,
        height: height,
        child: MouseRegion(
          cursor: cursor,
          opaque: false,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => Win32Bridge.startResize(edge),
          ),
        ),
      );
    }

    return Positioned.fill(
      child: Stack(
        children: [
          handle(
            edge: 'top',
            cursor: SystemMouseCursors.resizeUpDown,
            left: _corner,
            right: _corner,
            top: 0,
            height: _edge,
          ),
          handle(
            edge: 'bottom',
            cursor: SystemMouseCursors.resizeUpDown,
            left: _corner,
            right: _corner,
            bottom: 0,
            height: _edge,
          ),
          handle(
            edge: 'left',
            cursor: SystemMouseCursors.resizeLeftRight,
            top: _corner,
            bottom: _corner,
            left: 0,
            width: _edge,
          ),
          handle(
            edge: 'right',
            cursor: SystemMouseCursors.resizeLeftRight,
            top: _corner,
            bottom: _corner,
            right: 0,
            width: _edge,
          ),
          handle(
            edge: 'topLeft',
            cursor: SystemMouseCursors.resizeUpLeftDownRight,
            top: 0,
            left: 0,
            width: _corner,
            height: _corner,
          ),
          handle(
            edge: 'topRight',
            cursor: SystemMouseCursors.resizeUpRightDownLeft,
            top: 0,
            right: 0,
            width: _corner,
            height: _corner,
          ),
          handle(
            edge: 'bottomLeft',
            cursor: SystemMouseCursors.resizeUpRightDownLeft,
            bottom: 0,
            left: 0,
            width: _corner,
            height: _corner,
          ),
          handle(
            edge: 'bottomRight',
            cursor: SystemMouseCursors.resizeUpLeftDownRight,
            bottom: 0,
            right: 0,
            width: _corner,
            height: _corner,
          ),
        ],
      ),
    );
  }
}

class _FloatingMiniPlayer extends StatelessWidget {
  const _FloatingMiniPlayer({required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final snap = c.snapshot;
    final coverAsset = refArtFor(snap.title);
    final dur = snap.durationSec.toDouble();
    final progress = dur > 0 ? (snap.positionSec / dur).clamp(0.0, 1.0) : 0.0;
    final muted = snap.volume <= 0.01;
    final bg = p.isLight ? const Color(0xFFF6F6F9) : const Color(0xFF0A0A0E);
    return Scaffold(
      backgroundColor: bg,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanStart: (_) => Win32Bridge.dragWindow(),
        child: Container(
          height: double.infinity,
          decoration: BoxDecoration(
            color: bg,
            border: Border.all(color: p.borderStrong),
          ),
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SizedBox(
                  height: 2,
                  child: Stack(
                    children: [
                      Container(color: p.border),
                      FractionallySizedBox(
                        widthFactor: progress,
                        child: Container(color: p.accent),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: SpyCoverImage(
                          url: snap.coverArt,
                          assetPath: coverAsset,
                          fit: BoxFit.cover,
                          fallback: Container(
                            color: p.surfaceElevated,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.music_note_rounded,
                              size: 18,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            snap.hasTrack && snap.title.isNotEmpty
                                ? snap.title
                                : 'Chưa phát bài hát',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            snap.hasTrack ? snap.artist : '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Bài trước',
                      onPressed: c.prevTrack,
                      iconSize: 18,
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(28, 28),
                      ),
                      color: p.textSecondary,
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                    const SizedBox(width: 2),
                    InkWell(
                      onTap: c.togglePause,
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: p.isLight
                              ? const Color(0xFF111827)
                              : Colors.white,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          snap.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 20,
                          color: p.isLight
                              ? Colors.white
                              : const Color(0xFF09090B),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      tooltip: 'Bài tiếp',
                      onPressed: c.nextTrack,
                      iconSize: 18,
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(28, 28),
                      ),
                      color: p.textSecondary,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: muted ? 'Bật tiếng' : 'Tắt tiếng',
                      onPressed: c.toggleMute,
                      iconSize: 16,
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(24, 24),
                      ),
                      color: p.textSecondary,
                      icon: Icon(
                        muted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                      ),
                    ),
                    SizedBox(
                      width: 64,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          activeTrackColor: p.accent,
                          inactiveTrackColor: p.borderStrong,
                          thumbColor: p.accent,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 4.5,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 9,
                          ),
                        ),
                        child: Slider(
                          value: snap.volume.clamp(0.0, 1.0),
                          onChanged: c.setVolume,
                        ),
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 22,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      color: p.borderStrong,
                    ),
                    IconButton(
                      tooltip: 'Mở rộng cửa sổ',
                      onPressed: c.toggleFloatingMiniPlayer,
                      iconSize: 15,
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(26, 26),
                      ),
                      color: p.textSecondary,
                      icon: const Icon(Icons.open_in_full_rounded),
                    ),
                    IconButton(
                      tooltip: c.minimizeToTray
                          ? 'Thu xuống khay'
                          : 'Đóng ứng dụng',
                      onPressed: () => c.minimizeToTray
                          ? Win32Bridge.hideToTray()
                          : Win32Bridge.closeWindow(),
                      iconSize: 16,
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: const Size(26, 26),
                      ),
                      color: p.textSecondary,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
