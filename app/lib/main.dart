import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:spytify_ferrum/screens/catalog_screen.dart';
import 'package:spytify_ferrum/screens/home_screen.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/screens/search_screen.dart';
import 'package:spytify_ferrum/screens/settings_screen.dart';
import 'package:spytify_ferrum/screens/spyjam_screen.dart';
import 'package:spytify_ferrum/services/tray_menu.dart';
import 'package:spytify_ferrum/platform/phone_bridge.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/frb_generated.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/announcement_notice.dart';
import 'package:spytify_ferrum/widgets/wave_picker.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/christmas_snow_overlay.dart';
import 'package:spytify_ferrum/widgets/lunar_petals_overlay.dart';
import 'package:spytify_ferrum/widgets/idle_player.dart';
import 'package:spytify_ferrum/widgets/incoming_invite_overlay.dart';
import 'package:spytify_ferrum/widgets/karaoke_modal.dart';
import 'package:spytify_ferrum/widgets/liquid_backdrop.dart';
import 'package:spytify_ferrum/widgets/livekit_room_host.dart';
import 'package:spytify_ferrum/widgets/mini_player.dart';
import 'package:spytify_ferrum/widgets/mini_theatre_overlay.dart';
import 'package:spytify_ferrum/widgets/mobile_shell.dart';
import 'package:spytify_ferrum/widgets/update_prompt.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/radio_bot_audio_host.dart';
import 'package:spytify_ferrum/widgets/sidebar.dart';
import 'package:spytify_ferrum/widgets/recap_modal.dart';
import 'package:spytify_ferrum/widgets/splash_screen.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/standby_screen.dart';
import 'package:spytify_ferrum/widgets/theme_invite_notice.dart';
import 'package:spytify_ferrum/widgets/top_bar.dart';
import 'package:spytify_ferrum/widgets/vesper_perch.dart';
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
  final ready = controller.bootstrap();
  // Hiện app ngay, phần còn lại tải phía sau màn hình mở app.
  await controller.settingsLoaded;
  runApp(SpytifyFerrumApp(controller: controller));
  await ready;
  final link =
      args.map((arg) => arg.trim()).where(isSpytifyLink).firstOrNull ??
      await PhoneBridge.takeLaunchLink();
  if (link != null) unawaited(controller.openExternalLink(link));
  controller
    ..startUpdateChecks()
    ..startThemeSchedule();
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

/// Con trỏ đang ở ô nhập chữ, kể cả ô nằm trong cửa sổ đang mở.
bool _isTextInputFocused() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>() !=
    null;

class SpytifyFerrumApp extends StatefulWidget {
  const SpytifyFerrumApp({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SpytifyFerrumApp> createState() => _SpytifyFerrumAppState();
}

const bool _kMobilePreviewEnv = bool.fromEnvironment('MOBILE_PREVIEW');

class _SpytifyFerrumAppState extends State<SpytifyFerrumApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;
  late final TrayMenu _trayMenu = TrayMenu(widget.controller);
  bool _mobilePreview = _kMobilePreviewEnv;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onEscape);
    FocusManager.instance.addEarlyKeyEventHandler(_onPlaybackKey);
    Win32Bridge.setTrayActionHandler(
      (action) {
        switch (action) {
          case 'togglePause':
            widget.controller.togglePause();
          case 'prev':
            widget.controller.prevTrack();
          case 'next':
            widget.controller.nextTrack();
          case 'hidden':
            widget.controller.onHiddenToTray();
        }
      },
      onTrayMenu: _trayMenu.open,
      onOpenLink: widget.controller.openExternalLink,
    );
    _lifecycle = AppLifecycleListener(
      onShow: () => widget.controller.setAppVisible(true),
      onResume: () => widget.controller.setAppVisible(true),
      onHide: () => widget.controller.setAppVisible(false),
      onInactive: () => widget.controller.setAppVisible(false),
      onPause: () => widget.controller.setAppVisible(false),
    );
  }

  bool get _windowOpen => _navigator.currentState?.canPop() ?? false;

  bool _onEscape(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    // Ctrl+Shift+M bật/tắt khung giả lập iPhone 390x844 (chỉ ở chế độ debug/dev).
    if ((kDebugMode || _kMobilePreviewEnv) &&
        event.logicalKey == LogicalKeyboardKey.keyM &&
        HardwareKeyboard.instance.isControlPressed &&
        HardwareKeyboard.instance.isShiftPressed) {
      setState(() => _mobilePreview = !_mobilePreview);
      return true;
    }
    // Đang có cửa sổ thì Esc chỉ đóng cửa sổ đó, video phía sau giữ nguyên.
    if (event.logicalKey != LogicalKeyboardKey.escape || _windowOpen) {
      return false;
    }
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

  /// Phím phát nhạc phải chặn trước khi tới nút đang được chọn, nếu không một
  /// lần nhấn vừa phát hoặc tua nhạc vừa bấm hay chuyển sang nút khác.
  KeyEventResult _onPlaybackKey(KeyEvent event) {
    if (event is KeyUpEvent ||
        !widget.controller.snapshot.hasTrack ||
        HardwareKeyboard.instance.isControlPressed ||
        _isTextInputFocused()) {
      return KeyEventResult.ignored;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    final VoidCallback action;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space:
        // Nút đã chọn bằng Tab thì Space bấm nút đó.
        if (focused != null &&
            Actions.maybeFind<ActivateIntent>(focused) != null) {
          return KeyEventResult.ignored;
        }
        action = widget.controller.togglePause;
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight:
        // Cửa sổ đang mở và thanh trượt đang chọn tự dùng phím mũi tên.
        if (_windowOpen ||
            focused?.findAncestorWidgetOfExactType<Slider>() != null) {
          return KeyEventResult.ignored;
        }
        final back = event.logicalKey == LogicalKeyboardKey.arrowLeft;
        action = () => widget.controller.seekRelative(back ? -5 : 5);
      default:
        return KeyEventResult.ignored;
    }
    // Giữ phím chỉ tính một lần.
    if (event is KeyDownEvent) action();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onEscape);
    FocusManager.instance.removeEarlyKeyEventHandler(_onPlaybackKey);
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
          navigatorKey: _navigator,
          title: 'Spytify',
          debugShowCheckedModeBanner: false,
          theme: buildSpytifyThemeData(palette),
          builder: (context, child) {
            final themed = SpyIconTheme(
              set: widget.controller.iconSet,
              child: child!,
            );
            if (!_mobilePreview) return themed;
            return _MobilePreviewFrame(
              onClose: () => setState(() => _mobilePreview = false),
              child: themed,
            );
          },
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
        !controller.splashDone ||
        controller.updatePromptVisible ||
        kIsWeb) {
      return;
    }
    _startupOnboardingChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      if (!controller.shouldShowStartupOnboarding()) return;
      final firstLaunch = controller.isFirstLaunch;
      controller.markOnboardingSeenForCurrentVersion();
      showUpdateRecap(context, controller, firstLaunch: firstLaunch);
    });
  }

  Future<void> _promptLocalFile(BuildContext context) async {
    final path = await Win32Bridge.pickAudioFile();
    if (path == null) return;
    await controller.playLocal(path: path);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_isTextInputFocused()) return KeyEventResult.ignored;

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
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _buildShell(context),
    );
  }

  Widget _buildShell(BuildContext context) {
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
        body: Stack(
          children: [
            LiquidBackdrop(controller: controller),
            if (isMobile)
              SpyMobileShell(controller: controller)
            else
              // Karaoke và rạp hát lớn phủ kín cửa sổ nên phần còn lại chỉ ẩn đi, giữ nguyên
              // trạng thái để quay về đúng chỗ.
              SizedBox.expand(
                child: _HiddenPart(
                  hidden:
                      controller.karaokeOpen || controller.theatreFillsWindow,
                  child: BackdropGroup(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(
                                ShellMetrics.margin,
                              ),
                              child: SpySidebar(
                                controller: controller,
                                onPickFolder: _pickFolder,
                                onOpenAppearance: () =>
                                    showAppearanceDialog(context, controller),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                children: [
                                  SpyTopBar(controller: controller),
                                  Expanded(
                                    child: Stack(
                                      fit: StackFit.expand,
                                      // Vesper đứng sát thanh phát nhạc, thấp
                                      // hơn mép trang một chút.
                                      clipBehavior: Clip.none,
                                      children: [
                                        if (controller.section !=
                                            NavSection.spyjam)
                                          VesperPerch.reserve(
                                            context,
                                            controller,
                                            child: _buildActiveSection(),
                                          ),
                                        if (controller.spyJamMounted ||
                                            controller.section ==
                                                NavSection.spyjam)
                                          _HiddenPart(
                                            hidden:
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
                                        Positioned(
                                          right: 12,
                                          bottom: -12,
                                          child: VesperPerch(
                                            controller: controller,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      0,
                                      playerInPanel ? 0 : 12,
                                      ShellMetrics.margin,
                                      ShellMetrics.margin,
                                    ),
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
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (!isMobile && controller.karaokeOpen)
              Positioned.fill(child: KaraokeOverlay(controller: controller)),
            if (controller.standbyOpen)
              Positioned.fill(child: SpyStandbyScreen(controller: controller)),
            if (!isMobile &&
                (controller.miniTheatreOpen || controller.isLiveStream))
              MiniTheatreOverlay(
                controller: controller,
                playerBarHeight: playerBarHeight,
                hidden: !controller.miniTheatreOpen,
              ),
            if (controller.isRadioBotActive)
              RadioBotAudioHost(controller: controller),
            if (controller.inVoiceCall && controller.livekitRoomToken != null)
              LiveKitRoomHost(controller: controller),
            if (controller.pendingIncomingInvite != null)
              IncomingInviteOverlay(
                controller: controller,
                playerBarHeight: playerBarHeight,
              ),
            if (controller.unlockedWave != null &&
                !controller.karaokeOpen &&
                !controller.miniTheatreOpen)
              WaveUnlockNotice(controller: controller)
            else if (controller.announcement != null &&
                !controller.karaokeOpen &&
                !controller.miniTheatreOpen &&
                !controller.standbyOpen)
              AnnouncementNotice(controller: controller)
            else if (controller.themeInvite != null &&
                !controller.karaokeOpen &&
                !controller.miniTheatreOpen &&
                !controller.standbyOpen)
              ThemeInviteNotice(controller: controller),
            Positioned.fill(
              child: IgnorePointer(
                // Không để tuyết rơi lên video, lớp tuyết đã đọng thì giữ lại.
                child: Visibility(
                  visible: isMobile || !controller.theatreFillsWindow,
                  maintainState: true,
                  child: controller.palette.isLunar
                      ? LunarPetalsOverlay(controller: controller)
                      : ChristmasSnowOverlay(controller: controller),
                ),
              ),
            ),
            if (controller.updatePromptVisible)
              UpdatePrompt(controller: controller),
            SplashScreen(
              controller: controller,
              onDone: controller.markSplashDone,
            ),
            if (Win32Bridge.drawsWindowFrame && !isMobile)
              const _WindowResizeBorders(),
          ],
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

/// Ẩn một phần giao diện mà vẫn giữ trạng thái. Phần đang ẩn cũng không nhận
/// phím, vì [Offstage] vẫn để nút bên trong giữ tiêu điểm.
class _HiddenPart extends StatelessWidget {
  const _HiddenPart({required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: hidden,
    child: ExcludeFocus(excluding: hidden, child: child),
  );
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

/// Khung giả lập iPhone 390×844 dùng trong chế độ dev/debug (`Ctrl+Shift+M` hoặc
/// `--dart-define=MOBILE_PREVIEW=true`) để xem trước và thao tác trực tiếp giao
/// diện Mobile ngay trên Windows trước khi build IPA/APK.
class _MobilePreviewFrame extends StatelessWidget {
  const _MobilePreviewFrame({required this.onClose, required this.child});

  static const Size _phoneSize = Size(390, 844);
  static const EdgeInsets _safeArea = EdgeInsets.only(top: 47, bottom: 34);

  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final phoneMq = mq.copyWith(
      size: _phoneSize,
      padding: _safeArea,
      viewPadding: _safeArea,
      viewInsets: EdgeInsets.zero,
    );
    return ColoredBox(
      color: const Color(0xFF0A0B10),
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: FittedBox(
                fit: BoxFit.contain,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF171923),
                    borderRadius: BorderRadius.circular(56),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.16),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.72),
                        blurRadius: 48,
                        offset: const Offset(0, 20),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(46),
                    child: SizedBox(
                      width: _phoneSize.width,
                      height: _phoneSize.height,
                      child: Stack(
                        children: [
                          MediaQuery(data: phoneMq, child: child),
                          // Dynamic Island ở trên
                          Positioned(
                            top: 11,
                            left: (_phoneSize.width - 120) / 2,
                            child: IgnorePointer(
                              child: Container(
                                width: 120,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: Colors.black,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                              ),
                            ),
                          ),
                          // Thanh Home Indicator ở dưới
                          Positioned(
                            bottom: 8,
                            left: (_phoneSize.width - 134) / 2,
                            child: IgnorePointer(
                              child: Container(
                                width: 134,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.38),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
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
          Positioned(
            top: 14,
            right: 16,
            child: Material(
              color: const Color(0xFF181B26),
              borderRadius: BorderRadius.circular(99),
              child: InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: onClose,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.phone_iphone_rounded,
                        size: 16,
                        color: Color(0xFFFF4163),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'iPhone 390×844 · Ctrl+Shift+M',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
