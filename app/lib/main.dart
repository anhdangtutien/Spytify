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
import 'package:spytify_ferrum/platform/phone_bridge.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/frb_generated.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/wave_picker.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/christmas_snow_overlay.dart';
import 'package:spytify_ferrum/widgets/idle_player.dart';
import 'package:spytify_ferrum/widgets/incoming_invite_overlay.dart';
import 'package:spytify_ferrum/widgets/karaoke_modal.dart';
import 'package:spytify_ferrum/widgets/liquid_backdrop.dart';
import 'package:spytify_ferrum/widgets/livekit_room_host.dart';
import 'package:spytify_ferrum/widgets/mini_player.dart';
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
  PhoneBridge.attach(controller);
  await controller.bootstrap();
  final link =
      args.map((arg) => arg.trim()).where(isSpytifyLink).firstOrNull ??
      await PhoneBridge.takeLaunchLink();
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
      return SpyMiniPlayer(controller: controller);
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
                if (controller.unlockedWave != null &&
                    controller.palette.isGlass &&
                    !controller.karaokeOpen &&
                    !controller.miniTheatreOpen)
                  WaveUnlockNotice(controller: controller),
                Positioned.fill(
                  child: IgnorePointer(
                    child: ChristmasSnowOverlay(controller: controller),
                  ),
                ),
                if (controller.updatePromptVisible)
                  UpdatePrompt(controller: controller),
                SplashScreen(controller: controller),
                if (Win32Bridge.drawsWindowFrame && !isMobile)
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
