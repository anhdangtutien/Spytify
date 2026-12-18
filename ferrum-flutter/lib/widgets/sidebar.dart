import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/app_strings.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';

class SpySidebar extends StatelessWidget {
  const SpySidebar({
    super.key,
    required this.palette,
    required this.expanded,
    required this.activeSection,
    required this.onToggleExpand,
    required this.onSelect,
    this.locale = 'vi',
    this.favoritesCount = 0,
    this.albumsCount = 0,
    this.localCount = 0,
    this.libraryTab = 0,
    this.onSelectLibraryTab,
    this.onPickFolder,
    this.searchFilter = 'all',
    this.onSourceFilter,
    this.inVoiceCall = false,
    this.version = '0.0.1',
  });

  final SpyPalette palette;
  final bool expanded;
  final NavSection activeSection;
  final VoidCallback onToggleExpand;
  final ValueChanged<NavSection> onSelect;
  final String locale;
  final int favoritesCount;
  final int albumsCount;
  final int localCount;
  final int libraryTab;
  final ValueChanged<int>? onSelectLibraryTab;
  final VoidCallback? onPickFolder;
  final String searchFilter;
  final ValueChanged<String>? onSourceFilter;
  final bool inVoiceCall;
  final String version;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(locale);
    final width = expanded ? 224.0 : 64.0;
    final showExpanded = expanded;

    final sideBarBody = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: width,
      decoration: BoxDecoration(
        color: palette.sidebarBg,
        border: Border(right: BorderSide(color: palette.border)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final expanded = showExpanded && constraints.maxWidth >= 150;
          return ClipRect(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BrandHeader(
                  palette: palette,
                  expanded: expanded,
                  onToggleExpand: onToggleExpand,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Column(
                    children: [
                      _NavItem(
                        palette: palette,
                        expanded: expanded,
                        icon: 'audio-lines',
                        label: s.homeNav,
                        selected: activeSection == NavSection.home,
                        onTap: () => onSelect(NavSection.home),
                      ),
                      const SizedBox(height: 2),
                      _NavItem(
                        palette: palette,
                        expanded: expanded,
                        icon: 'search',
                        label: s.search,
                        selected: activeSection == NavSection.search,
                        onTap: () => onSelect(NavSection.search),
                      ),
                      const SizedBox(height: 2),
                      _NavItem(
                        palette: palette,
                        expanded: expanded,
                        icon: 'spytify_mark',
                        label: s.spyjam,
                        selected: activeSection == NavSection.spyjam,
                        liveBadge: inVoiceCall,
                        onTap: () => onSelect(NavSection.spyjam),
                      ),
                    ],
                  ),
                ),
                if (expanded)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.librarySection,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.9,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 26,
                          height: 26,
                          child: IconButton(
                            tooltip: 'Chọn thư mục',
                            onPressed: onPickFolder,
                            padding: EdgeInsets.zero,
                            iconSize: 14,
                            color: palette.textMuted,
                            icon: SpyIcon(
                              'folder',
                              size: 14,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Divider(height: 1, color: palette.border),
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      children: [
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'layers',
                          label: s.myAlbums,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 3,
                          count: albumsCount,
                          onTap: () {
                            onSelectLibraryTab?.call(3);
                          },
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'hard-drive',
                          label: s.localMusic,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 2,
                          count: localCount,
                          onTap: () {
                            onSelectLibraryTab?.call(2);
                          },
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'spytify_mark',
                          label: s.catalog,
                          selected: activeSection == NavSection.catalog,
                          onTap: () => onSelect(NavSection.catalog),
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'youtube',
                          label: s.youTube,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 4,
                          onTap: () => onSelectLibraryTab?.call(4),
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'soundcloud',
                          label: s.soundCloud,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 5,
                          onTap: () => onSelectLibraryTab?.call(5),
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'audius',
                          label: s.audius,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 6,
                          onTap: () => onSelectLibraryTab?.call(6),
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'heart',
                          label: s.favorites,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 0,
                          count: favoritesCount,
                          onTap: () {
                            onSelectLibraryTab?.call(0);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: palette.border),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: expanded ? 14 : 4,
                    vertical: 8,
                  ),
                  child: expanded
                      ? Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Spytify Client',
                                style: TextStyle(
                                  fontSize: 10,

                                  color: palette.textMuted,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: palette.surfaceElevated.withValues(
                                  alpha: 0.55,
                                ),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: palette.borderStrong),
                              ),
                              child: Text(
                                'v$version',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Center(
                          child: Text(
                            'v$version',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w700,

                              color: palette.textMuted,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (!palette.isGlass) return sideBarBody;
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: sideBarBody,
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({
    required this.palette,
    required this.expanded,
    required this.onToggleExpand,
  });

  final SpyPalette palette;
  final bool expanded;
  final VoidCallback onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final boxSize = expanded ? 36.0 : 40.0;
    final markSize = boxSize * 0.74;
    final logo = Container(
      width: boxSize,
      height: boxSize,
      decoration: BoxDecoration(
        color: palette.isLight
            ? palette.surfaceElevated
            : const Color(0xD914141E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.accent.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
            color: palette.accent.withValues(alpha: 0.22),
            blurRadius: 14,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: SpyIcon('spytify_mark', size: markSize, color: palette.accent),
    );

    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: Tooltip(
            message: 'Mở rộng menu',
            child: InkWell(
              onTap: onToggleExpand,
              borderRadius: BorderRadius.circular(12),
              child: logo,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 10, 15),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          logo,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Spytify',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: palette.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: palette.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'SPY MUSIC',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,

                    color: palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Thu gọn menu',
            onPressed: onToggleExpand,
            constraints: const BoxConstraints(
              minWidth: 30,
              minHeight: 30,
              maxWidth: 32,
              maxHeight: 32,
            ),
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: SpyIcon(
              'panel-left-close',
              size: 16,
              color: palette.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.palette,
    required this.expanded,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.liveBadge = false,
  });

  final SpyPalette palette;
  final bool expanded;
  final String icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;
  final bool liveBadge;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      height: 36,
      padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 0),
      decoration: BoxDecoration(
        color: selected
            ? (palette.isLight
                  ? palette.surfaceElevated
                  : palette.surfaceElevated.withValues(alpha: 0.85))
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: selected
            ? Border.all(color: palette.borderStrong)
            : Border.all(color: Colors.transparent),
      ),
      child: Row(
        mainAxisAlignment: expanded
            ? MainAxisAlignment.start
            : MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              SpyIcon(
                icon,
                size: icon == 'spytify_mark' ? 18 : 16,
                color: selected ? palette.accent : palette.textMuted,
              ),
              if (!expanded && liveBadge)
                Positioned(
                  right: -3,
                  top: -2,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: palette.success,
                      shape: BoxShape.circle,
                      border: Border.all(color: palette.sidebarBg, width: 1.2),
                    ),
                  ),
                ),
            ],
          ),
          if (expanded) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? palette.textPrimary : palette.textSecondary,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (liveBadge)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: palette.success.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: palette.success.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  'LIVE',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: palette.success,
                  ),
                ),
              )
            else if (count != null && count! > 0)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  '$count',
                  style: TextStyle(fontSize: 10, color: palette.textMuted),
                ),
              ),
          ],
        ],
      ),
    );

    return Tooltip(
      message: expanded ? '' : label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: content,
      ),
    );
  }
}
