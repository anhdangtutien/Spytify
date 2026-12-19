import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/screens/catalog_screen.dart';
import 'package:spytify_ferrum/screens/home_screen.dart';
import 'package:spytify_ferrum/screens/library_screen.dart';
import 'package:spytify_ferrum/screens/search_screen.dart';
import 'package:spytify_ferrum/screens/settings_screen.dart';
import 'package:spytify_ferrum/screens/spyjam_screen.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/frb_generated.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/christmas_snow_overlay.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/karaoke_modal.dart';
import 'package:spytify_ferrum/widgets/liquid_backdrop.dart';
import 'package:spytify_ferrum/widgets/mini_theatre_overlay.dart';
import 'package:spytify_ferrum/widgets/mobile_shell.dart';
import 'package:spytify_ferrum/widgets/onboarding_modal.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart';
import 'package:spytify_ferrum/widgets/sidebar.dart';
import 'package:spytify_ferrum/widgets/splash_screen.dart';
import 'package:spytify_ferrum/widgets/top_bar.dart';
import 'package:spytify_ferrum/widgets/visualizer_strip.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var rustReady = false;
  String? initError;
  if (!kIsWeb && Platform.isWindows) {
    try {
      await RustLib.init(
        externalLibrary: ExternalLibrary.open('ferrum_core.dll'),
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
  await controller.bootstrap();
  runApp(SpytifyFerrumApp(controller: controller));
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
          title: 'Spytify Ferrum',
          debugShowCheckedModeBanner: false,
          theme: buildSpytifyThemeData(palette),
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
      try {
        final appData = Platform.environment['APPDATA'];
        if (appData == null || appData.isEmpty) return;
        final flagDir = Directory('$appData\\snutify');
        final flagFile = File('${flagDir.path}\\ferrum_onboarding_v001.flag');
        if (flagFile.existsSync()) return;
        flagDir.createSync(recursive: true);
        flagFile.writeAsStringSync('seen');
        showOnboardingModal(context, controller);
      } catch (_) {}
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
    if (ctrl && key == LogicalKeyboardKey.keyK) {
      controller.setSection(NavSection.search);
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

  Widget _buildIdleFooter() {
    final p = controller.palette;
    final snap = controller.snapshot;
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: p.chrome,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          if (snap.hasTrack) ...[
            InkWell(
              onTap: controller.togglePause,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Icon(
                  snap.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 16,
                  color: p.accent,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                snap.artist.isNotEmpty
                    ? '${snap.title} — ${snap.artist}'
                    : snap.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
            ),
          ] else
            Text(
              'Chưa phát bài hát',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: p.textSecondary,
              ),
            ),
          const Spacer(),
          InkWell(
            onTap: () => controller.setPlayerBarOpen(true),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Mở thanh phát nhạc',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: p.textMuted,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_up_rounded,
                    size: 15,
                    color: p.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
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
        !controller.playerBarHidden;
    final playerBarHeight = showPlayerBar
        ? (controller.miniPlayerMode ? 54.0 : 52.0)
        : 32.0;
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
              Column(
                children: [
                  SpyTopBar(controller: controller),
                  Expanded(
                    child: Row(
                      children: [
                        SpySidebar(
                          palette: p,
                          expanded: controller.sidebarExpanded,
                          activeSection: controller.section,
                          locale: controller.locale,
                          favoritesCount: controller.favorites.length,
                          albumsCount: controller.albums.length,
                          localCount: controller.localTracks.length,
                          libraryTab: controller.libraryTab,
                          searchFilter: controller.searchFilter,
                          inVoiceCall: controller.inVoiceCall,
                          version: kSpytifyFerrumVersion,
                          onToggleExpand: controller.toggleSidebar,
                          onSelect: controller.setSection,
                          onSelectLibraryTab: controller.setLibraryTab,
                          onPickFolder: _pickFolder,
                          onSourceFilter: (filter) {
                            controller.setSection(NavSection.search);
                            controller.setSearchFilter(filter);
                          },
                        ),
                        Expanded(
                          child: ColoredBox(
                            color: p.background,
                            child: Column(
                              children: [
                                if (controller.section != NavSection.spyjam)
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
                                Expanded(child: _buildActiveSection()),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => ClipRect(
                      child: SizeTransition(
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
                    ),
                    child: showPlayerBar
                        ? KeyedSubtree(
                            key: const ValueKey('player-bar-open'),
                            child: PlayerBar(
                              controller: controller,
                              onOpenLocalPrompt: () =>
                                  _promptLocalFile(context),
                            ),
                          )
                        : KeyedSubtree(
                            key: const ValueKey('player-bar-hidden'),
                            child: _buildIdleFooter(),
                          ),
                  ),
                ],
              ),
            if (!isMobile && controller.karaokeOpen)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                bottom: playerBarHeight,
                child: KaraokeOverlay(controller: controller),
              ),
            if (!isMobile && controller.miniTheatreOpen)
              MiniTheatreOverlay(
                controller: controller,
                playerBarHeight: playerBarHeight,
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: ChristmasSnowOverlay(controller: controller),
              ),
            ),
            SplashScreen(controller: controller),
            if (!kIsWeb && Platform.isWindows && !isMobile)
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
        return SpyJamScreen(controller: controller);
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
    return Scaffold(
      backgroundColor: p.chrome,
      body: Container(
        decoration: BoxDecoration(
          color: p.isGlass ? p.surface.withValues(alpha: 0.55) : p.surface,
          border: Border.all(color: p.border),
        ),
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 104,
                height: 104,
                child: SpyCoverImage(
                  url: snap.coverArt,
                  assetPath: coverAsset,
                  fit: BoxFit.cover,
                  fallback: Container(
                    color: p.surfaceElevated,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.music_note_rounded,
                      size: 34,
                      color: p.textMuted,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          snap.hasTrack && snap.title.isNotEmpty
                              ? snap.title
                              : 'Chưa phát bài hát',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      Listener(
                        onPointerDown: (_) => Win32Bridge.dragWindow(),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            size: 16,
                            color: p.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    snap.hasTrack ? snap.artist : '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Bài trước',
                        onPressed: c.prevTrack,
                        iconSize: 18,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        color: p.textSecondary,
                        icon: const Icon(Icons.skip_previous_rounded),
                      ),
                      InkWell(
                        onTap: c.togglePause,
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: p.accent,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            snap.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 19,
                            color: p.onAccent,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Bài tiếp',
                        onPressed: c.nextTrack,
                        iconSize: 18,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        color: p.textSecondary,
                        icon: const Icon(Icons.skip_next_rounded),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Thoát Mini Player nổi',
                        onPressed: c.toggleFloatingMiniPlayer,
                        iconSize: 16,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        color: p.textSecondary,
                        icon: const Icon(Icons.fullscreen_exit_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
