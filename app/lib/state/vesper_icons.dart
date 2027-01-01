import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Bộ icon Vesper dùng trong khung chat Spy Jam.
enum VesperIconPack { spy, casual }

/// Một icon/sticker Vesper.
///
/// Khi lưu hoặc gửi lên máy chủ, icon được viết dưới dạng mã `:vesper_hi:`.
/// Trong ô nhập tin nhắn, mỗi icon tương ứng đúng 1 ký tự PUA (`\uE100`..)
/// để con trỏ, chọn chữ và phím Backspace hoạt động chính xác 1-1.
class VesperIcon {
  const VesperIcon({
    required this.code,
    required this.pack,
    required this.placeholder,
    required this.labelVi,
    required this.labelEn,
  });

  final String code;
  final VesperIconPack pack;

  /// Ký tự giữ chỗ 1-char dùng riêng trong ô nhập tin nhắn.
  final String placeholder;
  final String labelVi;
  final String labelEn;

  String get shortcode => ':$code:';
  String get asset => 'assets/vesper/stickers/$code.webp';
  bool get premiumOnly => pack == VesperIconPack.casual;
  String get label => tr(labelVi, labelEn);
}

const List<VesperIcon> kVesperSpyIcons = [
  VesperIcon(
    code: 'vesper_idle',
    pack: VesperIconPack.spy,
    placeholder: '\uE100',
    labelVi: 'Vui vẻ',
    labelEn: 'Happy',
  ),
  VesperIcon(
    code: 'vesper_hi',
    pack: VesperIconPack.spy,
    placeholder: '\uE101',
    labelVi: 'Chào',
    labelEn: 'Hi',
  ),
  VesperIcon(
    code: 'vesper_love',
    pack: VesperIconPack.spy,
    placeholder: '\uE102',
    labelVi: 'Thả tim',
    labelEn: 'Love',
  ),
  VesperIcon(
    code: 'vesper_yay',
    pack: VesperIconPack.spy,
    placeholder: '\uE103',
    labelVi: 'Hào hứng',
    labelEn: 'Yay',
  ),
  VesperIcon(
    code: 'vesper_huh',
    pack: VesperIconPack.spy,
    placeholder: '\uE104',
    labelVi: 'Hỏi chấm',
    labelEn: 'Huh',
  ),
  VesperIcon(
    code: 'vesper_sweat',
    pack: VesperIconPack.spy,
    placeholder: '\uE105',
    labelVi: 'Ngại quá',
    labelEn: 'Sweat',
  ),
  VesperIcon(
    code: 'vesper_mad',
    pack: VesperIconPack.spy,
    placeholder: '\uE106',
    labelVi: 'Quạu',
    labelEn: 'Annoyed',
  ),
  VesperIcon(
    code: 'vesper_music',
    pack: VesperIconPack.spy,
    placeholder: '\uE107',
    labelVi: 'Nghe nhạc',
    labelEn: 'Vibing',
  ),
  VesperIcon(
    code: 'vesper_think',
    pack: VesperIconPack.spy,
    placeholder: '\uE108',
    labelVi: 'Đang nghĩ',
    labelEn: 'Thinking',
  ),
  VesperIcon(
    code: 'vesper_sleep',
    pack: VesperIconPack.spy,
    placeholder: '\uE109',
    labelVi: 'Buồn ngủ',
    labelEn: 'Sleepy',
  ),
];

const List<VesperIcon> kVesperCasualIcons = [
  VesperIcon(
    code: 'vesper_casual_idle',
    pack: VesperIconPack.casual,
    placeholder: '\uE10A',
    labelVi: 'Casual vui',
    labelEn: 'Casual happy',
  ),
  VesperIcon(
    code: 'vesper_casual_hi',
    pack: VesperIconPack.casual,
    placeholder: '\uE10B',
    labelVi: 'Casual chào',
    labelEn: 'Casual hi',
  ),
  VesperIcon(
    code: 'vesper_casual_love',
    pack: VesperIconPack.casual,
    placeholder: '\uE10C',
    labelVi: 'Casual tim',
    labelEn: 'Casual love',
  ),
  VesperIcon(
    code: 'vesper_casual_yay',
    pack: VesperIconPack.casual,
    placeholder: '\uE10D',
    labelVi: 'Casual hào hứng',
    labelEn: 'Casual yay',
  ),
  VesperIcon(
    code: 'vesper_casual_huh',
    pack: VesperIconPack.casual,
    placeholder: '\uE10E',
    labelVi: 'Casual hỏi chấm',
    labelEn: 'Casual huh',
  ),
  VesperIcon(
    code: 'vesper_casual_sweat',
    pack: VesperIconPack.casual,
    placeholder: '\uE10F',
    labelVi: 'Casual ngại',
    labelEn: 'Casual sweat',
  ),
  VesperIcon(
    code: 'vesper_casual_mad',
    pack: VesperIconPack.casual,
    placeholder: '\uE110',
    labelVi: 'Casual quạu',
    labelEn: 'Casual annoyed',
  ),
  VesperIcon(
    code: 'vesper_casual_music',
    pack: VesperIconPack.casual,
    placeholder: '\uE111',
    labelVi: 'Casual nghe nhạc',
    labelEn: 'Casual vibing',
  ),
  VesperIcon(
    code: 'vesper_casual_think',
    pack: VesperIconPack.casual,
    placeholder: '\uE112',
    labelVi: 'Casual đang nghĩ',
    labelEn: 'Casual thinking',
  ),
  VesperIcon(
    code: 'vesper_casual_sleep',
    pack: VesperIconPack.casual,
    placeholder: '\uE113',
    labelVi: 'Casual ngủ',
    labelEn: 'Casual sleepy',
  ),
];

const List<VesperIcon> kVesperIcons = [
  ...kVesperSpyIcons,
  ...kVesperCasualIcons,
];

final Map<String, VesperIcon> kVesperIconByCode = {
  for (final icon in kVesperIcons) icon.code: icon,
};

final Map<String, VesperIcon> kVesperIconByPlaceholder = {
  for (final icon in kVesperIcons) icon.placeholder: icon,
};

final _shortcodePattern = RegExp(r':(vesper_(?:casual_)?[a-z0-9_]+):');
final _placeholderPattern = RegExp('[\uE100-\uE113]');

/// Đổi các ký tự giữ chỗ trong ô nhập thành mã `:vesper_...:` trước khi gửi.
String encodeVesperIcons(String draft) {
  if (!_placeholderPattern.hasMatch(draft)) return draft;
  return draft.replaceAllMapped(_placeholderPattern, (match) {
    final icon = kVesperIconByPlaceholder[match.group(0)!];
    return icon?.shortcode ?? '';
  });
}

/// Đổi mã `:vesper_...:` thành ký tự giữ chỗ để hiện hình ngay trong ô nhập
/// khi mở sửa tin nhắn.
String decodeVesperIconsToDraft(String wire) {
  if (!wire.contains(':vesper_')) return wire;
  return wire.replaceAllMapped(_shortcodePattern, (match) {
    final icon = kVesperIconByCode[match.group(1)!];
    return icon?.placeholder ?? match.group(0)!;
  });
}

/// Tách văn bản thành các đoạn chữ thường và icon Vesper hợp lệ.
List<({String? text, VesperIcon? icon})> splitVesperIcons(String text) {
  if (!text.contains(':vesper_')) {
    return [(text: text, icon: null)];
  }
  final parts = <({String? text, VesperIcon? icon})>[];
  var at = 0;
  for (final match in _shortcodePattern.allMatches(text)) {
    final icon = kVesperIconByCode[match.group(1)!];
    if (icon == null) continue;
    if (match.start > at) {
      parts.add((text: text.substring(at, match.start), icon: null));
    }
    parts.add((text: null, icon: icon));
    at = match.end;
  }
  if (at < text.length) {
    parts.add((text: text.substring(at), icon: null));
  }
  return parts;
}

/// Nếu tin nhắn chỉ gồm từ 1 đến 3 icon Vesper (không có chữ nào khác),
/// trả về danh sách icon đó để hiện to như sticker. Ngược lại trả `null`.
List<VesperIcon>? stickerOnlyVesperIcons(String text) {
  if (!text.contains(':vesper_')) return null;
  final parts = splitVesperIcons(text);
  final icons = <VesperIcon>[];
  for (final part in parts) {
    if (part.icon != null) {
      icons.add(part.icon!);
      if (icons.length > 3) return null;
    } else if ((part.text ?? '').trim().isNotEmpty) {
      return null;
    }
  }
  return icons.isEmpty ? null : icons;
}

/// Rút gọn mã icon cho dòng xem trước một dòng (kênh chat, trích dẫn trả lời).
String previewVesperIcons(String text) {
  if (!text.contains(':vesper_')) return text;
  return text.replaceAllMapped(_shortcodePattern, (match) {
    final icon = kVesperIconByCode[match.group(1)!];
    if (icon == null) return match.group(0)!;
    return '[${icon.label}]';
  });
}

/// Kiểm tra nội dung có chứa icon bộ Casual (dành cho Premium) hay không.
bool hasPremiumVesperIcons(String text) {
  if (!text.contains(':vesper_casual_')) return false;
  for (final match in _shortcodePattern.allMatches(text)) {
    final icon = kVesperIconByCode[match.group(1)!];
    if (icon != null && icon.premiumOnly) return true;
  }
  return false;
}

/// Chèn một icon vào đúng vị trí con trỏ của ô nhập tin nhắn.
void insertVesperIcon(TextEditingController controller, VesperIcon icon) {
  final value = controller.value;
  final text = value.text;
  final sel = value.selection;
  final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
  final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
  final token = controller is VesperTextController
      ? icon.placeholder
      : icon.shortcode;
  final before = text.substring(0, start);
  final after = text.substring(end);
  final needLeadingSpace =
      before.isNotEmpty &&
      !before.endsWith(' ') &&
      !before.endsWith('\n') &&
      !_placeholderPattern.hasMatch(before[before.length - 1]);
  final inserted = '${needLeadingSpace ? ' ' : ''}$token';
  controller.value = TextEditingValue(
    text: '$before$inserted$after',
    selection: TextSelection.collapsed(offset: start + inserted.length),
  );
}

/// Bộ điều khiển ô nhập hiển thị trực tiếp hình icon Vesper ngay khi đang gõ,
/// đồng thời giữ 1 ký tự giữ chỗ cho mỗi icon để con trỏ và Backspace luôn mượt.
class VesperTextController extends TextEditingController {
  VesperTextController({super.text});

  /// Nội dung chuẩn để gửi lên máy chủ (đổi ký tự giữ chỗ sang `:vesper_...:`).
  String get wireText => encodeVesperIcons(text);

  /// Nạp nội dung từ máy chủ (ví dụ lúc sửa tin nhắn) về dạng có hình trong ô.
  void setWireText(String wire) {
    final draft = decodeVesperIconsToDraft(wire);
    value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final raw = value.text;
    if (!_placeholderPattern.hasMatch(raw)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final iconSize = ((style?.fontSize ?? 16) * 1.65).clamp(22.0, 32.0);
    final children = <InlineSpan>[];
    var at = 0;
    for (final match in _placeholderPattern.allMatches(raw)) {
      if (match.start > at) {
        children.add(TextSpan(text: raw.substring(at, match.start)));
      }
      final icon = kVesperIconByPlaceholder[match.group(0)!];
      if (icon != null) {
        children.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Image.asset(
                icon.asset,
                width: iconSize,
                height: iconSize,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => Text(
                  icon.shortcode,
                  style: style,
                ),
              ),
            ),
          ),
        );
      } else {
        children.add(TextSpan(text: match.group(0)!));
      }
      at = match.end;
    }
    if (at < raw.length) {
      children.add(TextSpan(text: raw.substring(at)));
    }
    return TextSpan(style: style, children: children);
  }
}
