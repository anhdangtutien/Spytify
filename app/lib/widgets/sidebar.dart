import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/l10n/app_strings.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/liquid_glass_slider.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/tour_target.dart';

/// Menu bên trái: một tấm kính nổi, thu gọn thành cột biểu tượng có nhãn hoặc
/// mở rộng để thấy cả các mục trong kho nhạc.
class SpySidebar extends StatelessWidget {
  const SpySidebar({
    super.key,
    required this.controller,
    required this.onPickFolder,
    required this.onOpenAppearance,
  });

  final FerrumController controller;
  final VoidCallback onPickFolder;
  static const Duration resizeDuration = Duration(milliseconds: 180);
  static const Curve resizeCurve = Curves.easeOutCubic;

  final VoidCallback onOpenAppearance;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final expanded = c.sidebarExpanded;
    return AnimatedContainer(
      duration: resizeDuration,
      curve: resizeCurve,
      width: expanded ? ShellMetrics.panelWidth : ShellMetrics.railWidth,
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: 36,
        child: LayoutBuilder(
          // Chỉ đổi bố cục khi tấm kính đã đủ rộng, tránh tràn chữ lúc kéo giãn.
          builder: (context, constraints) =>
              expanded && constraints.maxWidth >= 200
              ? _buildPanel(p)
              : _buildRail(p),
        ),
      ),
    );
  }

  AppStrings get _strings => AppStrings.of(controller.locale);

  List<_LibraryEntry> get _libraryEntries {
    final c = controller;
    final s = _strings;
    return [
      _LibraryEntry('layers', s.myAlbums, 3, c.albums.length),
      _LibraryEntry('heart', s.favorites, 0, c.favorites.length),
      _LibraryEntry('hard-drive', s.localMusic, 2, c.localTracks.length),
      _LibraryEntry(
        'audio-lines',
        tr('Nghe gần đây', 'Recently played'),
        1,
        c.history.length,
      ),
      _LibraryEntry('spytify_mark', s.catalog, 7, 0),
    ];
  }

  bool _isSelected(_LibraryEntry entry) =>
      controller.section == NavSection.library &&
      controller.libraryTab == entry.tab;

  void _openEntry(_LibraryEntry entry) {
    final tab = entry.tab;
    if (tab == null) {
      controller.setLibraryTab(7);
      return;
    }
    if (tab == 3 &&
        controller.section == NavSection.library &&
        controller.libraryTab == 3) {
      controller.closeAlbum();
    } else if (tab == 1 &&
        controller.section == NavSection.library &&
        controller.libraryTab == 1) {
      controller.closeRecentBucket();
    }
    controller.setLibraryTab(tab);
  }

  Widget _buildRail(SpyPalette p) {
    final c = controller;
    final s = _strings;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: 8),
                IconButton(
                  tooltip: tr('Mở rộng menu', 'Expand menu'),
                  onPressed: c.toggleSidebar,
                  iconSize: 44,
                  icon: SpyIcon('spytify_mark', size: 44, color: p.textPrimary),
                ),
                const SizedBox(height: 8),
                () {
                  final useLiquid =
                      p.isLiquidGlass && !c.profile.lowPowerEffects;
                  final railIdx = switch (c.section) {
                    NavSection.home => 0,
                    NavSection.search => 1,
                    NavSection.library || NavSection.catalog => 2,
                    NavSection.spyjam => 3,
                    NavSection.settings => -1,
                  };
                  final col = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _RailItem(
                        palette: p,
                        icon: 'audio-lines',
                        label: s.homeShort,
                        selected: c.section == NavSection.home,
                        liquidMode: useLiquid,
                        onTap: () => c.setSection(NavSection.home),
                      ),
                      _RailItem(
                        palette: p,
                        icon: 'search',
                        label: s.search,
                        selected: c.section == NavSection.search,
                        liquidMode: useLiquid,
                        onTap: () => c.setSection(NavSection.search),
                      ),
                      Builder(
                        builder: (context) => TourTarget(
                          spot: TourSpot.library,
                          child: _RailItem(
                            palette: p,
                            icon: 'library',
                            label: s.libraryShort,
                            selected:
                                c.section == NavSection.library ||
                                c.section == NavSection.catalog,
                            liquidMode: useLiquid,
                            onTap: () => _openLibraryMenu(context, p),
                          ),
                        ),
                      ),
                      TourTarget(
                        spot: TourSpot.spyJam,
                        child: _RailItem(
                          palette: p,
                          icon: 'spyjam',
                          label: s.spyjam,
                          selected: c.section == NavSection.spyjam,
                          live: c.inVoiceCall,
                          badgeCount: c.unreadMessageCount,
                          liquidMode: useLiquid,
                          onTap: () => c.setSection(NavSection.spyjam),
                        ),
                      ),
                    ],
                  );
                  if (!useLiquid) return col;
                  return SizedBox(
                    height: 68.0 * 4,
                    child: LiquidGlassSlidingBar(
                      palette: p,
                      axis: Axis.vertical,
                      itemCount: 4,
                      selectedIndex: railIdx,
                      radius: 22,
                      inset: const EdgeInsets.fromLTRB(3, 0, 3, 6),
                      child: col,
                    ),
                  );
                }(),
              ],
            ),
          ),
        ),
        TourTarget(
          spot: TourSpot.appearance,
          child: _RailItem(
            palette: p,
            icon: 'appearance',
            label: s.appearance,
            selected: false,
            onTap: onOpenAppearance,
          ),
        ),
        _RailItem(
          palette: p,
          icon: 'settings',
          label: s.settings,
          selected: c.section == NavSection.settings,
          onTap: () => c.setSection(NavSection.settings),
        ),
      ],
    );
  }

  Future<void> _openLibraryMenu(BuildContext context, SpyPalette p) async {
    final entry = await showSpyAnchoredPopover<_LibraryEntry>(
      anchorContext: context,
      palette: p,
      beside: true,
      minWidth: 220,
      items: [
        for (final entry in _libraryEntries)
          SpyPopoverItem(
            value: entry,
            label: entry.label,
            selected: _isSelected(entry),
            leading: _NavIcon(entry.icon, size: 18, color: p.textSecondary),
          ),
      ],
    );
    if (entry != null) _openEntry(entry);
  }

  Widget _panelEntry(SpyPalette p, _LibraryEntry entry) => _PanelItem(
    palette: p,
    icon: entry.icon,
    label: entry.label,
    count: entry.count,
    selected: _isSelected(entry),
    onTap: () => _openEntry(entry),
  );

  Widget _buildPanel(SpyPalette p) {
    final c = controller;
    final s = _strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 6, 6),
          child: Row(
            children: [
              SpyIcon('spytify_mark', size: 34, color: p.textPrimary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Spytify',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: spyDisplayStyle(p, size: 24),
                ),
              ),
              IconButton(
                tooltip: tr('Thu gọn menu', 'Collapse menu'),
                onPressed: c.toggleSidebar,
                iconSize: 20,
                color: p.textSecondary,
                icon: const Icon(Icons.keyboard_double_arrow_left_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PanelItem(
                  palette: p,
                  icon: 'audio-lines',
                  label: s.homeShort,
                  selected: c.section == NavSection.home,
                  onTap: () => c.setSection(NavSection.home),
                ),
                _PanelItem(
                  palette: p,
                  icon: 'search',
                  label: s.search,
                  selected: c.section == NavSection.search,
                  onTap: () => c.setSection(NavSection.search),
                ),
                TourTarget(
                  spot: TourSpot.spyJam,
                  child: _PanelItem(
                    palette: p,
                    icon: 'spyjam',
                    label: s.spyjam,
                    selected: c.section == NavSection.spyjam,
                    live: c.inVoiceCall,
                    badgeCount: c.unreadMessageCount,
                    onTap: () => c.setSection(NavSection.spyjam),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 12, top: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.libraryShort,
                          style: spyDisplayStyle(p, size: 18),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Chọn thư mục', 'Choose folder'),
                        onPressed: onPickFolder,
                        iconSize: 18,
                        color: p.textSecondary,
                        icon: const Icon(Icons.create_new_folder_outlined),
                      ),
                    ],
                  ),
                ),
                for (final entry in _libraryEntries)
                  entry.tab == 3
                      ? TourTarget(
                          spot: TourSpot.library,
                          child: _panelEntry(p, entry),
                        )
                      : _panelEntry(p, entry),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TourTarget(
                spot: TourSpot.appearance,
                child: _PanelItem(
                  palette: p,
                  icon: 'appearance',
                  label: s.appearance,
                  selected: false,
                  onTap: onOpenAppearance,
                ),
              ),
              _PanelItem(
                palette: p,
                icon: 'settings',
                label: s.settings,
                selected: c.section == NavSection.settings,
                onTap: () => c.setSection(NavSection.settings),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Text(
            kSpytifyVersionLabel,
            style: TextStyle(fontSize: 12, color: p.textMuted),
          ),
        ),
      ],
    );
  }
}

class _LibraryEntry {
  const _LibraryEntry(this.icon, this.label, this.tab, this.count);

  final String icon;
  final String label;

  /// Thẻ trong Kho nhạc, null với Spytify Artist vì đó là một trang riêng.
  final int? tab;
  final int count;
}

class _NavIcon extends StatelessWidget {
  const _NavIcon(this.name, {required this.size, required this.color});

  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final IconData? data = switch (name) {
      'audio-lines' => Icons.graphic_eq_rounded,
      'search' => Icons.search_rounded,
      'library' => Icons.library_music_outlined,
      'spyjam' => Icons.forum_outlined,
      'appearance' => Icons.palette_outlined,
      'settings' => Icons.settings_outlined,
      'layers' => Icons.layers_outlined,
      'hard-drive' => Icons.storage_rounded,
      'heart' => Icons.favorite_border_rounded,
      _ => null,
    };
    return data == null
        ? SpyIcon(name, size: size, color: color)
        : Icon(data, size: size, color: color);
  }
}

/// Phần chung của hai kiểu mục menu: rê chuột, bàn phím và nền khi được chọn.
class _NavSurface extends StatelessWidget {
  const _NavSurface({
    required this.palette,
    required this.selected,
    required this.radius,
    required this.onTap,
    required this.child,
  });

  final SpyPalette palette;
  final bool selected;
  final double radius;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? palette.accent : Colors.transparent,
        borderRadius: shape,
        child: InkWell(
          borderRadius: shape,
          hoverColor: palette.border,
          onTap: onTap,
          child: child,
        ),
      ),
    );
  }
}

class _LiveDot extends StatelessWidget {
  const _LiveDot({required this.palette});

  final SpyPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        color: palette.success,
        shape: BoxShape.circle,
        border: Border.all(color: palette.canvas, width: 1.5),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.palette,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.live = false,
    this.badgeCount = 0,
    this.liquidMode = false,
  });

  final SpyPalette palette;
  final String icon;
  final String label;
  final bool selected;
  final bool live;
  final int badgeCount;
  final bool liquidMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? (liquidMode ? palette.textPrimary : palette.onAccent)
        : palette.textPrimary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(3, 0, 3, 6),
      child: _NavSurface(
        palette: palette,
        selected: selected && !liquidMode,
        radius: 22,
        onTap: onTap,
        child: SizedBox(
          height: 62,
          width: double.infinity,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  _NavIcon(icon, size: 22, color: color),
                  if (badgeCount > 0)
                    Positioned(
                      right: -10,
                      top: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        decoration: BoxDecoration(
                          color: palette.danger,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: palette.canvas, width: 1.5),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          badgeCount > 99 ? '99+' : '$badgeCount',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.0,
                          ),
                        ),
                      ),
                    )
                  else if (live)
                    Positioned(
                      right: -5,
                      top: -3,
                      child: _LiveDot(palette: palette),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PanelItem extends StatelessWidget {
  const _PanelItem({
    required this.palette,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count = 0,
    this.live = false,
    this.badgeCount = 0,
  });

  final SpyPalette palette;
  final String icon;
  final String label;
  final bool selected;
  final int count;
  final bool live;
  final int badgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? palette.onAccent : palette.textPrimary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: _NavSurface(
        palette: palette,
        selected: selected,
        radius: 20,
        onTap: onTap,
        child: SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                _NavIcon(icon, size: 19, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 20,
                      minHeight: 20,
                    ),
                    decoration: BoxDecoration(
                      color: palette.danger,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.0,
                      ),
                    ),
                  )
                else if (live)
                  _LiveDot(palette: palette)
                else if (count > 0)
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 13,
                      color: selected ? color : palette.textMuted,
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
