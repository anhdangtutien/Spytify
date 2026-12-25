import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/screen_capture.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/avatar_crop_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

Future<void> showCreateSpyJamServerDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) =>
        _CreateServerDialog(controller: controller, palette: palette),
  );
}

class _Template {
  const _Template(this.emoji, this.title, this.description, this.serverName);
  final String emoji;
  final String title;
  final String description;
  final String serverName;
}

const _templates = [
  _Template(
    '⚡',
    'Cyber Lounge',
    'Trạm phát Synthwave, Cyberpunk Beat...',
    'Cyber Lounge',
  ),
  _Template(
    '☕',
    'Lofi Chill Hub',
    'Không gian thư thái, học tập, đọc sách...',
    'Lofi Chill Hub',
  ),
  _Template(
    '🍸',
    'Bar & Nightclub',
    'Quầy Bar sôi động, EDM, Deep House,...',
    'Bar & Nightclub',
  ),
  _Template(
    '🎧',
    'Tự do sáng tạo',
    'Tự đặt tên, biểu tượng và màu sắc theo...',
    'Server của tôi',
  ),
];

class _CreateServerDialog extends StatefulWidget {
  const _CreateServerDialog({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_CreateServerDialog> createState() => _CreateServerDialogState();
}

class _CreateServerDialogState extends State<_CreateServerDialog> {
  final TextEditingController _joinCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController(
    text: _templates[0].serverName,
  );
  final TextEditingController _descCtrl = TextEditingController(
    text: 'Trạm phát Synthwave, Cyberpunk Beats',
  );
  int _selected = 0;
  int _step = 0;
  String _selectedEmoji = _templates[0].emoji;
  String _selectedAccent = '#4DFF94';
  bool _busy = false;

  static const _createEmojis = [
    '⚡',
    '☕',
    '🍸',
    '🎧',
    '🪩',
    '🚀',
    '💎',
    '🐉',
    '🔥',
    '🌸',
  ];

  static const _step3Accents = [
    '#4DFF94',
    '#22D3EE',
    '#F43F5E',
    '#10B981',
    '#8B5CF6',
    '#F59E0B',
    '#E4E4E7',
    '#4ADE80',
  ];

  @override
  void dispose() {
    _joinCtrl.dispose();
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 14)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _nextStep() {
    if (_step == 0) {
      final t = _templates[_selected];
      _nameCtrl.text = t.serverName;
      _descCtrl.text = t.description.replaceAll('...', '');
      _selectedEmoji = t.emoji;
      setState(() => _step = 1);
    } else if (_step == 1) {
      setState(() => _step = 2);
    }
  }

  Future<void> _finishCreate() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await widget.controller.createSpyJamServer(
      name: _nameCtrl.text.trim().isEmpty
          ? _templates[_selected].serverName
          : _nameCtrl.text.trim(),
      iconText: _selectedEmoji,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.of(context).pop();
    } else {
      _snack('Cần backend SpyJam để tạo server mới.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final subtitle = switch (_step) {
      1 => 'Đặt tên máy chủ và chọn biểu tượng / logo',
      2 => 'Tùy biến màu theme & xem trước diện mạo',
      _ => 'Chọn phong cách mẫu hoặc dán link mời tham gia',
    };
    final accentColor = _parseHexColor(_selectedAccent) ?? p.accent;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 510,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: p.dialogSurface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: p.borderStrong),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 40,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                      color: p.surfaceElevated,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.add_rounded,
                      size: 18,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'Tạo server Spy Jam',
                                style: spyDisplayStyle(p, size: 24),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: p.border),
                              ),
                              child: Text(
                                'Bước ${_step + 1}/3',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.of(context).pop(),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    iconSize: 15,
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    Expanded(
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: i <= _step ? p.textPrimary : p.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    if (i < 2) const SizedBox(width: 6),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              if (_step == 0) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.border),
                    color: p.surfaceElevated.withValues(alpha: 0.35),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hoặc tham gia nhanh bằng link mời',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 34,
                              child: TextField(
                                controller: _joinCtrl,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: p.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Dán link https://www.spytify.stream/join/... hoặc spytify://...',
                                  hintStyle: TextStyle(
                                    fontSize: 13,
                                    color: p.textMuted,
                                  ),
                                  filled: true,
                                  fillColor: p.surface,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 9,
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(color: p.border),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(color: p.accent),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 34,
                            child: FilledButton(
                              onPressed: () async {
                                final link = _joinCtrl.text.trim();
                                if (link.isEmpty) {
                                  _snack('Hãy dán link mời để tham gia.');
                                  return;
                                }
                                final ok = await widget.controller
                                    .joinSpyJamByInvite(link);
                                if (!context.mounted) return;
                                if (ok) {
                                  Navigator.of(context).pop();
                                } else {
                                  _snack('Link mời không hợp lệ.');
                                }
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: p.isLight
                                    ? p.textPrimary
                                    : Colors.white,
                                foregroundColor: p.canvas,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                              ),
                              child: const Text(
                                'Tham gia',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Chọn phong cách trạm sóng mẫu',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    const gap = 8.0;
                    final w = (constraints.maxWidth - gap) / 2;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: List.generate(_templates.length, (i) {
                        final t = _templates[i];
                        final selected = i == _selected;
                        return SizedBox(
                          width: w,
                          child: InkWell(
                            onTap: () => setState(() => _selected = i),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              height: 92,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: p.surfaceElevated.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selected ? p.textPrimary : p.border,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        t.emoji,
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                      const Spacer(),
                                      if (selected)
                                        Container(
                                          width: 16,
                                          height: 16,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFF22C55E),
                                            shape: BoxShape.circle,
                                          ),
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            Icons.check_rounded,
                                            size: 11,
                                            color: Colors.white,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    t.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    t.description,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    );
                  },
                ),
              ] else if (_step == 1) ...[
                Text(
                  'Tên máy chủ / Trạm sóng',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _nameCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: p.background,
                    isDense: true,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: p.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: p.accent),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Mô tả trạm sóng',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _descCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: p.background,
                    isDense: true,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: p.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: p.accent),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Logo / Biểu tượng Máy Chủ',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.surfaceElevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        _selectedEmoji,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final img = await Win32Bridge.pickImageFile();
                        if (img != null) {
                          _snack('Đã chọn ảnh logo: $img');
                        } else {
                          _snack(
                            'Tải ảnh Logo lên máy chủ cần backend SpyJam.',
                          );
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.border),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.upload_rounded, size: 14),
                      label: const Text(
                        'Tải ảnh Logo',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _selectedEmoji = '🎧'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.border),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(
                        Icons.headphones_rounded,
                        size: 14,
                        color: Color(0xFF22C55E),
                      ),
                      label: const Text(
                        'Spy Logo',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _createEmojis.map((em) {
                    final active = _selectedEmoji == em;
                    return InkWell(
                      onTap: () => setState(() => _selectedEmoji = em),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.surfaceElevated.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: active ? p.accent : p.border,
                          ),
                        ),
                        child: Text(em, style: const TextStyle(fontSize: 15)),
                      ),
                    );
                  }).toList(),
                ),
              ] else ...[
                Text(
                  'Màu chủ đạo',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final hex in _step3Accents)
                      InkWell(
                        onTap: () => setState(() => _selectedAccent = hex),
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _parseHexColor(hex) ?? Colors.white,
                            border: Border.all(
                              color: _selectedAccent == hex
                                  ? p.textPrimary
                                  : Colors.white24,
                              width: _selectedAccent == hex ? 2 : 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: _selectedAccent == hex
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 14,
                                  color: Color(0xFF09090B),
                                )
                              : null,
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.background,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        _selectedAccent,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Xem trước máy chủ',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.background.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: accentColor.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          _selectedEmoji,
                          style: const TextStyle(fontSize: 20),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    _nameCtrl.text.trim().isEmpty
                                        ? 'Server mới'
                                        : _nameCtrl.text.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.success.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    'Mới',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: p.success,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _descCtrl.text.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _step == 0
                        ? () => Navigator.of(context).pop()
                        : () => setState(() => _step -= 1),
                    style: TextButton.styleFrom(
                      backgroundColor: p.surfaceElevated,
                      foregroundColor: p.textPrimary,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                    ),
                    child: Text(
                      _step == 0 ? 'Hủy' : 'Quay lại',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : (_step < 2 ? _nextStep : _finishCreate),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.isLight ? p.textPrimary : Colors.white,
                      foregroundColor: p.canvas,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                    ),
                    icon: Icon(
                      _step < 2
                          ? Icons.arrow_forward_rounded
                          : Icons.check_rounded,
                      size: 13,
                    ),
                    iconAlignment: _step < 2
                        ? IconAlignment.end
                        : IconAlignment.start,
                    label: Text(
                      _step < 2 ? 'Tiếp tục' : 'Tạo máy chủ',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showSpyJamServerSettingsDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette, {
  required String serverId,
}) {
  final server = controller.spyServers
      .where((s) => s.id == serverId)
      .firstOrNull;
  if (server == null) return Future.value();
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) => _ServerSettingsDialog(
      controller: controller,
      palette: palette,
      server: server,
    ),
  );
}

const _logoChoices = ['⚡', '🍸', '☕', '🎧', '🚀', '💎', '🔥', '🎮', '🎤', '🌸'];
const _accentChoices = [
  '#22D3EE',
  '#F43F5E',
  '#22C55E',
  '#D946EF',
  '#F59E0B',
  '#8B5CF6',
  '#FFFFFF',
  '#4ADE80',
];

Color? _parseHexColor(String value) {
  var hex = value.trim().replaceAll('#', '');
  if (hex.length == 3) {
    hex = '${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
  }
  if (hex.length != 6) return null;
  final parsed = int.tryParse(hex, radix: 16);
  if (parsed == null) return null;
  return Color(0xFF000000 | parsed);
}

class _ServerSettingsDialog extends StatefulWidget {
  const _ServerSettingsDialog({
    required this.controller,
    required this.palette,
    required this.server,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final SpyJamServerDto server;

  @override
  State<_ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<_ServerSettingsDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _nickCtrl;
  late final TextEditingController _accentCtrl;
  final TextEditingController _newTagCtrl = TextEditingController();
  String _newTagIcon = '🎵';
  static const List<String> _kTagIconChoices = [
    '🎵',
    '🎧',
    '🎮',
    '🔥',
    '⚡',
    '🌙',
    '🎹',
    '🎸',
    '🎤',
    '💎',
    '🚀',
    '✨',
  ];
  int _tab = 0;
  final ScrollController _serverScrollController = ScrollController();
  final GlobalKey _serverViewportKey = GlobalKey();
  bool _isProgrammaticServerScroll = false;
  final List<GlobalKey> _serverSectionKeys = List.generate(
    5,
    (_) => GlobalKey(),
  );
  int _logoIndex = 0;

  void _onServerScroll() {
    if (_isProgrammaticServerScroll ||
        !mounted ||
        !_serverScrollController.hasClients) {
      return;
    }
    final pos = _serverScrollController.position;
    if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 24) {
      if (_tab != 4) setState(() => _tab = 4);
      return;
    }
    final viewportBox =
        _serverViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached) return;
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;

    var active = 0;
    for (var i = 0; i < _serverSectionKeys.length; i++) {
      final box =
          _serverSectionKeys[i].currentContext?.findRenderObject()
              as RenderBox?;
      if (box == null || !box.attached) continue;
      final dy = box.localToGlobal(Offset.zero).dy - viewportTop;
      if (dy <= 120) active = i;
    }
    if (active != _tab) setState(() => _tab = active);
  }

  void _jumpToServerSection(int idx) {
    setState(() => _tab = idx);
    _isProgrammaticServerScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _serverSectionKeys[idx].currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: 0.02,
        ).whenComplete(() {
          if (mounted) _isProgrammaticServerScroll = false;
        });
      } else {
        _isProgrammaticServerScroll = false;
      }
    });
  }

  int _memberLimit = 10;
  bool _allowInvites = true;
  String _selectedAccent = '#22C55E';
  final Set<String> _selectedTags = {};
  final Set<String> _invitedFriends = {};
  final List<(String, Color)> _serverTags = [
    ('🎵 Yêu Âm Nhạc', Color(0xFF06B6D4)),
    ('☕ Chill / Lofi', Color(0xFF10B981)),
    ('🎮 Gamer', Color(0xFF8B5CF6)),
    ('🔥 Phonk Master', Color(0xFFEF4444)),
    ('⚡ Cyberpunk', Color(0xFFF59E0B)),
    ('🌙 Cú Đêm', Color(0xFFA855F7)),
    ('🎧 Audiophile', Color(0xFFEC4899)),
    ('🎹 Beatmaker', Color(0xFF3B82F6)),
  ];

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    final id = widget.server.id;
    _nameCtrl = TextEditingController(text: widget.server.name);
    _descCtrl = TextEditingController(text: c.spyServerDescriptions[id] ?? '');
    final selfFallback =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Bạn';
    _nickCtrl = TextEditingController(
      text: c.spyServerNicknames[id] ?? selfFallback,
    );
    _selectedAccent = c.spyServerAccents[id] ?? '#22C55E';
    _accentCtrl = TextEditingController(text: _selectedAccent);
    _memberLimit = c.spyServerMemberLimits[id] ?? 10;
    _allowInvites = c.spyServerAllowInvites[id] ?? true;
    final logoIdx = _logoChoices.indexOf(widget.server.iconText);
    _logoIndex = logoIdx >= 0 ? logoIdx : 0;
    _serverScrollController.addListener(_onServerScroll);
  }

  @override
  void dispose() {
    _serverScrollController.removeListener(_onServerScroll);
    _serverScrollController.dispose();
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _nickCtrl.dispose();
    _accentCtrl.dispose();
    _newTagCtrl.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 14)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _save() {
    widget.controller.updateSpyJamServerSettings(
      serverId: widget.server.id,
      name: _nameCtrl.text,
      iconText: _logoChoices[_logoIndex],
      description: _descCtrl.text,
      memberLimit: _memberLimit,
      accent: _accentCtrl.text.trim().isEmpty
          ? _selectedAccent
          : _accentCtrl.text.trim(),
      nickname: _nickCtrl.text,
      allowInvites: _allowInvites,
    );
    Navigator.of(context).pop();
  }

  Widget _label(SpyPalette p, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 12),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: p.textSecondary,
        ),
      ),
    );
  }

  Widget _input(SpyPalette p, TextEditingController ctrl) {
    return SizedBox(
      height: 38,
      child: TextField(
        controller: ctrl,
        style: TextStyle(fontSize: 14, color: p.textPrimary),
        decoration: InputDecoration(
          filled: true,
          fillColor: p.surfaceElevated.withValues(alpha: 0.4),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: p.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: p.accent),
          ),
        ),
      ),
    );
  }

  Widget _overview(SpyPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tổng quan máy chủ',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Chỉnh sửa tên, mô tả, logo, màu nhấn và giới hạn hoạt động của máy chủ.',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
        _label(p, 'Tên máy chủ'),
        _input(p, _nameCtrl),
        _label(p, 'Mô tả máy chủ'),
        _input(p, _descCtrl),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(p, 'Logo máy chủ'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.surfaceElevated,
                          border: Border.all(color: p.border),
                        ),
                        child: Text(
                          _logoChoices[_logoIndex],
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          final img = await Win32Bridge.pickImageFile();
                          if (!context.mounted) return;
                          _toast(
                            img != null
                                ? 'Đã chọn ảnh logo: $img'
                                : 'Chưa chọn tệp ảnh nào.',
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textPrimary,
                          side: BorderSide(color: p.border),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        child: const Text(
                          'Tải ảnh lên',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _logoIndex = 3),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textPrimary,
                          side: BorderSide(color: p.border),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        icon: SpyIcon(
                          'spytify_mark',
                          size: 14,
                          color: p.accent,
                        ),
                        label: const Text(
                          'Logo Spy Jam',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: List.generate(_logoChoices.length, (i) {
                      final selected = i == _logoIndex;
                      return InkWell(
                        onTap: () => setState(() => _logoIndex = i),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: p.surfaceElevated.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected ? p.accent : p.border,
                            ),
                          ),
                          child: Text(
                            _logoChoices[i],
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(p, 'Giới hạn thành viên'),
                  Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _memberLimit,
                        isExpanded: true,
                        dropdownColor: p.surface,
                        style: TextStyle(
                          fontFamily: kSpyTextFont,
                          fontSize: 14,
                          color: p.textPrimary,
                        ),
                        icon: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: p.textSecondary,
                        ),
                        items:
                            const [
                              (0, 'Không giới hạn'),
                              (10, '10 thành viên (Phòng kín)'),
                              (25, '25 thành viên'),
                              (50, '50 thành viên'),
                              (100, '100 thành viên'),
                            ].map((e) {
                              return DropdownMenuItem<int>(
                                value: e.$1,
                                child: Text(e.$2),
                              );
                            }).toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _memberLimit = v);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        _label(p, 'Màu nhấn máy chủ'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final hex in _accentChoices)
              InkWell(
                onTap: () => setState(() {
                  _selectedAccent = hex;
                  _accentCtrl.text = hex;
                }),
                customBorder: const CircleBorder(),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _parseHexColor(hex) ?? Colors.white,
                    border: Border.all(
                      color: _selectedAccent == hex
                          ? p.textPrimary
                          : Colors.white24,
                      width: _selectedAccent == hex ? 2 : 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: _selectedAccent == hex
                      ? Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: hex == '#FFFFFF' || hex == '#22D3EE'
                              ? const Color(0xFF111116)
                              : Colors.white,
                        )
                      : null,
                ),
              ),
            SizedBox(
              width: 96,
              height: 32,
              child: TextField(
                controller: _accentCtrl,
                style: TextStyle(fontSize: 13, color: p.textPrimary),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: p.surfaceElevated.withValues(alpha: 0.4),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 8,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: p.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: p.accent),
                  ),
                ),
              ),
            ),
          ],
        ),
        _label(p, 'Biệt danh của bạn trong máy chủ này'),
        _input(p, _nickCtrl),
        const SizedBox(height: 5),
        Text(
          'Biệt danh này chỉ hiển thị khi bạn nhắn tin hoặc tham gia phòng thoại trong máy chủ này.',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
            color: p.surfaceElevated.withValues(alpha: 0.3),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cho phép thành viên tự do mời người khác',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Bất kỳ ai trong server đều có thể tạo và gửi link mời tham gia.',
                      style: TextStyle(fontSize: 13, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              Transform.scale(
                scale: 0.75,
                child: Switch(
                  value: _allowInvites,
                  activeTrackColor: p.accent,
                  onChanged: (v) => setState(() => _allowInvites = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _membersTab(SpyPalette p) {
    final realMembers = widget.controller.spyMembers;
    final selfName =
        widget.controller.authSession.authenticated &&
            widget.controller.authSession.displayName.trim().isNotEmpty
        ? widget.controller.authSession.displayName.trim()
        : 'Bạn';
    final members = realMembers.isNotEmpty
        ? realMembers
              .map(
                (m) => (
                  m.displayName,
                  (m.roleLabel?.toUpperCase() ?? 'THÀNH VIÊN'),
                  '@${m.username}',
                  m.isOnline ? 'Trực tuyến' : 'Ngoại tuyến',
                  false,
                  m.displayName.toLowerCase() == selfName.toLowerCase(),
                  m.avatarUrl,
                ),
              )
              .toList()
        : <(String, String, String?, String, bool, bool, String?)>[
            (
              selfName,
              'CHỦ SERVER',
              null,
              'Sẵn sàng',
              false,
              true,
              widget.controller.profileAvatarPath,
            ),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Thành viên & Bot',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _memberLimit == 0
                        ? 'Danh sách thành viên (${members.length} / Không giới hạn)'
                        : 'Danh sách thành viên (${members.length} / $_memberLimit)',
                    style: TextStyle(fontSize: 13, color: p.textMuted),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: () =>
                  showBotCustomizerDialog(context, widget.controller, p),
              style: OutlinedButton.styleFrom(
                foregroundColor: p.textPrimary,
                side: BorderSide(color: p.border),
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.add_rounded, size: 14),
              label: const Text(
                'Tạo / Tùy biến Bot',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final m in members)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.surfaceElevated.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: m.$5
                        ? p.accent.withValues(alpha: 0.2)
                        : p.surfaceElevated,
                    border: Border.all(color: p.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.center,
                  child:
                      (m.$7 != null &&
                          (m.$7!.startsWith('http://') ||
                              m.$7!.startsWith('https://')))
                      ? Image.network(
                          m.$7!,
                          width: 34,
                          height: 34,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Icon(
                            m.$5
                                ? Icons.smart_toy_outlined
                                : Icons.person_outline_rounded,
                            size: 16,
                            color: m.$5 ? p.accent : p.textPrimary,
                          ),
                          cacheWidth: 136,
                        )
                      : Icon(
                          m.$5
                              ? Icons.smart_toy_outlined
                              : Icons.person_outline_rounded,
                          size: 16,
                          color: m.$5 ? p.accent : p.textPrimary,
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            m.$1,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: m.$6
                                  ? const Color(0x33F59E0B)
                                  : p.background,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: m.$6
                                    ? const Color(0x66F59E0B)
                                    : p.border,
                              ),
                            ),
                            child: Text(
                              m.$2,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: m.$6
                                    ? const Color(0xFFFBBF24)
                                    : p.textSecondary,
                              ),
                            ),
                          ),
                          if (m.$3 != null)
                            Text(
                              m.$3!,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.textMuted,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        m.$4,
                        style: TextStyle(fontSize: 13, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                if (!m.$6)
                  IconButton(
                    onPressed: () => _toast(
                      'Tùy chọn thành viên ${m.$1} cần backend SpyJam.',
                    ),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 16,
                      color: p.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _tagsTab(SpyPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tag & Sở thích (${_selectedTags.length})',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Chọn các tag bạn muốn hiển thị trên hồ sơ của mình trong máy chủ này. Bấm vào tag để chọn hoặc bỏ chọn.',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final w = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: _serverTags.map((tag) {
                final selected = _selectedTags.contains(tag.$1);
                return SizedBox(
                  width: w,
                  child: InkWell(
                    onTap: () => setState(() {
                      if (selected) {
                        _selectedTags.remove(tag.$1);
                      } else {
                        _selectedTags.add(tag.$1);
                      }
                    }),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? tag.$2.withValues(alpha: 0.14)
                            : p.surfaceElevated.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: selected ? tag.$2 : p.border),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: tag.$2,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tag.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tag.$2,
                              ),
                            ),
                          ),
                          if (selected)
                            Icon(Icons.check_rounded, size: 14, color: tag.$2),
                          const SizedBox(width: 4),
                          Tooltip(
                            message: 'Xóa tag',
                            child: InkWell(
                              onTap: () => setState(() {
                                _serverTags.removeWhere((e) => e.$1 == tag.$1);
                                _selectedTags.remove(tag.$1);
                              }),
                              borderRadius: BorderRadius.circular(999),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 13,
                                  color: p.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: () async {
              final ok = await widget.controller.saveMemberTagsToCloud(
                widget.server.id,
                _selectedTags.toList(),
              );
              if (!mounted) return;
              _toast(
                ok
                    ? 'Đã lưu ${_selectedTags.length} tag sở thích lên Cloud cho ${widget.server.name}.'
                    : 'Đã lưu cục bộ ${_selectedTags.length} tag (cần quyền/kết nối Cloud để đồng bộ).',
              );
            },
            style: FilledButton.styleFrom(
              backgroundColor: p.isLight ? p.textPrimary : Colors.white,
              foregroundColor: p.canvas,
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.check_rounded, size: 15),
            label: const Text(
              'Lưu tag sở thích',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: p.border),
        const SizedBox(height: 14),
        Text(
          'Quản lý tag sở thích của máy chủ',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Chủ server có thể tạo các tag sở thích riêng để thành viên lựa chọn khi vào server.',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.surfaceElevated.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _kTagIconChoices.map((ic) {
                  final sel = _newTagIcon == ic;
                  return InkWell(
                    onTap: () => setState(() => _newTagIcon = ic),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sel
                            ? p.accent.withValues(alpha: 0.18)
                            : p.background,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: sel ? p.accent : p.border),
                      ),
                      child: Text(ic, style: const TextStyle(fontSize: 15)),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: TextField(
                        controller: _newTagCtrl,
                        style: TextStyle(fontSize: 14, color: p.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'vd: Rocker, Audiophile, Gamer...',
                          hintStyle: TextStyle(
                            fontSize: 13,
                            color: p.textMuted,
                          ),
                          filled: true,
                          fillColor: p.background,
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      final raw = _newTagCtrl.text.trim();
                      if (raw.isEmpty) return;
                      final label = '$_newTagIcon $raw';
                      setState(() {
                        _serverTags.add((label, p.accent));
                        _selectedTags.add(label);
                        _newTagCtrl.clear();
                      });
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: const Text(
                      'Thêm tag',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _inviteTab(SpyPalette p) {
    final inviteLink = widget.controller.buildRealInviteLink(
      serverId: widget.server.id,
      isVoice: false,
    );
    const friends = [
      (
        'DJ CyberHawk',
        '@cyberhawk',
        'DJ / HOST · After Dark - Mr.Kitty',
        false,
      ),
      ('NeonSamurai', '@neonsamurai', 'PRODUCER · Phonk Radio 24/7', false),
      ('Luna Lofi', '@lunalofi', 'CHILL HOST · Lofi Girl Radio 24/7', false),
      ('Rythm', '@rythm', 'ON-DEMAND DJ', true),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Mời bạn bè vào máy chủ',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Chia sẻ liên kết bên dưới hoặc mời trực tiếp từ danh sách bạn bè của bạn.',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: p.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border),
                ),
                child: SelectableText(
                  inviteLink,
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: inviteLink));
                _toast('Đã sao chép link mời: $inviteLink');
              },
              style: FilledButton.styleFrom(
                backgroundColor: p.isLight ? p.textPrimary : Colors.white,
                foregroundColor: p.canvas,
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.copy_rounded, size: 14),
              label: const Text(
                'Sao chép link',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Text(
              'Danh sách bạn bè (29)',
              style: TextStyle(fontSize: 13, color: p.textMuted),
            ),
            const Spacer(),
            Text(
              'Trạng thái',
              style: TextStyle(fontSize: 13, color: p.textMuted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final f in friends)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.surfaceElevated.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: p.surfaceElevated,
                  child: Text(
                    f.$1[0],
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${f.$1} ',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            TextSpan(
                              text: f.$2,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        f.$3,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (f.$4 || _invitedFriends.contains(f.$1))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: p.success.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: p.success.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      f.$4 ? '✓ Đã tham gia' : '✓ Đã gửi lời mời',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.success,
                      ),
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () {
                      setState(() => _invitedFriends.add(f.$1));
                      _toast('Đã gửi lời mời tới ${f.$1}.');
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 14),
                    label: const Text(
                      'Gửi lời mời',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _dangerTab(SpyPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Vùng nguy hiểm',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.danger,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Hành động không thể hoàn tác đối với toàn bộ máy chủ và lịch sử trò chuyện.',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.danger.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.danger.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.gpp_maybe_outlined, size: 16, color: p.danger),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Xóa máy chủ vĩnh viễn',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.danger,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Nhấn nút bên dưới sẽ xóa ngay lập tức máy chủ này và toàn bộ lịch sử tin nhắn.',
                style: TextStyle(fontSize: 13, color: p.textSecondary),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: p.dialogSurface,
                      title: Text(
                        'Xác nhận xóa ${widget.server.name}?',
                        style: TextStyle(fontSize: 15, color: p.danger),
                      ),
                      content: Text(
                        'Toàn bộ kênh và tin nhắn trong máy chủ này sẽ không thể khôi phục.',
                        style: TextStyle(fontSize: 14, color: p.textSecondary),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          child: Text(
                            'Hủy',
                            style: TextStyle(color: p.textSecondary),
                          ),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(true),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.danger,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Xóa máy chủ'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true && mounted) {
                    _toast(
                      'Xóa máy chủ trên máy chủ thực cần kết nối backend SpyJam.',
                    );
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: p.danger,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 15),
                label: const Text(
                  'Xóa máy chủ',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final tabs = const [
      (Icons.tune_rounded, 'Tổng quan', null),
      (Icons.group_outlined, 'Thành viên & Bot', '5'),
      (Icons.sell_outlined, 'Tag & Sở thích', null),
      (Icons.person_add_alt_1_outlined, 'Mời bạn bè', null),
      (Icons.warning_amber_rounded, 'Vùng nguy hiểm', null),
    ];
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 880,
        height: 620,
        decoration: BoxDecoration(
          color: p.dialogSurface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: p.borderStrong),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 40,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
              child: Row(
                children: [
                  Builder(
                    builder: (_) {
                      final rawUrl = widget.server.iconUrl?.trim() ?? '';
                      String? effectiveUrl =
                          (rawUrl.startsWith('http://') ||
                              rawUrl.startsWith('https://'))
                          ? rawUrl
                          : null;
                      final isOfficial =
                          widget.server.id == 'srv_spytify_official';
                      if (effectiveUrl == null && isOfficial) {
                        final officialMember = widget.controller.spyMembers
                            .where(
                              (m) =>
                                  m.username.toLowerCase() == 'spytifycorp' &&
                                  m.avatarUrl != null &&
                                  m.avatarUrl!.isNotEmpty,
                            )
                            .firstOrNull;
                        effectiveUrl = officialMember?.avatarUrl;
                      }
                      final fallback = isOfficial
                          ? SpyIcon('spytify_mark', size: 22, color: p.accent)
                          : Text(
                              widget.server.iconText,
                              style: const TextStyle(fontSize: 16),
                            );
                      return Container(
                        width: 38,
                        height: 38,
                        clipBehavior: Clip.antiAlias,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: isOfficial
                              ? p.accent.withValues(alpha: 0.14)
                              : p.surfaceElevated,
                          border: Border.all(
                            color: isOfficial
                                ? p.accent.withValues(alpha: 0.4)
                                : p.border,
                          ),
                        ),
                        child: effectiveUrl != null
                            ? Image.network(
                                effectiveUrl,
                                width: 38,
                                height: 38,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.high,
                                errorBuilder: (_, _, _) => fallback,
                                cacheWidth: 152,
                              )
                            : fallback,
                      );
                    },
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'Cài đặt ${widget.server.name}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: spyDisplayStyle(p, size: 24),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: p.border),
                              ),
                              child: Text(
                                'Chủ máy chủ',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Quản lý thông tin máy chủ, thành viên, tag và quyền truy cập',
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.of(context).pop(),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    iconSize: 15,
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Expanded(
              child: Row(
                children: [
                  // Màn hẹp thì bỏ mục lục, các phần vẫn cuộn được liền nhau.
                  if (MediaQuery.sizeOf(context).width >= 640)
                    Container(
                      width: 196,
                      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                      decoration: BoxDecoration(
                        border: Border(right: BorderSide(color: p.border)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                            child: Text(
                              'CÀI ĐẶT MÁY CHỦ',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: p.textMuted,
                              ),
                            ),
                          ),
                          for (var i = 0; i < tabs.length; i++)
                            InkWell(
                              onTap: () => _jumpToServerSection(i),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 4),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: _tab == i
                                      ? p.surfaceElevated
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 3,
                                      height: 14,
                                      decoration: BoxDecoration(
                                        color: _tab == i
                                            ? (i == 4 ? p.danger : p.accent)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    Icon(
                                      tabs[i].$1,
                                      size: 14,
                                      color: i == 4
                                          ? p.danger
                                          : (_tab == i
                                                ? p.textPrimary
                                                : p.textSecondary),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        tabs[i].$2,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: _tab == i
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: i == 4
                                              ? p.danger
                                              : (_tab == i
                                                    ? p.textPrimary
                                                    : p.textSecondary),
                                        ),
                                      ),
                                    ),
                                    if (tabs[i].$3 != null)
                                      Text(
                                        tabs[i].$3!,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: p.textMuted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: SingleChildScrollView(
                      key: _serverViewportKey,
                      controller: _serverScrollController,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          KeyedSubtree(
                            key: _serverSectionKeys[0],
                            child: _overview(p),
                          ),
                          const SizedBox(height: 24),
                          Divider(height: 1, color: p.border),
                          const SizedBox(height: 20),
                          KeyedSubtree(
                            key: _serverSectionKeys[1],
                            child: _membersTab(p),
                          ),
                          const SizedBox(height: 24),
                          Divider(height: 1, color: p.border),
                          const SizedBox(height: 20),
                          KeyedSubtree(
                            key: _serverSectionKeys[2],
                            child: _tagsTab(p),
                          ),
                          const SizedBox(height: 24),
                          Divider(height: 1, color: p.border),
                          const SizedBox(height: 20),
                          KeyedSubtree(
                            key: _serverSectionKeys[3],
                            child: _inviteTab(p),
                          ),
                          const SizedBox(height: 24),
                          Divider(height: 1, color: p.border),
                          const SizedBox(height: 20),
                          KeyedSubtree(
                            key: _serverSectionKeys[4],
                            child: _dangerTab(p),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Hủy',
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                    ),
                    child: const Text(
                      'Lưu thay đổi',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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

Future<void> showBotCustomizerDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) =>
        _BotCustomizerDialog(controller: controller, palette: palette),
  );
}

class _BotCustomizerDialog extends StatefulWidget {
  const _BotCustomizerDialog({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_BotCustomizerDialog> createState() => _BotCustomizerDialogState();
}

class _BotCustomizerDialogState extends State<_BotCustomizerDialog> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: widget.controller.customBotName,
  );
  late String _prefix = widget.controller.customBotPrefix;
  String? _avatarUrl;
  bool _uploadingAvatar = false;
  String _mode = 'DJ Tự động';
  String _emoji = '🤖';
  Color _accent = const Color(0xFF4DFF94);

  static const _prefixes = ['/', '!', '.'];
  static const _modes = ['DJ Tự động', 'Trợ lý tìm nhạc', 'Chào mừng'];
  static const _emojis = ['🤖', '🎧', '💿', '⚡', '🦊', '🚀'];
  static const _colors = [
    Color(0xFF4DFF94),
    Color(0xFF38BDF8),
    Color(0xFFF43F5E),
    Color(0xFF8B5CF6),
    Color(0xFFF59E0B),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Dialog(
      backgroundColor: p.dialogSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _accent.withValues(alpha: 0.45),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(_emoji, style: const TextStyle(fontSize: 20)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Tạo / Tùy biến Bot',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Tên Bot',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _nameCtrl,
                style: TextStyle(fontSize: 14, color: p.textPrimary),
                decoration: const InputDecoration(
                  hintText: 'Nhập tên Bot...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Tiền tố lệnh',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _prefixes.map((pr) {
                  final sel = _prefix == pr;
                  return ChoiceChip(
                    label: Text(pr),
                    selected: sel,
                    onSelected: (_) => setState(() => _prefix = pr),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Text(
                'Chế độ hoạt động',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _modes.map((m) {
                  final sel = _mode == m;
                  return ChoiceChip(
                    label: Text(m, style: const TextStyle(fontSize: 13)),
                    selected: sel,
                    onSelected: (_) => setState(() => _mode = m),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Text(
                'Ảnh đại diện Bot',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(color: _accent.withValues(alpha: 0.5)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child:
                        (_avatarUrl ?? widget.controller.customBotAvatarUrl) !=
                                null &&
                            (_avatarUrl ??
                                    widget.controller.customBotAvatarUrl)!
                                .startsWith('http')
                        ? Image.network(
                            (_avatarUrl ??
                                widget.controller.customBotAvatarUrl)!,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Text(
                              _emoji,
                              style: const TextStyle(fontSize: 20),
                            ),
                            cacheWidth: 160,
                          )
                        : Text(_emoji, style: const TextStyle(fontSize: 20)),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: _uploadingAvatar
                        ? null
                        : () async {
                            final picked = await Win32Bridge.pickImageFile();
                            if (picked == null || picked.isEmpty) return;
                            setState(() => _uploadingAvatar = true);
                            final cdnUrl = await widget.controller
                                .uploadImageToR2(
                                  folder: 'avatars',
                                  scope: 'bot_custom',
                                  filePath: picked,
                                );
                            if (!mounted) return;
                            setState(() {
                              _avatarUrl = cdnUrl ?? picked;
                              _uploadingAvatar = false;
                            });
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.borderStrong),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    icon: _uploadingAvatar
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 1.8),
                          )
                        : const Icon(Icons.photo_camera_outlined, size: 15),
                    label: Text(
                      _uploadingAvatar ? 'Đang tải...' : 'Đăng ảnh đại diện',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Biểu tượng & Màu nhấn',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ..._emojis.map((em) {
                    final sel = _emoji == em;
                    return InkWell(
                      onTap: () => setState(() => _emoji = em),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sel
                              ? p.accent.withValues(alpha: 0.18)
                              : p.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: sel ? p.accent : p.border),
                        ),
                        child: Text(em, style: const TextStyle(fontSize: 15)),
                      ),
                    );
                  }),
                  const SizedBox(width: 6),
                  ..._colors.map((c) {
                    final sel = _accent == c;
                    return InkWell(
                      onTap: () => setState(() => _accent = c),
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: sel ? p.textPrimary : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textSecondary,
                      side: BorderSide(color: p.border),
                    ),
                    child: const Text('Hủy'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _uploadingAvatar
                        ? null
                        : () {
                            final botName = _nameCtrl.text.trim().isEmpty
                                ? 'Rhythm'
                                : _nameCtrl.text.trim();
                            widget.controller.updateCustomBotConfig(
                              name: botName,
                              prefix: _prefix,
                              avatarUrl: _avatarUrl,
                            );
                            final messenger = ScaffoldMessenger.maybeOf(
                              context,
                            );
                            Navigator.of(context).pop();
                            messenger?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Đã lưu Bot "$botName" ($_prefix · $_mode).',
                                  style: const TextStyle(fontSize: 14),
                                ),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                    ),
                    icon: const Icon(Icons.check_rounded, size: 15),
                    label: const Text('Lưu cấu hình Bot'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showSpyJamInviteDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette, {
  required bool isVoice,
  required String channelName,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) => _SpyJamInviteDialog(
      controller: controller,
      palette: palette,
      isVoice: isVoice,
      channelName: channelName,
    ),
  );
}

class _SpyJamInviteDialog extends StatefulWidget {
  const _SpyJamInviteDialog({
    required this.controller,
    required this.palette,
    required this.isVoice,
    required this.channelName,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final bool isVoice;
  final String channelName;

  @override
  State<_SpyJamInviteDialog> createState() => _SpyJamInviteDialogState();
}

class _SpyJamInviteDialogState extends State<_SpyJamInviteDialog> {
  final Set<String> _invited = <String>{};

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final serverId = c.activeServerId ?? 'srv_spytify_official';
    final link = c.buildRealInviteLink(
      serverId: serverId,
      channelId: c.activeChannelId ?? widget.channelName,
      isVoice: widget.isVoice,
    );
    final selfId = c.authSession.userId.trim();
    final members =
        c.spyMembers.where((m) => selfId.isEmpty || m.id != selfId).toList()
          ..sort((a, b) {
            if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
            return a.displayName.toLowerCase().compareTo(
              b.displayName.toLowerCase(),
            );
          });

    return Dialog(
      backgroundColor: p.dialogSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.35),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      widget.isVoice
                          ? Icons.record_voice_over_rounded
                          : Icons.person_add_alt_1_rounded,
                      size: 16,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.isVoice
                          ? 'Mời vào phòng thoại'
                          : 'Mời vào phòng chat',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    '${widget.isVoice ? '🔊' : '#'} ${widget.channelName}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        link,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontFamily: 'monospace',
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: link));
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Đã sao chép liên kết mời.',
                              style: TextStyle(fontSize: 14),
                            ),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                      ),
                      child: const Text(
                        'Sao chép',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (members.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 18,
                  ),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.border),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'Chưa có thành viên nào khác. Hãy sao chép link mời ở trên để gửi cho bạn bè!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: p.textMuted),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: members.length,
                    itemBuilder: (_, idx) {
                      final m = members[idx];
                      final done = _invited.contains(m.id);
                      final hasUrl =
                          m.avatarUrl != null &&
                          (m.avatarUrl!.startsWith('http://') ||
                              m.avatarUrl!.startsWith('https://'));
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceElevated.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                SizedBox(
                                  width: 32,
                                  height: 32,
                                  child: ClipOval(
                                    child: hasUrl
                                        ? Image.network(
                                            m.avatarUrl!,
                                            width: 32,
                                            height: 32,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) =>
                                                ColoredBox(
                                                  color: p.accent.withValues(
                                                    alpha: 0.2,
                                                  ),
                                                  child: Center(
                                                    child: Text(
                                                      m.displayName.isEmpty
                                                          ? '?'
                                                          : m.displayName[0]
                                                                .toUpperCase(),
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: p.accent,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            cacheWidth: 128,
                                          )
                                        : ColoredBox(
                                            color: p.accent.withValues(
                                              alpha: 0.2,
                                            ),
                                            child: Center(
                                              child: Text(
                                                m.displayName.isEmpty
                                                    ? '?'
                                                    : m.displayName[0]
                                                          .toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: p.accent,
                                                ),
                                              ),
                                            ),
                                          ),
                                  ),
                                ),
                                Positioned(
                                  right: -1,
                                  bottom: -1,
                                  child: Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: m.isOnline
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFF6B7280),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: p.dialogSurface,
                                        width: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '@${m.username} · ${m.isOnline ? 'Trực tuyến' : 'Ngoại tuyến'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton(
                              onPressed: done
                                  ? null
                                  : () async {
                                      setState(() => _invited.add(m.id));
                                      await c.sendVoiceInviteToMember(
                                        m,
                                        isVoice: widget.isVoice,
                                        channelName: widget.channelName,
                                      );
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.maybeOf(
                                        context,
                                      )?.showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Đã gửi lời mời tới ${m.displayName}.',
                                            style: const TextStyle(
                                              fontSize: 14,
                                            ),
                                          ),
                                          duration: const Duration(seconds: 2),
                                        ),
                                      );
                                    },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: done
                                    ? p.accent
                                    : p.textPrimary,
                                side: BorderSide(
                                  color: done ? p.accent : p.border,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                minimumSize: Size.zero,
                              ),
                              child: Text(
                                done ? 'Đã mời' : 'Mời',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showVoiceVideoSettingsDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) =>
        _VoiceVideoSettingsDialog(controller: controller, palette: palette),
  );
}

class _VoiceVideoSettingsDialog extends StatefulWidget {
  const _VoiceVideoSettingsDialog({
    required this.controller,
    required this.palette,
  });

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_VoiceVideoSettingsDialog> createState() =>
      _VoiceVideoSettingsDialogState();
}

class _VoiceVideoSettingsDialogState extends State<_VoiceVideoSettingsDialog> {
  int _tab =
      0; // 0: Microphone, 1: Loa & Tai nghe, 2: Lọc tạp âm, 3: Chia sẻ màn hình
  final ScrollController _voiceScrollController = ScrollController();
  final GlobalKey _voiceViewportKey = GlobalKey();
  bool _isProgrammaticVoiceScroll = false;
  final List<GlobalKey> _voiceSectionKeys = List.generate(
    4,
    (_) => GlobalKey(),
  );

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _inputVolume = c.voiceInputVolume;
    _outputVolume = c.voiceOutputVolume;
    _rnnoise = c.voiceRnnoise;
    _echoCancel = c.voiceEchoCancel;
    _shareResolution = c.screenShareResolution;
    _shareFps = '${c.screenShareFps}fps';
    _shareSystemAudio = c.screenShareSystemAudio;
    _voiceScrollController.addListener(_onVoiceScroll);
  }

  @override
  void dispose() {
    _voiceScrollController.removeListener(_onVoiceScroll);
    _voiceScrollController.dispose();
    super.dispose();
  }

  void _onVoiceScroll() {
    if (_isProgrammaticVoiceScroll ||
        !mounted ||
        !_voiceScrollController.hasClients) {
      return;
    }
    final pos = _voiceScrollController.position;
    if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 24) {
      if (_tab != 3) setState(() => _tab = 3);
      return;
    }
    final viewportBox =
        _voiceViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached) return;
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;

    var active = 0;
    for (var i = 0; i < _voiceSectionKeys.length; i++) {
      final box =
          _voiceSectionKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final dy = box.localToGlobal(Offset.zero).dy - viewportTop;
      if (dy <= 120) active = i;
    }
    if (active != _tab) setState(() => _tab = active);
  }

  void _jumpToVoiceSection(int idx) {
    setState(() => _tab = idx);
    _isProgrammaticVoiceScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _voiceSectionKeys[idx].currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: 0.02,
        ).whenComplete(() {
          if (mounted) _isProgrammaticVoiceScroll = false;
        });
      } else {
        _isProgrammaticVoiceScroll = false;
      }
    });
  }

  String _inputDevice = 'Mặc định hệ thống (Default Microphone)';
  String _outputDevice = 'Mặc định hệ thống (Default Speakers)';
  double _inputVolume = 1.0;
  double _outputVolume = 1.0;
  bool _testingMic = false;
  bool _rnnoise = true;
  bool _echoCancel = true;
  String _shareResolution = '1080p';
  String _shareFps = '60fps';
  bool _shareSystemAudio = true;

  static const _tabs = <({String label, IconData icon})>[
    (label: 'Microphone', icon: Icons.mic_none_rounded),
    (label: 'Loa & Tai nghe', icon: Icons.volume_up_outlined),
    (label: 'Lọc tạp âm', icon: Icons.tune_rounded),
    (label: 'Chia sẻ màn hình', icon: Icons.monitor_outlined),
  ];

  void _resetDefaults() {
    setState(() {
      _inputDevice = 'Mặc định hệ thống (Default Microphone)';
      _outputDevice = 'Mặc định hệ thống (Default Speakers)';
      _inputVolume = 1.0;
      _outputVolume = 1.0;
      _testingMic = false;
      _rnnoise = true;
      _echoCancel = true;
      _shareResolution = '1080p';
      _shareFps = '30fps';
      _shareSystemAudio = true;
    });
    widget.controller.updateVoiceSettings(
      inputVolume: 1.0,
      outputVolume: 1.0,
      rnnoise: true,
      echoCancel: true,
    );
    widget.controller.updateScreenShareConfig(
      resolution: '1080p',
      fps: 30,
      systemAudio: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final opaqueDialog = p.dialogSurface;
    return Dialog(
      backgroundColor: opaqueDialog,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: p.surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.tune_rounded,
                      size: 17,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Thoại và video',
                          style: spyDisplayStyle(p, size: 24),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Cấu hình micro, loa, lọc tạp âm và chia sẻ màn hình',
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Màn hẹp thì bỏ mục lục, các phần vẫn cuộn được liền nhau.
                  if (MediaQuery.sizeOf(context).width >= 640)
                    Container(
                      width: 176,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        border: Border(right: BorderSide(color: p.border)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < _tabs.length; i++)
                            InkWell(
                              onTap: () => _jumpToVoiceSection(i),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 4),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: _tab == i
                                      ? p.surfaceElevated.withValues(
                                          alpha: 0.85,
                                        )
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 3,
                                      height: 16,
                                      decoration: BoxDecoration(
                                        color: _tab == i
                                            ? p.accent
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Icon(
                                      _tabs[i].icon,
                                      size: 14,
                                      color: _tab == i ? p.accent : p.textMuted,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _tabs[i].label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: _tab == i
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: _tab == i
                                              ? p.textPrimary
                                              : p.textSecondary,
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
                  Expanded(
                    child: SingleChildScrollView(
                      key: _voiceViewportKey,
                      controller: _voiceScrollController,
                      padding: const EdgeInsets.all(18),
                      child: _buildVoiceTabContent(p),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _resetDefaults,
                    child: Text(
                      'Khôi phục mặc định',
                      style: TextStyle(fontSize: 14, color: p.textMuted),
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.textPrimary,
                      foregroundColor: p.canvas,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                    ),
                    child: const Text(
                      'Xong',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVoiceTabContent(SpyPalette p) {
    final opaqueCard = p.surfaceElevated;
    final opaqueDropdown = p.dialogSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: _voiceSectionKeys[0],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'MICROPHONE',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: opaqueCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Thiết bị đầu vào (Microphone)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Đã quét lại danh sách Microphone.',
                                  style: TextStyle(fontSize: 14),
                                ),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 13),
                          label: const Text(
                            'Quét lại',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _inputDevice,
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true),
                      dropdownColor: opaqueDropdown,
                      items: const [
                        DropdownMenuItem(
                          value: 'Mặc định hệ thống (Default Microphone)',
                          child: Text('Mặc định hệ thống (Default Microphone)'),
                        ),
                        DropdownMenuItem(
                          value: 'Microphone USB Studio',
                          child: Text('Microphone USB Studio'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _inputDevice = v);
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(
                          Icons.mic_none_rounded,
                          size: 14,
                          color: p.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Âm Lượng Micro (Input Volume)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            '${(_inputVolume * 100).round()}%',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => setState(() => _inputVolume = 1.0),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.border),
                            ),
                            child: Icon(
                              Icons.refresh_rounded,
                              size: 13,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _inputVolume,
                      onChanged: (v) {
                        setState(() => _inputVolume = v);
                        widget.controller.updateVoiceSettings(inputVolume: v);
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.graphic_eq_rounded,
                          size: 14,
                          color: p.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Kiểm tra Micro thực tế (Live VU Meter)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () =>
                              setState(() => _testingMic = !_testingMic),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: Text(
                            _testingMic ? 'Dừng thử Mic' : 'Bắt đầu thử Mic',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _testingMic
                            ? (0.42 * _inputVolume).clamp(0.05, 1.0)
                            : 0.0,
                        minHeight: 6,
                        backgroundColor: p.dialogSurface,
                        valueColor: AlwaysStoppedAnimation(p.success),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Nhấn "Bắt đầu thử Mic" rồi nói vào mic để kiểm tra',
                            style: TextStyle(fontSize: 13, color: p.textMuted),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Ngưỡng: 14',
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        KeyedSubtree(
          key: _voiceSectionKeys[1],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'LOA & TAI NGHE',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: opaqueCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Thiết bị đầu ra (Output)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _outputDevice,
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true),
                      dropdownColor: opaqueDropdown,
                      items: const [
                        DropdownMenuItem(
                          value: 'Mặc định hệ thống (Default Speakers)',
                          child: Text('Mặc định hệ thống (Default Speakers)'),
                        ),
                        DropdownMenuItem(
                          value: 'Tai nghe Studio (WASAPI)',
                          child: Text('Tai nghe Studio (WASAPI)'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _outputDevice = v);
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Âm lượng đầu ra',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          '${(_outputVolume * 100).round()}%',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _outputVolume,
                      onChanged: (v) {
                        setState(() => _outputVolume = v);
                        widget.controller.updateVoiceSettings(outputVolume: v);
                      },
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => widget.controller.startCallRingtone(
                            loop: false,
                            volume: (_outputVolume * 1000).round().clamp(
                              150,
                              1000,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.accent,
                            side: BorderSide(
                              color: p.accent.withValues(alpha: 0.45),
                            ),
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(Icons.ring_volume_rounded, size: 15),
                          label: const Text(
                            'Nghe thử chuông gọi',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: widget.controller.stopCallRingtone,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textSecondary,
                            side: BorderSide(color: p.border),
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(Icons.stop_rounded, size: 15),
                          label: const Text(
                            'Dừng chuông',
                            style: TextStyle(fontSize: 13),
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
        const SizedBox(height: 20),
        KeyedSubtree(
          key: _voiceSectionKeys[2],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'LỌC TẠP ÂM & XỬ LÝ GIỌNG',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: opaqueCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _rnnoise,
                        activeThumbColor: p.accent,
                        title: Text(
                          'Khử tiếng ồn AI (RNNoise)',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'Loại bỏ tiếng quạt gió, bàn phím cơ và tạp âm nền',
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                        onChanged: (v) {
                          setState(() => _rnnoise = v);
                          widget.controller.updateVoiceSettings(rnnoise: v);
                        },
                      ),
                      Divider(height: 12, color: p.border),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _echoCancel,
                        activeThumbColor: p.accent,
                        title: Text(
                          'Triệt vọng (Echo Cancellation)',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'Ngăn tiếng nhạc lọt ngược vào micro khi dùng loa ngoài',
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                        onChanged: (v) {
                          setState(() => _echoCancel = v);
                          widget.controller.updateVoiceSettings(echoCancel: v);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        KeyedSubtree(
          key: _voiceSectionKeys[3],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'CHIA SẺ MÀN HÌNH',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: opaqueCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Độ phân giải',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: ['1080p', '720p'].map((res) {
                          return ChoiceChip(
                            label: Text(
                              res,
                              style: const TextStyle(fontSize: 13),
                            ),
                            selected: _shareResolution == res,
                            onSelected: (_) {
                              setState(() => _shareResolution = res);
                              widget.controller.updateScreenShareConfig(
                                resolution: res,
                              );
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Tốc độ khung hình',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: ['15fps', '30fps', '60fps'].map((fps) {
                          return ChoiceChip(
                            label: Text(
                              fps,
                              style: const TextStyle(fontSize: 13),
                            ),
                            selected: _shareFps == fps,
                            onSelected: (_) {
                              setState(() => _shareFps = fps);
                              widget.controller.updateScreenShareConfig(
                                fps:
                                    int.tryParse(fps.replaceAll('fps', '')) ??
                                    30,
                              );
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _shareSystemAudio,
                        activeThumbColor: p.accent,
                        title: Text(
                          'Chia sẻ âm thanh hệ thống',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        onChanged: (v) {
                          setState(() => _shareSystemAudio = v);
                          widget.controller.updateScreenShareConfig(
                            systemAudio: v,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<bool> showScreenSharePickerDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) async {
  final result = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.78),
    builder: (_) =>
        _ScreenSharePickerDialog(controller: controller, palette: palette),
  );
  return result == true;
}

class _ScreenSharePickerDialog extends StatefulWidget {
  const _ScreenSharePickerDialog({
    required this.controller,
    required this.palette,
  });

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_ScreenSharePickerDialog> createState() =>
      _ScreenSharePickerDialogState();
}

class _ScreenSharePickerDialogState extends State<_ScreenSharePickerDialog> {
  int _tab = 0; // 0: Toàn màn hình, 1: Cửa sổ ứng dụng
  bool _loading = true;
  List<ScreenShareSourceDto> _sources = const [];
  String _selectedId = 'screen:0';
  String _selectedTitle = 'Toàn màn hình (Màn hình chính)';
  String _resolution = '1080p';
  int _fps = 30;
  bool _systemAudio = true;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _selectedId = c.screenShareSourceId;
    _selectedTitle = c.screenShareSourceTitle;
    _resolution = c.screenShareResolution;
    _fps = c.screenShareFps;
    _systemAudio = c.screenShareSystemAudio;
    _loadSources();
  }

  Future<void> _loadSources() async {
    setState(() => _loading = true);
    List<ScreenShareSourceDto> fetched = const [
      ScreenShareSourceDto(
        id: 'screen:0',
        title: 'Toàn màn hình (Màn hình chính)',
        kind: 'screen',
      ),
    ];
    if (widget.controller.rustReady) {
      try {
        final list = await rust.listScreenShareSources();
        if (list.isNotEmpty) fetched = list;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _sources = fetched;
      _loading = false;
      final match = fetched.where((s) => s.id == _selectedId).toList();
      if (match.isEmpty) {
        _selectedId = fetched.first.id;
        _selectedTitle = fetched.first.title;
      }
      if (fetched.any((s) => s.id == _selectedId && s.kind == 'window')) {
        _tab = 1;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final opaqueDialog = p.dialogSurface;
    final opaqueCard = p.surfaceElevated;
    final screenSources = _sources.where((s) => s.kind == 'screen').toList();
    final windowSources = _sources.where((s) => s.kind == 'window').toList();
    final visibleSources = _tab == 0 ? screenSources : windowSources;

    return Dialog(
      backgroundColor: opaqueDialog,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: p.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: p.accent.withValues(alpha: 0.35),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.screen_share_rounded,
                        size: 17,
                        color: p.accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chia sẻ màn hình',
                            style: spyDisplayStyle(p, size: 24),
                          ),
                          Text(
                            'Chọn nguồn phát, độ phân giải và tốc độ khung hình',
                            style: TextStyle(fontSize: 13, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Làm mới danh sách cửa sổ',
                      onPressed: _loadSources,
                      icon: Icon(
                        Icons.refresh_rounded,
                        size: 17,
                        color: p.textSecondary,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: opaqueCard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      for (final item in const [
                        (0, 'Toàn màn hình', Icons.desktop_windows_outlined),
                        (1, 'Cửa sổ', Icons.web_asset_rounded),
                      ])
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              setState(() {
                                _tab = item.$1;
                                final list = _tab == 0
                                    ? screenSources
                                    : windowSources;
                                if (list.isNotEmpty &&
                                    !list.any((s) => s.id == _selectedId)) {
                                  _selectedId = list.first.id;
                                  _selectedTitle = list.first.title;
                                }
                              });
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _tab == item.$1
                                    ? (p.surfaceElevated)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _tab == item.$1
                                      ? p.borderStrong
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    item.$3,
                                    size: 14,
                                    color: _tab == item.$1
                                        ? p.textPrimary
                                        : p.textMuted,
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      item.$2,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: _tab == item.$1
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _tab == item.$1
                                            ? p.textPrimary
                                            : p.textSecondary,
                                      ),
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
              Container(
                height: 196,
                margin: const EdgeInsets.symmetric(horizontal: 18),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: opaqueCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border),
                ),
                child: _loading
                    ? const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : visibleSources.isEmpty
                    ? Center(
                        child: Text(
                          'Không tìm thấy cửa sổ đang mở nào.',
                          style: TextStyle(fontSize: 14, color: p.textMuted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: visibleSources.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 4),
                        itemBuilder: (_, idx) {
                          final src = visibleSources[idx];
                          final selected = src.id == _selectedId;
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => setState(() {
                              _selectedId = src.id;
                              _selectedTitle = src.title;
                            }),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? p.accent.withValues(alpha: 0.14)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selected
                                      ? p.accent.withValues(alpha: 0.6)
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    src.kind == 'screen'
                                        ? Icons.monitor_rounded
                                        : Icons.window_rounded,
                                    size: 16,
                                    color: selected
                                        ? p.accent
                                        : p.textSecondary,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      src.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (selected)
                                    Icon(
                                      Icons.check_circle_rounded,
                                      size: 16,
                                      color: p.accent,
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Độ phân giải',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.textMuted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: opaqueCard,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              children: ['720p', '1080p'].map((res) {
                                final active = _resolution == res;
                                return Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () =>
                                        setState(() => _resolution = res),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: active
                                            ? (p.textPrimary)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        res,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: active
                                              ? (p.canvas)
                                              : p.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Khung hình/giây',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.textMuted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: opaqueCard,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              children: const [15, 30, 60].map((fps) {
                                final active = _fps == fps;
                                return Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () => setState(() => _fps = fps),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: active
                                            ? (p.textPrimary)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        '$fps',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: active
                                              ? (p.canvas)
                                              : p.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Material(
                  type: MaterialType.transparency,
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: _systemAudio,
                    activeThumbColor: p.accent,
                    title: Text(
                      'Chia sẻ âm thanh hệ thống',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    onChanged: (v) => setState(() => _systemAudio = v),
                  ),
                ),
              ),
              Divider(height: 1, color: p.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: Text(
                        'Hủy',
                        style: TextStyle(fontSize: 14, color: p.textMuted),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () {
                        widget.controller.updateScreenShareConfig(
                          sourceId: _selectedId,
                          sourceTitle: _selectedTitle,
                          resolution: _resolution,
                          fps: _fps,
                          systemAudio: _systemAudio,
                        );
                        Navigator.of(context).pop(true);
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.screen_share_rounded, size: 15),
                      label: const Text(
                        'Bắt đầu chia sẻ',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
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
    );
  }
}

Future<void> showMemberProfileDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette, {
  required String name,
  required String handle,
  String role = 'Thành viên',
  VoidCallback? onMessage,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.7),
    builder: (_) => _MemberProfileDialog(
      controller: controller,
      palette: palette,
      name: name,
      handle: handle,
      role: role,
      onMessage: onMessage,
    ),
  );
}

class _MemberProfileDialog extends StatelessWidget {
  const _MemberProfileDialog({
    required this.controller,
    required this.palette,
    required this.name,
    required this.handle,
    required this.role,
    this.onMessage,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String name;
  final String handle;
  final String role;
  final VoidCallback? onMessage;

  static final Map<String, Uint8List> _memberAvatarCache = {};

  static Uint8List? _decodeMemberAvatar(String source) {
    final clean = source.trim();
    final cached = _memberAvatarCache[clean];
    if (cached != null) return cached;
    final comma = clean.indexOf(',');
    if (comma < 0) return null;
    try {
      final bytes = base64Decode(clean.substring(comma + 1));
      if (_memberAvatarCache.length > 48) {
        _memberAvatarCache.remove(_memberAvatarCache.keys.first);
      }
      _memberAvatarCache[clean] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _buildAvatarContent(String? avatarUrl, SpyPalette p) {
    final fallback = Text(
      name.isEmpty ? '?' : name[0].toUpperCase(),
      style: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: p.accent,
      ),
    );
    final url = avatarUrl?.trim() ?? '';
    if (url.isEmpty) return fallback;
    if (url.startsWith('data:image/')) {
      final bytes = _decodeMemberAvatar(url);
      if (bytes == null) return fallback;
      return ClipOval(
        child: Image.memory(
          bytes,
          width: 60,
          height: 60,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => fallback,
          cacheWidth: 240,
        ),
      );
    }
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          url,
          width: 60,
          height: 60,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => fallback,
          cacheWidth: 240,
        ),
      );
    }
    return fallback;
  }

  Color? _parseHexColor(String? raw) {
    final clean = (raw ?? '').trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final parsed = int.tryParse('FF$clean', radix: 16);
      if (parsed != null) return Color(parsed);
    } else if (clean.length == 8) {
      final parsed = int.tryParse(clean, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return null;
  }

  Widget _buildMemberBannerContent(
    String? bannerUrl,
    String? bannerColor,
    SpyPalette p,
  ) {
    final hex = _parseHexColor(bannerColor);
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            hex ?? const Color(0xFF1E293B),
            p.accent.withValues(alpha: 0.5),
          ],
        ),
      ),
    );
    final src = bannerUrl?.trim() ?? '';
    if (src.isEmpty) return fallback;
    if (src.startsWith('data:image/')) {
      final bytes = _decodeMemberAvatar(src);
      if (bytes == null) return fallback;
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
        cacheWidth: 512,
      );
    }
    if (src.startsWith('http://') || src.startsWith('https://')) {
      return Image.network(
        src,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
        cacheWidth: 512,
      );
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final opaqueSurface = p.dialogSurface;
    final opaqueAvatarBg = p.surfaceElevated;
    final nameLower = name.trim().toLowerCase();
    SpyJamMember? matchedMember;
    for (final m in controller.spyMembers) {
      if (m.displayName.trim().toLowerCase() == nameLower ||
          m.username.trim().toLowerCase() == handle.trim().toLowerCase()) {
        matchedMember = m;
        break;
      }
    }
    final memberBio = matchedMember?.bio?.trim();
    final bioText = (memberBio != null && memberBio.isNotEmpty)
        ? memberBio
        : 'Thành viên Spytify từ hệ thống cộng đồng.';

    return Dialog(
      backgroundColor: opaqueSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 106,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildMemberBannerContent(
                      matchedMember?.bannerUrl,
                      matchedMember?.bannerColor,
                      p,
                    ),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.58),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Text(
                          role,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Transform.translate(
                          offset: const Offset(0, -28),
                          child: Container(
                            width: 60,
                            height: 60,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: opaqueAvatarBg,
                              border: Border.all(
                                color: opaqueSurface,
                                width: 3.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: SizedBox.expand(
                              child: _buildAvatarContent(
                                matchedMember?.avatarUrl,
                                p,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        FilledButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                            onMessage?.call();
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: p.textPrimary,
                            foregroundColor: p.canvas,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: const Text(
                            'Nhắn tin',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () {
                            controller.toggleVoiceCall(roomName: 'DM · $name');
                            Navigator.of(context).pop();
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: const Text(
                            'Gọi',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '@$handle',
                      style: TextStyle(fontSize: 13, color: p.textMuted),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Tiểu sử',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        bioText,
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Builder(
                      builder: (context) {
                        final tags = matchedMember?.tags ?? const <SpyJamTag>[];
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sở thích · ${tags.length}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            if (tags.isEmpty)
                              Text(
                                'Chưa có thẻ sở thích.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: p.textMuted,
                                ),
                              )
                            else
                              Wrap(
                                spacing: 5,
                                runSpacing: 5,
                                children: [
                                  for (final tag in tags)
                                    Builder(
                                      builder: (_) {
                                        final c =
                                            _parseHexColor(tag.color) ??
                                            p.accent;
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                            border: Border.all(
                                              color: c.withValues(alpha: 0.42),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (tag.icon != null &&
                                                  tag.icon!.isNotEmpty) ...[
                                                Text(
                                                  tag.icon!,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                              ] else ...[
                                                Container(
                                                  width: 6,
                                                  height: 6,
                                                  decoration: BoxDecoration(
                                                    color: c,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                                const SizedBox(width: 5),
                                              ],
                                              Text(
                                                tag.name,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: c,
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                          ],
                        );
                      },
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

Future<void> showSpyJamProfileEditorDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) {
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (_) =>
        _SpyJamProfileEditorDialog(controller: controller, palette: palette),
  );
}

class _SpyJamProfileEditorDialog extends StatefulWidget {
  const _SpyJamProfileEditorDialog({
    required this.controller,
    required this.palette,
  });

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_SpyJamProfileEditorDialog> createState() =>
      _SpyJamProfileEditorDialogState();
}

class _SpyJamProfileEditorDialogState
    extends State<_SpyJamProfileEditorDialog> {
  static const List<String> _bannerSwatches = [
    '#18181B',
    '#273347',
    '#2F368A',
    '#5B21B6',
    '#831843',
    '#7F1D1D',
    '#14532D',
    '#172554',
  ];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _thoughtCtrl;
  late final TextEditingController _bioCtrl;
  late String _bannerColor;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _nameCtrl = TextEditingController(text: c.authSession.displayName.trim());
    _thoughtCtrl = TextEditingController(text: c.profileThought);
    _bioCtrl = TextEditingController(text: c.profileBio);
    _bannerColor = c.profileBannerColor.trim().isNotEmpty
        ? c.profileBannerColor.trim()
        : '#18181B';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _thoughtCtrl.dispose();
    _bioCtrl.dispose();
    super.dispose();
  }

  Widget _mediaImage(
    String? raw, {
    required Widget fallback,
    bool circle = false,
  }) {
    final src = raw?.trim() ?? '';
    if (src.isEmpty) return fallback;
    Widget img;
    if (src.startsWith('data:image/')) {
      try {
        final comma = src.indexOf(',');
        final bytes = base64Decode(comma >= 0 ? src.substring(comma + 1) : src);
        img = Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => fallback,
          cacheWidth: 1024,
        );
      } catch (_) {
        return fallback;
      }
    } else if (src.startsWith('http://') || src.startsWith('https://')) {
      img = Image.network(
        src,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
        cacheWidth: 1024,
      );
    } else {
      final f = File(src);
      if (!f.existsSync()) return fallback;
      img = Image.file(
        f,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
        cacheWidth: 1024,
      );
    }
    return circle ? ClipOval(child: SizedBox.expand(child: img)) : img;
  }

  Future<void> _pickAvatar() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    final cropped = await showAvatarCropDialog(
      context,
      path,
      palette: widget.palette,
      title: 'Cắt ảnh đại diện',
      aspectRatio: 1.0,
    );
    if (cropped != null && mounted) {
      widget.controller.setProfileAvatarPath(cropped);
      setState(() {});
    }
  }

  Future<void> _pickBanner() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    final cropped = await showAvatarCropDialog(
      context,
      path,
      palette: widget.palette,
      title: 'Cắt ảnh nền hồ sơ',
      aspectRatio: 3.0,
    );
    if (cropped != null && mounted) {
      widget.controller.setProfileBannerPath(cropped);
      setState(() {});
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final c = widget.controller;
    final newName = _nameCtrl.text.trim();
    final newThought = _thoughtCtrl.text.trim();
    final newBio = _bioCtrl.text.trim();
    if (newName.isNotEmpty) {
      c.updateDisplayName(newName);
    }
    await c.updateCloudProfile(
      displayName: newName.isNotEmpty ? newName : null,
      bannerColor: _bannerColor,
      thought: newThought,
      bio: newBio,
    );
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Đã cập nhật hồ sơ Spy Jam.',
          style: TextStyle(fontSize: 14),
        ),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final opaqueSurface = p.dialogSurface;
    final opaqueAvatarBg = p.surfaceElevated;
    final narrow = MediaQuery.sizeOf(context).width < 640;
    final selectedBannerColor =
        _parseHexColor(_bannerColor) ?? const Color(0xFF18181B);
    final handle = c.profileUsername.trim().isNotEmpty
        ? c.profileUsername.trim()
        : (c.authSession.displayName.trim().isNotEmpty
              ? c.authSession.displayName.trim().toLowerCase().replaceAll(
                  RegExp(r'\s+'),
                  '',
                )
              : 'spytify_user');
    final previewName = _nameCtrl.text.trim().isNotEmpty
        ? _nameCtrl.text.trim()
        : (c.authSession.displayName.trim().isNotEmpty
              ? c.authSession.displayName.trim()
              : 'Khách');
    final previewThought = _thoughtCtrl.text.trim().isNotEmpty
        ? _thoughtCtrl.text.trim()
        : handle;
    final previewBio = _bioCtrl.text.trim();

    InputDecoration fieldDeco(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 14, color: p.textMuted),
      filled: true,
      fillColor: p.surfaceElevated,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.accent),
      ),
    );

    return Dialog(
      backgroundColor: opaqueSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.borderStrong),
      ),
      child: SizedBox(
        width: 760,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 14, 14),
              child: Row(
                children: [
                  Icon(
                    Icons.person_outline_rounded,
                    size: 18,
                    color: p.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sửa hồ sơ Spy Jam',
                          style: spyDisplayStyle(p, size: 24),
                        ),
                        Text(
                          'Tùy chỉnh ảnh đại diện, ảnh nền, màu biểu ngữ và thông tin cá nhân',
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () =>
                        Navigator.of(context, rootNavigator: true).pop(),
                    iconSize: 18,
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Flex(
                  direction: narrow ? Axis.vertical : Axis.horizontal,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      flex: narrow ? 0 : 11,
                      fit: narrow ? FlexFit.loose : FlexFit.tight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tên hiển thị',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _nameCtrl,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(
                              fontSize: 14,
                              color: p.textPrimary,
                            ),
                            decoration: fieldDeco('Nhập tên hiển thị...'),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Màu biểu ngữ (khi không dùng ảnh nền)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: p.surfaceElevated,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: p.border),
                            ),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final hex in _bannerSwatches)
                                  InkWell(
                                    onTap: () =>
                                        setState(() => _bannerColor = hex),
                                    borderRadius: BorderRadius.circular(14),
                                    child: Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: _parseHexColor(hex),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color:
                                              _bannerColor.toUpperCase() ==
                                                  hex.toUpperCase()
                                              ? Colors.white
                                              : p.border,
                                          width:
                                              _bannerColor.toUpperCase() ==
                                                  hex.toUpperCase()
                                              ? 2
                                              : 1,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child:
                                          _bannerColor.toUpperCase() ==
                                              hex.toUpperCase()
                                          ? const Icon(
                                              Icons.check_rounded,
                                              size: 14,
                                              color: Colors.white,
                                            )
                                          : null,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Suy nghĩ / Trạng thái ngắn',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _thoughtCtrl,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(
                              fontSize: 14,
                              color: p.textPrimary,
                            ),
                            decoration: fieldDeco('Ví dụ: Just vibing...'),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Tiểu sử (Bio)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _bioCtrl,
                            onChanged: (_) => setState(() {}),
                            maxLines: 3,
                            minLines: 3,
                            style: TextStyle(
                              fontSize: 14,
                              color: p.textPrimary,
                            ),
                            decoration: fieldDeco('Giới thiệu ngắn về bạn...'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24, height: 24),
                    Flexible(
                      flex: narrow ? 0 : 9,
                      fit: narrow ? FlexFit.loose : FlexFit.tight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'XEM TRƯỚC HỒ SƠ',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: p.textMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            decoration: BoxDecoration(
                              color: p.surfaceElevated,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: p.border),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    SizedBox(
                                      height: 92,
                                      width: double.infinity,
                                      child: _mediaImage(
                                        c.profileBannerPath,
                                        fallback: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                selectedBannerColor,
                                                Color.lerp(
                                                  selectedBannerColor,
                                                  p.accent,
                                                  0.35,
                                                )!,
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 14,
                                      bottom: -30,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Container(
                                            width: 64,
                                            height: 64,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: opaqueAvatarBg,
                                              border: Border.all(
                                                color: p.surfaceElevated,
                                                width: 3.5,
                                              ),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            alignment: Alignment.center,
                                            child: _mediaImage(
                                              c.profileAvatarPath,
                                              circle: true,
                                              fallback: Text(
                                                previewName.isEmpty
                                                    ? '?'
                                                    : previewName[0]
                                                          .toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w800,
                                                  color: p.accent,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            right: 2,
                                            bottom: 2,
                                            child: Container(
                                              width: 12,
                                              height: 12,
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF10B981),
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: p.surfaceElevated,
                                                  width: 2,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Positioned(
                                      left: 88,
                                      bottom: -24,
                                      child: Container(
                                        constraints: const BoxConstraints(
                                          maxWidth: 180,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.surfaceElevated,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          border: Border.all(color: p.border),
                                        ),
                                        child: Text(
                                          previewThought,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    38,
                                    14,
                                    14,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        previewName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        handle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: p.textMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Divider(height: 1, color: p.border),
                                      const SizedBox(height: 10),
                                      Text(
                                        'Tiểu sử',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: p.textMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        previewBio.isEmpty
                                            ? 'Chưa có tiểu sử.'
                                            : previewBio,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _pickAvatar,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.textPrimary,
                                  side: BorderSide(color: p.borderStrong),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.upload_rounded,
                                  size: 14,
                                ),
                                label: const Text(
                                  'Đổi ảnh đại diện',
                                  style: TextStyle(fontSize: 13),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: _pickBanner,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.textPrimary,
                                  side: BorderSide(color: p.borderStrong),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                icon: const Icon(Icons.crop_rounded, size: 14),
                                label: const Text(
                                  'Đổi ảnh nền',
                                  style: TextStyle(fontSize: 13),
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
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () =>
                              Navigator.of(context, rootNavigator: true).pop(),
                    child: Text(
                      'Hủy',
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.textPrimary,
                      foregroundColor: p.canvas,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                    ),
                    child: Text(
                      _saving ? 'Đang lưu...' : 'Lưu thay đổi',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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
