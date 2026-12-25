import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/l10n/app_strings.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/avatar_crop_dialog.dart';
import 'package:spytify_ferrum/widgets/hover_impact.dart';
import 'package:spytify_ferrum/widgets/onboarding_modal.dart';
import 'package:spytify_ferrum/widgets/recap_modal.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const Map<int, String> _sectionKeywords = {
    1: 'ho so giao dien theme mau nhan accent giang sinh christmas noel tuyet snow liquid glass kinh dark light avatar ten hien thi tieu su bio profile display',
    2: 'thong tin tai khoan account username email dang nhap google mat khau password phone sdt',
    3: 'trang thai bao mat 2fa totp xac thuc security status verify',
    4: 'phat nhac am thanh audio equalizer eq crossfade chuyen bai am luong volume visualizer song nhac lossless karaoke',
    5: 'tai xuong luu tru download storage local thu muc folder mp3 m4a mp4 cache bo nho dem offline',
    6: 'dong bo dam may cloud sao luu backup json khoi phuc restore export import album',
    7: 'he thong cap nhat system update discord rich presence rpc khay he thong tray minimize khoi dong startup windows fps hieu nang remote',
    8: 'ngon ngu language tieng viet english vi en',
    9: 'lich su thong ke history stats recap top artist nghe gan day',
    10: 'ho tro lien he support contact ticket bao loi report github huong dan onboarding tour phien ban version',
  };

  static String _normalizeSearchText(String input) {
    var s = input.toLowerCase();
    const groups = <String, String>{
      'a': 'àáạảãâầấậẩẫăằắặẳẵ',
      'e': 'èéẹẻẽêềếệểễ',
      'i': 'ìíịỉĩ',
      'o': 'òóọỏõôồốộổỗơờớợởỡ',
      'u': 'ùúụủũưừứựửữ',
      'y': 'ỳýỵỷỹ',
      'd': 'đ',
    };
    groups.forEach((plain, accented) {
      for (var i = 0; i < accented.length; i++) {
        s = s.replaceAll(accented[i], plain);
      }
    });
    return s;
  }

  static const List<(int, String)> _railLabels = [
    (1, 'Hồ sơ & giao diện'),
    (2, 'Thông tin tài khoản'),
    (3, 'Trạng thái tài khoản'),
    (4, 'Phát nhạc & Âm thanh'),
    (5, 'Tải xuống & lưu trữ'),
    (6, 'Đồng bộ đám mây & sao lưu'),
    (7, 'Hệ thống & cập nhật'),
    (8, 'Ngôn ngữ'),
    (9, 'Lịch sử & thống kê'),
    (10, 'Hỗ trợ & Liên hệ'),
  ];

  bool _railMatchesQuery(int rail, String label, String query) {
    final normQ = _normalizeSearchText(query.trim());
    if (normQ.isEmpty) return true;
    final normLabel = _normalizeSearchText(label);
    final normKw = _normalizeSearchText(_sectionKeywords[rail] ?? '');
    return normLabel.contains(normQ) || normKw.contains(normQ);
  }

  final TextEditingController _totpCodeController = TextEditingController();
  final TextEditingController _settingsSearchCtrl = TextEditingController();
  String _settingsQuery = '';
  int _selectedCategory = 1;
  final ScrollController _scrollController = ScrollController();
  final ScrollController _historyScrollCtrl = ScrollController();
  final GlobalKey _scrollViewportKey = GlobalKey();
  bool _isProgrammaticScroll = false;
  final Map<int, GlobalKey> _sectionKeys = {
    for (var i = 1; i <= 10; i++) i: GlobalKey(),
  };
  bool _backgroundPlayback = true;
  bool _showGuideAfterUpdate = true;
  String _bioText = 'Đang khám phá âm nhạc trên Spytify.';
  bool _editingBio = false;
  final TextEditingController _bioCtrl = TextEditingController();
  String _phoneText = '';

  void _onScroll() {
    if (_isProgrammaticScroll || !mounted || !_scrollController.hasClients) {
      return;
    }
    final pos = _scrollController.position;
    if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 24) {
      if (_selectedCategory != 10) {
        setState(() => _selectedCategory = 10);
      }
      return;
    }
    final viewportBox =
        _scrollViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached) return;
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;

    var active = 1;
    for (var i = 1; i <= 10; i++) {
      final box =
          _sectionKeys[i]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final dy = box.localToGlobal(Offset.zero).dy - viewportTop;
      if (dy <= 120) {
        active = i;
      }
    }
    if (active != _selectedCategory) {
      setState(() => _selectedCategory = active);
    }
  }

  void _jumpToCategory(int rail) {
    setState(() => _selectedCategory = rail);
    _isProgrammaticScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _sectionKeys[rail]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: 0.02,
        ).whenComplete(() {
          if (mounted) _isProgrammaticScroll = false;
        });
      } else {
        _isProgrammaticScroll = false;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    final savedBio = widget.controller.profileBio.trim();
    if (savedBio.isNotEmpty) {
      _bioText = savedBio;
    }
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _historyScrollCtrl.dispose();
    _totpCodeController.dispose();
    _settingsSearchCtrl.dispose();
    _bioCtrl.dispose();
    super.dispose();
  }

  void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showEditFieldDialog(
    BuildContext context,
    SpyPalette p, {
    required String title,
    required String initialValue,
    required ValueChanged<String> onSave,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.dialogSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.borderStrong),
        ),
        title: Text(
          title,
          style: TextStyle(fontSize: 15, color: p.textPrimary),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(fontSize: 13, color: p.textPrimary),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: p.background,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Hủy', style: TextStyle(color: p.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
            ),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved != null) onSave(saved);
  }

  Future<void> _showDeleteAccountDialog(
    BuildContext context,
    SpyPalette p,
    FerrumController c,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.dialogSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border),
        ),
        title: Text(
          'Xóa tài khoản vĩnh viễn?',
          style: TextStyle(fontSize: 15, color: p.danger),
        ),
        content: Text(
          'Hành động này sẽ đăng xuất và xóa toàn bộ phiên cục bộ trên thiết bị này. Dữ liệu đám mây không thể khôi phục sau khi xóa.',
          style: TextStyle(fontSize: 13, height: 1.5, color: p.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Hủy', style: TextStyle(color: p.textSecondary)),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              if (c.authSession.authenticated) c.signOut();
              _toast(context, 'Đã xóa dữ liệu phiên cục bộ trên thiết bị.');
            },
            style: FilledButton.styleFrom(
              backgroundColor: p.danger,
              foregroundColor: Colors.white,
            ),
            child: const Text('Xóa tài khoản'),
          ),
        ],
      ),
    );
  }

  void _showShortcutsDialog(BuildContext context, SpyPalette p) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.dialogSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border),
        ),
        title: Text(
          'Phím tắt điều khiển Desktop',
          style: TextStyle(fontSize: 15, color: p.textPrimary),
        ),
        content: Text(
          '• Space: Phát / Tạm dừng\n'
          '• Ctrl + ← / →: Bài trước / Bài tiếp\n'
          '• Ctrl + ↑ / ↓: Tăng / Giảm âm lượng (±5%)\n'
          '• M: Tắt / Bật tiếng nhanh\n'
          '• Ctrl + K: Mở nhanh Tìm kiếm đa nguồn',
          style: TextStyle(fontSize: 13, height: 1.55, color: p.textSecondary),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
            ),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  (String, String) _headerForCategory(
    int rail,
    AppStrings strings,
    String loc,
  ) {
    final isEn = loc == 'en';
    return switch (rail) {
      1 => (
        isEn ? 'Profile & Appearance' : 'Hồ sơ & giao diện',
        isEn ? 'Customize your avatar, accent color and theme mode.' : 'Tùy biến hình đại diện, màu sắc chủ đạo và chế độ giao diện sáng hoặc tối.',
      ),
      2 => (
        isEn ? 'Account Information' : 'Thông tin tài khoản',
        isEn ? 'Manage username, contact info and Spytify security status.' : 'Quản lý tên người dùng, thông tin liên hệ và trạng thái xác thực tài khoản Spytify.',
      ),
      3 => (
        isEn ? 'Account Status' : 'Trạng thái tài khoản',
        isEn ? 'Inspect compliance tier, trust status and local SQLite sync.' : 'Kiểm tra mức độ tuân thủ, độ tin cậy và trạng thái đồng bộ cơ sở dữ liệu.',
      ),
      4 => (
        isEn ? 'Playback & Audio' : 'Phát nhạc & Âm thanh',
        isEn
            ? 'Adjust master volume, smooth Crossfade, background playback and FPS tier.'
            : 'Điều chỉnh âm lượng phát nhạc chính, chuyển bài mượt (Crossfade) và phát nền.',
      ),
      5 => (
        isEn ? 'Downloads & Storage' : 'Tải xuống & lưu trữ',
        isEn
            ? 'Configure offline download folder and local cache storage.'
            : 'Cấu hình thư mục lưu nhạc ngoại tuyến khi tải về máy tính.',
      ),
      6 => (
        isEn ? 'Cloud Sync & Backup' : 'Đồng bộ đám mây & sao lưu',
        isEn
            ? 'Sync albums, avatar and listening history across devices, or export JSON.'
            : 'Đồng bộ album, ảnh đại diện và lịch sử nghe nhạc giữa các thiết bị, hoặc xuất tệp sao lưu JSON.',
      ),
      7 => (
        isEn ? 'System & Updates' : 'Hệ thống & cập nhật',
        isEn
            ? 'Manage app updates, background mode and Windows startup.'
            : 'Cập nhật ứng dụng, chạy nền và khởi động cùng Windows.',
      ),
      8 => (
        isEn ? 'Language' : 'Ngôn ngữ',
        isEn
            ? 'Select display language for interface, menus and notifications.'
            : 'Chọn ngôn ngữ hiển thị cho giao diện, menu và thông báo.',
      ),
      9 => (
        isEn ? 'History & Statistics' : 'Lịch sử & thống kê',
        isEn
            ? 'Summary of listening activity, top artists and recently played tracks.'
            : 'Tổng hợp hoạt động nghe nhạc, nghệ sĩ được nghe nhiều nhất và các bài hát gần đây.',
      ),
      10 => (
        isEn ? 'Support & Contact' : 'Hỗ trợ & Liên hệ',
        isEn ? 'Spytify version info, developer channels and bug reports.' : 'Thông tin phiên bản Spytify, kênh liên hệ trực tiếp với nhà phát triển và báo lỗi.',
      ),
      _ => (
        strings.settingsTitle,
        'Hiệu năng GPU, Spy Themes, Tài khoản Cloud, Cập nhật & Spytify Recap.',
      ),
    };
  }

  String _topArtistFromHistory(FerrumController c) {
    if (c.history.isEmpty) return 'Chưa xác định';
    final counts = <String, int>{};
    for (final t in c.history) {
      final a = t.artist.trim();
      if (a.isEmpty) continue;
      counts[a] = (counts[a] ?? 0) + 1;
    }
    if (counts.isEmpty) return 'Chưa xác định';
    var best = counts.entries.first;
    for (final e in counts.entries) {
      if (e.value > best.value) best = e;
    }
    return best.key;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final sess = c.authSession;
    final strings = AppStrings.of(c.locale);
    final displayName = sess.authenticated && sess.displayName.trim().isNotEmpty
        ? sess.displayName.trim()
        : 'Chưa đăng nhập';
    final handle = sess.authenticated
        ? displayName.toLowerCase().replaceAll(RegExp(r'\s+'), '')
        : 'guest';
    final emailLabel = sess.authenticated && sess.email.trim().isNotEmpty
        ? sess.email.trim()
        : 'Đăng nhập để đồng bộ hồ sơ & đám mây';

    Widget sectionHeader(int rail) {
      final (title, subtitle) = _headerForCategory(rail, strings, c.locale);
      return Container(
        key: _sectionKeys[rail],
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 13, color: p.textSecondary),
                  ),
                ],
              ),
            ),
            if (rail == 9) ...[
              const SizedBox(width: 12),
              SpyHoverImpact(
                scale: 1.02,
                glowColor: p.accent,
                glowAlpha: 0.08,
                glowBlur: 7,
                borderRadius: BorderRadius.circular(10),
                child: FilledButton.icon(
                  onPressed: () => showRecapModal(context, c),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                  label: const Text(
                    'Spytify Recap',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    final listContent = KeyedSubtree(
      key: const ValueKey('settings-list'),
      child: SingleChildScrollView(
        key: _scrollViewportKey,
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            sectionHeader(1),
            const SizedBox(height: 14),
            _HeroStudioProfileCard(
              palette: p,
              controller: c,
              displayName:
                  sess.authenticated && sess.displayName.trim().isNotEmpty
                  ? sess.displayName.trim()
                  : 'Chưa đăng nhập',
              email: sess.authenticated && sess.email.trim().isNotEmpty
                  ? sess.email.trim()
                  : 'Đăng nhập để đồng bộ hồ sơ & đám mây',
              authenticated: sess.authenticated,
              onEditTap: () => showAuthModal(context, c),
            ),
            const SizedBox(height: 14),

            // Theme & Accent Picker (2x2 Display Grid + 6 Theme Chips + 8 Spy Accent)
            _SectionCard(
              palette: p,
              title: 'Chế độ hiển thị (Display Theme Mode)',
              subtitle: '',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final twoCols = constraints.maxWidth >= 520;
                      const gap = 10.0;
                      final w = twoCols
                          ? (constraints.maxWidth - gap) / 2
                          : constraints.maxWidth;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          SizedBox(
                            width: w,
                            child: SpyHoverImpact(
                              scale: 1.015,
                              glowColor: const Color(0xFF10B981),
                              glowAlpha: 0.08,
                              glowBlur: 8,
                              borderRadius: BorderRadius.circular(12),
                              child: _DisplayThemeTile(
                                title: 'Giáng sinh',
                                badge: 'Mặc định',
                                badgeBg: const Color(0x4010B981),
                                badgeFg: const Color(0xFF6EE7B7),
                                subtitle: 'Đêm Noel & Tuyết rơi',
                                bgGradient: const [
                                  Color(0xFF0A1C15),
                                  Color(0xFF091712),
                                ],
                                fgColor: const Color(0xFFE6F0EB),
                                subColor: const Color(0xFF86B59F),
                                selected: p.isChristmas,
                                onTap: () =>
                                    c.setThemeMode(SpyThemeMode.christmas),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: w,
                            child: SpyHoverImpact(
                              scale: 1.015,
                              glowColor: p.accent,
                              glowAlpha: 0.08,
                              glowBlur: 8,
                              borderRadius: BorderRadius.circular(12),
                              child: _DisplayThemeTile(
                                title: 'Điệp vụ Ban đêm (Dark Stealth)',
                                subtitle: 'Nền đen huyền bí',
                                bgGradient: const [
                                  Color(0xFF09090B),
                                  Color(0xFF111115),
                                ],
                                fgColor: Colors.white,
                                subColor: const Color(0xFFA1A1AA),
                                selected: c.themeMode == SpyThemeMode.dark,
                                onTap: () => c.setThemeMode(SpyThemeMode.dark),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: w,
                            child: SpyHoverImpact(
                              scale: 1.015,
                              glowColor: const Color(0xFF94A3B8),
                              glowAlpha: 0.08,
                              glowBlur: 8,
                              borderRadius: BorderRadius.circular(12),
                              child: _DisplayThemeTile(
                                title: 'Hồ sơ Mật Ban ngày (Light Dossier)',
                                subtitle: 'Giao diện giấy hồ sơ',
                                bgGradient: const [
                                  Color(0xFFF8FAFC),
                                  Color(0xFFECE9E2),
                                ],
                                fgColor: const Color(0xFF0F172A),
                                subColor: const Color(0xFF64748B),
                                selected: c.themeMode == SpyThemeMode.light,
                                onTap: () => c.setThemeMode(SpyThemeMode.light),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: w,
                            child: SpyHoverImpact(
                              scale: 1.015,
                              glowColor: const Color(0xFF38BDF8),
                              glowAlpha: 0.08,
                              glowBlur: 8,
                              borderRadius: BorderRadius.circular(12),
                              child: _DisplayThemeTile(
                                title: 'Liquid Glass',
                                badge: 'Mới',
                                badgeBg: const Color(0x3838BDF8),
                                badgeFg: const Color(0xFF7DD3FC),
                                subtitle: 'Kính lỏng trong suốt & khúc xạ',
                                bgGradient: const [
                                  Color(0xEB141826),
                                  Color(0xF00C1220),
                                ],
                                fgColor: Colors.white,
                                subColor: const Color(0xFFCBD5E1),
                                selected: p.isGlass,
                                onTap: () => c.setThemeMode(
                                  SpyThemeMode.liquidGlassDark,
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  if (p.isGlass) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: Row(
                            children: [
                              Text(
                                'Sắc thái kính',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                              const Spacer(),
                              SpyHoverImpact(
                                scale: 1.02,
                                glowColor: p.accent,
                                glowAlpha: 0.08,
                                glowBlur: 6,
                                borderRadius: BorderRadius.circular(10),
                                child: _ThemeChip(
                                  palette: p,
                                  label: 'Kính tối (Tối)',
                                  selected:
                                      c.themeMode ==
                                      SpyThemeMode.liquidGlassDark,
                                  onTap: () => c.setThemeMode(
                                    SpyThemeMode.liquidGlassDark,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              SpyHoverImpact(
                                scale: 1.02,
                                glowColor: p.accent,
                                glowAlpha: 0.08,
                                glowBlur: 6,
                                borderRadius: BorderRadius.circular(10),
                                child: _ThemeChip(
                                  palette: p,
                                  label: 'Kính băng (Sáng)',
                                  selected:
                                      c.themeMode ==
                                      SpyThemeMode.liquidGlassLight,
                                  onTap: () => c.setThemeMode(
                                    SpyThemeMode.liquidGlassLight,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  SpyHairlineDivider(palette: p),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 700 ? 4 : 2;
                      const gap = 10.0;
                      final w =
                          (constraints.maxWidth - gap * (cols - 1)) / cols;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: kSpyAccentPresets.map((preset) {
                          final selected = c.accentPreset.id == preset.id;
                          return SizedBox(
                            width: w,
                            child: SpyHoverImpact(
                              scale: 1.015,
                              glowColor: preset.color,
                              glowAlpha: 0.08,
                              glowBlur: 8,
                              borderRadius: BorderRadius.circular(10),
                              child: InkWell(
                                onTap: () => c.setAccentPreset(preset),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: p.surfaceElevated.withValues(
                                      alpha: 0.45,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: selected ? p.accent : p.border,
                                      width: selected ? 1.5 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          color: preset.color,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: selected
                                            ? const Icon(
                                                Icons.check_rounded,
                                                size: 16,
                                                color: Colors.white,
                                              )
                                            : null,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              _accentTitle(preset.id),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              _accentDesc(preset.id),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: p.textMuted,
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
                          );
                        }).toList(),
                      );
                    },
                  ),
                  if (p.isChristmas) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Sắc thái Noel:',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Hiệu ứng tuyết',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Switch(
                                value: c.snowEnabled,
                                activeThumbColor: p.accent,
                                onChanged: c.setSnowEnabled,
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Tan tuyết',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Switch(
                                value: c.snowMeltEnabled,
                                activeThumbColor: p.accent,
                                onChanged: c.setSnowMeltEnabled,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            const SizedBox(height: 26),
            sectionHeader(2),
            const SizedBox(height: 14),
            _GroupedSettingsCard(
              palette: p,
              children: [
                _SettingsRowTile(
                  palette: p,
                  title: 'Tên đăng nhập',
                  valueText: '@$handle',
                  trailing: OutlinedButton(
                    onPressed: () {
                      showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: p.dialogSurface,
                          surfaceTintColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: p.borderStrong),
                          ),
                          title: Text(
                            'Không thể tự đổi tên đăng nhập',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          content: Text(
                            'Tên đăng nhập (@$handle) được cố định để bảo vệ định danh tài khoản. Nếu cần thay đổi, vui lòng gửi Ticket hỗ trợ để quản trị viên xét duyệt.',
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.5,
                              color: p.textSecondary,
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(),
                              child: Text(
                                'Đóng',
                                style: TextStyle(color: p.textSecondary),
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                _openSupportTicketDialog(context, c, p);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: p.accent,
                                foregroundColor: p.onAccent,
                              ),
                              icon: const Icon(
                                Icons.support_agent_rounded,
                                size: 15,
                              ),
                              label: const Text('Gửi Ticket hỗ trợ'),
                            ),
                          ],
                        ),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                    ),
                    child: const Text('Yêu cầu đổi'),
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Tên hiển thị',
                  valueText: displayName,
                  trailing: OutlinedButton(
                    onPressed: () => _showEditFieldDialog(
                      context,
                      p,
                      title: 'Đổi tên hiển thị',
                      initialValue: displayName,
                      onSave: c.updateDisplayName,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                    ),
                    child: const Text('Chỉnh sửa'),
                  ),
                ),
                if (_editingBio)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Tiểu sử cá nhân (Bio)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _bioCtrl,
                                autofocus: true,
                                maxLines: 2,
                                minLines: 1,
                                onSubmitted: (v) {
                                  final next = v.trim();
                                  setState(() {
                                    if (next.isNotEmpty) _bioText = next;
                                    _editingBio = false;
                                  });
                                  if (next.isNotEmpty) {
                                    unawaited(c.updateCloudProfile(bio: next));
                                  }
                                },
                                style: TextStyle(
                                  fontSize: 13,
                                  color: p.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Nhập tiểu sử của bạn...',
                                  hintStyle: TextStyle(
                                    fontSize: 12.5,
                                    color: p.textMuted,
                                  ),
                                  isDense: true,
                                  filled: true,
                                  fillColor: p.surfaceElevated.withValues(
                                    alpha: 0.45,
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(color: p.border),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(color: p.accent),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () =>
                                  setState(() => _editingBio = false),
                              child: const Text('Hủy'),
                            ),
                            const SizedBox(width: 4),
                            FilledButton(
                              onPressed: () {
                                final next = _bioCtrl.text.trim();
                                setState(() {
                                  if (next.isNotEmpty) _bioText = next;
                                  _editingBio = false;
                                });
                                if (next.isNotEmpty) {
                                  unawaited(c.updateCloudProfile(bio: next));
                                }
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: p.accent,
                                foregroundColor: p.onAccent,
                              ),
                              child: const Text('Lưu'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else
                  _SettingsRowTile(
                    palette: p,
                    title: 'Tiểu sử cá nhân (Bio)',
                    subtitle: _bioText,
                    trailing: OutlinedButton(
                      onPressed: () => setState(() {
                        _bioCtrl.text = _bioText;
                        _editingBio = true;
                      }),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.border),
                      ),
                      child: const Text('Chỉnh sửa'),
                    ),
                  ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Email',
                  valueText: emailLabel,
                  trailing: OutlinedButton(
                    onPressed: () => showAuthModal(context, c),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                    ),
                    child: const Text('Chỉnh sửa'),
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Số điện thoại',
                  subtitle: _phoneText.isEmpty
                      ? 'Bạn chưa thêm số điện thoại nào vào Spytify.'
                      : _phoneText,
                  trailing: OutlinedButton(
                    onPressed: () => _showEditFieldDialog(
                      context,
                      p,
                      title: 'Số điện thoại liên hệ',
                      initialValue: _phoneText,
                      onSave: (v) => setState(() => _phoneText = v),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                    ),
                    child: Text(_phoneText.isEmpty ? 'Thêm' : 'Chỉnh sửa'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _SettingsSectionLabel(palette: p, label: 'MẬT KHẨU & BẢO MẬT'),
            const SizedBox(height: 8),
            _GroupedSettingsCard(
              palette: p,
              children: [
                _SettingsRowTile(
                  palette: p,
                  title: 'Tài khoản Google bảo vệ & khôi phục',
                  subtitle: emailLabel,
                  trailing: sess.authenticated
                      ? _PillBadge(
                          label: 'Đã gắn Google',
                          color: p.success,
                          icon: Icons.check_circle_outline_rounded,
                        )
                      : FilledButton.icon(
                          onPressed: () => showAuthModal(context, c),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.accent,
                            foregroundColor: p.onAccent,
                          ),
                          icon: const Icon(Icons.login_rounded, size: 15),
                          label: const Text('Đăng nhập / Đăng ký'),
                        ),
                ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Mật khẩu',
                  subtitle: '••••••••••••',
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.08,
                        glowBlur: 6,
                        borderRadius: BorderRadius.circular(999),
                        child: OutlinedButton.icon(
                          onPressed: sess.authenticated
                              ? () => _showLogoutAllDialog(context, p, c)
                              : () => showAuthModal(context, c),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                          ),
                          icon: const Icon(Icons.logout_rounded, size: 14),
                          label: const Text('Đăng xuất mọi thiết bị khác'),
                        ),
                      ),
                      SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.08,
                        glowBlur: 6,
                        borderRadius: BorderRadius.circular(999),
                        child: OutlinedButton(
                          onPressed: sess.authenticated
                              ? () => _showChangePasswordDialog(context, p, c)
                              : () => showAuthModal(context, c),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                          ),
                          child: const Text('Đổi mật khẩu'),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'Xác thực đa nhân tố (2FA)',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    _PillBadge(
                                      label: 'Google Authenticator',
                                      color: p.textSecondary,
                                      filled: false,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Bảo mật tài khoản bằng mã xác thực 6 số (RFC 6238 TOTP)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          FilledButton.icon(
                            onPressed: c.twoFactorEnabled
                                ? () async {
                                    final err = await c.setTwoFactorCloud(
                                      enabled: false,
                                    );
                                    if (!context.mounted) return;
                                    _toast(
                                      context,
                                      err ?? 'Đã tắt xác thực 2FA trên Cloud.',
                                    );
                                  }
                                : c.generateTotp,
                            style: FilledButton.styleFrom(
                              backgroundColor: c.twoFactorEnabled
                                  ? p.danger
                                  : p.accent,
                              foregroundColor: c.twoFactorEnabled
                                  ? Colors.white
                                  : p.onAccent,
                            ),
                            icon: Icon(
                              c.twoFactorEnabled
                                  ? Icons.lock_open_rounded
                                  : Icons.verified_user_outlined,
                              size: 15,
                            ),
                            label: Text(
                              c.twoFactorEnabled
                                  ? 'Tắt 2FA'
                                  : 'Kích hoạt 2FA',
                            ),
                          ),
                        ],
                      ),
                      if (c.totpSecret != null) ...[
                        const SizedBox(height: 12),
                        SpyHairlineDivider(palette: p),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: p.surfaceElevated,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.border),
                              ),
                              child: SelectableText(
                                'Secret: ${c.totpSecret}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 140,
                              child: TextField(
                                controller: _totpCodeController,
                                keyboardType: TextInputType.number,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: p.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Mã 6 số',
                                  isDense: true,
                                  filled: true,
                                  fillColor: p.background,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                            FilledButton(
                              onPressed: () async {
                                final code = _totpCodeController.text.trim();
                                await c.verifyTotp(code);
                                if (c.totpVerified == true &&
                                    c.authSession.authenticated) {
                                  final err = await c.setTwoFactorCloud(
                                    enabled: true,
                                    secret: c.totpSecret,
                                    code: code,
                                  );
                                  if (!context.mounted) return;
                                  _toast(
                                    context,
                                    err ?? 'Đã bật xác thực 2FA trên Cloud.',
                                  );
                                }
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: p.accent,
                                foregroundColor: p.onAccent,
                              ),
                              child: const Text('Xác thực 2FA'),
                            ),
                            if (c.totpVerified != null)
                              Text(
                                c.totpVerified! ? 'Mã hợp lệ' : 'Mã không khớp',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: c.totpVerified! ? p.success : p.danger,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Thiết bị đã đăng nhập',
                  subtitle: '1 thiết bị máy tính đang hoạt động',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.accent,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Thiết bị hiện tại',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const SizedBox(height: 26),
            sectionHeader(3),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: p.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Nhóm tuổi quyết định quyền truy cập nội dung và cài đặt dành cho người lớn. Tài khoản của bạn thuộc nhóm người lớn (18+).',
                      style: TextStyle(fontSize: 12, color: p.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _GroupedSettingsCard(
              palette: p,
              children: [
                _SettingsRowTile(
                  palette: p,
                  leadingIcon: Icons.person_outline_rounded,
                  leadingColor: p.textSecondary,
                  title: 'Nhóm tuổi',
                  subtitle: 'Bạn thuộc nhóm người lớn (18+) và có quyền truy cập tất cả tính năng.',
                  trailing: Text(
                    'Người lớn',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  leadingIcon: Icons.check_circle_outline_rounded,
                  leadingColor: c.accountPaused ? p.warning : p.success,
                  title: 'Trạng thái tài khoản',
                  subtitle: !sess.authenticated
                      ? 'Chưa đăng nhập Spytify Cloud — tài khoản cục bộ hoạt động bình thường.'
                      : 'Cảm ơn bạn đã sử dụng Spytify và tuân thủ nguyên tắc cộng đồng.',
                  trailing: Text(
                    c.accountPaused ? 'Đang tạm dừng' : 'Hoạt động tốt',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.accountPaused ? p.warning : p.success,
                    ),
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  leadingIcon: Icons.storage_rounded,
                  leadingColor: p.textSecondary,
                  title: 'Cơ sở dữ liệu nội bộ SQLite',
                  subtitle:
                      'Lưu trữ nhanh trên máy tính với dữ liệu được bảo vệ.',
                  trailing: Text(
                    'Đang hoạt động',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: p.accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _SettingsSectionLabel(palette: p, label: 'QUẢN LÝ TÀI KHOẢN'),
            const SizedBox(height: 8),
            _GroupedSettingsCard(
              palette: p,
              children: [
                if (sess.authenticated)
                  _SettingsRowTile(
                    palette: p,
                    leadingIcon: Icons.password_rounded,
                    leadingColor: p.accent,
                    title: 'Đổi mật khẩu',
                    subtitle: 'Cập nhật mật khẩu bảo vệ tài khoản Spytify Cloud.',
                    trailing: OutlinedButton(
                      onPressed: () => _showChangePasswordDialog(context, p, c),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.border),
                      ),
                      child: const Text('Đổi mật khẩu'),
                    ),
                  ),
                if (sess.authenticated)
                  _SettingsRowTile(
                    palette: p,
                    leadingIcon: Icons.devices_other_rounded,
                    leadingColor: p.warning,
                    title: 'Đăng xuất tất cả thiết bị',
                    subtitle: 'Thu hồi phiên đăng nhập đang hoạt động trên mọi thiết bị khác.',
                    trailing: OutlinedButton(
                      onPressed: () => _showLogoutAllDialog(context, p, c),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.danger,
                        side: BorderSide(
                          color: p.danger.withValues(alpha: 0.45),
                        ),
                      ),
                      child: const Text('Đăng xuất hết'),
                    ),
                  ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Tạm dừng tài khoản',
                  subtitle: 'Tạm ẩn và đăng xuất tài khoản khỏi thiết bị này. Toàn bộ album, lịch sử và máy chủ được giữ nguyên; đăng nhập lại bất cứ lúc nào để mở lại.',
                  trailing: OutlinedButton(
                    onPressed: sess.authenticated
                        ? c.togglePauseAccount
                        : () => showAuthModal(context, c),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                    ),
                    child: Text(
                      !sess.authenticated
                          ? 'Đăng nhập'
                          : (c.accountPaused ? 'Kích hoạt lại' : 'Tạm dừng'),
                    ),
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Xóa tài khoản vĩnh viễn',
                  titleColor: p.danger,
                  subtitle: 'Xóa vĩnh viễn hồ sơ, album, danh sách yêu thích, lịch sử nghe và dữ liệu đồng bộ. Không thể hoàn tác.',
                  trailing: OutlinedButton.icon(
                    onPressed: () => _showDeleteAccountDialog(context, p, c),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.danger,
                      side: BorderSide(color: p.danger.withValues(alpha: 0.45)),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 15),
                    label: const Text('Xóa tài khoản'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const SizedBox(height: 26),
            sectionHeader(4),
            const SizedBox(height: 14),
            _GroupedSettingsCard(
              palette: p,
              children: [
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.volume_up_rounded,
                            size: 16,
                            color: p.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Âm lượng phát nhạc chính (Master)',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          _PillBadge(
                            label: '${(c.snapshot.volume * 100).round()}%',
                            color: p.textPrimary,
                            filled: false,
                          ),
                          const SizedBox(width: 6),
                          Tooltip(
                            message: 'Đặt lại 80%',
                            child: InkWell(
                              onTap: () => c.setVolume(0.8),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: p.surfaceElevated,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: p.border),
                                ),
                                child: Icon(
                                  Icons.refresh_rounded,
                                  size: 14,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: p.accent,
                          thumbColor: p.accent,
                          inactiveTrackColor: p.borderStrong,
                          trackHeight: 3,
                        ),
                        child: Slider(
                          value: c.snapshot.volume.clamp(0.0, 1.0),
                          onChanged: c.setVolume,
                        ),
                      ),
                      Text(
                        '0% – 100% · Đồng bộ trực tiếp với thanh phát nhạc',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Chuyển bài chéo (Crossfade)',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _PillBadge(
                            label: '${c.crossfadeSecs}s',
                            color: p.textPrimary,
                            filled: false,
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Chuyển bài mượt khiến trải nghiệm nghe nhạc không bị gián đoạn.',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: p.surfaceElevated.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            for (final sec in [0, 3, 5, 8, 12])
                              Expanded(
                                child: InkWell(
                                  onTap: () => c.setCrossfadeSecs(sec),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.crossfadeSecs == sec
                                          ? (p.isLight
                                                ? p.textPrimary
                                                : Colors.white)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      sec == 0 ? 'Tắt (0s)' : '${sec}s',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: c.crossfadeSecs == sec
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: c.crossfadeSecs == sec
                                            ? (p.isLight
                                                  ? Colors.white
                                                  : const Color(0xFF09090B))
                                            : p.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            '0s',
                            style: TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                activeTrackColor: p.accent,
                                thumbColor: p.accent,
                                inactiveTrackColor: p.borderStrong,
                                trackHeight: 3,
                              ),
                              child: Slider(
                                min: 0,
                                max: 12,
                                divisions: 12,
                                value: c.crossfadeSecs.toDouble().clamp(0, 12),
                                onChanged: (v) => c.setCrossfadeSecs(v.round()),
                              ),
                            ),
                          ),
                          Text(
                            '12s',
                            style: TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Phát nhạc nền khi tắt màn hình',
                  subtitle: 'Giữ nhạc phát & tự chuyển bài khi thu gọn hoặc khóa màn hình',
                  trailing: Switch(
                    value: _backgroundPlayback,
                    activeThumbColor: p.accent,
                    onChanged: (v) => setState(() => _backgroundPlayback = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),
            sectionHeader(5),
            const SizedBox(height: 14),
            _GroupedSettingsCard(
              palette: p,
              children: [
                _SettingsRowTile(
                  palette: p,
                  leadingIcon: Icons.folder_outlined,
                  leadingColor: p.accent,
                  title: 'Thư mục lưu nhạc Offline',
                  subtitle:
                      '${c.localFolderPath.isEmpty ? 'Downloads/Spytify' : c.localFolderPath}\nNơi lưu trữ các bài hát (${c.localTracks.length} bài) để bạn nghe khi không có mạng',
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.08,
                        glowBlur: 6,
                        borderRadius: BorderRadius.circular(999),
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final dir = await Win32Bridge.pickFolder();
                            if (dir != null) await c.scanLocalFolder(dir);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                          ),
                          icon: const Icon(
                            Icons.drive_folder_upload_outlined,
                            size: 15,
                          ),
                          label: const Text('Đổi thư mục'),
                        ),
                      ),
                      SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.08,
                        glowBlur: 6,
                        borderRadius: BorderRadius.circular(999),
                        child: FilledButton.icon(
                          onPressed: () => c.setLibraryTab(2),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.accent,
                            foregroundColor: p.onAccent,
                          ),
                          icon: const Icon(Icons.folder_open_rounded, size: 15),
                          label: const Text('Mở thư mục'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _GroupedSettingsCard(
              palette: p,
              children: [
                _SettingsRowTile(
                  palette: p,
                  leadingIcon: Icons.cleaning_services_outlined,
                  leadingColor: p.textSecondary,
                  title: 'Bộ nhớ đệm (App Cache)',
                  subtitle: 'Xóa dữ liệu đệm tạm thời (cache tìm kiếm, avatar, file cập nhật tạm). Không xóa tài khoản, album hay nhạc đã tải.',
                  trailing: OutlinedButton.icon(
                    onPressed: () => _toast(
                      context,
                      'Đã dọn sạch bộ nhớ đệm tạm thời của Spytify.',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 15),
                    label: const Text('Dọn cache'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const SizedBox(height: 26),
            sectionHeader(6),
            const SizedBox(height: 14),
            _SectionCard(
              palette: p,
              title: 'Đồng bộ đám mây & Sao lưu',
              subtitle: 'Đồng bộ album, bài hát yêu thích và ảnh đại diện giữa các máy tính theo thời gian thực.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.cloud_outlined,
                        size: 16,
                        color: p.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          sess.authenticated
                              ? 'Đang bật đồng bộ cho ${sess.email}'
                              : 'Đăng nhập để bật đồng bộ đám mây.',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      _PillBadge(
                        label: sess.authenticated
                            ? 'Đám mây đã sẵn sàng'
                            : 'Chế độ cục bộ',
                        color: sess.authenticated ? p.success : p.textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.08,
                        glowBlur: 6,
                        borderRadius: BorderRadius.circular(999),
                        child: FilledButton.icon(
                          onPressed: sess.authenticated
                              ? c.syncFavoritesToCloud
                              : () => showAuthModal(context, c),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.accent,
                            foregroundColor: p.onAccent,
                          ),
                          icon: const Icon(Icons.cloud_sync_rounded, size: 15),
                          label: Text(
                            sess.authenticated ? 'Đồng bộ ngay' : 'Đăng nhập',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _SectionCard(
              palette: p,
              title: 'Sao lưu & Khôi phục dữ liệu (Local Vault)',
              subtitle: 'Xuất tệp JSON kèm URL bài hát để chuyển album sang máy khác vẫn mở phát bình thường.',
              child: Row(
                children: [
                  Expanded(
                    child: _ActionTileBox(
                      palette: p,
                      icon: Icons.download_rounded,
                      title: 'Xuất tệp sao lưu (.json)',
                      subtitle:
                          'Lưu JSON album (kèm URL), yêu thích & cài đặt.',
                      onTap: () async {
                        final res = await c.exportBackupJson();
                        await Clipboard.setData(ClipboardData(text: res.json));
                        if (!context.mounted) return;
                        _toast(
                          context,
                          res.savedPath != null
                              ? 'Đã lưu ${res.albumCount} album (${res.trackCount} bài) vào ${res.savedPath} & Clipboard.'
                              : 'Đã sao chép JSON ${res.albumCount} album (${res.trackCount} bài) vào Clipboard.',
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionTileBox(
                      palette: p,
                      icon: Icons.upload_file_rounded,
                      title: 'Khôi phục từ tệp (.json)',
                      subtitle:
                          'Nhập lại album & URL bài hát từ JSON/tệp sao lưu.',
                      onTap: () => _openRestoreBackupDialog(context, c, p),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const SizedBox(height: 26),
            sectionHeader(7),
            const SizedBox(height: 14),
            _GroupedSettingsCard(
              palette: p,
              children: [
                _SettingsRowTile(
                  palette: p,
                  leadingIcon: Icons.explore_outlined,
                  leadingColor: p.accent,
                  title: 'Hướng dẫn sử dụng tương tác',
                  subtitle:
                      'Xem hướng dẫn từng bước cách dùng Bảng bài hát (TrackTable), tìm kiếm đa nguồn, Album và Spy Jam.',
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.08,
                        glowBlur: 6,
                        borderRadius: BorderRadius.circular(999),
                        child: OutlinedButton.icon(
                          onPressed: () => showOnboardingModal(context, c),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.borderStrong),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          icon: const Icon(Icons.headphones_rounded, size: 15),
                          label: const Text('Hướng dẫn Spy Jam'),
                        ),
                      ),
                      SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.08,
                        glowBlur: 6,
                        borderRadius: BorderRadius.circular(999),
                        child: FilledButton.icon(
                          onPressed: () => showOnboardingModal(context, c),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.accent,
                            foregroundColor: p.onAccent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          icon: const Icon(Icons.explore_outlined, size: 15),
                          label: const Text('Mở hướng dẫn'),
                        ),
                      ),
                    ],
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Hiện hướng dẫn khi mới tải hoặc cập nhật',
                  subtitle: c.showOnboardingOnInstallOrUpdate
                      ? 'Bật: Tự động mở hướng dẫn khi vừa cài đặt hoặc nâng cấp lên phiên bản mới.'
                      : 'Tắt: Không tự động mở hướng dẫn khi khởi động bản mới.',
                  trailing: Switch(
                    value: c.showOnboardingOnInstallOrUpdate,
                    activeTrackColor: const Color(0xFF10B981),
                    activeThumbColor: Colors.white,
                    onChanged: c.setShowOnboardingOnInstallOrUpdate,
                  ),
                ),
                if (!Platform.isIOS)
                  _SettingsRowTile(
                  palette: p,
                  title: 'Khởi động cùng Windows',
                  subtitle: c.launchAtStartup
                      ? 'Bật: Tự động mở Spytify khi bật máy tính.'
                      : 'Tắt: Spytify sẽ không tự khởi chạy khi bật máy tính.',
                  trailing: Switch(
                    value: c.launchAtStartup,
                    activeTrackColor: const Color(0xFF10B981),
                    activeThumbColor: Colors.white,
                    onChanged: (v) => c.setLaunchAtStartup(v),
                  ),
                ),
                if (!Platform.isIOS)
                  _SettingsRowTile(
                  palette: p,
                  title: 'Chạy ngầm ở khay hệ thống',
                  subtitle: c.minimizeToTray
                      ? 'Bật: Nút [X] sẽ ẩn ứng dụng xuống khay để tiếp tục phát nhạc.'
                      : 'Tắt: Nút [X] sẽ đóng hoàn toàn ứng dụng.',
                  trailing: Switch(
                    value: c.minimizeToTray,
                    activeTrackColor: const Color(0xFF10B981),
                    activeThumbColor: Colors.white,
                    onChanged: c.setMinimizeToTray,
                  ),
                ),
                if (!Platform.isIOS)
                  _SettingsRowTile(
                  palette: p,
                  title: 'Discord Rich Presence',
                  subtitle:
                      'Hiển thị bài hát đang phát trên hồ sơ Discord Desktop của bạn.',
                  trailing: Switch(
                    value: c.discordRpcEnabled,
                    activeTrackColor: const Color(0xFF10B981),
                    activeThumbColor: Colors.white,
                    onChanged: (val) => c.setDiscordRpc(val, c.discordClientId),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hiệu năng ứng dụng',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Chọn mức độ mượt giao diện, tiết kiệm RAM và tắt kính mờ phù hợp với máy.',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          for (final tier in const [
                            (
                              mode: 'high',
                              title: 'Cao',
                              desc:
                                  'Mượt tối đa 120fps, giữ đầy đủ hiệu ứng & kính mờ.',
                            ),
                            (
                              mode: 'medium',
                              title: 'Trung bình',
                              desc:
                                  'Cân bằng 90fps, mượt mà và tiết kiệm tài nguyên.',
                            ),
                            (
                              mode: 'low',
                              title: 'Thấp',
                              desc:
                                  'Tiết kiệm 60fps, giảm hiệu ứng nền & kính mờ.',
                            ),
                          ]) ...[
                            if (tier.mode != 'high') const SizedBox(width: 10),
                            Expanded(
                              child: SpyHoverImpact(
                                scale: 1.015,
                                glowColor: const Color(0xFF10B981),
                                glowAlpha: 0.09,
                                glowBlur: 8,
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  onTap: () => c.setPerformanceMode(tier.mode),
                                  borderRadius: BorderRadius.circular(12),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: c.profile.mode == tier.mode
                                          ? const Color(0xFF10B981)
                                                .withValues(alpha: 0.12)
                                          : p.surfaceElevated
                                                .withValues(alpha: 0.35),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: c.profile.mode == tier.mode
                                            ? const Color(0xFF10B981)
                                                  .withValues(alpha: 0.65)
                                            : p.border,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                tier.title,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                            ),
                                            Container(
                                              width: 8,
                                              height: 8,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color:
                                                    c.profile.mode == tier.mode
                                                    ? const Color(0xFF10B981)
                                                    : p.textMuted.withValues(
                                                        alpha: 0.4,
                                                      ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          tier.desc,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            height: 1.35,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Cập nhật ứng dụng Spytify',
                  badge: _PillBadge(
                    label: kSpytifyFerrumDisplayVersion,
                    color: p.textSecondary,
                    filled: false,
                  ),
                  subtitle: c.updateInfo != null
                      ? 'Bản mới nhất: ${c.updateInfo!.tagName} · Cập nhật trực tiếp.'
                      : 'Tự động kiểm tra bản dựng mới nhất trên GitHub.',
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.08,
                        glowBlur: 6,
                        borderRadius: BorderRadius.circular(999),
                        child: OutlinedButton.icon(
                          onPressed: c.updateChecking
                              ? null
                              : () => c.checkForUpdate(forceRepair: false),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.borderStrong),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 15),
                          label: Text(
                            c.updateChecking
                                ? 'Đang kiểm tra...'
                                : 'Kiểm tra bản mới',
                          ),
                        ),
                      ),
                      SpyHoverImpact(
                        scale: 1.02,
                        glowColor: p.accent,
                        glowAlpha: 0.08,
                        glowBlur: 6,
                        borderRadius: BorderRadius.circular(999),
                        child: OutlinedButton.icon(
                          onPressed: c.updateChecking
                              ? null
                              : () => c.checkForUpdate(forceRepair: true),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.borderStrong),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          icon: const Icon(Icons.build_outlined, size: 14),
                          label: const Text('Sửa & Cài lại'),
                        ),
                      ),
                    ],
                  ),
                ),
                _SettingsRowTile(
                  palette: p,
                  title: 'Thông báo cập nhật mỗi khi khởi động ứng dụng',
                  subtitle:
                      'Mở app sẽ tự kiểm tra và hiện popup nếu có bản mới (vẫn cho phép Bỏ qua nếu chưa muốn cập nhật).',
                  trailing: Switch(
                    value: _showGuideAfterUpdate,
                    activeTrackColor: const Color(0xFF10B981),
                    activeThumbColor: Colors.white,
                    onChanged: (v) => setState(() => _showGuideAfterUpdate = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const SizedBox(height: 26),
            sectionHeader(8),
            const SizedBox(height: 14),
            // Language Picker (Vietnamese & English only per Ferrum spec)
            _SectionCard(
              palette: p,
              title: 'Ngôn ngữ hiển thị',
              subtitle: 'Hỗ trợ Tiếng Việt và English (US).',
              child: Row(
                children: [
                  Expanded(
                    child: _LanguageOptionTile(
                      palette: p,
                      title: 'Tiếng Việt',
                      subtitle: 'Việt Nam · VN',
                      selected: c.locale == 'vi',
                      onTap: () => c.setLocale('vi'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _LanguageOptionTile(
                      palette: p,
                      title: 'English (US)',
                      subtitle: 'United States · US',
                      selected: c.locale == 'en',
                      onTap: () => c.setLocale('en'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const SizedBox(height: 26),
            sectionHeader(9),
            const SizedBox(height: 14),
            // History & Statistics (3 KPI cards + Recent 30 tracks)
            Row(
              children: [
                Expanded(
                  child: _KpiMetricCard(
                    palette: p,
                    icon: Icons.headphones_rounded,
                    label: 'Tổng lượt nghe',
                    value: '${c.history.length}',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _KpiMetricCard(
                    palette: p,
                    icon: Icons.favorite_border_rounded,
                    label: 'Bài hát yêu thích',
                    value: '${c.favorites.length}',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _KpiMetricCard(
                    palette: p,
                    icon: Icons.album_outlined,
                    label: 'Nghệ sĩ nghe nhiều',
                    value: _topArtistFromHistory(c),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _GroupedSettingsCard(
              palette: p,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.history_rounded,
                        size: 15,
                        color: p.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Bài hát phát gần đây (30 bài)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        'Nhấn vào bài hát bất kỳ để phát lại',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                if (c.history.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'Chưa có lịch sử phát nhạc.',
                        style: TextStyle(fontSize: 12.5, color: p.textMuted),
                      ),
                    ),
                  )
                else
                  Builder(
                    builder: (context) {
                      final recent = c.history.take(30).toList();
                      return SizedBox(
                        height: 260,
                        child: Scrollbar(
                          controller: _historyScrollCtrl,
                          thumbVisibility: true,
                          child: ListView.separated(
                            controller: _historyScrollCtrl,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            itemCount: recent.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              color: p.border.withValues(alpha: 0.5),
                            ),
                            itemBuilder: (context, index) {
                              final track = recent[index];
                              return InkWell(
                                onTap: () => c.playTrack(track),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    children: [
                                      buildTrackArtwork(
                                        url: track.coverArt,
                                        palette: p,
                                        size: 30,
                                        radius: 6,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              track.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              '${track.artist} · ${track.source.name.toUpperCase()}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const SizedBox(height: 26),
            sectionHeader(10),
            const SizedBox(height: 14),
            _GroupedSettingsCard(
              palette: p,
              children: [
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: p.accent.withValues(alpha: 0.35),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: SpyIcon(
                              'spytify_mark',
                              size: 22,
                              color: p.accent,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Spytify',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _PillBadge(
                                      label: kSpytifyFerrumDisplayVersion,
                                      color: p.textSecondary,
                                      filled: false,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Trình phát nhạc đa nguồn & phòng nghe Spy Jam mã nguồn mở bởi AnhDangTuTien.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: () {
                              final info =
                                  'Spytify Ferrum $kSpytifyFerrumDisplayVersion · ${Platform.operatingSystem} · Rust ${c.rustReady ? 'ready' : 'preview'}';
                              Clipboard.setData(ClipboardData(text: info));
                              _toast(context, 'Đã sao chép thông tin máy.');
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.textPrimary,
                              side: BorderSide(color: p.border),
                            ),
                            icon: const Icon(Icons.copy_rounded, size: 14),
                            label: const Text('Chép thông tin máy'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: p.surfaceElevated.withValues(
                                  alpha: 0.45,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.mail_outline_rounded,
                                        size: 14,
                                        color: p.accent,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          'Email hỗ trợ',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        'Spytify Administration',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  SelectableText(
                                    'spytifycorp@gmail.com',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      SpyHoverImpact(
                                        scale: 1.02,
                                        glowColor: p.accent,
                                        glowAlpha: 0.08,
                                        glowBlur: 6,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        child: FilledButton.icon(
                                          onPressed: () =>
                                              _openSupportTicketDialog(
                                                context,
                                                c,
                                                p,
                                              ),
                                          style: FilledButton.styleFrom(
                                            backgroundColor: p.accent,
                                            foregroundColor: p.onAccent,
                                          ),
                                          icon: const Icon(
                                            Icons.send_rounded,
                                            size: 14,
                                          ),
                                          label: const Text('Gửi Ticket'),
                                        ),
                                      ),
                                      SpyHoverImpact(
                                        scale: 1.02,
                                        glowColor: p.accent,
                                        glowAlpha: 0.08,
                                        glowBlur: 6,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        child: OutlinedButton.icon(
                                          onPressed: () {
                                            Clipboard.setData(
                                              const ClipboardData(
                                                text: 'spytifycorp@gmail.com',
                                              ),
                                            );
                                            _toast(
                                              context,
                                              'Đã sao chép spytifycorp@gmail.com',
                                            );
                                          },
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: p.textPrimary,
                                            side: BorderSide(color: p.border),
                                          ),
                                          icon: const Icon(
                                            Icons.copy_rounded,
                                            size: 14,
                                          ),
                                          label: const Text('Sao chép Email'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: p.surfaceElevated.withValues(
                                  alpha: 0.45,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.public_rounded,
                                        size: 14,
                                        color: p.accent,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Mã nguồn GitHub',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  SelectableText(
                                    'anhdangtutien/Spytify',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        Win32Bridge.openExternalUrl(
                                          'https://github.com/anhdangtutien/Spytify',
                                        ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: p.textPrimary,
                                      side: BorderSide(color: p.border),
                                    ),
                                    icon: const Icon(
                                      Icons.open_in_new_rounded,
                                      size: 14,
                                    ),
                                    label: const Text('GitHub'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          InkWell(
                            onTap: () => Win32Bridge.openExternalUrl(
                              'https://www.spytify.stream',
                            ),
                            child: Text(
                              'www.spytify.stream ↗',
                              style: TextStyle(
                                fontSize: 11.5,
                                decoration: TextDecoration.underline,
                                color: p.textMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          InkWell(
                            onTap: () => _showShortcutsDialog(context, p),
                            child: Text(
                              'Phím tắt & Điều khoản ↗',
                              style: TextStyle(
                                fontSize: 11.5,
                                decoration: TextDecoration.underline,
                                color: p.textMuted,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'by AnhDangTuTien',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 880) {
          return listContent;
        }
        final displayName =
            sess.authenticated && sess.displayName.trim().isNotEmpty
            ? sess.displayName.trim()
            : 'Chưa đăng nhập';
        final hasAnyRailMatch = _railLabels.any(
          (item) => _railMatchesQuery(item.$1, item.$2, _settingsQuery),
        );
        Widget railHeader(String label) {
          if (_settingsQuery.isNotEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 9.0,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: p.textMuted,
              ),
            ),
          );
        }

        Widget railItem(int rail, String label, IconData icon) {
          if (!_railMatchesQuery(rail, label, _settingsQuery)) {
            return const SizedBox.shrink();
          }
          return _SettingsRailItem(
            palette: p,
            label: label,
            icon: icon,
            selected: _selectedCategory == rail,
            onTap: () => _jumpToCategory(rail),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 245,
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: () => _jumpToCategory(1),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceElevated.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: p.accent,
                              ),
                              clipBehavior: Clip.antiAlias,
                              alignment: Alignment.center,
                              child:
                                  sess.authenticated &&
                                      _hasProfileMedia(c.profileAvatarPath)
                                  ? _buildProfileMediaImage(
                                      c.profileAvatarPath!,
                                      width: 30,
                                      height: 30,
                                      fallback: Text(
                                        displayName[0].toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: p.onAccent,
                                        ),
                                      ),
                                    )
                                  : Text(
                                      displayName[0].toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: p.onAccent,
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    displayName,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 1),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.edit_outlined,
                                        size: 10,
                                        color: p.textMuted,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Sửa hồ sơ',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    SizedBox(
                      height: 30,
                      child: TextField(
                        controller: _settingsSearchCtrl,
                        onChanged: (v) =>
                            setState(() => _settingsQuery = v.trim()),
                        onSubmitted: (v) {
                          final q = v.trim();
                          for (final item in _railLabels) {
                            if (_railMatchesQuery(item.$1, item.$2, q)) {
                              _jumpToCategory(item.$1);
                              break;
                            }
                          }
                        },
                        style: TextStyle(fontSize: 12, color: p.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Tìm kiếm cài đặt...',
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: p.textMuted,
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 15,
                          ),
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          suffixIcon: _settingsQuery.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Xóa tìm kiếm',
                                  onPressed: () {
                                    _settingsSearchCtrl.clear();
                                    setState(() => _settingsQuery = '');
                                  },
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: p.textMuted,
                                  ),
                                )
                              : null,
                          filled: true,
                          fillColor: p.surfaceElevated.withValues(alpha: 0.45),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 8,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.accent),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            railHeader('CÀI ĐẶT NGƯỜI DÙNG'),
                            railItem(
                              1,
                              'Hồ sơ & giao diện',
                              Icons.palette_outlined,
                            ),
                            railItem(
                              2,
                              'Thông tin tài khoản',
                              Icons.person_outline_rounded,
                            ),
                            railItem(
                              3,
                              'Trạng thái tài khoản',
                              Icons.verified_user_outlined,
                            ),
                            railHeader('CÀI ĐẶT ỨNG DỤNG'),
                            railItem(
                              4,
                              'Phát nhạc & Âm thanh',
                              Icons.headphones_outlined,
                            ),
                            railItem(
                              5,
                              'Tải xuống & lưu trữ',
                              Icons.folder_outlined,
                            ),
                            railItem(
                              6,
                              'Đồng bộ đám mây & sao lưu',
                              Icons.cloud_outlined,
                            ),
                            railItem(
                              7,
                              'Hệ thống & cập nhật',
                              Icons.bolt_rounded,
                            ),
                            railItem(8, 'Ngôn ngữ', Icons.public_rounded),
                            railItem(
                              9,
                              'Lịch sử & thống kê',
                              Icons.history_rounded,
                            ),
                            railItem(
                              10,
                              'Hỗ trợ & Liên hệ',
                              Icons.info_outline_rounded,
                            ),
                            if (_settingsQuery.isNotEmpty && !hasAnyRailMatch)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 16,
                                ),
                                child: Text(
                                  'Không tìm thấy cài đặt phù hợp',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Divider(height: 1, color: p.border),
                    const SizedBox(height: 4),
                    SpyHoverImpact(
                      scale: 1.02,
                      glowColor: p.danger,
                      glowAlpha: 0.1,
                      glowBlur: 7,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: () {
                          if (sess.authenticated) {
                            c.signOut();
                          } else {
                            showAuthModal(context, c);
                          }
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.logout_rounded,
                                size: 14,
                                color: p.danger,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Đăng xuất',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.danger,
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
              const SizedBox(width: 28),
              Expanded(child: listContent),
            ],
          ),
        );
      },
    );
  }
}

String _accentTitle(String id) => switch (id) {
  'rose' => 'Crimson Red',
  'sky' => 'Cyber Cyan',
  'gold' => 'Solar Gold',
  'emerald' => 'Matrix Green',
  'violet' => 'Phantom Violet',
  'titanium' => 'Titanium White',
  'orange' => 'Agent Orange',
  'cobalt' => 'Cobalt Blue',
  _ => id,
};

String _accentDesc(String id) => switch (id) {
  'rose' => 'Báo động đỏ (Mặc định)',
  'sky' => 'Công nghệ Neon',
  'gold' => 'Đặc vụ Hoàng kim',
  'emerald' => 'Mạng ngầm Terminal',
  'violet' => 'Cảm hứng Huyền bí',
  'titanium' => 'Sạch sẽ Tối giản',
  'orange' => 'Năng lượng Bùng nổ',
  'cobalt' => 'Điềm tĩnh Chuyên nghiệp',
  _ => '',
};

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.palette,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final SpyPalette palette;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ],
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _ThemeChip extends StatelessWidget {
  const _ThemeChip({
    required this.palette,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final SpyPalette palette;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? palette.accent.withValues(alpha: 0.16)
              : palette.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? palette.accent : palette.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: palette.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _HeroStudioProfileCard extends StatefulWidget {
  const _HeroStudioProfileCard({
    required this.palette,
    required this.controller,
    required this.displayName,
    required this.email,
    required this.authenticated,
    required this.onEditTap,
  });

  final SpyPalette palette;
  final FerrumController controller;
  final String displayName;
  final String email;
  final bool authenticated;
  final VoidCallback onEditTap;

  @override
  State<_HeroStudioProfileCard> createState() => _HeroStudioProfileCardState();
}

class _HeroStudioProfileCardState extends State<_HeroStudioProfileCard> {
  late final TextEditingController _nameCtrl;
  static const List<String> _avatarIcons = [
    'spytify_mark',
    'user',
    'headphones',
    'layers',
    'heart',
    'music',
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.displayName);
  }

  @override
  void didUpdateWidget(covariant _HeroStudioProfileCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.displayName != widget.displayName &&
        _nameCtrl.text != widget.displayName) {
      _nameCtrl.text = widget.displayName;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final c = widget.controller;
    final displayName = widget.displayName;
    final handle = displayName.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SizedBox(
            height: 196,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.authenticated &&
                    _hasProfileMedia(c.profileBannerPath))
                  _buildProfileMediaImage(
                    c.profileBannerPath!,
                    fallback: const _DefaultHeroBannerBg(),
                  )
                else
                  const _DefaultHeroBannerBg(),
                Positioned(
                  top: 10,
                  right: 12,
                  child: InkWell(
                    onTap: () async {
                      final path = await Win32Bridge.pickImageFile();
                      if (path == null || !context.mounted) return;
                      final cropped = await showAvatarCropDialog(
                        context,
                        path,
                        palette: p,
                        title: 'Cắt ảnh bìa hồ sơ (3:1)',
                        aspectRatio: 3.0,
                      );
                      if (cropped != null) c.setProfileBannerPath(cropped);
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.52),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.24),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.crop_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'Đổi ảnh bìa (3:1)',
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
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Transform.translate(
                  offset: const Offset(0, -18),
                  child: Tooltip(
                    message: 'Bấm để đổi ảnh đại diện',
                    child: InkWell(
                      onTap: () async {
                        final path = await Win32Bridge.pickImageFile();
                        if (path == null || !context.mounted) return;
                        final cropped = await showAvatarCropDialog(
                          context,
                          path,
                          palette: p,
                        );
                        if (cropped != null) c.setProfileAvatarPath(cropped);
                      },
                      customBorder: const CircleBorder(),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  p.accent,
                                  Color.lerp(
                                    p.accent,
                                    const Color(0xFF6366F1),
                                    0.6,
                                  )!,
                                ],
                              ),
                              border: Border.all(
                                color: const Color(0x66FFFFFF),
                                width: 3,
                              ),
                            ),
                            alignment: Alignment.center,
                            child:
                                widget.authenticated &&
                                    _hasProfileMedia(c.profileAvatarPath)
                                ? ClipOval(
                                    child: _buildProfileMediaImage(
                                      c.profileAvatarPath!,
                                      width: 58,
                                      height: 58,
                                      fallback: Center(
                                        child: SpyIcon(
                                          _avatarIcons[c.profileAvatarPreset
                                              .clamp(
                                                0,
                                                _avatarIcons.length - 1,
                                              )],
                                          size: 24,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  )
                                : SpyIcon(
                                    _avatarIcons[c.profileAvatarPreset.clamp(
                                      0,
                                      _avatarIcons.length - 1,
                                    )],
                                    size: 24,
                                    color: Colors.white,
                                  ),
                          ),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: p.surfaceElevated,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: p.borderStrong,
                                  width: 1.5,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.camera_alt_rounded,
                                size: 12,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.authenticated
                              ? '@$handle • Đang khám phá âm nhạc trên Spytify.'
                              : 'Đăng nhập để đồng bộ hồ sơ & đám mây.',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SpyHoverImpact(
                  scale: 1.02,
                  glowColor: p.accent,
                  glowAlpha: 0.08,
                  glowBlur: 6,
                  borderRadius: BorderRadius.circular(999),
                  child: OutlinedButton.icon(
                    onPressed: widget.onEditTap,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 13,
                      color: p.textSecondary,
                    ),
                    label: Text(
                      widget.authenticated ? 'Chỉnh sửa' : 'Đăng nhập',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Avatar đặc nhiệm có sẵn',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Chọn nhanh 1 chạm hoặc tải ảnh riêng bên trên',
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    ...List.generate(_avatarIcons.length, (i) {
                      final selected = c.profileAvatarPreset == i;
                      return InkWell(
                        onTap: () => c.setProfileAvatarPreset(i),
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color.lerp(
                                  p.accent,
                                  const Color(0xFF38BDF8),
                                  (i % 3) * 0.25,
                                )!,
                                const Color(0xFF1E1B4B),
                              ],
                            ),
                            border: Border.all(
                              color: selected ? p.accent : p.border,
                              width: selected ? 2 : 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: SpyIcon(
                            _avatarIcons[i],
                            size: 15,
                            color: Colors.white,
                          ),
                        ),
                      );
                    }),
                    Tooltip(
                      message: 'Tải ảnh đại diện riêng',
                      child: InkWell(
                        onTap: () async {
                          final path = await Win32Bridge.pickImageFile();
                          if (path == null || !context.mounted) return;
                          final cropped = await showAvatarCropDialog(
                            context,
                            path,
                            palette: p,
                          );
                          if (cropped != null) c.setProfileAvatarPath(cropped);
                        },
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.surfaceElevated,
                            border: Border.all(
                              color: c.profileAvatarPath != null
                                  ? p.accent
                                  : p.border,
                              width: c.profileAvatarPath != null ? 2 : 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          clipBehavior: Clip.antiAlias,
                          child:
                              c.authSession.authenticated &&
                                  _hasProfileMedia(c.profileAvatarPath)
                              ? _buildProfileMediaImage(
                                  c.profileAvatarPath!,
                                  width: 34,
                                  height: 34,
                                  fallback: Icon(
                                    Icons.add_photo_alternate_outlined,
                                    size: 16,
                                    color: p.textSecondary,
                                  ),
                                )
                              : Icon(
                                  Icons.add_photo_alternate_outlined,
                                  size: 15,
                                  color: p.textSecondary,
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tên hiển thị',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Hiển thị trên Spy Jam & Hồ sơ',
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 210,
                  height: 36,
                  child: TextField(
                    controller: _nameCtrl,
                    onSubmitted: c.updateDisplayName,
                    style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: p.surfaceElevated.withValues(alpha: 0.5),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: p.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: p.accent),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => c.updateDisplayName(_nameCtrl.text),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.surfaceElevated,
                    foregroundColor: p.textPrimary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Lưu',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DisplayThemeTile extends StatelessWidget {
  const _DisplayThemeTile({
    required this.title,
    required this.subtitle,
    required this.bgGradient,
    required this.fgColor,
    required this.subColor,
    required this.selected,
    required this.onTap,
    this.badge,
    this.badgeBg,
    this.badgeFg,
  });

  final String title;
  final String subtitle;
  final List<Color> bgGradient;
  final Color fgColor;
  final Color subColor;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;
  final Color? badgeBg;
  final Color? badgeFg;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: bgGradient,
          ),
          border: Border.all(
            color: selected ? const Color(0xFF38BDF8) : const Color(0x28FFFFFF),
            width: selected ? 1.5 : 1,
          ),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x4538BDF8),
                    blurRadius: 10,
                    spreadRadius: 0.5,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: fgColor,
                  ),
                ),
                if (badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badge!,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: badgeFg,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(subtitle, style: TextStyle(fontSize: 10, color: subColor)),
          ],
        ),
      ),
    );
  }
}

class _GroupedSettingsCard extends StatelessWidget {
  const _GroupedSettingsCard({required this.palette, required this.children});

  final SpyPalette palette;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: palette.border),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _SettingsRowTile extends StatelessWidget {
  const _SettingsRowTile({
    required this.palette,
    required this.title,
    this.subtitle,
    this.valueText,
    this.trailing,
    this.leadingIcon,
    this.leadingColor,
    this.badge,
    this.titleColor,
  });

  final SpyPalette palette;
  final String title;
  final String? subtitle;
  final String? valueText;
  final Widget? trailing;
  final IconData? leadingIcon;
  final Color? leadingColor;
  final Widget? badge;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        children: [
          if (leadingIcon != null) ...[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: (leadingColor ?? palette.accent).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: (leadingColor ?? palette.accent).withValues(
                    alpha: 0.3,
                  ),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                leadingIcon,
                size: 16,
                color: leadingColor ?? palette.accent,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: titleColor ?? palette.textPrimary,
                      ),
                    ),
                    ?badge,
                  ],
                ),
                if (valueText != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    valueText!,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.textPrimary,
                    ),
                  ),
                ],
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 12, color: palette.textMuted),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child:
                  (trailing is Text ||
                      trailing is Switch ||
                      trailing is SizedBox ||
                      trailing is Wrap ||
                      trailing is Row ||
                      trailing is Column)
                  ? trailing!
                  : SpyHoverImpact(
                      scale: 1.02,
                      glowColor: palette.accent,
                      glowAlpha: 0.08,
                      glowBlur: 6,
                      borderRadius: BorderRadius.circular(999),
                      child: trailing!,
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SettingsSectionLabel extends StatelessWidget {
  const _SettingsSectionLabel({required this.palette, required this.label});

  final SpyPalette palette;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: palette.textMuted,
      ),
    );
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    required this.label,
    required this.color,
    this.icon,
    this.filled = true,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? color.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageOptionTile extends StatelessWidget {
  const _LanguageOptionTile({
    required this.palette,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final SpyPalette palette;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: palette.surfaceElevated.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? palette.textPrimary : palette.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11.5, color: palette.textMuted),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_rounded, size: 16, color: palette.accent),
          ],
        ),
      ),
    );
  }
}

class _KpiMetricCard extends StatelessWidget {
  const _KpiMetricCard({
    required this.palette,
    required this.icon,
    required this.label,
    required this.value,
  });

  final SpyPalette palette;
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.accent.withValues(alpha: 0.3)),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 16, color: palette.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11.5, color: palette.textMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionTileBox extends StatelessWidget {
  const _ActionTileBox({
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final SpyPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SpyHoverImpact(
      scale: 1.015,
      glowColor: palette.accent,
      glowAlpha: 0.08,
      glowBlur: 8,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: palette.surfaceElevated.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: palette.accent.withValues(alpha: 0.3),
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 16, color: palette.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 11, color: palette.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

class _DefaultHeroBannerBg extends StatelessWidget {
  const _DefaultHeroBannerBg();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: [0.0, 0.55, 1.0],
          colors: [Color(0xFF6D2338), Color(0xFF2A1C48), Color(0xFF0F172A)],
        ),
      ),
    );
  }
}

final Map<String, Uint8List> _profileDataUriCache = {};

Uint8List? _decodeDataImageUri(String source) {
  final clean = source.trim();
  final cached = _profileDataUriCache[clean];
  if (cached != null) return cached;
  final comma = clean.indexOf(',');
  if (comma < 0) return null;
  try {
    final bytes = base64Decode(clean.substring(comma + 1));
    if (_profileDataUriCache.length > 40) {
      _profileDataUriCache.remove(_profileDataUriCache.keys.first);
    }
    _profileDataUriCache[clean] = bytes;
    return bytes;
  } catch (_) {
    return null;
  }
}

bool _isNetworkMediaUrl(String? raw) {
  if (raw == null) return false;
  return raw.startsWith('http://') || raw.startsWith('https://');
}

bool _hasProfileMedia(String? source) {
  if (source == null || source.trim().isEmpty) return false;
  final clean = source.trim();
  if (_isNetworkMediaUrl(clean) || clean.startsWith('data:image/')) {
    return true;
  }
  return File(clean).existsSync();
}

Widget _buildProfileMediaImage(
  String source, {
  double? width,
  double? height,
  required Widget fallback,
}) {
  final clean = source.trim();
  if (clean.startsWith('data:image/')) {
    final bytes = _decodeDataImageUri(clean);
    if (bytes == null) return fallback;
    return Image.memory(
      bytes,
      width: width,
      height: height,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
    );
  }
  if (_isNetworkMediaUrl(clean)) {
    return Image.network(
      clean,
      width: width,
      height: height,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
    );
  }
  return Image.file(
    File(clean),
    width: width,
    height: height,
    fit: BoxFit.cover,
    filterQuality: FilterQuality.high,
    errorBuilder: (_, _, _) => fallback,
  );
}

Future<void> _openSupportTicketDialog(
  BuildContext context,
  FerrumController c,
  SpyPalette p,
) async {
  final emailCtrl = TextEditingController(
    text: c.authSession.email.isNotEmpty ? c.authSession.email : '',
  );
  final titleCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  var category = 'bug';
  String? errorMsg;
  var sending = false;

  InputDecoration fieldDeco(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(fontSize: 12.5, color: p.textMuted),
    filled: true,
    fillColor: p.surface,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: p.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: p.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: p.accent, width: 1.4),
    ),
  );

  Widget fieldLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: p.textSecondary,
      ),
    ),
  );

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        backgroundColor: p.dialogSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.borderStrong),
        ),
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: p.accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.send_rounded, size: 15, color: p.accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Gửi Ticket Hỗ trợ Spytify',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
            ),
            IconButton(
              onPressed: sending ? null : () => Navigator.of(ctx).pop(),
              iconSize: 16,
              color: p.textMuted,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              fieldLabel('Email liên hệ'),
              TextField(
                controller: emailCtrl,
                style: TextStyle(fontSize: 13, color: p.textPrimary),
                decoration: fieldDeco('you@example.com'),
              ),
              const SizedBox(height: 12),
              fieldLabel('Phân loại'),
              DropdownButtonFormField<String>(
                initialValue: category,
                dropdownColor: p.dialogSurface,
                style: TextStyle(fontSize: 13, color: p.textPrimary),
                decoration: fieldDeco('Chọn phân loại'),
                items: const [
                  DropdownMenuItem(value: 'bug', child: Text('Lỗi ứng dụng')),
                  DropdownMenuItem(
                    value: 'account',
                    child: Text('Tài khoản / OTP'),
                  ),
                  DropdownMenuItem(value: 'security', child: Text('Bảo mật')),
                  DropdownMenuItem(
                    value: 'feature',
                    child: Text('Đề xuất tính năng'),
                  ),
                  DropdownMenuItem(value: 'other', child: Text('Khác')),
                ],
                onChanged: (v) => setState(() => category = v ?? 'bug'),
              ),
              const SizedBox(height: 12),
              fieldLabel('Tiêu đề'),
              TextField(
                controller: titleCtrl,
                style: TextStyle(fontSize: 13, color: p.textPrimary),
                decoration: fieldDeco('Tóm tắt vấn đề (tối thiểu 4 ký tự)...'),
              ),
              const SizedBox(height: 12),
              fieldLabel('Nội dung chi tiết'),
              TextField(
                controller: descCtrl,
                maxLines: 4,
                style: TextStyle(fontSize: 13, color: p.textPrimary),
                decoration: fieldDeco(
                  'Mô tả chi tiết lỗi hoặc đề xuất của bạn (tối thiểu 10 ký tự)...',
                ),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  errorMsg!,
                  style: TextStyle(fontSize: 11.5, color: p.danger),
                ),
              ],
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: sending ? null : () => Navigator.of(ctx).pop(),
            style: OutlinedButton.styleFrom(
              foregroundColor: p.textSecondary,
              side: BorderSide(color: p.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Hủy'),
          ),
          FilledButton.icon(
            onPressed: sending
                ? null
                : () async {
                    setState(() {
                      sending = true;
                      errorMsg = null;
                    });
                    final ticketId = await c.submitSupportTicket(
                      email: emailCtrl.text,
                      category: category,
                      title: titleCtrl.text,
                      description: descCtrl.text,
                    );
                    if (!ctx.mounted) return;
                    if (ticketId != null) {
                      Navigator.of(ctx).pop();
                    } else {
                      setState(() {
                        sending = false;
                        errorMsg = c.statusNotice ?? 'Không gửi được ticket.';
                      });
                    }
                  },
            style: FilledButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.send_rounded, size: 14),
            label: Text(sending ? 'Đang gửi...' : 'Gửi Ticket'),
          ),
        ],
      ),
    ),
  );
  emailCtrl.dispose();
  titleCtrl.dispose();
  descCtrl.dispose();
}

Future<void> _openRestoreBackupDialog(
  BuildContext context,
  FerrumController c,
  SpyPalette p,
) async {
  final jsonCtrl = TextEditingController();
  final pathCtrl = TextEditingController(text: c.lastBackupFilePath ?? '');
  String? errorMsg;
  var restoring = false;

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        backgroundColor: p.dialogSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.borderStrong),
        ),
        title: Text(
          'Khôi phục Album & Bài hát từ JSON',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: p.textPrimary,
          ),
        ),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: pathCtrl,
                decoration: const InputDecoration(
                  labelText: 'Đường dẫn tệp .json (tùy chọn)',
                  hintText:
                      r'C:\Users\...\Downloads\spytify-ferrum-backup.json',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: jsonCtrl,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: 'Hoặc dán nội dung JSON sao lưu vào đây',
                  alignLabelWithHint: true,
                  suffixIcon: IconButton(
                    tooltip: 'Dán từ Clipboard',
                    icon: const Icon(Icons.content_paste_rounded, size: 17),
                    onPressed: () async {
                      final data = await Clipboard.getData(
                        Clipboard.kTextPlain,
                      );
                      if (data?.text != null) {
                        jsonCtrl.text = data!.text!;
                      }
                    },
                  ),
                ),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  errorMsg!,
                  style: TextStyle(fontSize: 11.5, color: p.danger),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: restoring ? null : () => Navigator.of(ctx).pop(),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: restoring
                ? null
                : () async {
                    setState(() {
                      restoring = true;
                      errorMsg = null;
                    });
                    try {
                      var raw = jsonCtrl.text.trim();
                      final filePath = pathCtrl.text.trim();
                      if (raw.isEmpty && filePath.isNotEmpty) {
                        raw = await File(filePath).readAsString();
                      }
                      if (raw.isEmpty) {
                        throw const FormatException(
                          'Vui lòng nhập đường dẫn .json hoặc dán nội dung JSON.',
                        );
                      }
                      final msg = await c.importBackupJson(raw);
                      if (!ctx.mounted) return;
                      Navigator.of(ctx).pop();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              msg,
                              style: const TextStyle(fontSize: 12),
                            ),
                            duration: const Duration(seconds: 3),
                          ),
                        );
                      }
                    } catch (e) {
                      if (!ctx.mounted) return;
                      setState(() {
                        restoring = false;
                        errorMsg = 'Lỗi khôi phục: $e';
                      });
                    }
                  },
            style: FilledButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
            ),
            child: Text(restoring ? 'Đang khôi phục...' : 'Khôi phục ngay'),
          ),
        ],
      ),
    ),
  );
  jsonCtrl.dispose();
  pathCtrl.dispose();
}

class _SettingsRailItem extends StatefulWidget {
  const _SettingsRailItem({
    required this.palette,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final SpyPalette palette;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SettingsRailItem> createState() => _SettingsRailItemState();
}

class _SettingsRailItemState extends State<_SettingsRailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final selected = widget.selected;
    final hovered = _hovered;
    final activeOrHover = selected || hovered;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 145),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.only(bottom: 1),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5.5),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      p.accent.withValues(alpha: 0.20),
                      p.surfaceElevated.withValues(alpha: 0.78),
                    ],
                  )
                : (hovered
                      ? LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            p.accent.withValues(alpha: 0.13),
                            p.surfaceElevated.withValues(alpha: 0.55),
                          ],
                        )
                      : null),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? p.accent.withValues(alpha: 0.42)
                  : (hovered
                        ? p.accent.withValues(alpha: 0.28)
                        : Colors.transparent),
            ),
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 145),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(
              hovered && !selected ? 2.0 : 0.0,
              0.0,
              0.0,
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 145),
                  width: 3,
                  height: selected ? 14 : (hovered ? 9 : 0),
                  decoration: BoxDecoration(
                    color: activeOrHover ? p.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(width: 7),
                Icon(
                  widget.icon,
                  size: 13.5,
                  color: activeOrHover ? p.accent : p.textMuted,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected
                          ? FontWeight.w700
                          : (hovered ? FontWeight.w600 : FontWeight.w500),
                      color: activeOrHover ? p.textPrimary : p.textSecondary,
                    ),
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

(String, Color, double) _evaluatePasswordStrength(
  String pw,
  SpyPalette p,
) {
  if (pw.isEmpty) return ('', p.textMuted, 0.0);
  var score = 0;
  if (pw.length >= 6) score++;
  if (pw.length >= 10) score++;
  if (RegExp(r'[A-Z]').hasMatch(pw) && RegExp(r'[a-z]').hasMatch(pw)) score++;
  if (RegExp(r'\d').hasMatch(pw)) score++;
  if (RegExp(r'[^A-Za-z0-9]').hasMatch(pw)) score++;
  if (score <= 2) return ('Yếu', p.danger, 0.33);
  if (score <= 3) return ('Trung bình', p.warning, 0.66);
  return ('Mạnh', p.success, 1.0);
}

Future<void> _showChangePasswordDialog(
  BuildContext context,
  SpyPalette p,
  FerrumController c,
) {
  final currentCtrl = TextEditingController();
  final newCtrl = TextEditingController();
  final confirmCtrl = TextEditingController();
  final otpCtrl = TextEditingController();
  var saving = false;
  var otpBusy = false;
  var otpSent = false;
  String? errorMsg;

  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setStateDialog) {
        final (strengthLabel, strengthColor, strengthValue) =
            _evaluatePasswordStrength(newCtrl.text, p);
        return AlertDialog(
          backgroundColor: p.isLight ? Colors.white : const Color(0xFF111218),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: p.border),
          ),
          title: Text(
            'Đổi mật khẩu',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (c.authSession.email.trim().isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: otpCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: 'Mã OTP email (6 số)',
                            hintStyle: TextStyle(
                              fontSize: 12,
                              color: p.textMuted,
                            ),
                            isDense: true,
                            filled: true,
                            fillColor: p.surfaceElevated.withValues(alpha: 0.45),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: otpBusy
                            ? null
                            : () async {
                                setStateDialog(() {
                                  otpBusy = true;
                                  errorMsg = null;
                                });
                                final ok = await c.sendOtpEmail(
                                  c.authSession.email,
                                  createUser: false,
                                );
                                setStateDialog(() {
                                  otpBusy = false;
                                  otpSent = ok;
                                  if (!ok) {
                                    errorMsg =
                                        c.statusNotice ??
                                        'Không gửi được mã OTP.';
                                  }
                                });
                              },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.accent,
                          side: BorderSide(
                            color: p.accent.withValues(alpha: 0.55),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                        ),
                        child: Text(
                          otpBusy
                              ? 'Đang gửi...'
                              : (otpSent ? 'Gửi lại OTP' : 'Gửi OTP'),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: currentCtrl,
                  obscureText: true,
                  style: TextStyle(fontSize: 13, color: p.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu hiện tại (bỏ trống nếu tài khoản Google)',
                    labelStyle: TextStyle(color: p.textSecondary, fontSize: 12),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: newCtrl,
                  obscureText: true,
                  onChanged: (_) => setStateDialog(() {}),
                  style: TextStyle(fontSize: 13, color: p.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu mới',
                    labelStyle: TextStyle(color: p.textSecondary, fontSize: 12),
                  ),
                ),
                if (newCtrl.text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: strengthValue,
                            minHeight: 5,
                            backgroundColor: p.surfaceElevated,
                            color: strengthColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        strengthLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: strengthColor,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  style: TextStyle(fontSize: 13, color: p.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Xác nhận mật khẩu mới',
                    labelStyle: TextStyle(color: p.textSecondary, fontSize: 12),
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    errorMsg!,
                    style: TextStyle(fontSize: 12, color: p.danger),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (newCtrl.text != confirmCtrl.text) {
                        setStateDialog(() {
                          errorMsg = 'Mật khẩu xác nhận không khớp.';
                        });
                        return;
                      }
                      setStateDialog(() {
                        saving = true;
                        errorMsg = null;
                      });
                      final err = await c.changePassword(
                        currentPassword: currentCtrl.text,
                        newPassword: newCtrl.text,
                      );
                      if (!ctx.mounted) return;
                      if (err != null) {
                        setStateDialog(() {
                          saving = false;
                          errorMsg = err;
                        });
                      } else {
                        Navigator.of(ctx).pop();
                      }
                    },
              child: Text(saving ? 'Đang lưu...' : 'Lưu mật khẩu'),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> _showLogoutAllDialog(
  BuildContext context,
  SpyPalette p,
  FerrumController c,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.isLight ? Colors.white : const Color(0xFF111218),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.border),
      ),
      title: Text(
        'Đăng xuất khỏi tất cả thiết bị?',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: p.textPrimary,
        ),
      ),
      content: Text(
        'Mọi phiên đăng nhập đang hoạt động trên máy tính hoặc thiết bị khác sẽ bị thu hồi ngay lập tức.',
        style: TextStyle(fontSize: 13, color: p.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () async {
            Navigator.of(ctx).pop();
            await c.logoutAllDevices();
          },
          style: FilledButton.styleFrom(
            backgroundColor: p.danger,
            foregroundColor: Colors.white,
          ),
          child: const Text('Đăng xuất tất cả'),
        ),
      ],
    ),
  );
}
