import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show FileImage;
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/platform/app_paths.dart';
import 'package:spytify_ferrum/platform/phone_bridge.dart';
import 'package:spytify_ferrum/platform/unix_login_item.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/download_queue.dart';
import 'package:spytify_ferrum/services/local_store.dart';
import 'package:spytify_ferrum/services/offline_instrumentals.dart';
import 'package:spytify_ferrum/services/realtime_presence_service.dart';
import 'package:spytify_ferrum/services/remote/ferrum_remote_player.dart';
import 'package:spytify_ferrum/services/remote/remote_host.dart';
import 'package:spytify_ferrum/services/remote/remote_models.dart';
import 'package:spytify_ferrum/services/voice_sound_service.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/src/rust/announcements.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/artist_albums.dart';
import 'package:spytify_ferrum/src/rust/audio_engine.dart';
import 'package:spytify_ferrum/src/rust/catalog.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/src/rust/device_info.dart';
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/lyrics.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/src/rust/playback_extras.dart';
import 'package:spytify_ferrum/src/rust/playback_tracker.dart';
import 'package:spytify_ferrum/src/rust/playlist_import.dart';
import 'package:spytify_ferrum/src/rust/settings_store.dart';
import 'package:spytify_ferrum/src/rust/sources/youtube_video.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/src/rust/theme_schedule.dart';
import 'package:spytify_ferrum/src/rust/updater.dart';
import 'package:spytify_ferrum/state/spy_chat_store.dart';
import 'package:spytify_ferrum/state/spy_mentions.dart';
import 'package:spytify_ferrum/state/listening_waves.dart';
import 'package:spytify_ferrum/state/vesper_chat.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';
import 'package:spytify_ferrum/state/vesper_spot.dart';
import 'package:spytify_ferrum/state/room_bot.dart';
import 'package:spytify_ferrum/state/voice_room.dart';
import 'package:spytify_ferrum/state/voice_settings.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart' show SpyIconSet;

enum NavSection { home, catalog, search, library, spyjam, settings }

enum SleepTimerMode { off, duration, endOfTrack, endOfAlbum }

enum MiniTheatreSize { small, medium, fullscreen }

class SpyJamRadioPreset {
  const SpyJamRadioPreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.streamId,
    this.backupIds = const [],
  });

  final String id;
  final String name;
  final String subtitle;
  final String streamId;
  final List<String> backupIds;
}

const List<SpyJamRadioPreset> kSpyJamRadioPresets = [
  SpyJamRadioPreset(
    id: 'usr_host',
    name: 'DJ CyberHawk',
    subtitle: 'Synthwave Radio 24/7 (Lofi Girl)',
    streamId: '4xDzrJKXOOY',
    backupIds: ['5yx6BWlEVcY', '8GW6sLrK40k', 'MV_3Dpw-BRY'],
  ),
  SpyJamRadioPreset(
    id: 'usr_agent_01',
    name: 'NeonSamurai',
    subtitle: 'Phonk Radio 24/7 (Warrior & Drift Phonk)',
    streamId: 'o4JHOGFnl18',
    backupIds: ['WbVpY4mR5Yw', 'PTZgxW_3LIQ'],
  ),
  SpyJamRadioPreset(
    id: 'usr_agent_02',
    name: 'Luna Lofi',
    subtitle: 'Lofi Girl Radio 24/7 (Beats to Relax/Study)',
    streamId: 'jfKfPfyJRdk',
    backupIds: ['4xDzrJKXOOY', '5qap5aO4i9A'],
  ),
  SpyJamRadioPreset(
    id: 'custom',
    name: 'Custom Station',
    subtitle: '',
    streamId: '',
  ),
];

class SpyJamChannelMeta {
  const SpyJamChannelMeta({
    this.isRadio = false,
    this.djBotId,
    this.botName,
    this.botAvatar,
    this.streamUrl,
    this.streamTitle,
    this.backupStreams = const [],
  });

  final bool isRadio;
  final String? djBotId;
  final String? botName;
  final String? botAvatar;
  final String? streamUrl;
  final String? streamTitle;
  final List<String> backupStreams;

  SpyJamRadioPreset? get preset {
    final id = djBotId?.trim() ?? '';
    if (id.isEmpty) return null;
    for (final p in kSpyJamRadioPresets) {
      if (p.id == id) return p;
    }
    return null;
  }

  String get resolvedBotName {
    final custom = botName?.trim() ?? '';
    if (custom.isNotEmpty) return custom;
    final pName = preset?.name ?? '';
    if (pName.isNotEmpty && preset?.id != 'custom') return pName;
    final title = streamTitle?.trim() ?? '';
    if (title.isNotEmpty) return title;
    return 'DJ Bot';
  }

  String? get resolvedStreamUrl {
    final custom = streamUrl?.trim() ?? '';
    if (custom.isNotEmpty) {
      if (custom.startsWith('http://') || custom.startsWith('https://')) {
        return custom;
      }
      return 'https://www.youtube.com/watch?v=$custom';
    }
    final pid = preset?.streamId ?? '';
    if (pid.isNotEmpty) {
      return 'https://www.youtube.com/watch?v=$pid';
    }
    return null;
  }
}

class SpyJamTag {
  const SpyJamTag({
    required this.id,
    required this.name,
    required this.color,
    this.icon,
  });

  final String id;
  final String name;
  final String color;
  final String? icon;
}

const List<SpyJamTag> kDefaultServerTags = [
  SpyJamTag(id: 'tag_music', name: '🎵 Yêu Âm Nhạc', color: '#00E5FF'),
  SpyJamTag(id: 'tag_chill', name: '☕ Chill / Lofi', color: '#10B981'),
  SpyJamTag(id: 'tag_gamer', name: '🎮 Gamer', color: '#8B5CF6'),
  SpyJamTag(id: 'tag_phonk', name: '🔥 Phonk Master', color: '#EF4444'),
  SpyJamTag(id: 'tag_synthwave', name: '⚡ Cyberpunk', color: '#F59E0B'),
  SpyJamTag(id: 'tag_nightowl', name: '🌙 Cú Đêm', color: '#A855F7'),
  SpyJamTag(id: 'tag_audiophile', name: '🎧 Audiophile', color: '#EC4899'),
  SpyJamTag(id: 'tag_beatmaker', name: '🎹 Beatmaker', color: '#3B82F6'),
];

const List<SpyJamTag> kRhythmBotTags = [
  SpyJamTag(id: 'bot_tag_ondemand', name: '🎵 On-Demand DJ', color: '#10B981'),
  SpyJamTag(id: 'bot_tag_queue', name: '📑 Music Queue', color: '#00E5FF'),
];

/// Một bot nhạc của máy chủ. Bot gốc luôn có và chỉnh riêng trên từng máy;
/// bot thêm nằm trong `custom_bots` của máy chủ nên mọi thành viên đều thấy.
class SpyMusicBot {
  const SpyMusicBot({
    required this.id,
    required this.name,
    required this.prefix,
    this.avatarUrl,
  });

  static const baseId = 'bot_rhythm';

  /// Ký tự gọi bot thêm. Dấu / luôn dành cho bot gốc.
  static const extraPrefixes = [
    '!', '.', '?', '-', '+', r'$', '%', '>', '=', '~', //
  ];

  /// Số bot nhạc nhiều nhất của một máy chủ, tính cả bot gốc.
  static const maxPerServer = 10;

  final String id;
  final String name;
  final String prefix;
  final String? avatarUrl;

  bool get isBase => id == baseId;
}

/// Link mời mà app nhận: `spytify://` hoặc trang spytify.stream.
bool isSpytifyLink(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return false;
  if (uri.scheme == 'spytify') return true;
  return uri.scheme == 'https' &&
      (uri.host == 'spytify.stream' || uri.host == 'www.spytify.stream');
}

/// Một cộng đồng công khai trong danh sách khám phá.
class SpyJamCommunity {
  const SpyJamCommunity({
    required this.id,
    required this.name,
    this.description = '',
    this.icon = '',
    this.memberCount = 0,
    this.official = false,
    this.full = false,
    this.joined = false,
    this.requested = false,
  });

  factory SpyJamCommunity.fromJson(Map<dynamic, dynamic> json) =>
      SpyJamCommunity(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
        description: '${json['description'] ?? ''}'.trim(),
        icon: '${json['icon'] ?? ''}',
        memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
        official: json['is_official'] == true,
        full: json['is_full'] == true,
        joined: json['joined'] == true,
        requested: json['requested'] == true,
      );

  final String id;
  final String name;
  final String description;

  /// Link ảnh, hoặc chữ viết tắt khi chưa có ảnh.
  final String icon;
  final int memberCount;
  final bool official;
  final bool full;
  final bool joined;

  /// Đã xin vào, đang chờ chủ máy chủ hoặc Mod duyệt.
  final bool requested;

  String? get imageUrl => icon.startsWith('http') ? icon : null;

  SpyJamCommunity copyWith({bool? joined, bool? requested}) => SpyJamCommunity(
    id: id,
    name: name,
    description: description,
    icon: icon,
    memberCount: memberCount,
    official: official,
    full: full,
    joined: joined ?? this.joined,
    requested: requested ?? this.requested,
  );
}

/// Người đang xin vào một máy chủ mà mình quản lý.
typedef SpyJoinRequest = ({
  String serverId,
  String serverName,
  String userId,
  String username,
  String displayName,
});

/// Cài đặt hiện có của một máy chủ, đọc từ dữ liệu trên cloud.
typedef SpyJamServerSettings = ({
  String name,
  String description,
  String icon,
  int memberLimit,
  bool allowInvites,
  bool isPublic,
  int autoDeleteHours,
});

class SpyJamMember {
  const SpyJamMember({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.bannerUrl,
    this.bannerColor,
    this.bio,
    this.thought,
    this.roleLabel,
    this.isOnline = false,
    this.tags = const [],
  });

  final String id;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final String? bannerUrl;
  final String? bannerColor;
  final String? bio;
  final String? thought;
  final String? roleLabel;
  final bool isOnline;
  final List<SpyJamTag> tags;
}

class SavedAccountEntry {
  const SavedAccountEntry({
    required this.identifier,
    required this.displayName,
    required this.email,
    required this.provider,
    this.avatarUrl,
    this.savedPassword,
  });

  final String identifier;
  final String displayName;
  final String email;
  final String provider; // 'password' | 'google'
  final String? avatarUrl;
  final String? savedPassword;

  Map<String, dynamic> toJson() => {
    'identifier': identifier,
    'displayName': displayName,
    'email': email,
    'provider': provider,
    'avatarUrl': avatarUrl,
    'savedPassword': savedPassword,
  };

  factory SavedAccountEntry.fromJson(Map<dynamic, dynamic> json) {
    return SavedAccountEntry(
      identifier: (json['identifier'] as String?)?.trim() ?? '',
      displayName: (json['displayName'] as String?)?.trim() ?? '',
      email: (json['email'] as String?)?.trim() ?? '',
      provider: (json['provider'] as String?)?.trim() ?? 'password',
      avatarUrl: (json['avatarUrl'] as String?)?.trim(),
      savedPassword: json['savedPassword'] as String?,
    );
  }
}

/// Kết quả nhập một playlist của dịch vụ khác.
class AlbumImport {
  const AlbumImport({
    required this.added,
    required this.total,
    required this.missing,
  });

  final int added;

  /// Số bài trong danh sách gốc.
  final int total;

  /// Những bài không có bản nghe được.
  final List<String> missing;
}

class FerrumController extends ChangeNotifier {
  FerrumController({
    this.rustReady = false,
    String? initError,
    @visibleForTesting RealtimePresenceService? presence,
  }) : _presenceService = presence ?? RealtimePresenceService() {
    spyLanguage = _locale;
    if (rustReady) {
      _loadCustomBot();
      _loadSavedTrackOrders();
    }
    _presenceService.loadTopics = () async => RealtimeTopics.fromJson(
      await _communityAction('realtime_topics', {
        'presenceKey': rust.presencePublicKey(),
      }),
    );
    _presenceService.onPresenceChanged = _refreshMemberOnlineStates;
    _presenceService.onVoiceInviteReceived = _handleIncomingVoiceInvite;
    _presenceService.onVoiceInviteCancelled = _handleIncomingVoiceCancel;
    _presenceService.onDirectMessage = _handleDirectMessage;
    _presenceService.onEntitlementsChanged = (data) {
      if (!authSession.authenticated) return;
      applyEntitlements(authSession.userId, data);
    };
    _presenceService.onChannelMessagePing = _handleChannelMessagePing;
    if (!rustReady && initError != null && initError.isNotEmpty) {
      statusNotice = tr(
        'Chế độ xem trước (chưa nạp được lõi Rust): $initError',
        'Preview mode (Rust core not loaded): $initError',
      );
    }
  }

  final RealtimePresenceService _presenceService;
  IncomingVoiceInvite? pendingIncomingInvite;
  String? resolvedCloudUserId;
  String? _outgoingCallTargetUserId;

  String get effectivePresenceUserId =>
      (resolvedCloudUserId?.trim().isNotEmpty == true)
      ? resolvedCloudUserId!.trim()
      : authSession.userId.trim();
  String? _outgoingCallId;
  bool dmCallAccepted = false;
  Timer? _outgoingRingTimer;
  String? _activeDmCallFriend;
  String? _activeDmPeerId;
  DateTime? _activeDmCallStartedAt;
  final Map<String, List<({String text, String time})>> _dmCallHistory = {};

  List<({String text, String time})> dmCallHistoryFor(String friend) {
    final key = friend.trim().toLowerCase();
    return _dmCallHistory[key] ?? const [];
  }

  void _recordDmCallHistory(String friend, String text) {
    final key = friend.trim().toLowerCase();
    if (key.isEmpty) return;
    final now = DateTime.now();
    final stamp =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final list = _dmCallHistory.putIfAbsent(key, () => []);
    list.add((text: text, time: stamp));
  }

  bool rustReady;
  NavSection section = NavSection.home;
  bool sidebarExpanded = false;
  final List<NavSection> _navBackStack = [];
  final List<NavSection> _navForwardStack = [];
  bool get canGoBack => _navBackStack.isNotEmpty;
  bool get canGoForward => _navForwardStack.isNotEmpty;
  SpyThemeMode themeMode = SpyThemeMode.dark;
  SpyAccentPreset accentPreset = kSpyAccentPresets[0];

  rust.CoreInfo? coreInfo;
  DeviceInfoDto? deviceInfo;

  /// Thông tin máy để gửi kèm khi báo lỗi, mỗi ý một dòng. Không có tên máy,
  /// tên người dùng hay số sê-ri.
  List<String> get systemInfoLines {
    const app = 'Spytify $kSpytifyVersionLabel';
    final info = deviceInfo;
    if (info == null) return ['$app · ${Platform.operatingSystem}'];
    final physical = info.physicalCores;
    final logical = info.logicalCores;
    final cores = physical > 0 && physical != logical
        ? tr(
            '$physical nhân, $logical luồng',
            '$physical cores, $logical threads',
          )
        : tr('$logical nhân', '$logical cores');
    final memory = (info.memoryMb / 1024).toStringAsFixed(1);
    return [
      '$app · ${info.os}',
      if (info.model.isNotEmpty) info.model,
      [
        if (info.cpu.isNotEmpty) info.cpu,
        if (logical > 0) cores,
        info.arch,
      ].join(' · '),
      if (info.memoryMb > 0)
        tr('RAM ${memory.replaceAll('.', ',')} GB', '$memory GB RAM'),
    ];
  }

  Future<void> _loadDeviceInfo() async {
    try {
      deviceInfo = await rust.deviceInfo();
      notifyListeners();
    } catch (e) {
      debugPrint('Không đọc được thông tin máy: $e');
    }
  }

  rust.PerformanceProfileDto profile = const rust.PerformanceProfileDto(
    mode: 'medium',
    visualizerFps: 90,
    timelineFps: 60,
    christmasFps: 60,
    lowPowerEffects: false,
  );

  PlaybackSnapshot snapshot = PlaybackSnapshot(
    isPlaying: false,
    isLoading: false,
    hasTrack: false,
    trackId: '',
    title: '',
    artist: '',
    source: '',
    path: '',
    positionSec: 0,
    durationSec: BigInt.zero,
    volume: 0.8,
    eqEnabled: true,
    vocalCut: false,
    preampDb: 0,
    spatial3D: false,
    speed: 1,
    eqBands: Float32List(10),
    bassDb: 0,
    midDb: 0,
    trebleDb: 0,
    repeatMode: 'all',
    shuffle: false,
    queueLen: 0,
    queueIndex: 0,
    spectrumLevels: Float32List(24),
  );

  List<EqPresetDto> eqPresets = [];
  List<TrackItem> queue = [];
  RecapSummaryDto? recap;
  SleepTimerMode sleepMode = SleepTimerMode.off;
  DateTime? sleepEndsAt;

  /// Tăng mỗi lần bấm phát, để kết quả của lần bấm cũ không đè lên lần mới.
  int _playSeq = 0;
  bool _resolvingTrack = false;

  static const String catalogAlbumPrefix = 'catalog:';

  static bool isCatalogAlbumHit(AlbumHitDto album) =>
      album.id.startsWith(catalogAlbumPrefix);

  static String catalogAlbumId(AlbumHitDto album) =>
      album.id.substring(catalogAlbumPrefix.length);

  String searchQuery = '';
  String searchFilter = 'all';
  bool searchLoading = false;
  bool searchTracksFailed = false;
  List<TrackItem> searchResults = [];
  Map<String, int> searchArtistListeners = const {};
  List<AlbumHitDto> searchAlbums = [];
  AlbumArtistDto? searchAlbumArtist;

  /// Album nổi tiếng đúng tên đã gõ, làm kết quả đầu thay cho bài hát.
  AlbumHitDto? searchTopAlbum;
  bool searchAlbumsLoading = false;
  bool searchAlbumsFailed = false;
  bool _lastSearchWithAlbums = true;
  bool get lastSearchWithAlbums => _lastSearchWithAlbums;
  List<String> searchHistory = [];

  List<TrackItem> favorites = [];
  List<TrackItem> history = [];

  /// Lúc nghe gần nhất của từng bài trong [history], theo mili giây.
  Map<String, int> _historyPlayedAt = {};

  @visibleForTesting
  set historyTimes(Map<String, DateTime> times) => _historyPlayedAt = {
    for (final MapEntry(:key, :value) in times.entries)
      key: value.millisecondsSinceEpoch,
  };

  /// Lúc nghe gần nhất; null với bài nghe trước khi app biết ghi giờ.
  DateTime? historyPlayedAt(TrackItem track) {
    final ms = _historyPlayedAt[track.id];
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  List<TrackItem> localTracks = [];
  Set<String> favoriteIds = {};
  String localFolderPath = '';
  int libraryTab = 3;
  int profileAvatarPreset = 0;
  String? profileAvatarPath;
  String? profileBannerPath;
  String profileUsername = '';
  String profileBio = '';
  String profileThought = '';
  String profileBannerColor = '#18181B';
  String spyPresenceStatus = 'online';
  List<String> _savedServerOrder = [];

  // Chặng 4: Albums & Updater
  List<AlbumSummary> albums = [];
  String? selectedAlbumId;
  String? selectedRecentBucket;
  List<TrackItem> selectedAlbumTracks = [];
  final Map<String, List<TrackItem>> _mockAlbumTracks = {};
  ReleaseInfoDto? updateInfo;
  bool updateInstalling = false;
  String? updateError;
  bool _updateDismissed = false;
  bool _forceRepairPrompt = false;
  Timer? _updateTimer;

  bool get isForceRepairing =>
      _forceRepairPrompt && !(updateInfo?.hasUpdate ?? false);

  /// Chỉ khóa trên Windows, nơi app tự cài được bản mới.
  bool get updateRequired =>
      Platform.isWindows &&
      (updateInfo?.mandatory ?? false) &&
      updateInfo?.installerUrl != null;

  bool get updatePromptVisible =>
      updateInfo != null &&
      ((updateInfo!.hasUpdate || _forceRepairPrompt) &&
          (updateRequired || !_updateDismissed));
  bool updateChecking = false;

  // Chặng 5: Cloud Auth (DPAPI), SpyJam & Christmas snow
  AuthSessionDto authSession = const AuthSessionDto(
    userId: '',
    email: '',
    displayName: '',
    authenticated: false,
  );
  static const String _savedAccountsStoreKey = 'spytify_saved_accounts';
  List<SavedAccountEntry> savedAccounts = [];
  bool authLoading = false;
  bool googleAuthPending = false;
  bool accountPaused = false;
  List<SpyJamServerDto> spyServers = [];
  List<SpyJamChannelDto> spyChannels = [];
  List<SpyJamMessageDto> spyMessages = [];

  /// Danh sách tin nhắn còn hiệu lực theo cấu hình tự xóa của máy chủ (6h/12h/24h).
  List<SpyJamMessageDto> get visibleSpyMessages {
    final sid = activeServerId;
    if (sid == null) return spyMessages;
    final hours = spyJamServerSettings(sid).autoDeleteHours;
    if (hours <= 0) return spyMessages;
    final cutoff = DateTime.now().subtract(Duration(hours: hours));
    return [
      for (final m in spyMessages)
        if (m.pinnedAt != null ||
            (DateTime.tryParse(m.createdAt)?.isAfter(cutoff) ?? true))
          m,
    ];
  }

  List<SpyJamMember> spyMembers = [];
  final Set<String> spyFriendUsernames = {};

  /// Người muốn kết bạn với mình, đang chờ mình trả lời.
  final Set<String> spyPendingRequestUsernames = {};

  /// Người mình đã gửi lời mời mà họ chưa đồng ý.
  final Set<String> spySentRequestUsernames = {};

  static const _declinedRequestsKey = 'spytify_declined_requests';
  Set<String>? _declinedRequestIds;

  static String _cleanHandle(String username) =>
      username.trim().replaceFirst(RegExp(r'^@+'), '').toLowerCase();

  SpyJamMember? _memberByHandle(String handle) => spyMembers
      .where(
        (m) =>
            m.username.toLowerCase() == handle ||
            m.displayName.toLowerCase() == handle,
      )
      .firstOrNull;

  /// Lưu quan hệ lên cloud. `false` khi không lưu được.
  Future<bool> _saveFollow(String action, String? targetId) async {
    if (!rustReady) return true;
    if (targetId == null || !authSession.authenticated) return false;
    final res = await _postSignedApi('/api/community', {
      'action': action,
      'targetId': targetId,
    });
    return res != null && res['_httpError'] != true && res['ok'] == true;
  }

  Future<bool> sendFriendRequest(String username) async {
    final handle = _cleanHandle(username);
    if (handle.isEmpty || spyFriendUsernames.contains(handle)) return false;
    // Họ đã mời mình rồi thì gửi lại chính là đồng ý.
    if (spyPendingRequestUsernames.contains(handle)) {
      return acceptFriendRequest(handle);
    }
    spySentRequestUsernames.add(handle);
    notifyListeners();
    final ok = await _saveFollow('push_follow', _memberByHandle(handle)?.id);
    if (!ok) {
      spySentRequestUsernames.remove(handle);
      notifyListeners();
    }
    return ok;
  }

  Future<bool> acceptFriendRequest(String username) async {
    final handle = _cleanHandle(username);
    // Chỉ người đã mời mình mới thành bạn ngay được.
    if (!spyPendingRequestUsernames.remove(handle)) return false;
    spyFriendUsernames.add(handle);
    notifyListeners();
    final ok = await _saveFollow('push_follow', _memberByHandle(handle)?.id);
    if (!ok) {
      spyFriendUsernames.remove(handle);
      spyPendingRequestUsernames.add(handle);
      statusNotice = tr(
        'Chưa chấp nhận được lời mời. Kiểm tra mạng rồi thử lại.',
        "Couldn't accept the request. Check your connection and try again.",
      );
      notifyListeners();
    }
    return ok;
  }

  /// Từ chối lời mời, thu hồi lời mời đã gửi, hoặc hủy kết bạn.
  Future<void> removeFriendOrRequest(String username) async {
    final handle = _cleanHandle(username);
    if (handle.isEmpty) return;
    final targetId = _memberByHandle(handle)?.id;
    final declined = spyPendingRequestUsernames.remove(handle);
    final sent = spySentRequestUsernames.remove(handle);
    final friend = spyFriendUsernames.remove(handle);
    notifyListeners();
    // Máy chủ chỉ cho xóa chiều của mình, nên phải tự nhớ người đã từ chối.
    if ((declined || friend) && targetId != null) {
      final ids = await _loadDeclinedRequests()
        ..add(targetId);
      if (rustReady) {
        try {
          await rust.secureStoreSet(
            key: _declinedRequestsStoreKey,
            value: jsonEncode(ids.toList()),
          );
        } catch (_) {}
      }
    }
    if (sent || friend) await _saveFollow('remove_follow', targetId);
  }

  String get _declinedRequestsStoreKey =>
      '${_declinedRequestsKey}_${authSession.userId.trim()}';

  Future<Set<String>> _loadDeclinedRequests() async {
    final known = _declinedRequestIds;
    if (known != null) return known;
    var ids = <String>{};
    if (rustReady) {
      try {
        final raw = await rust.secureStoreGet(key: _declinedRequestsStoreKey);
        final list = raw == null ? null : jsonDecode(raw);
        if (list is List) ids = list.whereType<String>().toSet();
      } catch (_) {}
    }
    return _declinedRequestIds = ids;
  }

  String? activeServerId;
  String? activeChannelId;
  bool spyJamLoading = false;
  bool spyMessagesLoading = false;
  bool spyJamLoaded = false;
  bool _spyJamLoadFailed = false;
  bool spyJamMounted = false;
  late final SpyChatStore _chat = SpyChatStore(
    fetch: (key) => rust.spyjamFetchMessages(channelId: key),
    onChanged: (key) {
      if (key != _activeChatKey) return;
      spyMessages = _chat[key];
      _noticeNewMentions(key);
      notifyListeners();
    },
  );
  final Map<String, List<SpyJamMember>> _spyServerMembersCache = {};
  final Map<String, List<SpyJamChannelDto>> _spyServerChannelsCache = {};
  List<Map<String, dynamic>>? _cachedRawProfiles;
  DateTime? _cachedRawProfilesAt;
  static const Duration _profilesCacheTtl = Duration(seconds: 45);
  final Map<
    String,
    ({String ownerId, Set<String> modIds, Set<String> memberIds})
  >
  _serverRolesById = {};
  final Map<String, List<SpyJamTag>> _serverTagsById = {};
  final Map<String, Map<String, List<String>>> _memberTagIdsByServer = {};
  final Map<String, SpyJamChannelMeta> _channelMetaByKey = {};
  final Map<String, Map<String, dynamic>> _rawServerDataById = {};
  bool twoFactorEnabled = false;
  Timer? _spyJamUnmountTimer;
  Timer? _spyJamPollTimer;
  final Map<String, String> spyServerDescriptions = {};
  final Map<String, String> spyServerAccents = {};
  final Map<String, int> spyServerMemberLimits = {};
  final Map<String, bool> spyServerAllowInvites = {};
  final Map<String, String> spyServerNicknames = {};
  bool inVoiceCall = false;

  /// Lựa chọn bật tắt mic, giữ nguyên khi đổi phòng và khi mở lại app.
  late bool micMuted = _loadMicMuted();

  /// Mic bị tắt vì app ẩn xuống khay lúc đang trong phòng.
  bool micMutedByTray = false;

  /// Lần bật micro gần nhất không thành.
  bool micFailed = false;
  String voiceRoomName = '';
  String? livekitServerUrl;
  String? livekitRoomToken;
  String livekitStatus = '';
  String? activeRadioChannelId;
  String? activeRadioServerId;
  String? activeRadioBotName;
  String? activeRadioBotAvatar;

  /// Bot theo yêu cầu đang phát; trống khi là trạm radio.
  String? activeRadioBotId;

  /// Máy chủ có bot theo yêu cầu đang phát.
  String? _musicBotServerId;

  /// Gửi một tin cho người cùng phòng thoại, hoặc chỉ cho [to]. Trang thoại
  /// gắn vào; trống khi chưa có phòng thật.
  void Function(Map<String, dynamic> message, {String? to})? sendToRoom;
  final RoomBotClock _roomBotClock = RoomBotClock();
  Timer? _roomBotStartTimer;

  /// Máy này vừa gọi bài, nên mọi người bắt đầu khi máy này tải xong.
  bool _roomBotStartsHere = false;
  Duration? _radioBotPausedAt;

  /// Bot theo yêu cầu, được đồng bộ cho cả phòng. Trạm radio thì phát thẳng.
  bool get isRoomBotActive => isRadioBotActive && activeRadioBotId != null;

  bool get radioBotPaused => _radioBotPausedAt != null;

  /// Bài đã tới lúc phát chưa; trong lúc chờ thì mọi máy đứng ở đầu bài.
  bool get radioBotPlaying => activeRadioStartedAt != null && !radioBotPaused;

  Duration get radioBotPosition {
    final paused = _radioBotPausedAt;
    if (paused != null) return paused;
    final started = activeRadioStartedAt;
    return started == null ? Duration.zero : DateTime.now().difference(started);
  }

  String? activeRadioStreamTitle;
  String? activeRadioStreamUrl;
  bool activeRadioIsStation = false;
  String? activeRadioVoiceRoomName;
  DateTime? activeRadioStartedAt;
  String customBotName = 'Rhythm';
  String customBotPrefix = '/';
  String? customBotAvatarUrl;
  double radioBotVolume = 0.75;
  bool radioBotMuted = false;
  bool radioBotScreenSharing = false;
  bool cameraEnabled = false;
  int _voiceAttempt = 0;
  bool _listeningRoomOpen = false;
  bool spyJamShowFriends = true;
  bool spyFriendsLoaded = false;
  bool spyFriendsLoading = false;

  Future<void> ensureSpyFriendsLoaded() async {
    if (!rustReady ||
        !authSession.authenticated ||
        spyFriendsLoaded ||
        spyFriendsLoading) {
      return;
    }
    spyFriendsLoading = true;
    notifyListeners();
    try {
      final owner = _dmOwnerKey;
      final dmFuture = () async {
        if (_loadedDmContactsUserId == owner) return;
        _loadedDmContactsUserId = owner;
        try {
          final list = await rust.dmListContacts(owner: owner);
          if (_loadedDmContactsUserId == owner) {
            dmRecentContacts
              ..clear()
              ..addAll(list);
          }
        } catch (_) {}
      }();
      if (spyMembers.isEmpty || spyJamShowFriends) {
        await loadSpyJamMembers(
          serverId: 'srv_spytify_official',
        ).timeout(
          const Duration(seconds: 6),
          onTimeout: () {},
        );
      }
      await Future.wait([
        loadCloudFollowGraph(),
        loadCommunities(),
        loadJoinRequests(),
        dmFuture,
      ]).timeout(const Duration(seconds: 8), onTimeout: () => const []);
      // Tải sẵn tin nhắn riêng của các đoạn chat gần nhất / có tin chưa đọc
      // để bấm vào là hiện ngay không phải chờ (giới hạn thời gian để không kẹt).
      final preloadIds = <String>{...unreadDmUserIds};
      for (final name in dmRecentContacts) {
        if (preloadIds.length >= 6) break;
        final lower = name.trim().toLowerCase();
        final m = spyMembers
            .where(
              (u) =>
                  u.displayName.trim().toLowerCase() == lower ||
                  u.username.trim().toLowerCase() == lower,
            )
            .firstOrNull;
        if (m != null && m.id.isNotEmpty) preloadIds.add(m.id);
      }
      for (final uname in spyFriendUsernames) {
        if (preloadIds.length >= 6) break;
        final m = spyMembers
            .where((u) => u.username.trim().toLowerCase() == uname)
            .firstOrNull;
        if (m != null && m.id.isNotEmpty) preloadIds.add(m.id);
      }
      if (preloadIds.isNotEmpty) {
        await Future.wait([
          for (final uid in preloadIds) fetchDmMessages(uid),
        ]).timeout(const Duration(seconds: 3), onTimeout: () => const []);
      }
    } catch (_) {
    } finally {
      spyFriendsLoading = false;
      // Chỉ đánh dấu đã tải xong khi thực sự lấy được follow graph và danh sách hồ sơ,
      // tránh kẹt "Tất cả 0" mãi mãi nếu lần gọi đầu lúc mở app bị timeout/lỗi mạng.
      spyFriendsLoaded = _hasCachedFollowGraph && spyMembers.isNotEmpty;
      notifyListeners();
    }
  }

  void setSpyJamShowFriends(bool show) {
    if (spyJamShowFriends == show && (!show || !_listeningRoomOpen)) return;
    spyJamShowFriends = show;
    if (show) {
      _listeningRoomOpen = false;
      _syncRoomChat();
      if (rustReady && authSession.authenticated) {
        if (!spyFriendsLoaded) {
          unawaited(ensureSpyFriendsLoaded());
        } else {
          unawaited(
            loadSpyJamMembers(serverId: 'srv_spytify_official').then((_) {
              _applyFollowGraphToMembers();
              notifyListeners();
            }),
          );
          unawaited(loadCloudFollowGraph());
        }
      }
    } else if (activeServerId != null && activeServerId!.isNotEmpty) {
      _dropServerUnread(activeServerId!);
    }
    notifyListeners();
  }

  bool voiceDeafened = false;
  bool screenSharing = false;

  /// Kênh của phòng thoại đang ở, khác với kênh chat đang xem.
  String? voiceChannelId;

  /// Máy chủ có phòng thoại đang nghe, có thể khác máy chủ đang xem.
  String? _voiceServerId;

  /// Kênh chữ đang xem trước khi mở phòng thoại, để quay về đúng kênh đó.
  String? _textChannelBeforeRoom;

  /// Người và hình trong phòng thoại, do trang thoại báo về.
  final ValueNotifier<VoiceRoomState> voiceRoom = ValueNotifier(
    const VoiceRoomState(),
  );
  final List<TrackItem> radioBotQueue = [];
  int radioBotQueueIndex = 0;
  Timer? _botShareIdleTimer;
  final Map<String, double> peerVoiceVolumes = {};
  final Set<String> mutedPeerIds = {};
  String screenShareSourceId = 'screen:0';
  String screenShareSourceTitle = tr(
    'Toàn màn hình (Màn hình chính)',
    'Full screen (main display)',
  );
  String screenShareResolution = '720p';
  int screenShareFps = 30;

  /// Quyền theo gói mà máy chủ trả về, kèm tài khoản nó thuộc về.
  ({String userId, bool premium, bool fullHd, int maxFps, DateTime? until})? _plan;

  /// Gói của tài khoản đang đăng nhập, `null` khi chưa hỏi được hoặc đã hết hạn.
  ({String userId, bool premium, bool fullHd, int maxFps, DateTime? until})?
  get _livePlan {
    final plan = _plan;
    if (plan == null ||
        !authSession.authenticated ||
        plan.userId != authSession.userId) {
      return null;
    }
    final until = plan.until;
    return until == null || until.isAfter(DateTime.now()) ? plan : null;
  }

  /// Gói để hiện trong Cài đặt, `null` khi chưa hỏi được máy chủ.
  /// `until` trống khi đang có Premium nghĩa là vĩnh viễn.
  ({bool premium, DateTime? until})? get plan {
    final known = _plan;
    if (known == null ||
        !authSession.authenticated ||
        known.userId != authSession.userId) {
      return null;
    }
    final live = _livePlan;
    return (premium: live?.premium ?? false, until: live?.until);
  }

  /// 1080p dành cho Premium. Chưa biết gói thì coi như Free.
  bool get canShare1080p => _livePlan?.fullHd ?? false;
  int get maxScreenShareFps => _livePlan?.maxFps ?? 60;

  /// Đổi trang phục cho Vesper dành cho Premium, tính cả dùng thử.
  bool get canChangeOutfit => _livePlan?.premium ?? false;
  String get _outfitKey => 'vesper_outfit_${authSession.userId}';

  /// Hết Premium thì Vesper mặc lại bộ điệp viên. Lựa chọn vẫn được nhớ, nên có
  /// Premium lại thì không phải chọn lần nữa.
  VesperOutfit get vesperOutfit =>
      canChangeOutfit ? _savedOutfit : VesperOutfit.spy;

  /// Nút Vesper hỏi lại mỗi lần app báo thay đổi, nên chỉ đọc đĩa một lần cho
  /// mỗi tài khoản.
  VesperOutfit get _savedOutfit {
    final key = _outfitKey;
    if (_outfitRead?.$1 != key) {
      final casual = _store.read(key) == VesperOutfit.casual.name;
      _outfitRead = (key, casual ? VesperOutfit.casual : VesperOutfit.spy);
    }
    return _outfitRead!.$2;
  }

  (String, VesperOutfit)? _outfitRead;
  set vesperOutfit(VesperOutfit outfit) {
    if (!canChangeOutfit) return;
    _outfitRead = (_outfitKey, outfit);
    unawaited(_store.write(_outfitKey, outfit.name));
    notifyListeners();
  }

  static const _spotKey = 'vesper_spot';

  /// Chỗ đứng của Vesper, nhớ theo máy.
  VesperSpot get vesperSpot => _spot;
  late VesperSpot _spot = _store.read(_spotKey) == VesperSpot.card.name
      ? VesperSpot.card
      : VesperSpot.stand;
  set vesperSpot(VesperSpot spot) {
    _spot = spot;
    unawaited(_store.write(_spotKey, spot.name));
    notifyListeners();
  }

  static const _styleKey = 'vesper_style';

  /// Kiểu vẽ Vesper, nhớ theo máy.
  VesperStyle get vesperStyle => _style;
  late VesperStyle _style =
      VesperStyle.values.asNameMap()[_store.read(_styleKey)] ??
      VesperStyle.mixed;
  set vesperStyle(VesperStyle style) {
    _style = style;
    unawaited(_store.write(_styleKey, style.name));
    notifyListeners();
  }

  bool get isRadioBotActive =>
      inVoiceCall &&
      activeRadioStreamUrl != null &&
      activeRadioStreamUrl!.isNotEmpty &&
      (activeRadioVoiceRoomName == null ||
          activeRadioVoiceRoomName == voiceRoomName);
  bool snowEnabled = true;
  bool snowMeltEnabled = true;

  // Chặng 7-9: Splash, Language, Smart DJ, Lyrics & 2FA TOTP
  bool isBootstrapping = false;
  String _locale = 'en';
  String get locale => _locale;
  set locale(String value) {
    _locale = value;
    spyLanguage = value;
    unawaited(Win32Bridge.setLanguage(value));
  }

  double _preMuteVolume = 0.8;
  String selectedMood = 'US-UK';
  /// Ngôn ngữ ưu tiên cho Smart DJ & nhạc tự nối tiếp theo:
  /// `'auto'`, `'vi'`, `'en'`, `'ja'`, `'ko'`, `'zh'`.
  String smartDjLanguage = 'auto';
  final Set<String> _autoEnrichedTrackIds = {};
  List<TrackItem> smartDjTracks = [];
  bool smartDjLoading = false;
  bool smartDjFailed = false;
  int _smartDjSeq = 0;

  /// Bài gần với bài đang phát, hiện trong hàng chờ. Tách khỏi
  /// [smartDjTracks] để bảng xếp hạng ở Home luôn đúng mục đang chọn.
  List<TrackItem> similarTracks = [];
  String? _similarSeedId;
  Timer? _albumSyncTimer;
  int _albumSyncFailures = 0;

  /// Đang lấy album của tài khoản lần đầu, hoặc đang thử lại sau khi lỗi.
  bool albumsSyncing = false;

  /// Lần lấy album gần nhất bị lỗi, app sẽ tự thử lại.
  bool albumSyncFailed = false;
  bool _albumsFetched = false;
  int _albumLoads = 0;
  int _favoriteLoads = 0;
  final Set<String> downloadedTrackIds = {};
  final Set<String> downloadingTrackIds = {};
  final Set<String> queuedDownloadTrackIds = {};

  bool isTrackDownloading(TrackItem track) =>
      downloadingTrackIds.contains(track.id);

  bool isTrackQueuedForDownload(TrackItem track) =>
      queuedDownloadTrackIds.contains(track.id);

  bool isAnyTrackDownloading(Iterable<TrackItem> tracks) => tracks.any(
    (t) =>
        downloadingTrackIds.contains(t.id) ||
        queuedDownloadTrackIds.contains(t.id),
  );

  void startBatchDownloadQueue(Iterable<TrackItem> tracks) {
    final ids = [for (final t in tracks) t.id];
    for (final id in ids) {
      queuedDownloadTrackIds.add(id);
    }
    if (rustReady && ids.isNotEmpty) {
      unawaited(rust.downloadQueueEnqueue(trackIds: ids).catchError((_) {}));
    }
    notifyListeners();
  }

  void finishBatchDownloadItem(TrackItem track) {
    queuedDownloadTrackIds.remove(track.id);
    notifyListeners();
  }

  void clearBatchDownloadQueue(Iterable<TrackItem> tracks) {
    final ids = [for (final t in tracks) t.id];
    for (final id in ids) {
      queuedDownloadTrackIds.remove(id);
    }
    if (rustReady && ids.isNotEmpty) {
      unawaited(rust.downloadQueueClear(trackIds: ids).catchError((_) {}));
    }
    notifyListeners();
  }

  final Set<String> downloadedVideoTrackIds = {};
  final Map<String, String> downloadedSourceUrls = {};
  final OfflineInstrumentals _offlineInstrumentals = OfflineInstrumentals();
  late final DownloadQueue downloads = DownloadQueue(this);
  bool _offlineDownloadsLoaded = false;
  LyricsDataDto? currentLyrics;
  bool lyricsLoading = false;

  /// Không tải được lời do mạng hoặc máy chủ, khác với bài không có lời.
  bool lyricsFailed = false;
  int _lyricsRequestSeq = 0;
  late final LocalStore _store = rustReady
      ? LocalStore.rust()
      : LocalStore.memory();
  String _lyricsTrackId = '';
  String? totpSecret;
  String? totpUri;
  bool? totpVerified;

  /// Mã QR của [totpUri]: số ô mỗi cạnh và các ô, null khi không tạo được.
  (int, Uint8List)? totpQr;

  // Chặng 10-12: Settings Persistence, Catalog, Remote, Crossfade & MiniPlayer
  int crossfadeSecs = 12;
  String visualizerStyle = 'bars';
  SpyIconSet iconSet = SpyIconSet.solid;

  /// Sóng nền và số phút đã nghe để mở khóa chúng.
  late final ListeningWaves waves = ListeningWaves(_store)..load();

  /// Cuộc trò chuyện với Vesper-07 và các album ghim lên Sóng.
  late final VesperChat vesper = VesperChat(
    post: (payload) => _postSignedApi('/api/ai', payload),
    find: (pick) async {
      final found = await searchSongs(
        '${pick.title} ${pick.artist}'.trim(),
        source: 'youtube',
      );
      return found.firstOrNull;
    },
    recent: () => history,
    store: _store,
    pinStore: rustReady ? const RustVesperPinStore() : MemoryVesperPinStore(),
    onPinsChanged: _syncAlbumsSoon,
    account: _accountHistoryKey,
    fromJson: _trackFromJson,
    taste: _vesperTaste,
  );

  /// Gu nhạc và album cho Vesper, lõi Rust tính và đã bỏ bài trong máy.
  Future<Map<String, dynamic>?> _vesperTaste(String said) async {
    if (!rustReady) return null;
    try {
      final found = await rust.libraryVesperTaste(
        recent: history.take(60).toList(),
        said: said,
      );
      return {
        'artists': found.artists,
        'albums': [
          for (final album in found.albums)
            {
              'title': album.title,
              'songs': album.songs,
              'tracks': [
                for (final t in album.tracks)
                  {'title': t.title, 'artist': t.artist},
              ],
            },
        ],
      };
    } catch (_) {
      // Thiếu gu nhạc thì Vesper vẫn trả lời được.
      return null;
    }
  }

  final Stopwatch _listenClock = Stopwatch()..start();

  /// Kiểu sóng vừa mở khóa mà người dùng chưa xem thông báo.
  SpyWave? unlockedWave;
  bool floatingMiniPlayer = false;
  bool playerBarOpen = false;
  bool playerBarHidden = false;
  int snowMeltTrigger = 0;
  bool spyJamKeepPlayerBarOpen = false;
  bool _playerBarHiddenOutsideSpyJam = false;
  bool karaokeOpen = false;
  bool standbyOpen = false;
  bool miniTheatreOpen = false;
  bool isLiveStream = false;
  MiniTheatreSize miniTheatreSize = MiniTheatreSize.small;
  late final RemoteStore remoteStore = rustReady
      ? const RustRemoteStore()
      : MemoryRemoteStore();

  /// Cho điện thoại đã ghép đôi điều khiển nhạc trên máy này.
  late final RemoteHost remoteHost = RemoteHost(
    player: FerrumRemotePlayer(this),
    store: remoteStore,
  )..addListener(notifyListeners);
  bool get remoteRunning => remoteHost.running;
  CatalogOverviewDto? catalogOverview;
  bool catalogLoading = false;
  String? selectedCatalogAlbumId;

  bool discordRpcEnabled = false;
  String discordClientId = '1580652090181685371';
  bool minimizeToTray = false;
  bool launchAtStartup = false;
  bool mixWithOtherApps = false;
  bool duckWithOtherApps = false;
  double? _preDuckVolume;
  int _duckRampGen = 0;
  bool showOnboardingOnInstallOrUpdate = true;
  String _lastSeenOnboardingVersion = '';

  /// Các bước hướng dẫn đã làm xong trên máy này.
  final Set<String> guideDone = {};
  String? lastBackupFilePath;
  bool isAppVisible = true;
  bool _rawAppVisible = true;
  bool pauseInBackground = false;
  String? statusNotice;
  String? dpapiStatus;
  StreamSubscription<PlaybackEventDto>? _playbackEvents;
  int _relatedQueueSeq = 0;
  Timer? _liveHistoryTimer;

  void triggerSnowMelt() {
    snowMeltTrigger++;
  }

  void _resetLyricsForTrackChange() {
    _lyricsRequestSeq++;
    currentLyrics = null;
    _lyricsTrackId = '';
    lyricsLoading = false;
    if (karaokeOpen && snapshot.hasTrack && snapshot.trackId.isNotEmpty) {
      unawaited(loadLyricsForCurrentTrack());
      if (_vocalsRemoved) unawaited(setVocalsRemoved(true));
    }
  }

  SpyPalette get palette => SpyPalette.of(
    themeMode,
    accentPreset.resolve(isLight: themeMode.isLight),
  );

  final Completer<void> _settingsLoaded = Completer();

  /// Xong khi đã biết giao diện, ngôn ngữ người dùng chọn. Màn hình mở app chờ
  /// tới đây để không nháy sai màu.
  Future<void> get settingsLoaded => _settingsLoaded.future;

  Future<void> bootstrap() async {
    if (!rustReady) {
      _settingsLoaded.complete();
      await loadSmartDj(selectedMood);
      return;
    }
    isBootstrapping = true;
    notifyListeners();
    try {
      coreInfo = await rust.coreInfo();
      final saved = await rust.loadAppSettings();
      themeMode = SpyThemeMode.fromName(saved.themeMode);
      accentPreset = SpyAccentPreset.fromId(saved.accentId);
      locale = saved.locale == 'en' ? 'en' : 'vi';
      crossfadeSecs = saved.crossfadeSecs.clamp(0, 12);
      visualizerStyle = switch (saved.visualizerStyle) {
        'dots' => 'dots',
        'ribbon' => 'ribbon',
        _ => 'bars',
      };
      snowEnabled = saved.snowEnabled;
      snowMeltEnabled = saved.snowMeltEnabled;
      discordRpcEnabled = saved.discordRpcEnabled;
      minimizeToTray = saved.minimizeToTray;
      _settingsLoaded.complete();
      unawaited(_loadDeviceInfo());
      unawaited(Win32Bridge.setMinimizeToTray(minimizeToTray));
      launchAtStartup = saved.launchAtStartup;
      _loadOnboardingPrefs();
      profileAvatarPreset = saved.profileAvatarPreset.clamp(0, 5);
      profileAvatarPath = saved.profileAvatarPath.trim().isEmpty
          ? null
          : saved.profileAvatarPath.trim();
      profileBannerPath = saved.profileBannerPath.trim().isEmpty
          ? null
          : saved.profileBannerPath.trim();
      discordClientId = saved.discordClientId;
      profile = await rust.getPerformanceProfile(mode: saved.performanceMode);
      snapshot = await rust.audioSnapshot();
      _listenToPlayback();
      await rust.audioSetCrossfade(secs: crossfadeSecs);
      await setVolume(saved.volume);
      await setPreampAnd3d(
        preampDb: saved.preampDb,
        spatial3d: saved.spatial3D,
        save: false,
      );
      await setEq10Bands(
        enabled: saved.eqEnabled,
        gains: saved.eqBands,
        vocalCut: false,
        save: false,
      );
      authSession = await rust.authRestoreSession();
      await _loadSavedAccounts();
      if (authSession.authenticated) {
        _startRealtimePresence();
        unawaited(syncAlbums());
        unawaited(syncCloudProfile());
        unawaited(syncLibraryCloud());
        unawaited(refreshEntitlements());
      } else {
        _presenceService.stop();
        profileAvatarPath = null;
        profileBannerPath = null;
      }
      await loadEqPresets();
      await loadLibrary();
      await loadRecap();
      await loadAlbums();
      await _loadOfflineDownloads();
      await _restoreLocalMusicState();
      await loadSmartDj(selectedMood);
    } catch (e) {
      statusNotice = tr(
        'Lỗi khởi tạo lõi Rust: $e',
        'Rust core failed to start: $e',
      );
    } finally {
      isBootstrapping = false;
      if (!_settingsLoaded.isCompleted) _settingsLoaded.complete();
    }
    _syncPresenceActivity();
    _persistSettings();
    notifyListeners();
    unawaited(prefetchTopArtistMixes());
    if (!kIsWeb && !Platform.isIOS && !Platform.isAndroid) {
      unawaited(remoteHost.restore().catchError((Object _) {}));
    }
    unawaited(_preloadSpyJam());
  }

  Set<String> get knownRadioBotNames {
    final names = <String>{
      'adam smasher',
      'dj cyberhawk',
      'neonsamurai',
      'luna lofi',
      'rhythm',
      'custom station',
      'dj bot',
      'spytify artist',
      'smart dj',
      'unknown artist',
      'spytify smart dj',
      'audius 320k',
      'nghệ sĩ chưa rõ',
    };
    for (final preset in kSpyJamRadioPresets) {
      final n = preset.name.trim().toLowerCase();
      if (n.isNotEmpty) names.add(n);
    }
    for (final meta in _channelMetaByKey.values) {
      if (!meta.isRadio) continue;
      final resolved = meta.resolvedBotName.trim().toLowerCase();
      if (resolved.isNotEmpty) names.add(resolved);
      final custom = meta.botName?.trim().toLowerCase() ?? '';
      if (custom.isNotEmpty) names.add(custom);
      final title = meta.streamTitle?.trim().toLowerCase() ?? '';
      if (title.isNotEmpty) names.add(title);
    }
    return names;
  }

  bool isNonArtistTrack(TrackItem t) {
    final id = t.id.trim().toLowerCase();
    if (id.startsWith('radio_')) return true;
    final album = t.album.trim().toLowerCase();
    if (album.contains('spy jam radio') || album.contains('radio 24/24')) {
      return true;
    }
    final artist = t.artist.trim().toLowerCase();
    if (artist.isEmpty) return true;
    return knownRadioBotNames.contains(artist);
  }

  /// Kênh đăng lại nhạc, không phải nghệ sĩ. Lõi Rust ghi album "YouTube Audio"
  /// cho video thường; tên kênh có trong tên bài thì vẫn là nghệ sĩ.
  static bool isUploaderChannel(TrackItem t) =>
      t.album == 'YouTube Audio' &&
      !t.title.toLowerCase().contains(
        canonicalArtistName(t.artist).toLowerCase(),
      );

  List<TrackItem> get realArtistHistory =>
      history.where((t) => !isNonArtistTrack(t)).toList();

  String _accountHistoryKey() {
    if (!authSession.authenticated) return 'guest';
    final raw = authSession.userId.trim().isNotEmpty
        ? authSession.userId.trim()
        : authSession.email.trim();
    if (raw.isEmpty) return 'guest';
    return raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '_');
  }

  static String _historyDedupeKey(TrackItem t) =>
      '${t.title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}||'
      '${t.artist.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}';

  List<TrackItem> _dedupeHistory(Iterable<TrackItem> tracks) {
    final seenIds = <String>{};
    final seenKeys = <String>{};
    final out = <TrackItem>[];
    for (final t in tracks) {
      if (isNonArtistTrack(t)) continue;
      final key = _historyDedupeKey(t);
      if (seenIds.add(t.id) && seenKeys.add(key)) {
        out.add(t);
        if (out.length >= 80) break;
      }
    }
    return out;
  }

  Future<void> _loadAccountHistory() async {
    final key = _accountHistoryKey();
    final decoded = _store.read('account_history_$key');
    _historyPlayedAt = {
      if (decoded is List)
        for (final raw in decoded)
          if (raw case {'id': final String id, 'playedAt': final int ms})
            id: ms,
    };
    if (decoded is List) {
      history = _dedupeHistory(
        decoded.map(_trackFromJson).whereType<TrackItem>(),
      );
      _countOldHistory();
      notifyListeners();
      return;
    }

    if (key != 'guest') {
      if (_accountHistoryKey() == key) {
        history = [];
        notifyListeners();
      }
      return;
    }

    if (rustReady) {
      try {
        final raw = await rust.libraryGetHistory(limit: 80);
        if (_accountHistoryKey() == key) {
          history = _dedupeHistory(raw);
          _countOldHistory();
          notifyListeners();
        }
      } catch (_) {}
    }
  }

  void _countOldHistory() => waves.countHistory([
    for (final track in history) Duration(seconds: track.durationSecs.toInt()),
  ]);

  Future<void> _persistAccountHistory() => _store.write(
    'account_history_${_accountHistoryKey()}',
    [
      for (final track in realArtistHistory.take(80))
        {..._trackToJson(track), 'playedAt': ?_historyPlayedAt[track.id]},
    ],
  );

  List<List<TrackItem>>? _cachedDailyMixGroups;
  int? _cachedDailyMixSlot;
  String? _cachedDailyMixAccount;

  /// Khung 6 tiếng cố định cho Hồ sơ nhạc hôm nay (0h, 6h, 12h, 18h).
  static int currentSixHourSlot([DateTime? now]) =>
      (now ?? DateTime.now()).millisecondsSinceEpoch ~/
      (Duration.millisecondsPerHour * 6);

  static final RegExp _waveBracketRe = RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]');
  static final RegExp _waveInstMarkerRe = RegExp(
    r'\b(instrumental|karaoke|inst|beat|off\s*vocal|backing\s*track)\b|không\s*lời|khong\s*loi',
    caseSensitive: false,
  );
  static final RegExp _waveNoiseRe = RegExp(
    r'\b(instrumental|karaoke|inst|beat|off\s*vocal|backing\s*track|official|audio|video|mv|lyric|lyrics|version|ver|hd|hq|4k)\b|không\s*lời|khong\s*loi',
    caseSensitive: false,
  );

  static bool isInstrumentalTrack(TrackItem t) =>
      _waveInstMarkerRe.hasMatch(t.title) ||
      _waveInstMarkerRe.hasMatch(t.album);

  static String _waveBaseSongKey(TrackItem t) {
    final cleaned = t.title
        .toLowerCase()
        .replaceAll(_waveBracketRe, ' ')
        .replaceAll(_waveNoiseRe, ' ')
        .replaceAll(RegExp(r'[^a-z0-9\u00c0-\u1ef9]+'), ' ')
        .trim();
    return cleaned.isNotEmpty ? cleaned : t.title.trim().toLowerCase();
  }

  /// Giới hạn thời lượng tối đa (12 phút) cho bài lẻ trong các Mix tự động ở Home
  /// để loại bỏ video tổng hợp Full Album / Mashup / Podcast 30–60 phút.
  static const int _maxWaveMixTrackSecs = 12 * 60;

  /// Loại bỏ bài trùng, video quá dài (>12 phút) và không trộn bản instrumental trùng với bản có lời trong một mix đề xuất ở Sóng.
  static List<TrackItem> dedupeWaveMixTracks(
    Iterable<TrackItem> tracks, {
    int? limit,
  }) {
    final seenIds = <String>{};
    final baseSlots = <String, ({int index, bool isInst})>{};
    final out = <TrackItem>[];
    for (final t in tracks) {
      if (t.id.isNotEmpty && seenIds.contains(t.id)) continue;
      if (t.durationSecs.toInt() > _maxWaveMixTrackSecs) continue;
      if (t.source == TrackSource.local &&
          (t.pathOrUrl.contains('/') || t.pathOrUrl.contains('\\')) &&
          !File(t.pathOrUrl).existsSync()) {
        continue;
      }
      final isInst = isInstrumentalTrack(t);
      final base = _waveBaseSongKey(t);
      final existing = base.isNotEmpty ? baseSlots[base] : null;
      if (existing != null) {
        if (!isInst && existing.isInst) {
          if (t.id.isNotEmpty) seenIds.add(t.id);
          out[existing.index] = t;
          baseSlots[base] = (index: existing.index, isInst: false);
        }
        continue;
      }
      if (limit != null && out.length >= limit) continue;
      if (t.id.isNotEmpty) seenIds.add(t.id);
      final idx = out.length;
      if (base.isNotEmpty) {
        baseSlots[base] = (index: idx, isInst: isInst);
      }
      out.add(t);
    }
    return out;
  }

  /// Album app tự ghép nhắm tới chừng này bài.
  static const int mixSize = 25;

  /// Ít hơn mức này thì tìm thêm.
  static const int mixEnough = 20;

  static String canonicalArtistName(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    // Tách nghệ sĩ chính nếu bài là collab (feat. / ft. / , / & / x / ×).
    s = s
        .split(
          RegExp(
            r'\s*(?:,|;|\b(?:feat\.?|ft\.?|featuring)\b|\s+[&x×]\s+)',
            caseSensitive: false,
          ),
        )
        .first
        .trim();
    s = s.replaceFirst(
      RegExp(r'^(?:the\s+)?official\s+', caseSensitive: false),
      '',
    );
    // Bỏ các hậu tố kênh kiểu "(Official)", "[Official]", "- Topic", "Official Music/Video/Channel", "VEVO".
    s = s.replaceAll(
      RegExp(
        r'\s*[\(\[]\s*official(?:\s+(?:music|video|channel|audio))?\s*[\)\]]\s*',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceFirst(
      RegExp(
        r'\s*(?:-\s*topic|official\s*(?:music|video|audio|channel|youtube)?|vevo)\s*$',
        caseSensitive: false,
      ),
      '',
    );
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.isEmpty ? raw.trim() : s;
  }

  List<TrackItem> _topUpDailyMixGroup(List<TrackItem> group) {
    if (group.length >= mixEnough) return group;
    final artists = <String>[];
    final seenArtists = <String>{};
    for (final t in group) {
      final name = canonicalArtistName(t.artist);
      if (name.isNotEmpty && seenArtists.add(name.toLowerCase())) {
        artists.add(name);
      }
    }
    if (artists.isEmpty) return group;
    final extra = getCachedGroupMix(artists, seedTracks: group);
    if (extra.length <= group.length) return group;
    final baseIds = {for (final t in group) t.id};
    return dedupeWaveMixTracks([
      ...group,
      for (final t in extra)
        if (!baseIds.contains(t.id)) t,
    ], limit: mixSize);
  }

  /// Giữ cố định các mix trong "Hồ sơ nhạc hôm nay" suốt 6 tiếng mỗi đợt,
  /// kể cả khi nghe thêm bài mới hoặc tắt mở lại app.
  List<List<TrackItem>> dailyMixGroupsForHome(
    List<List<TrackItem>> Function() compute,
  ) {
    final slot = currentSixHourSlot();
    final acct = _accountHistoryKey();
    if (_cachedDailyMixGroups != null &&
        _cachedDailyMixGroups!.isNotEmpty &&
        _cachedDailyMixSlot == slot &&
        _cachedDailyMixAccount == acct) {
      return _cachedDailyMixGroups!;
    }

    final saved = _store.read('daily_mix_cache_$acct');
    if (saved is Map && saved['slot'] == slot && saved['groups'] is List) {
      final restored = <List<TrackItem>>[];
      for (final rawGroup in saved['groups'] as List) {
        if (rawGroup is List) {
          final tracks = dedupeWaveMixTracks(
            rawGroup.map(_trackFromJson).whereType<TrackItem>(),
            limit: mixSize,
          );
          if (tracks.isNotEmpty) restored.add(tracks);
        }
      }
      if (restored.isNotEmpty) {
        _cachedDailyMixGroups = restored;
        _cachedDailyMixSlot = slot;
        _cachedDailyMixAccount = acct;
        return restored;
      }
    }

    final fresh = compute()
        .map((g) => _topUpDailyMixGroup(dedupeWaveMixTracks(g, limit: mixSize)))
        .where((g) => g.isNotEmpty)
        .toList();
    if (fresh.isNotEmpty) {
      _cachedDailyMixGroups = fresh;
      _cachedDailyMixSlot = slot;
      _cachedDailyMixAccount = acct;
      unawaited(
        _store.write('daily_mix_cache_$acct', {
          'slot': slot,
          'groups': [
            for (final group in fresh) group.map(_trackToJson).toList(),
          ],
        }),
      );
    }
    return fresh;
  }

  void _recordHistoryEntry(TrackItem track) {
    if (isNonArtistTrack(track)) return;
    final key = _historyDedupeKey(track);
    history = [
      track,
      ...history.where(
        (t) =>
            t.id != track.id &&
            _historyDedupeKey(t) != key &&
            !isNonArtistTrack(t),
      ),
    ].take(80).toList();
    _historyPlayedAt[track.id] = DateTime.now().millisecondsSinceEpoch;
    unawaited(_persistAccountHistory());
    if (rustReady) {
      unawaited(
        rust
            .libraryRecordHistory(track: track)
            .then((_) => loadRecap())
            .catchError((_) {}),
      );
    }
  }

  Future<void> loadLibrary() async {
    if (!rustReady) return;
    // Lượt đọc cũ về sau khi đã đổi tài khoản thì bỏ đi.
    final load = ++_favoriteLoads;
    try {
      final loaded = await rust.libraryGetFavorites();
      if (load != _favoriteLoads) return;
      favorites = _applySavedOrder('favorites', loaded);
      favoriteIds = favorites.map((t) => t.id).toSet();
      await _loadAccountHistory();
      notifyListeners();
    } catch (_) {}
  }

  void setSection(NavSection next) {
    if (section == next) return;
    _navBackStack.add(section);
    if (_navBackStack.length > 30) {
      _navBackStack.removeAt(0);
    }
    _navForwardStack.clear();
    _openSection(next);
  }

  void _scheduleSpyJamUnmount() {
    if (!rustReady) return;
    _spyJamUnmountTimer?.cancel();
    _spyJamUnmountTimer = Timer(
      const Duration(seconds: 60),
      _unmountSpyJamIdle,
    );
  }

  void _unmountSpyJamIdle() {
    if (section == NavSection.spyjam) return;
    _spyJamUnmountTimer = null;
    // Chỉ gỡ giao diện. Danh sách máy chủ, kênh và tin nhắn nhẹ nên giữ lại,
    // quay lại là thấy ngay.
    spyJamMounted = false;
    // Lightweight presence & now-playing listeners (authSession, snapshot,
    // _playbackEvents) intentionally remain active in the background.
    notifyListeners();
  }

  void _openSection(NavSection next) {
    final prev = section;
    if (next == NavSection.catalog) {
      libraryTab = 7;
      next = NavSection.library;
    }
    section = next;
    if (next == NavSection.spyjam) {
      _spyJamUnmountTimer?.cancel();
      _spyJamUnmountTimer = null;
      spyJamMounted = true;
      sidebarExpanded = false;
      if (!spyJamShowFriends && activeServerId != null) {
        _dropServerUnread(activeServerId!);
      }
      if (prev != NavSection.spyjam) {
        _playerBarHiddenOutsideSpyJam = playerBarHidden;
        if (!spyJamKeepPlayerBarOpen) {
          playerBarOpen = false;
          playerBarHidden = true;
        } else {
          playerBarOpen = true;
          playerBarHidden = false;
        }
      }
      if (!spyJamLoaded ||
          _spyJamLoadFailed ||
          spyServers.isEmpty ||
          (rustReady &&
              authSession.authenticated &&
              spyServers.length <= 1 &&
              spyServers.first.id == 'srv_spytify_official')) {
        if (!spyJamLoading) loadSpyJam();
      } else if (activeChannelId case final channelId?
          when prev != NavSection.spyjam) {
        unawaited(selectChannel(channelId).catchError((_) {}));
      }
      if (rustReady &&
          authSession.authenticated &&
          !spyFriendsLoaded &&
          !spyFriendsLoading) {
        unawaited(ensureSpyFriendsLoaded());
      }
      _syncSpyJamPollTimer();
    } else if (prev == NavSection.spyjam) {
      _syncSpyJamPollTimer();
      playerBarHidden = _playerBarHiddenOutsideSpyJam;
      if (!playerBarHidden && snapshot.hasTrack) {
        playerBarOpen = true;
      }
      if (spyJamMounted) {
        _scheduleSpyJamUnmount();
      }
    }
    if (next == NavSection.library) {
      loadLibrary();
      loadAlbums();
      _syncAlbumsSoon();
      if (libraryTab == 7 &&
          (catalogOverview == null ||
              (catalogOverview!.albums.isEmpty &&
                  catalogOverview!.tracks.isEmpty))) {
        loadCatalog();
      }
    } else if (next == NavSection.catalog &&
        (catalogOverview == null ||
            (catalogOverview!.albums.isEmpty &&
                catalogOverview!.tracks.isEmpty))) {
      loadCatalog();
    }
    notifyListeners();
  }

  void goBack() {
    if (_navBackStack.isEmpty) return;
    _navForwardStack.add(section);
    _openSection(_navBackStack.removeLast());
  }

  void goForward() {
    if (_navForwardStack.isEmpty) return;
    _navBackStack.add(section);
    _openSection(_navForwardStack.removeLast());
  }

  void setLibraryTab(int index) {
    if (index == 4 || index == 5 || index == 6) {
      libraryTab = 1;
      selectedRecentBucket = switch (index) {
        4 => 'youtube',
        5 => 'soundcloud',
        _ => 'audius',
      };
      if (section != NavSection.library) {
        setSection(NavSection.library);
        return;
      }
      notifyListeners();
      return;
    }
    final next = index.clamp(0, 7);
    libraryTab = next;
    if (next == 7 &&
        (catalogOverview == null ||
            (catalogOverview!.albums.isEmpty &&
                catalogOverview!.tracks.isEmpty))) {
      loadCatalog();
    }
    if (section != NavSection.library) {
      setSection(NavSection.library);
      return;
    }
    notifyListeners();
  }

  String? _persistProfileMediaFile(String? path, String prefix) {
    if (path == null) return null;
    final trimmed = path.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final source = File(trimmed);
    if (!source.existsSync()) return trimmed;
    try {
      final base =
          AppPaths.dataDir ??
          '${Directory.systemTemp.path}${Platform.pathSeparator}snutify';
      final dir = Directory('$base${Platform.pathSeparator}profile');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      if (source.parent.path == dir.path) return trimmed;
      final dot = trimmed.lastIndexOf('.');
      final ext = dot >= 0 ? trimmed.substring(dot) : '.png';
      final dest = File(
        '${dir.path}${Platform.pathSeparator}${prefix}_${DateTime.now().millisecondsSinceEpoch}$ext',
      );
      source.copySync(dest.path);
      return dest.path;
    } catch (_) {
      return trimmed;
    }
  }

  void setProfileAvatarPreset(int index) {
    final next = index.clamp(0, 5);
    if (profileAvatarPreset == next && profileAvatarPath == null) return;
    profileAvatarPreset = next;
    profileAvatarPath = null;
    _persistSettings();
    notifyListeners();
  }

  void setProfileAvatarPath(String? path) {
    final next = _persistProfileMediaFile(path, 'avatar');
    final isLocalFile =
        next != null &&
        !next.startsWith('http://') &&
        !next.startsWith('https://');
    if (profileAvatarPath == next && !isLocalFile) return;
    if (isLocalFile) {
      unawaited(FileImage(File(next)).evict());
    }
    profileAvatarPath = next;
    notifyListeners();
    _persistSettings();
    if (isLocalFile && rustReady && authSession.authenticated) {
      final scope = authSession.userId.isNotEmpty ? authSession.userId : 'me';
      unawaited(
        uploadImageToR2(folder: 'avatars', scope: scope, filePath: next).then((
          url,
        ) {
          if (url != null && profileAvatarPath == next) {
            profileAvatarPath = url;
            _persistSettings();
            notifyListeners();
            unawaited(updateCloudProfile(avatar: url));
          }
        }),
      );
    }
  }

  void setProfileBannerPath(String? path) {
    final next = _persistProfileMediaFile(path, 'banner');
    final isLocalFile =
        next != null &&
        !next.startsWith('http://') &&
        !next.startsWith('https://');
    if (profileBannerPath == next && !isLocalFile) return;
    if (isLocalFile) {
      unawaited(FileImage(File(next)).evict());
    }
    profileBannerPath = next;
    notifyListeners();
    _persistSettings();
    if (isLocalFile && rustReady && authSession.authenticated) {
      final scope = authSession.userId.isNotEmpty ? authSession.userId : 'me';
      unawaited(
        uploadImageToR2(folder: 'banners', scope: scope, filePath: next).then((
          url,
        ) {
          if (url != null && profileBannerPath == next) {
            profileBannerPath = url;
            _persistSettings();
            notifyListeners();
            unawaited(updateCloudProfile(banner: url));
          }
        }),
      );
    }
  }

  /// Vì sao lần tải ảnh hoặc tệp gần nhất thất bại, để hộp thoại nói đúng lý do.
  String uploadError = '';

  void _setUploadError(Object error) {
    uploadError = error is String
        ? error
        : tr(
            'Chưa tải lên được. Thử lại sau.',
            "Couldn't upload. Try again later.",
          );
    statusNotice = uploadError;
    notifyListeners();
  }

  Future<String?> uploadImageToR2({
    required String folder,
    required String scope,
    required String filePath,
  }) async {
    if (!rustReady) {
      _setUploadError(Exception('core not ready'));
      return null;
    }
    uploadError = '';
    try {
      final res = await rust.r2UploadImage(
        folder: folder,
        scope: scope,
        filePath: filePath,
      );
      statusNotice = tr('Đã tải ảnh lên.', 'Picture uploaded.');
      notifyListeners();
      return res.url;
    } catch (e) {
      _setUploadError(e);
      return null;
    }
  }

  Future<String?> uploadFileToR2({
    required String scope,
    required String filePath,
  }) async {
    if (!rustReady) {
      _setUploadError(Exception('core not ready'));
      return null;
    }
    uploadError = '';
    try {
      final res = await rust.r2UploadFile(scope: scope, filePath: filePath);
      statusNotice = tr('Đã tải tệp lên.', 'File uploaded.');
      notifyListeners();
      return res.url;
    } catch (e) {
      _setUploadError(e);
      return null;
    }
  }

  void updateDisplayName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    if (authSession.displayName == clean) return;
    authSession = AuthSessionDto(
      userId: authSession.userId,
      email: authSession.email,
      displayName: clean,
      authenticated: authSession.authenticated,
    );
    notifyListeners();
    if (authSession.authenticated) {
      unawaited(updateCloudProfile(displayName: clean));
    }
  }

  void setPlayerBarOpen(bool open) {
    final nextHidden = !open;
    if (section == NavSection.spyjam) {
      spyJamKeepPlayerBarOpen = open;
    } else {
      _playerBarHiddenOutsideSpyJam = nextHidden;
    }
    if (playerBarOpen == open && playerBarHidden == nextHidden) return;
    playerBarOpen = open;
    playerBarHidden = nextHidden;
    triggerSnowMelt();
    notifyListeners();
  }

  void toggleLocale() {
    setLocale(locale == 'vi' ? 'en' : 'vi');
  }

  void toggleSidebar() {
    sidebarExpanded = !sidebarExpanded;
    notifyListeners();
  }

  void setThemeMode(SpyThemeMode next) {
    if (themeMode == next) return;
    themeMode = next;
    _persistSettings();
    notifyListeners();
  }

  void cycleThemeMode() => setThemeMode(themeMode.counterpart);

  /// Theme theo mùa đang mở, theo lịch đặt trong Spytify Admin. Lõi Rust tính,
  /// xem `core/src/theme_schedule.rs`.
  List<ThemeSeasonDto> _themeSeasons = const [];
  Timer? _themeRefreshTimer;
  Timer? _themeEdgeTimer;
  late final Set<String> _answeredThemeInvites = switch (_store.read(
    'theme_invites',
  )) {
    final List<Object?> ids => ids.whereType<String>().toSet(),
    _ => {},
  };

  ThemeSeasonDto? _seasonOf(String theme) =>
      _themeSeasons.where((s) => s.theme == theme).firstOrNull;

  /// Có hiện [mode] trong bảng chọn không. Ai đang dùng theme theo mùa thì vẫn
  /// thấy nó khi hết mùa, app không tự đổi theme của họ.
  bool isThemeOffered(SpyThemeMode mode) => switch (mode) {
    SpyThemeMode.lunar || SpyThemeMode.lunarLight =>
      palette.isLunar || (_seasonOf('lunar')?.open ?? false),
    SpyThemeMode.christmas || SpyThemeMode.christmasLight =>
      palette.isChristmas || (_seasonOf('christmas')?.open ?? true),
    _ => true,
  };

  /// Bản sáng hoặc tối của theme theo mùa, theo nền đang dùng.
  SpyThemeMode themeForSeason(String theme) {
    final dark = SpyThemeMode.fromName(theme);
    return themeMode.isLight ? dark.counterpart : dark;
  }

  /// Đợt đang mời dùng thử mà người dùng chưa trả lời.
  ThemeSeasonDto? get themeInvite => _themeSeasons
      .where(
        (s) =>
            s.inviteId != null &&
            !_answeredThemeInvites.contains(s.inviteId) &&
            !(s.theme == 'lunar' ? palette.isLunar : palette.isChristmas),
      )
      .firstOrNull;

  void acceptThemeInvite() {
    final invite = themeInvite;
    if (invite == null) return;
    final next = themeForSeason(invite.theme);
    dismissThemeInvite();
    setThemeMode(next);
  }

  void dismissThemeInvite() {
    final id = themeInvite?.inviteId;
    if (id == null) return;
    _answeredThemeInvites.add(id);
    unawaited(_store.write('theme_invites', _answeredThemeInvites.toList()));
    notifyListeners();
  }

  void applyThemePlan(ThemePlanDto plan) {
    _themeSeasons = plan.seasons;
    _themeEdgeTimer?.cancel();
    final wait = plan.nextChangeMs;
    _themeEdgeTimer = wait == null
        ? null
        : Timer(
            Duration(milliseconds: wait.toInt()),
            () => applyThemePlan(rust.themePlan()),
          );
    notifyListeners();
  }

  /// Thông báo gửi từ Spytify Admin. Lõi Rust lọc giờ, phiên bản và link, xem
  /// `core/src/announcements.rs`.
  List<AnnouncementDto> _announcements = const [];
  Timer? _announcementTimer;
  late final Set<String> _closedAnnouncements = switch (_store.read(
    'announcements_closed',
  )) {
    final List<Object?> ids => ids.whereType<String>().toSet(),
    _ => {},
  };

  /// Thông báo cần hiện lúc này, lần lượt từng tin.
  AnnouncementDto? get announcement => _announcements
      .where((a) => !_closedAnnouncements.contains(a.id))
      .firstOrNull;

  void dismissAnnouncement() {
    final id = announcement?.id;
    if (id == null) return;
    _closedAnnouncements.add(id);
    unawaited(
      _store.write('announcements_closed', _closedAnnouncements.toList()),
    );
    notifyListeners();
  }

  void openAnnouncement() {
    final url = announcement?.actionUrl;
    if (url == null) return;
    dismissAnnouncement();
    unawaited(Win32Bridge.openExternalUrl(url));
  }

  void applyAnnouncementPlan(AnnouncementPlanDto plan) {
    _announcements = plan.showing;
    _announcementTimer?.cancel();
    final wait = plan.nextChangeMs;
    _announcementTimer = wait == null
        ? null
        : Timer(
            Duration(milliseconds: wait.toInt()),
            () => applyAnnouncementPlan(rust.announcementPlan()),
          );
    notifyListeners();
  }

  /// Áp lịch đã lưu ngay, rồi hỏi lịch mới lúc mở app và 30 phút một lần.
  void startThemeSchedule() {
    if (!rustReady) return;
    applyThemePlan(rust.themePlan());
    unawaited(_refreshThemeSchedule());
    _themeRefreshTimer ??= Timer.periodic(
      const Duration(minutes: 30),
      (_) => _refreshThemeSchedule(),
    );
  }

  Future<void> _refreshThemeSchedule() async {
    try {
      await rust.themeScheduleRefresh();
    } catch (_) {
      // Mất mạng thì vẫn theo lịch cũ.
    }
    if (_themeRefreshTimer == null) return;
    applyThemePlan(rust.themePlan());
    // Đợi hỏi máy chủ xong mới hiện, để tin Admin vừa gỡ không nháy lên lúc mở app.
    applyAnnouncementPlan(rust.announcementPlan());
  }

  void setAccentPreset(SpyAccentPreset preset) {
    accentPreset = preset;
    _persistSettings();
    notifyListeners();
  }

  /// Đổi màu nhấn trên màn hình mà chưa lưu, dùng khi đang kéo chọn màu.
  void previewAccentPreset(SpyAccentPreset preset) {
    if (accentPreset.id == preset.id) return;
    accentPreset = preset;
    notifyListeners();
  }

  void setAppVisible(bool visible) {
    _ensurePrivacyPrefsLoaded();
    final justReturned = visible && !_rawAppVisible;
    _rawAppVisible = visible;
    if (justReturned && rustReady && authSession.authenticated) {
      final now = DateTime.now();
      if (_lastFavoritesResumeSyncAt == null ||
          now.difference(_lastFavoritesResumeSyncAt!) >=
              const Duration(seconds: 30)) {
        _lastFavoritesResumeSyncAt = now;
        unawaited(_syncFavoritesQuietly());
      }
    }
    final effective = pauseInBackground ? visible : true;
    if (isAppVisible == effective) return;
    isAppVisible = effective;
    _syncPresenceActivity();
    if (rustReady) unawaited(rust.playbackSetVisible(visible: effective));
    _syncSpyJamPollTimer();
    _persistSettings();
    notifyListeners();
  }

  void setPauseInBackground(bool enabled) {
    _ensurePrivacyPrefsLoaded();
    if (pauseInBackground == enabled) return;
    pauseInBackground = enabled;
    _writePrivacyPrefs();
    final effective = pauseInBackground ? _rawAppVisible : true;
    if (isAppVisible != effective) {
      isAppVisible = effective;
      _syncPresenceActivity();
      if (rustReady) unawaited(rust.playbackSetVisible(visible: effective));
      _syncSpyJamPollTimer();
    }
    statusNotice = enabled
        ? tr(
            'Đã bật: tạm dừng hiệu ứng và tiến trình nền khi bấm ra ngoài.',
            'Enabled: pause visual effects and background tasks when unfocused.',
          )
        : tr(
            'Đã tắt: app chạy liên tục kể cả khi bấm ra ngoài cửa sổ.',
            'Disabled: app stays active even when unfocused.',
          );
    notifyListeners();
  }

  Future<void> setPerformanceMode(String mode) async {
    if (rustReady) {
      try {
        profile = await rust.getPerformanceProfile(mode: mode);
      } catch (_) {}
    } else {
      profile = switch (mode) {
        'high' => const rust.PerformanceProfileDto(
          mode: 'high',
          visualizerFps: 120,
          timelineFps: 60,
          christmasFps: 60,
          lowPowerEffects: false,
        ),
        'low' => const rust.PerformanceProfileDto(
          mode: 'low',
          visualizerFps: 60,
          timelineFps: 45,
          christmasFps: 45,
          lowPowerEffects: true,
        ),
        _ => const rust.PerformanceProfileDto(
          mode: 'medium',
          visualizerFps: 90,
          timelineFps: 60,
          christmasFps: 60,
          lowPowerEffects: false,
        ),
      };
    }
    _persistSettings();
    notifyListeners();
  }

  void setSearchFilter(String nextFilter) {
    if (searchFilter == nextFilter) return;
    searchFilter = nextFilter;
    notifyListeners();
    if (searchQuery.trim().isNotEmpty) {
      search(
        searchQuery,
        filter: nextFilter,
        withAlbums: _lastSearchWithAlbums,
      );
    }
  }

  void recordSearchHistory(String query) {
    final clean = query.trim();
    if (clean.isEmpty) return;
    final lower = clean.toLowerCase();
    searchHistory = [
      clean,
      ...searchHistory.where((q) => q.toLowerCase() != lower),
    ].take(12).toList();
  }

  void removeSearchHistoryItem(String query) {
    final lower = query.trim().toLowerCase();
    searchHistory = searchHistory
        .where((q) => q.toLowerCase() != lower)
        .toList();
    notifyListeners();
  }

  void clearSearchHistory() {
    if (searchHistory.isEmpty) return;
    searchHistory = [];
    notifyListeners();
  }

  /// Tăng mỗi lần tìm, để lượt cũ về muộn không đè lên lượt mới.
  int _searchRun = 0;

  List<AlbumHitDto> _matchingCatalogAlbums(String loweredQuery) {
    final overview = catalogOverview;
    if (overview == null || loweredQuery.isEmpty) return const [];
    return [
      for (final album in overview.albums)
        if (album.title.toLowerCase().contains(loweredQuery) ||
            album.artist.toLowerCase().contains(loweredQuery))
          AlbumHitDto(
            id: '$catalogAlbumPrefix${album.id}',
            title: album.title,
            artist: album.artist,
            year: album.releaseYear,
            coverArt: album.coverUrl,
            kind: AlbumKind.album,
          ),
    ];
  }

  Future<List<TrackItem>> readSearchTracks(
    String query,
    String sourceFilter,
  ) async {
    if (!rustReady) {
      final mock = [
        TrackItem(
          id: 'yt_mock1',
          title: '$query (Official Audio)',
          artist: 'Spytify Artist',
          album: 'YouTube Music',
          durationSecs: BigInt.from(214),
          pathOrUrl: 'mock_vid_1',
          source: TrackSource.youTube,
        ),
        TrackItem(
          id: 'aud_mock2',
          title: '$query (320K Lossless Mix)',
          artist: 'Audius Producer',
          album: 'Audius Open Music',
          durationSecs: BigInt.from(196),
          pathOrUrl: 'https://api.audius.co/v1/tracks/mock2/stream',
          source: TrackSource.audius,
        ),
      ];
      return switch (sourceFilter) {
        'youtube' =>
          mock.where((t) => t.source == TrackSource.youTube).toList(),
        'audius' => mock.where((t) => t.source == TrackSource.audius).toList(),
        'soundcloud' => const [],
        _ => mock,
      };
    }
    final raw = await rust.searchTracks(
      query: query,
      sourceFilter: sourceFilter,
    );
    return raw.map(searchResultToTrackItem).toList();
  }

  Future<AlbumSearchDto> readAlbums(String query) async {
    if (!rustReady) return const AlbumSearchDto(artist: null, albums: []);
    return rust.searchAlbums(query: query);
  }

  Future<ArtistAlbumsDto> readArtistAlbums(String artistId) async {
    if (!rustReady) {
      return ArtistAlbumsDto(
        artist: AlbumArtistDto(id: artistId, name: ''),
        albums: const [],
        singles: const [],
      );
    }
    return rust.artistAlbums(artistId: artistId);
  }

  /// Số người nghe của từng nghệ sĩ từ bảng `artist.bin`, tra một lần khi kết quả về.
  List<int> readArtistListeners(List<String> names) {
    if (!rustReady || names.isEmpty) {
      return List<int>.filled(names.length, 0);
    }
    return rust.artistListeners(names: names).toList();
  }

  void _refreshSearchArtistListeners(List<TrackItem> results) {
    if (results.isEmpty) {
      searchArtistListeners = const {};
      return;
    }
    final unique = <String, String>{};
    for (final track in results) {
      final raw = track.artist.trim();
      if (raw.isEmpty) continue;
      for (final part in raw.split(
        RegExp(
          r'\s*(?:,|&|•|·|\bfeat\.?\b|\bft\.?\b|\bx\b)\s*',
          caseSensitive: false,
        ),
      )) {
        final clean = canonicalArtistName(part);
        if (clean.length >= 2) {
          unique.putIfAbsent(clean.toLowerCase(), () => clean);
        }
      }
    }
    if (unique.isEmpty) {
      searchArtistListeners = const {};
      return;
    }
    final keys = unique.keys.toList();
    final names = [for (final k in keys) unique[k]!];
    final counts = readArtistListeners(names);
    searchArtistListeners = {
      for (var i = 0; i < keys.length && i < counts.length; i++)
        keys[i]: counts[i],
    };
  }

  Future<void> _loadSearchAlbums(
    String query,
    int run, {
    List<AlbumHitDto> catalogHits = const [],
  }) async {
    searchAlbumsLoading = true;
    searchAlbumsFailed = false;
    try {
      final result = await readAlbums(query);
      if (run != _searchRun) return;
      final seen = <String>{for (final a in catalogHits) a.id};
      searchAlbums = [
        ...catalogHits,
        for (final a in result.albums)
          if (seen.add(a.id)) a,
      ];
      searchAlbumArtist = result.artist;
      searchTopAlbum = result.top;
      searchAlbumsFailed = false;
    } catch (_) {
      if (run != _searchRun) return;
      searchAlbums = List<AlbumHitDto>.from(catalogHits);
      searchAlbumArtist = null;
      searchAlbumsFailed = true;
    } finally {
      if (run == _searchRun) {
        searchAlbumsLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> retrySearchAlbums() async {
    final clean = searchQuery.trim();
    if (clean.isEmpty) return;
    if (searchFilter != 'all' && searchFilter != 'youtube') return;
    final run = _searchRun;
    final catalogHits = searchFilter == 'all'
        ? _matchingCatalogAlbums(clean.toLowerCase())
        : const <AlbumHitDto>[];
    searchAlbumsLoading = true;
    searchAlbumsFailed = false;
    notifyListeners();
    await _loadSearchAlbums(clean, run, catalogHits: catalogHits);
  }

  Future<void> search(
    String query, {
    String? filter,
    bool withAlbums = true,
  }) async {
    final run = ++_searchRun;
    final clean = query.trim();
    searchQuery = clean;
    if (filter != null) searchFilter = filter;
    _lastSearchWithAlbums = withAlbums;
    searchTracksFailed = false;
    searchArtistListeners = const {};
    searchAlbums = [];
    searchAlbumArtist = null;
    searchTopAlbum = null;
    searchAlbumsLoading = false;
    searchAlbumsFailed = false;
    if (clean.isEmpty) {
      searchResults = [];
      searchLoading = false;
      notifyListeners();
      return;
    }
    recordSearchHistory(clean);

    searchLoading = true;
    statusNotice = null;

    final lowered = clean.toLowerCase();
    bool matches(TrackItem t) {
      return t.title.toLowerCase().contains(lowered) ||
          t.artist.toLowerCase().contains(lowered) ||
          t.album.toLowerCase().contains(lowered);
    }

    if (searchFilter == 'local') {
      searchResults = localTracks.where(matches).toList();
      _refreshSearchArtistListeners(searchResults);
      searchLoading = false;
      if (searchResults.isEmpty) {
        statusNotice = tr(
          'Không tìm thấy kết quả phù hợp trong nhạc trên máy.',
          'No matches in your local music.',
        );
      }
      notifyListeners();
      return;
    }

    if (searchFilter == 'catalog') {
      notifyListeners();
      if (rustReady && catalogOverview == null) {
        try {
          catalogOverview = await rust.fetchCatalogOverview();
        } catch (_) {}
        if (run != _searchRun) return;
      }
      searchResults = (catalogOverview?.tracks ?? const <TrackItem>[])
          .where(matches)
          .toList();
      _refreshSearchArtistListeners(searchResults);
      if (withAlbums) {
        searchAlbums = _matchingCatalogAlbums(lowered);
      }
      searchLoading = false;
      if (searchResults.isEmpty && searchAlbums.isEmpty) {
        statusNotice = tr(
          'Không tìm thấy kết quả phù hợp trong Spytify Artist.',
          'No matches in Spytify Artist.',
        );
      }
      notifyListeners();
      return;
    }

    final wantYtmAlbums =
        withAlbums && (searchFilter == 'all' || searchFilter == 'youtube');
    final catalogHits = (withAlbums && searchFilter == 'all')
        ? _matchingCatalogAlbums(lowered)
        : const <AlbumHitDto>[];
    if (catalogHits.isNotEmpty) {
      searchAlbums = catalogHits;
    }
    if (wantYtmAlbums) {
      searchAlbumsLoading = true;
    }
    notifyListeners();

    if (wantYtmAlbums) {
      unawaited(_loadSearchAlbums(clean, run, catalogHits: catalogHits));
    }

    try {
      final results = await readSearchTracks(clean, searchFilter);
      if (run != _searchRun) return;
      searchResults = results;
      _refreshSearchArtistListeners(searchResults);
      if (searchResults.isEmpty &&
          searchAlbums.isEmpty &&
          !searchAlbumsLoading) {
        statusNotice = tr(
          'Không tìm thấy kết quả phù hợp.',
          'No matches found.',
        );
      }
    } catch (e) {
      if (run != _searchRun) return;
      searchResults = [];
      searchTracksFailed = true;
      statusNotice = tr('Lỗi tìm kiếm: $e', 'Search failed: $e');
    } finally {
      if (run == _searchRun) {
        searchLoading = false;
        notifyListeners();
      }
    }
  }

  /// Tìm bài mà không đụng tới trang Tìm kiếm. [source] là `all`, `youtube`,
  /// `soundcloud` hoặc `audius`.
  Future<List<TrackItem>> searchSongs(
    String query, {
    required String source,
  }) async {
    if (!rustReady) {
      return [
        for (final (id, from) in [
          ('youtube', TrackSource.youTube),
          ('soundcloud', TrackSource.soundCloud),
          ('audius', TrackSource.audius),
        ])
          if (source == 'all' || source == id)
            TrackItem(
              id: '${id}_$query',
              title: query,
              artist: 'Spytify Artist',
              album: '',
              durationSecs: BigInt.from(214),
              pathOrUrl: 'mock_$id',
              source: from,
            ),
      ];
    }
    final raw = await rust.searchTracks(query: query, sourceFilter: source);
    return raw.map(searchResultToTrackItem).toList();
  }

  static TrackItem searchResultToTrackItem(SearchResultItem item) {
    final prefix = switch (item.source) {
      TrackSource.youTube => 'yt',
      TrackSource.audius => 'aud',
      TrackSource.soundCloud => 'sc',
      TrackSource.local => 'loc',
      TrackSource.catalog => 'cat',
    };
    return TrackItem(
      id: '${prefix}_${item.urlOrId}',
      title: item.title,
      artist: item.artist,
      album: item.album,
      durationSecs: item.durationSecs,
      pathOrUrl: item.urlOrId,
      coverArt: item.thumbnail,
      source: item.source,
    );
  }

  Future<bool> _tryActivateYouTubeLiveFallback(
    TrackItem resolvedTrack,
    List<TrackItem> resolvedQueue,
    int startIdx,
  ) async {
    if (resolvedTrack.source != TrackSource.youTube) return false;
    final vid =
        YoutubeVideoResolver.extractVideoId(resolvedTrack.pathOrUrl) ??
        YoutubeVideoResolver.extractVideoId(resolvedTrack.id);
    if (vid == null) return false;

    YoutubeVideoStreamsDto? streams;
    try {
      streams = await YoutubeVideoResolver.resolveVideoStreams(vid)
          .timeout(const Duration(seconds: 7));
    } catch (_) {}

    final isZeroDuration = resolvedTrack.durationSecs == BigInt.zero;
    final hasHls = streams?.hlsUrl != null && streams!.hlsUrl!.isNotEmpty;
    if (!hasHls && !isZeroDuration) return false;

    if (rustReady) {
      try {
        await rust.audioStop();
      } catch (_) {}
    }

    isLiveStream = true;
    statusNotice = null;
    playerBarOpen = true;
    playerBarHidden = false;
    karaokeOpen = false;
    miniTheatreOpen = true;
    queue = resolvedQueue;
    snapshot = _copySnapshot(
      isPlaying: true,
      hasTrack: true,
      trackId: resolvedTrack.id,
      title: resolvedTrack.title,
      artist: resolvedTrack.artist,
      source: 'youtube',
      path: resolvedTrack.pathOrUrl,
      coverArt: resolvedTrack.coverArt,
      durationSec: BigInt.zero,
      positionSec: 0,
      queueLen: resolvedQueue.length,
      queueIndex: startIdx,
      clearLastError: true,
    );
    _liveHistoryTimer?.cancel();
    if (rustReady) {
      _liveHistoryTimer = Timer(const Duration(seconds: 5), () async {
        if (!isLiveStream ||
            !snapshot.isPlaying ||
            snapshot.trackId != resolvedTrack.id) {
          return;
        }
        _recordHistoryEntry(resolvedTrack);
        notifyListeners();
      });
    }
    _syncPresenceActivity();
    _persistSettings();
    notifyListeners();
    return true;
  }

  Future<void> playTrackFromSearch(
    TrackItem track, {
    List<TrackItem>? searchPool,
  }) async {
    final initialQueue = rustReady
        ? rust.queueFromSearch(track: track, results: searchPool ?? const [])
        : [track];
    _autoEnrichedTrackIds.clear();
    final seq = ++_relatedQueueSeq;
    await playTrack(track, queue: initialQueue);
    if (rustReady) {
      unawaited(_enrichQueueWithRelatedTracks(track, initialQueue, seq: seq));
    }
  }

  Future<void> _enrichQueueWithRelatedTracks(
    TrackItem seed,
    List<TrackItem> already, {
    required int seq,
  }) async {
    bool stale() => seq != _relatedQueueSeq || snapshot.trackId != seed.id;
    try {
      final lang = smartDjLanguage;
      final related = await rust.relatedTracks(seed: seed, already: already);
      final picked = <TrackItem>[];
      final seenIds = {for (final t in already) t.id};
      final seenKeys = {for (final t in already) _historyDedupeKey(t)};

      for (final item in related) {
        if (!matchesSmartDjLanguage(item, lang)) continue;
        final key = _historyDedupeKey(item);
        if (seenIds.add(item.id) && seenKeys.add(key)) {
          picked.add(item);
        }
      }

      if (lang != 'auto' && picked.length < 8) {
        final extra = await _fetchSmartDjLanguageTracks(
          seed: seed,
          lang: lang,
          excludeIds: seenIds,
          excludeKeys: seenKeys,
          needed: 10 - picked.length,
        );
        picked.addAll(extra);
      }

      for (final item in picked) {
        if (stale()) return;
        try {
          await rust.audioAppendToQueue(track: item);
          _autoEnrichedTrackIds.add(item.id);
        } catch (_) {}
      }
      if (stale()) return;
      queue = await rust.audioGetQueue();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> playTrack(TrackItem track, {List<TrackItem>? queue}) async {
    final seq = ++_playSeq;
    _resolvingTrack = false;
    isLiveStream = false;
    final rawQueue = (queue != null && queue.isNotEmpty) ? queue : [track];
    final playQueue = <TrackItem>[];
    final seenIds = <String>{};
    final seenKeys = <String>{};
    final chosenKey = _historyDedupeKey(track);
    var chosenInserted = false;
    for (final t in rawQueue) {
      final isChosen = t.id == track.id;
      final key = _historyDedupeKey(t);
      if (isChosen) {
        if (!chosenInserted) {
          seenIds.add(t.id);
          seenKeys.add(key);
          playQueue.add(t);
          chosenInserted = true;
        }
        continue;
      }
      if (key == chosenKey) continue;
      if (seenIds.add(t.id) && seenKeys.add(key)) {
        playQueue.add(t);
      }
    }
    if (!chosenInserted) {
      playQueue.insert(0, track);
    }
    final idx = playQueue.indexWhere((t) => t.id == track.id);
    final startIdx = idx < 0 ? 0 : idx;
    var resolvedQueue = List<TrackItem>.from(playQueue);
    var resolvedTrack = track;

    final missingLocalFile =
        track.source == TrackSource.local &&
        track.pathOrUrl.isNotEmpty &&
        !track.pathOrUrl.startsWith('http://') &&
        !track.pathOrUrl.startsWith('https://') &&
        !track.pathOrUrl.startsWith('mock_') &&
        (track.pathOrUrl.contains('/') || track.pathOrUrl.contains('\\')) &&
        !File(track.pathOrUrl).existsSync();

    if (rustReady && missingLocalFile) {
      final savedUrl = downloadedSourceUrls[track.id]?.trim() ?? '';
      if (savedUrl.startsWith('http://') || savedUrl.startsWith('https://')) {
        final fallbackSource = savedUrl.contains('soundcloud.com')
            ? TrackSource.soundCloud
            : savedUrl.contains('audius.co')
            ? TrackSource.audius
            : TrackSource.youTube;
        resolvedTrack = TrackItem(
          id: track.id,
          title: track.title,
          artist: track.artist,
          album: track.album,
          durationSecs: track.durationSecs,
          pathOrUrl: savedUrl,
          coverArt: track.coverArt,
          source: fallbackSource,
        );
        resolvedQueue[startIdx] = resolvedTrack;
      }
    }

    final needsOnlineResolve =
        resolvedTrack.pathOrUrl.startsWith('mock_') ||
        resolvedTrack.pathOrUrl.startsWith('am_resolve:') ||
        (missingLocalFile && resolvedTrack.source == TrackSource.local);

    if (rustReady && needsOnlineResolve) {
      _showLoadingTrack(track, resolvedQueue, startIdx);
      _resolvingTrack = true;
      final isAppleChart = resolvedTrack.pathOrUrl.startsWith('am_resolve:');
      final filter = (isAppleChart || missingLocalFile)
          ? 'youtube'
          : switch (track.source) {
              TrackSource.youTube => 'youtube',
              TrackSource.soundCloud => 'soundcloud',
              TrackSource.audius => 'audius',
              _ => 'all',
            };
      try {
        final found = await rust.searchTracks(
          query: isAppleChart
              ? '${track.title} ${track.artist} official audio'.trim()
              : '${track.title} ${track.artist}'.trim(),
          sourceFilter: filter,
        );
        if (found.isNotEmpty) {
          final matched = searchResultToTrackItem(found.first);
          final cover =
              (track.coverArt != null && track.coverArt!.trim().isNotEmpty)
              ? track.coverArt
              : matched.coverArt;
          resolvedTrack = (isAppleChart || missingLocalFile)
              ? TrackItem(
                  id: matched.id,
                  title: track.title,
                  artist: track.artist,
                  album: track.album,
                  durationSecs: matched.durationSecs,
                  pathOrUrl: matched.pathOrUrl,
                  coverArt: cover,
                  source: matched.source,
                )
              : matched;
          if (missingLocalFile && matched.pathOrUrl.startsWith('http')) {
            downloadedSourceUrls[track.id] = matched.pathOrUrl;
          }
          resolvedQueue[startIdx] = resolvedTrack;
        }
      } catch (_) {
        // Lõi Rust sẽ tự tìm lại theo tên bài.
      }
      // Đã bấm bài khác trong lúc chờ tìm bài này.
      if (seq != _playSeq) return;
      _resolvingTrack = false;
    }

    if (!rustReady) {
      this.queue = resolvedQueue;
      playerBarOpen = true;
      playerBarHidden = false;
      snapshot = _copySnapshot(
        isPlaying: true,
        hasTrack: true,
        trackId: resolvedTrack.id,
        title: resolvedTrack.title,
        artist: resolvedTrack.artist,
        source: resolvedTrack.source.name.toLowerCase(),
        path: resolvedTrack.pathOrUrl,
        coverArt: resolvedTrack.coverArt,
        durationSec: resolvedTrack.durationSecs,
        positionSec: 0,
        queueLen: resolvedQueue.length,
        queueIndex: startIdx,
      );
      _resetLyricsForTrackChange();
      _recordHistoryEntry(resolvedTrack);
      notifyListeners();
      return;
    }

    if (resolvedTrack.source == TrackSource.youTube &&
        resolvedTrack.durationSecs == BigInt.zero) {
      final activated = await _tryActivateYouTubeLiveFallback(
        resolvedTrack,
        resolvedQueue,
        startIdx,
      );
      if (activated || seq != _playSeq) return;
    }

    _showLoadingTrack(resolvedTrack, resolvedQueue, startIdx);
    if (karaokeOpen) {
      unawaited(loadLyricsForCurrentTrack());
    }
    statusNotice = tr(
      'Đang tải luồng "${resolvedTrack.title}"...',
      'Loading "${resolvedTrack.title}"...',
    );
    notifyListeners();
    try {
      final next = await rust.audioSetQueueAndPlay(
        tracks: resolvedQueue,
        startIndex: startIdx,
      );
      if (seq != _playSeq) return;
      snapshot = next;
      final snapErr = snapshot.lastError?.trim() ?? '';
      final errLower = snapErr.toLowerCase();
      final maybeLiveFailure =
          resolvedTrack.source == TrackSource.youTube &&
          snapErr.isNotEmpty &&
          (errLower.contains('quá ngắn') ||
              errLower.contains('too short') ||
              errLower.contains('too short') ||
              errLower.contains('live') ||
              errLower.contains('không tìm thấy') ||
              errLower.contains('no playable') ||
              errLower.contains('no playable') ||
              errLower.contains('stream') ||
              errLower.contains('http'));
      if (maybeLiveFailure &&
          await _tryActivateYouTubeLiveFallback(
            resolvedTrack,
            resolvedQueue,
            startIdx,
          )) {
        return;
      }
      statusNotice = snapErr.isNotEmpty ? snapErr : null;
      _syncPresenceActivity();
      notifyListeners();
      if (karaokeOpen && _vocalsRemoved && snapErr.isEmpty) {
        unawaited(setVocalsRemoved(true));
      }
      // Refresh queue, library stats, Discord RPC, and persisted settings in
      // the background so track start/UI transition is never blocked.
      unawaited(
        rust
            .audioGetQueue()
            .then((q) {
              queue = q;
              notifyListeners();
            })
            .catchError((_) {}),
      );
      unawaited(loadLibrary());
      unawaited(_syncDiscordRpc());
      _persistSettings();
      return;
    } catch (e) {
      if (seq != _playSeq) return;
      final errStr = e.toString().toLowerCase();
      final maybeLiveFailure =
          resolvedTrack.source == TrackSource.youTube &&
          (errStr.contains('quá ngắn') ||
              errStr.contains('too short') ||
              errStr.contains('too short') ||
              errStr.contains('live') ||
              errStr.contains('không tìm thấy') ||
              errStr.contains('no playable') ||
              errStr.contains('no playable') ||
              errStr.contains('stream') ||
              errStr.contains('http'));
      if (maybeLiveFailure &&
          await _tryActivateYouTubeLiveFallback(
            resolvedTrack,
            resolvedQueue,
            startIdx,
          )) {
        return;
      }
      statusNotice = tr(
        'Không thể phát "${track.title}": $e',
        'Couldn\'t play "${track.title}": $e',
      );
      snapshot = _copySnapshot(
        isPlaying: false,
        isLoading: false,
        lastError: e.toString(),
      );
    }
    _syncPresenceActivity();
    _persistSettings();
    notifyListeners();
  }

  /// Bài đang chọn không phát được, bấm phát sẽ thử lại.
  bool get playbackFailed =>
      snapshot.hasTrack &&
      !snapshot.isPlaying &&
      !snapshot.isLoading &&
      (snapshot.lastError?.trim().isNotEmpty ?? false);

  /// Tên nguồn đang phát thay khi nguồn gốc của bài bị lỗi.
  String? get substituteSourceLabel => switch (snapshot.substituteSource) {
    'youtube' => 'YouTube',
    'soundcloud' => 'SoundCloud',
    'audius' => 'Audius',
    _ => null,
  };

  /// Nghệ sĩ của bài đang phát, kèm nguồn phát thay nếu có.
  String get nowPlayingCredit => switch (substituteSourceLabel) {
    null => snapshot.artist,
    final label => tr(
      'Phát từ $label · ${snapshot.artist}',
      'Playing from $label · ${snapshot.artist}',
    ),
  };

  /// Hiện ngay bài vừa bấm ở trạng thái đang tải, không chờ mạng.
  void _showLoadingTrack(TrackItem track, List<TrackItem> tracks, int index) {
    queue = tracks;
    playerBarOpen = true;
    playerBarHidden = false;
    _lyricsRequestSeq++;
    currentLyrics = null;
    _lyricsTrackId = '';
    lyricsLoading = false;
    snapshot = _copySnapshot(
      isPlaying: false,
      isLoading: true,
      hasTrack: true,
      trackId: track.id,
      title: track.title,
      artist: track.artist,
      source: track.source.name.toLowerCase(),
      path: track.pathOrUrl,
      coverArt: track.coverArt,
      durationSec: track.durationSecs,
      positionSec: 0,
      queueLen: tracks.length,
      queueIndex: index,
      clearLastError: true,
    );
    _liveHistoryTimer?.cancel();
    notifyListeners();
  }

  Future<void> playLocal({
    required String path,
    String? title,
    String? artist,
  }) async {
    final cleanPath = path.trim().replaceAll('"', '');
    if (cleanPath.isEmpty) {
      statusNotice = tr(
        'Nhập đường dẫn file nhạc (.mp3, .flac, .wav, .ogg)',
        'Enter a music file path (.mp3, .flac, .wav, .ogg)',
      );
      notifyListeners();
      return;
    }
    final fallbackTitle = cleanPath.split(RegExp(r'[/\\]')).last;
    final track = TrackItem(
      id: 'loc_${cleanPath.toLowerCase()}',
      title: (title?.trim().isNotEmpty ?? false)
          ? title!.trim()
          : fallbackTitle,
      artist: (artist?.trim().isNotEmpty ?? false)
          ? artist!.trim()
          : 'Local Audio',
      album: 'LOCAL',
      durationSecs: BigInt.zero,
      pathOrUrl: cleanPath,
      source: TrackSource.local,
    );
    localTracks = [track, ...localTracks.where((t) => t.id != track.id)];
    unawaited(_saveLocalMusicState());
    await playTrack(track, queue: localTracks);
  }

  Future<void> nextTrack() async {
    if (!rustReady) return;
    try {
      final seq = ++_playSeq;
      _resolvingTrack = false;
      isLiveStream = false;
      final next = await rust.audioNextTrack();
      if (seq != _playSeq) return;
      snapshot = next;
      _resetLyricsForTrackChange();
      await _syncDiscordRpc();
    } catch (e) {
      statusNotice = e.toString();
    }
    _syncPresenceActivity();
    _persistSettings();
    notifyListeners();
  }

  Future<void> prevTrack() async {
    if (!rustReady) return;
    try {
      final seq = ++_playSeq;
      _resolvingTrack = false;
      isLiveStream = false;
      final next = await rust.audioPrevTrack();
      if (seq != _playSeq) return;
      snapshot = next;
      _resetLyricsForTrackChange();
      await _syncDiscordRpc();
    } catch (e) {
      statusNotice = e.toString();
    }
    _syncPresenceActivity();
    _persistSettings();
    notifyListeners();
  }

  Future<void> seekTo(int positionSecs) async {
    final clamped = positionSecs < 0 ? 0 : positionSecs;
    if (rustReady) {
      snapshot = await rust.audioSeek(positionSecs: BigInt.from(clamped));
      unawaited(_syncDiscordRpc());
    } else {
      snapshot = _copySnapshot(positionSec: clamped.toDouble());
    }
    notifyListeners();
  }

  void seekRelative(int deltaSec) {
    final dur = snapshot.durationSec.toInt();
    if (!snapshot.hasTrack || dur <= 0) return;
    final next = (snapshot.positionSec + deltaSec).round().clamp(0, dur);
    seekTo(next);
  }

  Future<void> toggleFavorite(TrackItem track) async {
    if (!rustReady) {
      if (favoriteIds.contains(track.id)) {
        favoriteIds.remove(track.id);
        favorites = favorites.where((t) => t.id != track.id).toList();
      } else {
        favoriteIds.add(track.id);
        favorites = [track, ...favorites];
      }
      notifyListeners();
      return;
    }
    try {
      await rust.libraryToggleFavorite(track: track);
      await loadLibrary();
      _syncFavoritesSoon();
    } catch (e) {
      statusNotice = tr('Lỗi lưu Yêu thích: $e', "Couldn't save the like: $e");
      notifyListeners();
    }
  }

  Future<void> toggleCurrentTrackFavorite() async {
    if (!snapshot.hasTrack) return;
    final track = TrackItem(
      id: snapshot.trackId,
      title: snapshot.title,
      artist: snapshot.artist,
      album: snapshot.source.toUpperCase(),
      durationSecs: snapshot.durationSec,
      pathOrUrl: snapshot.path,
      coverArt: snapshot.coverArt,
      source: switch (snapshot.source) {
        'audius' => TrackSource.audius,
        'soundcloud' => TrackSource.soundCloud,
        'local' => TrackSource.local,
        'catalog' => TrackSource.catalog,
        _ => TrackSource.youTube,
      },
    );
    await toggleFavorite(track);
  }

  bool get isCurrentTrackFavorite =>
      snapshot.trackId.isNotEmpty && favoriteIds.contains(snapshot.trackId);

  Future<void> _saveLocalMusicState() => _store.write('local_music_state', {
    'folderPath': localFolderPath,
    'files': localTracks
        .where((t) => t.pathOrUrl.isNotEmpty)
        .take(200)
        .map((t) => t.pathOrUrl)
        .toList(),
  });

  Future<void> _restoreLocalMusicState() async {
    if (!rustReady) return;
    try {
      final decoded = _store.read('local_music_state');
      if (decoded is! Map) return;
      final savedFolder = (decoded['folderPath'] as String?)?.trim() ?? '';
      if (savedFolder.isNotEmpty && Directory(savedFolder).existsSync()) {
        localFolderPath = savedFolder;
        localTracks = _applySavedOrder(
          'local',
          await rust.libraryScanFolder(dirPath: savedFolder),
        );
      }
      final rawFiles = decoded['files'];
      if (rawFiles is List) {
        final seen = localTracks.map((t) => t.pathOrUrl.toLowerCase()).toSet();
        for (final item in rawFiles) {
          if (item is! String) continue;
          final clean = item.trim();
          if (clean.isEmpty || seen.contains(clean.toLowerCase())) continue;
          final f = File(clean);
          if (!f.existsSync()) continue;
          final stem = clean.split(RegExp(r'[/\\]')).last;
          final ext = stem.contains('.')
              ? stem.split('.').last.toUpperCase()
              : 'LOCAL';
          localTracks.add(
            TrackItem(
              id: 'loc_${clean.toLowerCase()}',
              title: stem.contains('.')
                  ? stem.substring(0, stem.lastIndexOf('.'))
                  : stem,
              artist: 'Local Audio',
              album: ext,
              durationSecs: BigInt.zero,
              pathOrUrl: clean,
              source: TrackSource.local,
            ),
          );
          seen.add(clean.toLowerCase());
        }
      }
    } catch (_) {}
  }

  Future<void> scanLocalFolder(String dirPath) async {
    final clean = dirPath.trim().replaceAll('"', '');
    if (clean.isEmpty) {
      statusNotice = tr(
        'Nhập đường dẫn thư mục chứa nhạc trên máy.',
        'Enter the folder that holds your music.',
      );
      notifyListeners();
      return;
    }
    localFolderPath = clean;
    if (!rustReady) {
      localTracks = [
        TrackItem(
          id: 'loc_demo_flac',
          title: 'Nightcall (Lossless Demo)',
          artist: 'Kavinsky',
          album: 'FLAC',
          durationSecs: BigInt.from(258),
          pathOrUrl: '$clean\\Kavinsky - Nightcall.flac',
          source: TrackSource.local,
          fileSizeBytes: BigInt.from(31457280),
        ),
      ];
      notifyListeners();
      return;
    }

    try {
      localTracks = _applySavedOrder(
        'local',
        await rust.libraryScanFolder(dirPath: clean),
      );
      unawaited(_saveLocalMusicState());
      statusNotice = tr(
        'Đã quét thấy ${localTracks.length} bài nhạc local.',
        'Found ${localTracks.length} local songs.',
      );
    } catch (e) {
      statusNotice = tr('Lỗi quét thư mục: $e', "Couldn't scan the folder: $e");
    }
    notifyListeners();
  }

  Future<void> togglePause() async {
    if (isLiveStream && snapshot.hasTrack) {
      snapshot = _copySnapshot(isPlaying: !snapshot.isPlaying);
      _syncPresenceActivity();
      _persistSettings();
      notifyListeners();
      return;
    }
    if (rustReady) {
      // Optimistically flip play/pause state so the UI responds immediately
      // without waiting for FFI + Discord IPC round-trips.
      if (snapshot.hasTrack) {
        snapshot = _copySnapshot(isPlaying: !snapshot.isPlaying);
        _syncPresenceActivity();
        notifyListeners();
      }
      snapshot = await rust.audioTogglePause();
      unawaited(_syncDiscordRpc());
    } else if (snapshot.hasTrack) {
      snapshot = _copySnapshot(isPlaying: !snapshot.isPlaying);
    }
    _syncPresenceActivity();
    _persistSettings();
    notifyListeners();
  }

  Future<void> stopPlayback() async {
    _playSeq++;
    _resolvingTrack = false;
    playerBarOpen = false;
    isLiveStream = false;
    snapshot = _copySnapshot(
      isPlaying: false,
      hasTrack: false,
      trackId: '',
      title: '',
      artist: '',
      source: '',
      path: '',
      positionSec: 0,
      durationSec: BigInt.zero,
    );
    _syncPresenceActivity();
    notifyListeners();
    if (rustReady) {
      snapshot = await rust.audioStop();
      if (discordRpcEnabled) {
        unawaited(rust.discordClearPresence().catchError((_) {}));
      }
    }
    _syncPresenceActivity();
    _persistSettings();
    notifyListeners();
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    if (isLiveStream) {
      snapshot = _copySnapshot(volume: clamped);
      if (rustReady) {
        unawaited(rust.audioSetVolume(volume: clamped));
      }
      notifyListeners();
      return;
    }
    if (rustReady) {
      snapshot = await rust.audioSetVolume(volume: clamped);
    } else {
      snapshot = _copySnapshot(volume: clamped);
    }
    notifyListeners();
  }

  Future<void> resetEq() async {
    if (rustReady) {
      snapshot = await rust.audioResetEq();
    } else {
      snapshot = _copySnapshot(
        vocalCut: false,
        preampDb: 0,
        spatial3D: false,
        eqBands: Float32List(10),
        bassDb: 0,
        midDb: 0,
        trebleDb: 0,
      );
    }
    _persistSettings();
    notifyListeners();
  }

  /// [save] là false khi đang kéo thanh, để không ghi file liên tục.
  Future<void> setPreampAnd3d({
    double? preampDb,
    bool? spatial3d,
    bool save = true,
  }) async {
    final preamp = (preampDb ?? snapshot.preampDb).clamp(-12.0, 12.0);
    final spatial = spatial3d ?? snapshot.spatial3D;
    snapshot = rustReady
        ? await rust.audioSetPreampAnd3D(preampDb: preamp, spatial3D: spatial)
        : _copySnapshot(preampDb: preamp, spatial3D: spatial);
    if (save) _persistSettings();
    notifyListeners();
  }

  /// [settled] là false khi còn đang kéo thanh, để không báo Discord liên tục.
  Future<void> setPlaybackSpeed(double speed, {bool settled = true}) async {
    snapshot = rustReady
        ? await rust.audioSetSpeed(speed: speed)
        : _copySnapshot(speed: speed);
    if (settled) unawaited(_syncDiscordRpc());
    notifyListeners();
  }

  Future<void> loadEqPresets() async {
    if (rustReady) {
      try {
        eqPresets = await rust.getEqPresets();
        notifyListeners();
        return;
      } catch (_) {}
    }
    eqPresets = [
      EqPresetDto(id: 'flat', label: 'Flat', gains: Float32List(10)),
      EqPresetDto(
        id: 'bass_boost',
        label: 'Bass Boost',
        gains: Float32List.fromList([6, 5, 3, 1, 0, 0, 0, 1, 1, 0]),
      ),
      EqPresetDto(
        id: 'vocal',
        label: 'Vocal',
        gains: Float32List.fromList([-2, -1, 0, 2, 4, 4, 3, 1, 0, -1]),
      ),
      EqPresetDto(
        id: 'acoustic',
        label: 'Acoustic',
        gains: Float32List.fromList([3, 2, 1, 1, 2, 1, 2, 3, 2, 1]),
      ),
      EqPresetDto(
        id: 'electronic',
        label: 'Electronic',
        gains: Float32List.fromList([5, 4, 1, -1, 0, 2, 3, 4, 4, 3]),
      ),
      EqPresetDto(
        id: 'studio',
        label: 'Studio',
        gains: Float32List.fromList([1, 1, 0, 0, 1, 1, 2, 2, 1, 1]),
      ),
      EqPresetDto(
        id: 'rock',
        label: 'Rock',
        gains: Float32List.fromList([4, 3, 1, -1, -1, 1, 3, 4, 4, 3]),
      ),
      EqPresetDto(
        id: 'late_night',
        label: 'Late Night',
        gains: Float32List.fromList([3, 2, 0, 0, -1, -1, 0, 1, 2, 1]),
      ),
    ];
    notifyListeners();
  }

  /// [save] là false khi đang kéo thanh, để không ghi file liên tục.
  Future<void> setEq10Bands({
    required bool enabled,
    required List<double> gains,
    required bool vocalCut,
    bool save = true,
  }) async {
    final normalized = List<double>.generate(
      10,
      (i) => i < gains.length ? gains[i].clamp(-12.0, 12.0) : 0.0,
    );
    if (rustReady) {
      snapshot = await rust.audioSetEq10Bands(
        enabled: enabled,
        gains: normalized,
        vocalCut: vocalCut,
      );
    } else {
      final bass = (normalized[0] + normalized[1] + normalized[2]) / 3.0;
      final mid =
          (normalized[3] + normalized[4] + normalized[5] + normalized[6]) / 4.0;
      final treble = (normalized[7] + normalized[8] + normalized[9]) / 3.0;
      snapshot = _copySnapshot(
        eqEnabled: enabled,
        vocalCut: vocalCut,
        eqBands: Float32List.fromList(normalized),
        bassDb: bass,
        midDb: mid,
        trebleDb: treble,
      );
    }
    if (save) _persistSettings();
    notifyListeners();
  }

  /// Bản gốc của các bài đang được thay bằng bản không lời, theo link bản thay.
  final Map<String, TrackItem> _instrumentalOriginals = {};
  bool _vocalsRemoved = false;
  bool findingInstrumental = false;

  bool get playingInstrumental =>
      snapshot.hasTrack && _originalOfCurrent() != null;

  /// Bài có lời, khi đang phát bản không lời.
  TrackItem? _originalOfCurrent() => _originalAt(snapshot.path);

  TrackItem? _originalAt(String path) =>
      _instrumentalOriginals[path] ?? _offlineInstrumentals.at(path)?.original;

  /// Bài có lời của [track] nếu nó đang là bản không lời, không thì chính nó.
  TrackItem originalOf(TrackItem track) =>
      _originalAt(track.pathOrUrl) ?? track;

  TrackItem? _queuedCurrentTrack() =>
      queue.where((t) => t.id == snapshot.trackId).firstOrNull;

  bool get vocalsRemoved => playingInstrumental || snapshot.vocalCut;

  /// Tách giọng ngay trên bài đang phát, đồng thời tìm bản không lời có sẵn để
  /// thay vào. Không có bản nào khớp thì giữ nguyên cách tách giọng.
  Future<void> setVocalsRemoved(bool removed) async {
    _vocalsRemoved = removed;
    if (removed) {
      if (!playingInstrumental) await _setVocalCut(true);
      await _switchToInstrumental();
      return;
    }
    await _setVocalCut(false);
    final original = _originalOfCurrent();
    final instrumental = _queuedCurrentTrack();
    if (original == null || instrumental == null) return;
    if (await _swapCurrentTrack(original)) return;
    // Không phát được bản gốc, thường là do mất mạng: thử file đã tải trong
    // máy, không có thì hát tiếp với bản không lời.
    if (snapshot.trackId != original.id) return;
    final local = _downloadedCopyOf(original);
    if (local != null && await _swapCurrentTrack(local)) return;
    if (snapshot.trackId != original.id) return;
    _vocalsRemoved = true;
    await _swapCurrentTrack(instrumental);
    statusNotice = tr(
      'Chưa mở được bản có lời.',
      "Couldn't open the version with vocals.",
    );
    notifyListeners();
  }

  TrackItem? _downloadedCopyOf(TrackItem original) {
    final url = downloadedSourceUrls[original.id];
    if (url == null) return null;
    final copy = localTracks
        .where((t) => downloadedSourceUrls[t.id] == url)
        .where((t) => File(t.pathOrUrl).existsSync())
        .firstOrNull;
    return copy == null
        ? null
        : _withSource(original, copy.pathOrUrl, copy.durationSecs);
  }

  /// Vẫn là bài đó trong hàng chờ, nhưng phát từ file trong máy.
  static TrackItem _withSource(TrackItem track, String path, BigInt duration) =>
      TrackItem(
        id: track.id,
        title: track.title,
        artist: track.artist,
        album: track.album,
        durationSecs: duration,
        pathOrUrl: path,
        coverArt: track.coverArt,
        source: TrackSource.local,
      );

  Future<void> _setVocalCut(bool on) => setEq10Bands(
    enabled: snapshot.eqEnabled,
    gains: snapshot.eqBands.map((v) => v.toDouble()).toList(),
    vocalCut: on,
  );

  Future<void> _switchToInstrumental() async {
    final index = snapshot.queueIndex;
    if (!rustReady || isLiveStream || index < 0 || index >= queue.length) {
      return;
    }
    if (playingInstrumental) return;
    final original = queue[index];
    if (original.id != snapshot.trackId) return;
    final duration = snapshot.durationSec;
    final saved = savedInstrumental(original, durationSecs: duration);
    if (saved != null) {
      final offline = _withSource(
        original,
        saved.path,
        saved.original.durationSecs,
      );
      _instrumentalOriginals[offline.pathOrUrl] = original;
      if (await _swapCurrentTrack(offline)) {
        await _setVocalCut(false);
        return;
      }
      // File hỏng thì tìm bản khác trên mạng.
      if (snapshot.trackId != original.id) return;
    }
    findingInstrumental = true;
    notifyListeners();
    TrackItem? found;
    try {
      final match = await rust.findInstrumental(
        title: original.title,
        artist: original.artist,
        durationSecs: duration,
      );
      if (match != null) {
        found = TrackItem(
          id: original.id,
          title: original.title,
          artist: original.artist,
          album: original.album,
          durationSecs: match.durationSecs,
          pathOrUrl: searchResultToTrackItem(match).pathOrUrl,
          coverArt: original.coverArt,
          source: TrackSource.youTube,
        );
      }
    } catch (_) {
      // Không tìm được thì vẫn đang tách giọng trên bản gốc.
    }
    findingInstrumental = false;
    final stillWanted = _vocalsRemoved && snapshot.trackId == original.id;
    if (found == null || !stillWanted) {
      notifyListeners();
      return;
    }
    _instrumentalOriginals[found.pathOrUrl] = original;
    if (await _swapCurrentTrack(found)) {
      await _setVocalCut(false);
    } else if (snapshot.trackId == original.id) {
      await _swapCurrentTrack(original);
    }
  }

  /// Đổi nguồn phát của bài hiện tại mà vẫn giữ vị trí đang nghe.
  Future<bool> _swapCurrentTrack(TrackItem replacement) async {
    final index = queue.indexWhere((t) => t.id == snapshot.trackId);
    if (index < 0) return false;
    final seq = ++_playSeq;
    final position = snapshot.positionSec;
    final wasPlaying = snapshot.isPlaying;
    final tracks = [...queue]..[index] = replacement;
    try {
      final next = await rust.audioSetQueueAndPlay(
        tracks: tracks,
        startIndex: index,
      );
      if (seq != _playSeq) return false;
      queue = tracks;
      snapshot = next;
      if (next.lastError?.trim().isNotEmpty ?? false) return false;
      snapshot = await rust.audioSeek(positionSecs: BigInt.from(position));
      if (!wasPlaying) snapshot = await rust.audioTogglePause();
      return true;
    } catch (_) {
      return false;
    } finally {
      _syncPresenceActivity();
      notifyListeners();
    }
  }

  Future<void> applyEqPreset(EqPresetDto preset) async {
    await setEq10Bands(
      enabled: true,
      gains: preset.gains.map((v) => v.toDouble()).toList(),
      vocalCut: snapshot.vocalCut,
    );
  }

  Future<void> loadQueue() async {
    if (rustReady) {
      try {
        queue = await rust.audioGetQueue();
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= queue.length) return;
    if (rustReady) {
      snapshot = await rust.audioRemoveFromQueue(index: index);
      queue = await rust.audioGetQueue();
    } else {
      final updated = List<TrackItem>.from(queue)..removeAt(index);
      queue = updated;
      snapshot = _copySnapshot(
        queueLen: updated.length,
        queueIndex: updated.isEmpty
            ? 0
            : snapshot.queueIndex.clamp(0, updated.length - 1),
      );
    }
    notifyListeners();
  }

  bool queueMixEnabled = false;
  bool queueMixBusy = false;
  final Set<String> mixedQueueTrackIds = {};

  bool isMixedQueueTrack(TrackItem track) =>
      mixedQueueTrackIds.contains(track.id);

  /// Tìm các bài hát mainstream cùng gu âm nhạc / thể loại dựa trên lịch sử
  /// nghe thật của người dùng kết hợp Smart DJ & bài tương tự.
  Future<List<TrackItem>> _fetchTasteMainstreamPicks({
    required bool preferFresh,
    int limit = 10,
  }) async {
    if (similarTracks.isEmpty && smartDjTracks.isEmpty) {
      await loadSmartDjForCurrentTrack();
    }
    final existingIds = {for (final t in queue) t.id};
    final existingKeys = {
      for (final t in queue)
        '${t.title.trim().toLowerCase()}|${t.artist.trim().toLowerCase()}',
    };
    final historyKeys = preferFresh
        ? {
            for (final t in history.take(40))
              '${t.title.trim().toLowerCase()}|${t.artist.trim().toLowerCase()}',
          }
        : const <String>{};

    final candidates = <TrackItem>[
      ...similarTracks,
      ...smartDjTracks,
    ];
    final lang = smartDjLanguage;

    // Truy vấn thêm bài mainstream cùng gu từ nghệ sĩ / thể loại user hay nghe.
    if (rustReady) {
      final seedArtist =
          realArtistHistory.isNotEmpty
              ? realArtistHistory.first.artist.trim()
              : snapshot.artist.trim();
      final queries = <String>[
        if (lang != 'auto') ..._smartDjLanguageQueries(lang, seedArtist: seedArtist),
      ];
      for (final q in queries.take(2)) {
        try {
          final found = await rust.searchTracks(
            query: q,
            sourceFilter: 'youtube',
          );
          for (final item in found.take(8)) {
            candidates.add(searchResultToTrackItem(item));
          }
        } catch (_) {}
      }
    }

    final picks = <TrackItem>[];
    for (final r in candidates) {
      if (!matchesSmartDjLanguage(r, lang)) continue;
      final key =
          '${r.title.trim().toLowerCase()}|${r.artist.trim().toLowerCase()}';
      if (existingIds.contains(r.id) || existingKeys.contains(key)) continue;
      if (preferFresh && historyKeys.contains(key)) continue;
      existingIds.add(r.id);
      existingKeys.add(key);
      picks.add(r);
      if (picks.length >= limit) break;
    }
    return picks;
  }

  /// Bật/tắt chế độ Mix: xen kẽ bài trong danh sách phát hiện tại với
  /// các bài hát mainstream cùng gu đề xuất từ Spytify Smart DJ.
  Future<void> toggleQueueMix() async {
    if (queueMixBusy) return;
    queueMixBusy = true;
    notifyListeners();
    try {
      final curIdx =
          snapshot.hasTrack &&
              snapshot.queueIndex >= 0 &&
              snapshot.queueIndex < queue.length
          ? snapshot.queueIndex
          : -1;

      if (queueMixEnabled) {
        // Tắt Mix: gỡ các bài do Mix chèn vào phía sau bài đang phát.
        if (rustReady) {
          for (var i = queue.length - 1; i > curIdx; i--) {
            if (mixedQueueTrackIds.contains(queue[i].id)) {
              try {
                snapshot = await rust.audioRemoveFromQueue(index: i);
              } catch (_) {}
            }
          }
          try {
            queue = await rust.audioGetQueue();
          } catch (_) {}
        } else {
          final kept = <TrackItem>[];
          for (var i = 0; i < queue.length; i++) {
            if (i <= curIdx || !mixedQueueTrackIds.contains(queue[i].id)) {
              kept.add(queue[i]);
            }
          }
          queue = kept;
          snapshot = _copySnapshot(queueLen: kept.length);
        }
        mixedQueueTrackIds.clear();
        queueMixEnabled = false;
        statusNotice = tr(
          'Đã tắt Mix đề xuất trong hàng chờ.',
          'Queue Mix turned off.',
        );
        return;
      }

      // Bật Mix: lấy bài mainstream cùng gu âm nhạc người dùng.
      final recs = await _fetchTasteMainstreamPicks(
        preferFresh: false,
        limit: 10,
      );
      if (recs.isEmpty) {
        statusNotice = tr(
          'Chưa có bài đề xuất mới để Mix.',
          'No fresh recommendations available to Mix.',
        );
        return;
      }

      final upcoming = curIdx >= 0
          ? queue.sublist(curIdx + 1)
          : List<TrackItem>.from(queue);
      final interleaved = <TrackItem>[];
      mixedQueueTrackIds.clear();

      if (upcoming.isEmpty) {
        for (final r in recs.take(6)) {
          interleaved.add(r);
          mixedQueueTrackIds.add(r.id);
        }
      } else {
        var rIdx = 0;
        for (final item in upcoming) {
          interleaved.add(item);
          if (rIdx < recs.length) {
            final rec = recs[rIdx++];
            interleaved.add(rec);
            mixedQueueTrackIds.add(rec.id);
          }
        }
      }

      if (rustReady) {
        for (var i = queue.length - 1; i > curIdx; i--) {
          try {
            snapshot = await rust.audioRemoveFromQueue(index: i);
          } catch (_) {}
        }
        for (final t in interleaved) {
          try {
            snapshot = await rust.audioAppendToQueue(track: t);
          } catch (_) {}
        }
        try {
          queue = await rust.audioGetQueue();
        } catch (_) {}
      } else {
        final head = curIdx >= 0 ? queue.sublist(0, curIdx + 1) : <TrackItem>[];
        queue = [...head, ...interleaved];
        snapshot = _copySnapshot(queueLen: queue.length);
      }

      queueMixEnabled = true;
      statusNotice = tr(
        'Đã bật Mix xen kẽ ${mixedQueueTrackIds.length} bài đề xuất Spytify.',
        'Queue Mix enabled with ${mixedQueueTrackIds.length} Spytify picks.',
      );
    } finally {
      queueMixBusy = false;
      notifyListeners();
    }
  }

  /// Chế độ phát của hàng chờ: `'normal'` (Tuần tự), `'fresh'` (Trộn mới), `'mix'` (Xen kẽ đề xuất).
  String get queuePlayMode {
    if (queueMixEnabled) return 'mix';
    if (snapshot.shuffle) return 'fresh';
    return 'normal';
  }

  /// Đổi thẳng sang một chế độ của [queuePlayMode].
  Future<void> setQueuePlayMode(String target) async {
    if (queueMixBusy || target == queuePlayMode) return;
    if (queueMixEnabled) await toggleQueueMix();
    if (target == 'fresh') return _startFreshQueue();
    if (snapshot.shuffle) await toggleShuffle();
    if (target == 'mix') return toggleQueueMix();
    statusNotice = tr(
      'Chế độ Tuần tự: phát theo đúng danh sách.',
      'In-order mode: playing your queue as listed.',
    );
    notifyListeners();
  }

  Future<void> _startFreshQueue() async {
    queueMixBusy = true;
    notifyListeners();
    try {
      if (!snapshot.shuffle) await toggleShuffle();
      // Fresh: bổ sung thêm vài bài mainstream mới cùng gu chưa nghe gần đây.
      final freshPicks = await _fetchTasteMainstreamPicks(
        preferFresh: true,
        limit: 5,
      );
      for (final t in freshPicks) {
        mixedQueueTrackIds.add(t.id);
        if (rustReady) {
          try {
            snapshot = await rust.audioAppendToQueue(track: t);
          } catch (_) {}
        } else {
          queue = [...queue, t];
        }
      }
      if (rustReady && freshPicks.isNotEmpty) {
        try {
          queue = await rust.audioGetQueue();
        } catch (_) {}
      }
      statusNotice = freshPicks.isNotEmpty
          ? tr(
              'Chế độ Fresh: đã trộn thêm ${freshPicks.length} bài mainstream mới cùng gu.',
              'Fresh mode: blended ${freshPicks.length} new mainstream picks for your taste.',
            )
          : tr('Chế độ Fresh: trộn bài mới.', 'Fresh mode: shuffled.');
    } finally {
      queueMixBusy = false;
      notifyListeners();
    }
  }

  Future<void> clearUpcomingQueue() async {
    if (queue.isEmpty) return;
    final keepIdx =
        snapshot.hasTrack &&
            snapshot.queueIndex >= 0 &&
            snapshot.queueIndex < queue.length
        ? snapshot.queueIndex
        : -1;
    if (rustReady) {
      for (var i = queue.length - 1; i >= 0; i--) {
        if (i == keepIdx) continue;
        try {
          snapshot = await rust.audioRemoveFromQueue(index: i);
        } catch (_) {}
      }
      try {
        queue = await rust.audioGetQueue();
      } catch (_) {}
    } else {
      final updated = keepIdx >= 0 ? [queue[keepIdx]] : <TrackItem>[];
      queue = updated;
      snapshot = _copySnapshot(queueLen: updated.length, queueIndex: 0);
    }
    notifyListeners();
  }

  Future<void> enqueueTrack(TrackItem track) async {
    if (queue.any((t) => t.id == track.id)) {
      statusNotice = tr(
        'Bài hát đã có trong danh sách.',
        'This song is already in the queue.',
      );
      notifyListeners();
      return;
    }
    var appended = false;
    if (rustReady) {
      try {
        snapshot = await rust.audioAppendToQueue(track: track);
        queue = await rust.audioGetQueue();
        appended = queue.any((t) => t.id == track.id);
      } catch (e) {
        statusNotice = tr(
          'Lỗi thêm vào hàng đợi: $e',
          "Couldn't add to the queue: $e",
        );
      }
    }
    if (!appended) {
      queue = [...queue, track];
      snapshot = _copySnapshot(queueLen: queue.length);
    }
    statusNotice = tr(
      'Đã thêm "${track.title}" vào cuối danh sách.',
      'Added "${track.title}" to the end of the queue.',
    );
    notifyListeners();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= queue.length) return;
    final target = newIndex.clamp(0, queue.length - 1);
    if (target == oldIndex) return;
    var moved = false;
    if (rustReady) {
      try {
        snapshot = await rust.audioMoveQueueItem(
          fromIndex: oldIndex,
          toIndex: target,
        );
        queue = await rust.audioGetQueue();
        moved = true;
      } catch (e) {
        statusNotice = tr(
          'Lỗi sắp xếp hàng đợi: $e',
          "Couldn't reorder the queue: $e",
        );
      }
    }
    if (!moved) {
      final updated = List<TrackItem>.from(queue);
      final item = updated.removeAt(oldIndex);
      updated.insert(target, item);
      queue = updated;
      final activeIndex = updated.indexWhere((t) => t.id == snapshot.trackId);
      snapshot = _copySnapshot(
        queueLen: updated.length,
        queueIndex: activeIndex < 0 ? snapshot.queueIndex : activeIndex,
      );
    }
    notifyListeners();
  }

  /// Vị trí trong [queue] của các bài sẽ phát sau bài hiện tại, theo chế độ lặp.
  /// Rỗng khi hết hàng chờ, hoặc khi phát ngẫu nhiên vì lúc đó app chỉ chọn bài
  /// kế khi bài này hết.
  List<int> upcomingQueueIndexes([int count = 3]) {
    final at = snapshot.queueIndex;
    if (!snapshot.hasTrack || at < 0 || at >= queue.length) return const [];
    if (snapshot.repeatMode == 'one') return [at];
    if (snapshot.shuffle && queue.length > 1) return const [];
    return [
      for (var i = at + 1; i < queue.length && i <= at + count; i++) i,
      if (snapshot.repeatMode == 'all')
        for (var i = 0; i < at && i < count - (queue.length - 1 - at); i++) i,
    ];
  }

  Future<void> playQueueIndex(int index) async {
    if (index < 0 || index >= queue.length) return;
    await playTrack(queue[index], queue: queue);
  }

  Future<void> cycleRepeatMode() async {
    if (rustReady) {
      snapshot = await rust.audioCycleRepeatMode();
    } else {
      final next = switch (snapshot.repeatMode) {
        'all' => 'one',
        'one' => 'off',
        _ => 'all',
      };
      snapshot = _copySnapshot(repeatMode: next);
    }
    notifyListeners();
  }

  Future<void> toggleShuffle() async {
    if (rustReady) {
      snapshot = await rust.audioToggleShuffle();
    } else {
      snapshot = _copySnapshot(shuffle: !snapshot.shuffle);
    }
    notifyListeners();
  }

  void setSleepDurationMinutes(int minutes) {
    if (minutes <= 0) {
      cancelSleepTimer();
      return;
    }
    final clamped = minutes.clamp(1, 1440);
    _setSleep(SleepTimerMode.duration, minutes: clamped);
  }

  void _setSleep(SleepTimerMode mode, {int minutes = 0}) {
    sleepMode = mode;
    sleepEndsAt = mode == SleepTimerMode.duration
        ? DateTime.now().add(Duration(minutes: minutes))
        : null;
    if (rustReady) {
      unawaited(
        rust.playbackSetSleep(
          mode: switch (mode) {
            SleepTimerMode.off => SleepModeDto.off,
            SleepTimerMode.duration => SleepModeDto.duration,
            SleepTimerMode.endOfTrack => SleepModeDto.endOfTrack,
            SleepTimerMode.endOfAlbum => SleepModeDto.endOfAlbum,
          },
          minutes: minutes,
        ),
      );
    }
    notifyListeners();
  }

  void setSleepCustom(int hours, int minutes) {
    final total = hours * 60 + minutes;
    if (total <= 0) {
      cancelSleepTimer();
      return;
    }
    setSleepDurationMinutes(total);
  }

  void setSleepMode(SleepTimerMode mode) => _setSleep(mode);

  void cancelSleepTimer() => _setSleep(SleepTimerMode.off);

  /// Đổi lần lượt: tắt, 15, 30, 60 phút, hết bài đang phát, rồi lại tắt.
  void cycleSleepTimer() {
    final left = sleepEndsAt?.difference(DateTime.now()) ?? Duration.zero;
    switch (sleepMode) {
      case SleepTimerMode.off:
        setSleepDurationMinutes(15);
      case SleepTimerMode.duration when left <= const Duration(minutes: 15):
        setSleepDurationMinutes(30);
      case SleepTimerMode.duration when left <= const Duration(minutes: 30):
        setSleepDurationMinutes(60);
      case SleepTimerMode.duration:
        _setSleep(SleepTimerMode.endOfTrack);
      case SleepTimerMode.endOfTrack || SleepTimerMode.endOfAlbum:
        cancelSleepTimer();
    }
  }

  Future<void> loadRecap() async {
    if (!rustReady) return;
    try {
      recap = await rust.getSpytifyRecap(
        utcOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
      );
      notifyListeners();
    } catch (_) {}
  }

  // --- Chặng 4: Albums, Playlist Import, Offline Download & Updater ---
  String albumDescription(String albumId) {
    for (final album in albums) {
      if (album.id == albumId && album.description.isNotEmpty) {
        return album.description;
      }
    }
    return tr(
      'Bộ sưu tập bài hát bạn đã tạo trên Spytify.',
      'Songs you collected on Spytify.',
    );
  }

  Future<void> loadAlbums() async {
    if (!rustReady) {
      notifyListeners();
      return;
    }
    unawaited(vesper.loadPins());
    // Lượt đọc cũ về sau khi đã đổi tài khoản thì bỏ đi.
    final load = ++_albumLoads;
    try {
      final loaded = await rust.libraryAlbumList();
      if (load != _albumLoads) return;
      albums = loaded;
      // Lần đồng bộ có thể vừa bỏ album đang mở.
      if (!albums.any((a) => a.id == selectedAlbumId)) {
        selectedAlbumId = null;
        selectedAlbumTracks = [];
      }
      if (selectedAlbumId case final id?) {
        final tracks = await rust.libraryAlbumGetTracks(albumId: id);
        if (load != _albumLoads) return;
        if (selectedAlbumId == id) {
          selectedAlbumTracks = _applySavedOrder('album::$id', tracks);
        }
      }
      notifyListeners();
    } catch (_) {}
  }

  /// Hiện album và bài yêu thích của tài khoản vừa đăng nhập, hoặc của khách khi
  Timer? _favoritesSyncTimer;
  DateTime? _lastFavoritesResumeSyncAt;

  Future<void> _syncFavoritesQuietly() async {
    _favoritesSyncTimer?.cancel();
    if (!rustReady || !authSession.authenticated) return;
    final userId = authSession.userId;
    try {
      await rust.librarySyncCloud();
      if (_disposed ||
          !authSession.authenticated ||
          authSession.userId != userId) {
        return;
      }
      await loadLibrary();
    } catch (_) {}
  }

  void _syncFavoritesSoon() {
    if (!rustReady || !authSession.authenticated) return;
    _favoritesSyncTimer?.cancel();
    _favoritesSyncTimer = Timer(
      const Duration(milliseconds: 600),
      _syncFavoritesQuietly,
    );
  }

  /// vừa đăng xuất.
  void _switchLibraryAccount() {
    _albumSyncTimer?.cancel();
    _favoritesSyncTimer?.cancel();
    _albumSyncFailures = 0;
    albumSyncFailed = false;
    albumsSyncing = false;
    _albumsFetched = false;
    if (!rustReady) return;
    favorites = [];
    favoriteIds = {};
    spyFriendsLoaded = false;
    spyFriendsLoading = false;
    dmMessagesCacheByUserId.clear();
    albums = [];
    selectedAlbumId = null;
    selectedAlbumTracks = [];
    unawaited(loadLibrary());
    unawaited(loadAlbums());
    unawaited(syncAlbums());
    if (authSession.authenticated) {
      unawaited(_syncFavoritesQuietly());
    }
  }

  /// Lấy album của tài khoản về và gửi thay đổi trên máy lên. Lỗi mạng thì tự
  /// thử lại, thưa dần tới 5 phút một lần.
  Future<void> syncAlbums() async {
    _albumSyncTimer?.cancel();
    if (!rustReady || !authSession.authenticated) return;
    final userId = authSession.userId;
    bool stale() =>
        _disposed || !authSession.authenticated || authSession.userId != userId;
    albumsSyncing = !_albumsFetched || albumSyncFailed;
    notifyListeners();
    var ok = true;
    try {
      await rust.librarySyncAlbums();
    } catch (_) {
      ok = false;
    }
    if (stale()) return;
    albumsSyncing = false;
    albumSyncFailed = !ok;
    _albumsFetched = _albumsFetched || ok;
    _albumSyncFailures = ok ? 0 : _albumSyncFailures + 1;
    if (!ok && !(_albumSyncTimer?.isActive ?? false)) {
      final seconds = math.min(300, 15 << math.min(_albumSyncFailures, 5));
      _albumSyncTimer = Timer(Duration(seconds: seconds), syncAlbums);
    }
    notifyListeners();
    await loadAlbums();
  }

  /// Đồng bộ sau khi ngừng sửa album vài giây.
  void _syncAlbumsSoon() {
    if (!rustReady || !authSession.authenticated) return;
    _albumSyncTimer?.cancel();
    _albumSyncTimer = Timer(const Duration(seconds: 4), syncAlbums);
  }

  Future<void> updateAlbumDetails(
    String albumId, {
    required String name,
    String? description,
    String? coverPath,
    bool updateCover = false,
  }) async {
    final cleanName = name.trim();
    final cleanDesc = description?.trim() ?? '';
    if (rustReady) {
      try {
        final updated = await rust.libraryAlbumUpdate(
          albumId: albumId,
          name: cleanName,
          description: cleanDesc,
        );
        albums = albums.map((a) => a.id == albumId ? updated : a).toList();
      } catch (e) {
        statusNotice = tr(
          'Không cập nhật được album: $e',
          "Couldn't update the album: $e",
        );
        notifyListeners();
        return;
      }
    } else {
      albums = albums.map((a) {
        if (a.id != albumId) return a;
        return AlbumSummary(
          id: a.id,
          name: cleanName.isNotEmpty ? cleanName : a.name,
          description: cleanDesc,
          coverArt: a.coverArt,
          trackCount: a.trackCount,
          createdAt: a.createdAt,
        );
      }).toList();
    }
    if (updateCover) await setAlbumCover(albumId, coverPath);
    _syncAlbumsSoon();

    statusNotice = tr('Đã cập nhật thông tin album.', 'Album details updated.');
    notifyListeners();
  }

  Future<void> createAlbum(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    if (!rustReady) {
      final id = 'alb_${DateTime.now().millisecondsSinceEpoch}';
      albums = [
        AlbumSummary(
          id: id,
          name: clean,
          description: '',
          trackCount: 0,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
        ...albums,
      ];
      _mockAlbumTracks[id] = [];
      selectedAlbumId = id;
      selectedAlbumTracks = [];
      notifyListeners();
      return;
    }
    try {
      final created = await rust.libraryAlbumCreate(name: clean);
      selectedAlbumId = created.id;
      _syncAlbumsSoon();
      await loadAlbums();
    } catch (e) {
      statusNotice = tr('Lỗi tạo Album: $e', "Couldn't create the album: $e");
      notifyListeners();
    }
  }

  Future<void> deleteAlbum(String albumId) async {
    if (!rustReady) {
      albums = albums.where((a) => a.id != albumId).toList();
      _mockAlbumTracks.remove(albumId);
      if (selectedAlbumId == albumId) {
        selectedAlbumId = null;
        selectedAlbumTracks = [];
      }
      notifyListeners();
      return;
    }
    try {
      await rust.libraryAlbumDelete(albumId: albumId);
      _syncAlbumsSoon();
      if (selectedAlbumId == albumId) {
        selectedAlbumId = null;
        selectedAlbumTracks = [];
      }
      await loadAlbums();
    } catch (e) {
      statusNotice = tr('Lỗi xóa Album: $e', "Couldn't delete the album: $e");
      notifyListeners();
    }
  }

  Future<void> setAlbumCover(String albumId, String? coverPath) async {
    if (!rustReady) {
      albums = albums
          .map(
            (a) => a.id == albumId
                ? AlbumSummary(
                    id: a.id,
                    name: a.name,
                    description: a.description,
                    coverArt: coverPath,
                    trackCount: a.trackCount,
                    createdAt: a.createdAt,
                  )
                : a,
          )
          .toList();
      notifyListeners();
      return;
    }
    try {
      String? resolvedCover = coverPath?.trim();
      if (resolvedCover != null && resolvedCover.isEmpty) {
        resolvedCover = null;
      }
      if (resolvedCover != null &&
          authSession.authenticated &&
          !resolvedCover.startsWith('http://') &&
          !resolvedCover.startsWith('https://') &&
          !resolvedCover.startsWith('data:image/')) {
        final cdnUrl = await uploadImageToR2(
          folder: 'covers',
          scope: albumId,
          filePath: resolvedCover,
        );
        if (cdnUrl != null && cdnUrl.trim().isNotEmpty) {
          resolvedCover = cdnUrl.trim();
        }
      }
      final updated = await rust.libraryAlbumSetCover(
        albumId: albumId,
        coverArt: resolvedCover,
      );
      albums = albums.map((a) => a.id == updated.id ? updated : a).toList();
      _syncAlbumsSoon();
      statusNotice = tr('Đã cập nhật ảnh bìa album.', 'Album cover updated.');
    } catch (e) {
      statusNotice = tr(
        'Không cập nhật được ảnh bìa album: $e',
        "Couldn't update the album cover: $e",
      );
    }
    notifyListeners();
  }

  Future<void> openAlbum(String albumId) async {
    selectedAlbumId = albumId;
    if (!rustReady) {
      selectedAlbumTracks = List<TrackItem>.from(
        _mockAlbumTracks[albumId] ?? [],
      );
      notifyListeners();
      return;
    }
    try {
      selectedAlbumTracks = _applySavedOrder(
        'album::$albumId',
        await rust.libraryAlbumGetTracks(albumId: albumId),
      );
    } catch (e) {
      statusNotice = tr(
        'Không mở được Album: $e',
        "Couldn't open the album: $e",
      );
    }
    notifyListeners();
  }

  Future<void> addTrackToAlbum(String albumId, TrackItem track) async {
    if (!rustReady) {
      final list = _mockAlbumTracks.putIfAbsent(albumId, () => []);
      final key = _historyDedupeKey(track);
      if (!list.any(
        (t) =>
            t.id == track.id ||
            (t.source == track.source && _historyDedupeKey(t) == key),
      )) {
        list.add(track);
      }
      albums = albums
          .map(
            (a) => a.id == albumId
                ? AlbumSummary(
                    id: a.id,
                    name: a.name,
                    description: a.description,
                    coverArt: a.coverArt ?? track.coverArt,
                    trackCount: list.length,
                    createdAt: a.createdAt,
                  )
                : a,
          )
          .toList();
      if (selectedAlbumId == albumId) {
        selectedAlbumTracks = List<TrackItem>.from(list);
      }
      statusNotice = tr(
        'Đã thêm "${track.title}" vào Album.',
        'Added "${track.title}" to the album.',
      );
      notifyListeners();
      return;
    }
    try {
      final added =
          await rust.libraryAlbumAddTrack(albumId: albumId, track: track);
      if (!added) {
        statusNotice = tr(
          '"${track.title}" đã có sẵn trong Album.',
          '"${track.title}" is already in the album.',
        );
        notifyListeners();
        return;
      }
      _syncAlbumsSoon();
      statusNotice = tr(
        'Đã thêm "${track.title}" vào Album.',
        'Added "${track.title}" to the album.',
      );
      await loadAlbums();
    } catch (e) {
      statusNotice = tr(
        'Lỗi thêm vào Album: $e',
        "Couldn't add to the album: $e",
      );
      notifyListeners();
    }
  }

  Future<bool> addTracksToAlbum(String albumId, List<TrackItem> tracks) async {
    if (!rustReady) {
      for (final track in tracks) {
        await addTrackToAlbum(albumId, track);
      }
      return true;
    }
    var ok = true;
    var addedCount = 0;
    var skippedCount = 0;
    try {
      for (final track in tracks) {
        final added =
            await rust.libraryAlbumAddTrack(albumId: albumId, track: track);
        if (added) {
          addedCount++;
        } else {
          skippedCount++;
        }
      }
    } catch (e) {
      ok = false;
      statusNotice = tr(
        'Lỗi thêm vào Album: $e',
        "Couldn't add to the album: $e",
      );
      notifyListeners();
    }
    if (addedCount > 0) {
      if (ok && skippedCount > 0) {
        statusNotice = tr(
          'Đã thêm $addedCount bài ($skippedCount bài đã có sẵn).',
          'Added $addedCount tracks ($skippedCount already in album).',
        );
      }
      _syncAlbumsSoon();
      await loadAlbums();
    } else if (ok && skippedCount > 0) {
      statusNotice = tr(
        'Các bài đã chọn đều đã có sẵn trong Album.',
        'Selected tracks are already in the album.',
      );
      notifyListeners();
    }
    return ok;
  }

  Future<void> removeTrackFromAlbum(String albumId, String trackId) async {
    if (!rustReady) {
      final list = _mockAlbumTracks[albumId];
      list?.removeWhere((t) => t.id == trackId);
      if (selectedAlbumId == albumId) {
        selectedAlbumTracks = List<TrackItem>.from(list ?? []);
      }
      notifyListeners();
      return;
    }
    try {
      await rust.libraryAlbumRemoveTrack(albumId: albumId, trackId: trackId);
      _syncAlbumsSoon();
      await loadAlbums();
    } catch (_) {}
  }

  /// Tạo album từ link playlist của dịch vụ khác. Ném ra câu báo lỗi khi không
  /// đọc được link, trả về null khi [cancelled] báo người dùng đã dừng.
  Future<AlbumImport?> importPlaylistUrl(
    String url, {
    String name = '',
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    bool stopped() => cancelled?.call() ?? false;
    final list = await readExternalPlaylist(url.trim());
    if (stopped()) return null;

    final tracks = <TrackItem>[];
    final missing = <String>[];
    if (list.needsMatch) {
      final found = List<TrackItem?>.filled(list.tracks.length, null);
      var next = 0;
      var done = 0;
      onProgress?.call(0, found.length);
      Future<void> worker() async {
        while (next < found.length && !stopped()) {
          final index = next++;
          found[index] = await matchExternalTrack(list.tracks[index]);
          if (!stopped()) onProgress?.call(++done, found.length);
        }
      }

      await Future.wait([for (var i = 0; i < 5; i++) worker()]);
      if (stopped()) return null;
      final seen = <String>{};
      for (final (index, track) in found.indexed) {
        if (track == null) {
          final source = list.tracks[index];
          missing.add('${source.title} - ${source.artist}');
        } else if (seen.add(track.id)) {
          tracks.add(track);
        }
      }
    } else {
      tracks.addAll(list.tracks);
    }
    if (tracks.isEmpty) {
      throw tr(
        'Không tìm được bản nghe được nào. Kiểm tra mạng rồi thử lại.',
        "Couldn't find a playable version of any song. Check your connection "
            'and try again.',
      );
    }

    final before = selectedAlbumId;
    await createAlbum(name.isEmpty ? list.title : name);
    final albumId = selectedAlbumId;
    if (albumId == null || albumId == before) {
      throw tr('Không tạo được album mới.', "Couldn't create the album.");
    }
    final cover = list.coverArt;
    if (cover != null) await setAlbumCover(albumId, cover);
    if (!await addTracksToAlbum(albumId, tracks)) {
      throw statusNotice ??
          tr('Không lưu được bài vào album.', "Couldn't save the songs.");
    }
    statusNotice = tr(
      'Đã nhập ${tracks.length} bài vào album mới.',
      'Imported ${tracks.length} songs into a new album.',
    );
    notifyListeners();
    return AlbumImport(
      added: tracks.length,
      total: list.total,
      missing: missing,
    );
  }

  Future<ExternalPlaylistResult> readExternalPlaylist(String url) =>
      rust.importExternalPlaylist(url: url);

  /// Bản nghe được của một bài Spotify hoặc Deezer, null khi không tìm thấy.
  Future<TrackItem?> matchExternalTrack(TrackItem track) async {
    try {
      return await rust.matchExternalTrack(track: track);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadOfflineDownloads() async {
    if (_offlineDownloadsLoaded) return;
    _offlineDownloadsLoaded = true;
    try {
      final decoded = _store.read('offline_downloads');
      if (decoded is Map) {
        final audio = decoded['audio'];
        if (audio is List) {
          for (final id in audio) {
            if (id is String && id.isNotEmpty) downloadedTrackIds.add(id);
          }
        }
        final video = decoded['video'];
        if (video is List) {
          for (final id in video) {
            if (id is String && id.isNotEmpty) downloadedVideoTrackIds.add(id);
          }
        }
        final urls = decoded['sourceUrls'];
        if (urls is Map) {
          urls.forEach((k, v) {
            if (k is String && k.isNotEmpty && v is String && v.isNotEmpty) {
              downloadedSourceUrls[k] = v;
            }
          });
        }
        final instrumentals = decoded['instrumentals'];
        if (instrumentals is List) {
          for (final raw in instrumentals) {
            final item = OfflineInstrumental.fromJson(raw, _trackFromJson);
            if (item != null) _offlineInstrumentals.add(item);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _saveOfflineDownloads() => _store.write('offline_downloads', {
    'audio': downloadedTrackIds.toList(),
    'video': downloadedVideoTrackIds.toList(),
    'sourceUrls': downloadedSourceUrls,
    'instrumentals': [
      for (final item in _offlineInstrumentals.items) item.toJson(_trackToJson),
    ],
  });

  void _rememberDownloadedSource(
    TrackItem sourceTrack, {
    String? savedId,
    String? savedPath,
    String? resolvedVideoId,
  }) {
    final vid =
        resolvedVideoId ??
        YoutubeVideoResolver.extractVideoId(sourceTrack.id) ??
        YoutubeVideoResolver.extractVideoId(sourceTrack.pathOrUrl) ??
        YoutubeVideoResolver.extractVideoId(sourceTrack.coverArt ?? '');
    String? bestUrl;
    if (vid != null && vid.isNotEmpty) {
      bestUrl = 'https://www.youtube.com/watch?v=$vid';
    } else if (sourceTrack.pathOrUrl.startsWith('http://') ||
        sourceTrack.pathOrUrl.startsWith('https://')) {
      bestUrl = sourceTrack.pathOrUrl;
    }
    if (bestUrl == null || bestUrl.isEmpty) return;

    if (sourceTrack.id.isNotEmpty) {
      downloadedSourceUrls[sourceTrack.id] = bestUrl;
    }
    if (savedId != null && savedId.isNotEmpty) {
      downloadedSourceUrls[savedId] = bestUrl;
    }
    if (savedPath != null && savedPath.isNotEmpty) {
      downloadedSourceUrls[savedPath.toLowerCase()] = bestUrl;
    }
    final titleNorm = _titleKey(sourceTrack.title);
    if (titleNorm.isNotEmpty) {
      downloadedSourceUrls['title:$titleNorm'] = bestUrl;
    }
  }

  String? savedSourceUrlForTrack(TrackItem track) {
    final byId = downloadedSourceUrls[track.id];
    if (byId != null && byId.isNotEmpty) return byId;
    if (track.pathOrUrl.isNotEmpty) {
      final byPath = downloadedSourceUrls[track.pathOrUrl.toLowerCase()];
      if (byPath != null && byPath.isNotEmpty) return byPath;
    }
    final titleNorm = _titleKey(track.title);
    if (titleNorm.isNotEmpty) {
      final byTitle = downloadedSourceUrls['title:$titleNorm'];
      if (byTitle != null && byTitle.isNotEmpty) return byTitle;
    }
    return null;
  }

  bool isTrackDownloaded(TrackItem track) {
    if (track.source == TrackSource.local) return true;
    if (downloadedTrackIds.contains(track.id)) return true;
    final title = track.title.trim().toLowerCase();
    final artist = track.artist.trim().toLowerCase();
    // Nhiều bài trùng tên nên phải đúng cả ca sĩ, trừ file không ghi ca sĩ.
    bool sameArtist(String other) =>
        other == 'local audio' ||
        other.contains(artist) ||
        artist.contains(other);
    return localTracks.any(
      (l) =>
          l.id == track.id ||
          (title.isNotEmpty &&
              l.title.trim().toLowerCase() == title &&
              sameArtist(l.artist.trim().toLowerCase())),
    );
  }

  bool isTrackVideoDownloaded(TrackItem track) {
    if (downloadedVideoTrackIds.contains(track.id)) return true;
    return track.pathOrUrl.toLowerCase().endsWith('.mp4');
  }

  Future<void> downloadTrackOffline(
    TrackItem track, {
    bool skipDuplicates = true,
  }) async {
    if (!rustReady) {
      downloadedTrackIds.add(track.id);
      statusNotice = tr(
        'Đã mô phỏng tải offline "${track.title}".',
        'Simulated offline download of "${track.title}".',
      );
      notifyListeners();
      return;
    }
    var target = track;
    if (track.source == TrackSource.local) {
      final savedUrl = savedSourceUrlForTrack(track);
      final savedVid = savedUrl == null
          ? null
          : YoutubeVideoResolver.extractVideoId(savedUrl);
      if (savedVid != null && savedVid.isNotEmpty) {
        target = TrackItem(
          id: 'yt_$savedVid',
          title: track.title,
          artist: track.artist,
          album: 'YouTube',
          durationSecs: track.durationSecs,
          pathOrUrl: savedVid,
          coverArt: track.coverArt,
          source: TrackSource.youTube,
        );
      } else {
        statusNotice = tr(
          'Đang tìm bản audio (.m4a) cho "${track.title}"...',
          'Finding audio (.m4a) for "${track.title}"...',
        );
        notifyListeners();
        try {
          final found = await rust.searchTracks(
            query: '${track.title} ${track.artist}'.trim(),
            sourceFilter: 'youtube',
          );
          if (found.isEmpty) {
            statusNotice = tr(
              'Không tìm thấy nguồn tải lại cho "${track.title}".',
              'No source found to download "${track.title}" again.',
            );
            notifyListeners();
            return;
          }
          target = searchResultToTrackItem(found.first);
        } catch (e) {
          statusNotice = tr(
            'Không tìm thấy nguồn tải lại: $e',
            'No source found to download again: $e',
          );
          notifyListeners();
          return;
        }
      }
    }
    downloadingTrackIds.add(track.id);
    statusNotice = tr(
      'Đang tải offline "${target.title}" (.m4a)...',
      'Downloading "${target.title}" (.m4a)...',
    );
    notifyListeners();
    try {
      final saved = await rust.downloadTrackOffline(
        track: target,
        targetDir: localFolderPath.trim().isNotEmpty
            ? localFolderPath.trim()
            : null,
        skipDuplicates: skipDuplicates,
      );
      localTracks = [saved, ...localTracks.where((t) => t.id != saved.id)];
      unawaited(_saveLocalMusicState());
      downloadedTrackIds.add(track.id);
      downloadedTrackIds.add(target.id);
      if (saved.id.isNotEmpty) downloadedTrackIds.add(saved.id);
      _rememberDownloadedSource(
        target,
        savedId: saved.id,
        savedPath: saved.pathOrUrl,
      );
      await _saveOfflineDownloads();
      statusNotice = tr(
        'Đã lưu offline: ${saved.pathOrUrl}',
        'Saved offline: ${saved.pathOrUrl}',
      );
    } catch (e) {
      statusNotice = tr(
        'Tải offline thất bại: $e',
        'Offline download failed: $e',
      );
    } finally {
      downloadingTrackIds.remove(track.id);
      notifyListeners();
    }
  }

  static String? _youtubeUrlOf(TrackItem track) {
    final id =
        YoutubeVideoResolver.extractVideoId(track.id) ??
        YoutubeVideoResolver.extractVideoId(track.pathOrUrl);
    return id == null ? null : 'https://www.youtube.com/watch?v=$id';
  }

  /// Khóa của lõi Rust bỏ hết chữ Nhật, Hàn nên khi đó dùng nguyên tên bài.
  String _instrumentalKey(TrackItem track) {
    final key = rustReady
        ? rust.songKey(title: track.title, artist: track.artist)
        : '';
    return key.isNotEmpty ? key : track.title.trim().toLowerCase();
  }

  /// Bản không lời đã tải của [track], null khi chưa tải hoặc file đã bị xóa.
  OfflineInstrumental? savedInstrumental(
    TrackItem track, {
    BigInt? durationSecs,
  }) => _offlineInstrumentals.find(
    durationSecs == null
        ? track
        : TrackItem(
            id: track.id,
            title: track.title,
            artist: track.artist,
            album: track.album,
            durationSecs: durationSecs,
            pathOrUrl: track.pathOrUrl,
            source: track.source,
          ),
    songKey: _instrumentalKey(track),
    sourceUrl: downloadedSourceUrls[track.id] ?? _youtubeUrlOf(track),
  );

  /// Độ dài thật của bài. Bài từ bảng xếp hạng chỉ có độ dài tạm.
  Future<BigInt> _realDuration(TrackItem track) async {
    if (snapshot.trackId == track.id && snapshot.durationSec > BigInt.zero) {
      return snapshot.durationSec;
    }
    if (track.durationSecs > BigInt.zero &&
        !track.pathOrUrl.startsWith('am_resolve:')) {
      return track.durationSecs;
    }
    final found = await rust.searchTracks(
      query: '${track.title} ${track.artist} official audio'.trim(),
      sourceFilter: 'youtube',
    );
    return found.firstOrNull?.durationSecs ?? BigInt.zero;
  }

  /// Tìm và tải bản không lời để hát karaoke, kèm lời khi có.
  Future<InstrumentalDownload> downloadInstrumental(TrackItem track) async {
    if (savedInstrumental(track) != null) {
      return InstrumentalDownload.alreadySaved;
    }
    if (!rustReady) return InstrumentalDownload.notFound;
    try {
      final duration = await _realDuration(track);
      if (savedInstrumental(track, durationSecs: duration) != null) {
        return InstrumentalDownload.alreadySaved;
      }
      final match = await rust.findInstrumental(
        title: track.title,
        artist: track.artist,
        durationSecs: duration,
      );
      if (match == null) return InstrumentalDownload.notFound;

      final found = searchResultToTrackItem(match);
      final saved = await rust.downloadTrackOffline(
        track: TrackItem(
          id: found.id,
          title: '${track.title} (Instrumental)',
          artist: track.artist,
          album: found.album,
          durationSecs: found.durationSecs,
          pathOrUrl: found.pathOrUrl,
          coverArt: track.coverArt ?? found.coverArt,
          source: TrackSource.youTube,
        ),
        targetDir: localFolderPath.trim().isNotEmpty
            ? localFolderPath.trim()
            : null,
      );
      // Nguồn hỏng thì lõi Rust tải bản khác, có thể không khớp lời.
      if ((saved.durationSecs - duration).toInt().abs() > 3) {
        await File(saved.pathOrUrl).delete();
        return InstrumentalDownload.notFound;
      }
      LyricsDataDto? lyrics;
      try {
        lyrics = await rust.fetchTrackLyrics(
          title: track.title,
          artist: track.artist,
          durationSecs: duration,
        );
      } catch (_) {
        // Chưa có lời thì karaoke tìm lại khi mở.
      }
      _offlineInstrumentals.add(
        OfflineInstrumental(
          original: TrackItem(
            id: track.id,
            title: track.title,
            artist: track.artist,
            album: track.album,
            durationSecs: duration,
            pathOrUrl: track.pathOrUrl,
            coverArt: track.coverArt,
            source: track.source,
          ),
          path: saved.pathOrUrl,
          songKey: _instrumentalKey(track),
          sourceUrl: downloadedSourceUrls[track.id] ?? _youtubeUrlOf(track),
          lyrics: lyrics,
        ),
      );
      localTracks = [saved, ...localTracks.where((t) => t.id != saved.id)];
      unawaited(_saveLocalMusicState());
      await _saveOfflineDownloads();
      notifyListeners();
      return InstrumentalDownload.saved;
    } catch (_) {
      return InstrumentalDownload.failed;
    }
  }

  Future<String?> downloadTrackMp4(
    TrackItem track, {
    int maxHeight = 720,
  }) async {
    var vid =
        YoutubeVideoResolver.extractVideoId(track.id) ??
        YoutubeVideoResolver.extractVideoId(track.pathOrUrl) ??
        YoutubeVideoResolver.extractVideoId(track.coverArt ?? '') ??
        YoutubeVideoResolver.extractVideoId(
          savedSourceUrlForTrack(track) ?? '',
        );
    if (vid == null && rustReady) {
      statusNotice = tr(
        'Đang tìm video YouTube cho "${track.title}" (${maxHeight}p)...',
        'Finding a YouTube video for "${track.title}" (${maxHeight}p)...',
      );
      notifyListeners();
      try {
        final found = await rust.searchTracks(
          query: '${track.title} ${track.artist}'.trim(),
          sourceFilter: 'youtube',
        );
        if (found.isNotEmpty) {
          final candidate = searchResultToTrackItem(found.first);
          vid =
              YoutubeVideoResolver.extractVideoId(candidate.id) ??
              YoutubeVideoResolver.extractVideoId(candidate.pathOrUrl) ??
              YoutubeVideoResolver.extractVideoId(candidate.coverArt ?? '');
        }
      } catch (_) {}
    }
    if (vid == null) {
      statusNotice = tr(
        'Không tìm thấy video YouTube để tải MP4.',
        'No YouTube video found to download as MP4.',
      );
      notifyListeners();
      return null;
    }
    if (!rustReady) {
      downloadedTrackIds.add(track.id);
      downloadedVideoTrackIds.add(track.id);
      statusNotice = tr(
        'Đã mô phỏng tải video MP4 ${maxHeight}p "${track.title}".',
        'Simulated ${maxHeight}p MP4 download of "${track.title}".',
      );
      notifyListeners();
      return 'mock_${vid}_${maxHeight}p.mp4';
    }

    downloadingTrackIds.add(track.id);
    statusNotice = tr(
      'Đang lấy luồng MP4 ${maxHeight}p "${track.title}"...',
      'Getting the ${maxHeight}p MP4 stream for "${track.title}"...',
    );
    notifyListeners();
    try {
      final downloads = AppPaths.userFilesDir ?? 'Downloads';
      final outPath = await rust.youtubeDownloadMp4(
        videoId: vid,
        title: track.title,
        maxHeight: maxHeight,
        targetDir: localFolderPath.trim().isNotEmpty
            ? localFolderPath.trim()
            : '$downloads${Platform.pathSeparator}Spytify',
      );
      downloadedTrackIds.add(track.id);
      downloadedVideoTrackIds.add(track.id);
      _rememberDownloadedSource(
        track,
        savedPath: outPath,
        resolvedVideoId: vid,
      );
      await _saveOfflineDownloads();

      statusNotice = tr(
        'Đã tải MP4 ${maxHeight}p: $outPath',
        'Downloaded ${maxHeight}p MP4: $outPath',
      );
      return outPath;
    } catch (e) {
      statusNotice = tr('Tải MP4 thất bại: $e', 'MP4 download failed: $e');
      return null;
    } finally {
      downloadingTrackIds.remove(track.id);
      notifyListeners();
    }
  }

  /// Hỏi bản mới khi mở app, rồi vài giờ một lần cho máy để app chạy cả ngày.
  void startUpdateChecks() {
    if (!rustReady) return;
    unawaited(_checkForUpdateQuietly());
    _updateTimer ??= Timer.periodic(
      const Duration(hours: 4),
      (_) => _checkForUpdateQuietly(),
    );
  }

  /// Không có mạng thì im lặng, lần sau hỏi lại.
  Future<void> _checkForUpdateQuietly() async {
    if (updateInstalling) return;
    try {
      final info = await rust.updaterCheckForUpdate();
      if (info.latestVersion != updateInfo?.latestVersion) {
        _updateDismissed = false;
      }
      updateInfo = info;
      notifyListeners();
    } catch (_) {}
  }

  void dismissUpdate() {
    _updateDismissed = true;
    _forceRepairPrompt = false;
    updateError = null;
    notifyListeners();
  }

  /// Tải bộ cài đã đối chiếu mã, mở nó rồi thoát để bộ cài thay được file.
  Future<void> installUpdate() async {
    final url = updateInfo?.installerUrl;
    if (url == null || updateInstalling) return;
    updateInstalling = true;
    updateError = null;
    notifyListeners();
    try {
      final path = await rust.updaterDownloadInstaller(installerUrl: url);
      if (Platform.isAndroid) {
        final outcome = await PhoneBridge.installApk(path);
        updateInstalling = false;
        if (outcome == 'permission_requested') {
          statusNotice = tr(
            'Hãy bật "Cho phép từ nguồn này" để tiếp tục cập nhật.',
            'Allow "Install unknown apps" to continue updating.',
          );
        }
        notifyListeners();
        return;
      }
      await Process.start(path, const [], mode: ProcessStartMode.detached);
      // Bỏ chế độ ẩn xuống khay để nút đóng thật sự thoát app.
      await Win32Bridge.setMinimizeToTray(false);
      await Win32Bridge.closeWindow();
    } catch (e) {
      updateError = '$e';
      updateInstalling = false;
      notifyListeners();
    }
  }

  Future<void> checkForUpdate({bool forceRepair = false}) async {
    _updateDismissed = false;
    _forceRepairPrompt = false;
    updateChecking = true;
    notifyListeners();
    if (!rustReady) {
      updateInfo = ReleaseInfoDto(
        tagName: 'v$kSpytifyBuildVersion',
        latestVersion: kSpytifyBuildVersion,
        currentVersion: coreInfo?.version ?? kSpytifyBuildVersion,
        hasUpdate: false,
        mandatory: false,
        notes: '',
        releaseUrl: 'https://github.com/anhdangtutien/Spytify/releases',
      );
      updateChecking = false;
      statusNotice = forceRepair
          ? tr(
              'Đã kiểm tra gói cài đặt mới nhất.',
              'Checked the latest installer.',
            )
          : tr(
              'Đang dùng bản mới nhất ($kSpytifyVersionLabel).',
              'You have the latest version ($kSpytifyVersionLabel).',
            );
      notifyListeners();
      return;
    }
    var shouldForceInstall = false;
    try {
      updateInfo = forceRepair
          ? await rust.updaterRepairApp()
          : await rust.updaterCheckForUpdate();
      if (forceRepair) {
        _forceRepairPrompt = true;
        shouldForceInstall =
            (Platform.isWindows || Platform.isAndroid) &&
            updateInfo?.installerUrl != null;
      }
      statusNotice = forceRepair
          ? (shouldForceInstall
                ? tr(
                    'Đang tải bộ cài mới nhất để ép cài lại…',
                    'Downloading the latest installer to reinstall…',
                  )
                : tr(
                    'Đã tìm thấy bộ cài mới nhất trên GitHub.',
                    'Found the latest installer on GitHub.',
                  ))
          : (updateInfo!.hasUpdate
                ? tr(
                    'Đã có bản mới trên GitHub.',
                    'A new version is on GitHub.',
                  )
                : tr(
                    'Đang dùng bản mới nhất ($kSpytifyVersionLabel).',
                    'You have the latest version ($kSpytifyVersionLabel).',
                  ));
    } catch (e) {
      statusNotice = tr(
        'Lỗi kiểm tra cập nhật: $e',
        "Couldn't check for updates: $e",
      );
    } finally {
      updateChecking = false;
      notifyListeners();
    }
    if (shouldForceInstall) {
      unawaited(installUpdate());
    }
  }

  Future<void> _loadSavedAccounts() async {
    if (!rustReady) return;
    try {
      final raw = await rust.secureStoreGet(key: _savedAccountsStoreKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      savedAccounts = decoded
          .whereType<Map>()
          .map(SavedAccountEntry.fromJson)
          .where((e) => e.identifier.isNotEmpty)
          .toList();
    } catch (_) {}
  }

  Future<void> _persistSavedAccounts() async {
    if (!rustReady) return;
    try {
      final encoded = jsonEncode(savedAccounts.map((e) => e.toJson()).toList());
      await rust.secureStoreSet(key: _savedAccountsStoreKey, value: encoded);
    } catch (_) {}
  }

  Future<void> upsertSavedAccount(SavedAccountEntry entry) async {
    final key = entry.identifier.trim().toLowerCase();
    if (key.isEmpty) return;
    final next = savedAccounts
        .where(
          (e) =>
              e.identifier.trim().toLowerCase() != key &&
              (entry.email.isEmpty ||
                  e.email.trim().toLowerCase() != entry.email.toLowerCase()),
        )
        .toList();
    next.insert(0, entry);
    savedAccounts = next.take(6).toList();
    await _persistSavedAccounts();
    notifyListeners();
  }

  Future<void> removeSavedAccount(String identifier) async {
    final key = identifier.trim().toLowerCase();
    savedAccounts = savedAccounts
        .where((e) => e.identifier.trim().toLowerCase() != key)
        .toList();
    await _persistSavedAccounts();
    notifyListeners();
  }

  // --- Chặng 5: Cloud Auth (DPAPI), SpyJam & Christmas Snow ---
  Future<bool> signIn({
    required String email,
    required String password,
    bool rememberPassword = false,
    String? totpCode,
  }) async {
    authLoading = true;
    statusNotice = null;
    notifyListeners();
    if (!rustReady) {
      authLoading = false;
      statusNotice = tr(
        'Lõi xác thực chưa sẵn sàng. Vui lòng khởi động lại ứng dụng.',
        'Sign-in is not ready yet. Restart the app.',
      );
      notifyListeners();
      return false;
    }
    try {
      authSession = await rust.authSignIn(
        email: email,
        password: password,
        totpCode: (totpCode != null && totpCode.trim().isNotEmpty)
            ? totpCode.trim()
            : null,
      );
      await upsertSavedAccount(
        SavedAccountEntry(
          identifier: email.trim().replaceFirst(RegExp(r'^@+'), ''),
          displayName: authSession.displayName.trim().isNotEmpty
              ? authSession.displayName.trim()
              : email.trim(),
          email: authSession.email.trim(),
          provider: 'password',
          avatarUrl: profileAvatarPath,
          savedPassword: rememberPassword ? password : null,
        ),
      );
      statusNotice = tr(
        'Đăng nhập thành công (${authSession.displayName}).',
        'Signed in (${authSession.displayName}).',
      );
      authLoading = false;
      _clearArtistMixes();
      _switchLibraryAccount();
      history = [];
      _startRealtimePresence();
      notifyListeners();
      unawaited(_loadAccountHistory());
      unawaited(_preloadSpyJam());
      unawaited(loadCatalog());
      unawaited(syncCloudProfile());
      unawaited(syncLibraryCloud());
      unawaited(refreshEntitlements());
      return true;
    } catch (e) {
      statusNotice = e.toString();
      authLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    authLoading = true;
    statusNotice = null;
    notifyListeners();
    if (!rustReady) {
      return signIn(email: email, password: password);
    }
    try {
      authSession = await rust.authSignUp(
        email: email,
        password: password,
        displayName: displayName,
      );
      statusNotice = authSession.authenticated
          ? tr('Đăng ký thành công!', 'Account created!')
          : tr('Đã gửi xác nhận tới $email.', 'Confirmation sent to $email.');
      authLoading = false;
      notifyListeners();
      if (authSession.authenticated) {
        _clearArtistMixes();
        _switchLibraryAccount();
        history = [];
        _startRealtimePresence();
        unawaited(_loadAccountHistory());
        unawaited(syncLibraryCloud());
        unawaited(_preloadSpyJam());
        unawaited(refreshEntitlements());
      }
      return true;
    } catch (e) {
      statusNotice = e.toString();
      authLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> signOut() async {
    if (rustReady) {
      authSession = await rust.authSignOut();
      vesper.clear();
    } else {
      authSession = const AuthSessionDto(
        userId: '',
        email: '',
        displayName: '',
        authenticated: false,
      );
    }
    accountPaused = false;
    profileAvatarPath = null;
    resolvedCloudUserId = null;
    profileBannerPath = null;
    profileUsername = '';
    profileBio = '';
    profileThought = '';
    profileBannerColor = '#18181B';
    spyPresenceStatus = 'online';
    activeServerId = null;
    activeChannelId = null;
    spyServers = [];
    spyChannels = [];
    spyMessages = [];
    spyMembers = [];
    spyJamLoaded = false;
    spyMessagesLoading = false;
    _chat.clear();
    _previewRequested.clear();
    _failedSpyMessages.clear();
    _spyServerMembersCache.clear();
    _spyServerChannelsCache.clear();
    _cachedRawProfiles = null;
    _cachedRawProfilesAt = null;
    _serverRolesById.clear();
    _serverTagsById.clear();
    _memberTagIdsByServer.clear();
    _channelMetaByKey.clear();
    _rawServerDataById.clear();
    twoFactorEnabled = false;
    _clearTotpSetup();
    history = [];
    favorites = [];
    favoriteIds = {};
    _clearArtistMixes();
    _switchLibraryAccount();
    _presenceService.stop();
    _spyJamPollTimer?.cancel();
    _spyJamPollTimer = null;
    statusNotice = tr('Đã đăng xuất.', 'Signed out.');
    _persistSettings();
    notifyListeners();
    if (rustReady) {
      unawaited(_preloadSpyJam());
    }
  }

  Future<void> syncFavoritesToCloud() async {
    await syncLibraryCloud();
  }

  Future<bool> signInWithGoogle() async {
    if (googleAuthPending) return false;
    googleAuthPending = true;
    googleNeedsCode = false;
    authLoading = true;
    statusNotice = tr(
      'Đang mở trình duyệt để đăng nhập Google OAuth...',
      'Opening your browser to sign in with Google...',
    );
    notifyListeners();
    if (!rustReady) {
      googleAuthPending = false;
      authLoading = false;
      statusNotice = tr(
        'Lõi xác thực chưa sẵn sàng. Vui lòng khởi động lại ứng dụng.',
        'Sign-in is not ready yet. Restart the app.',
      );
      notifyListeners();
      return false;
    }
    try {
      authSession = await rust.authSignInGoogle();
      return await _finishGoogleSignIn();
    } catch (e) {
      googleNeedsCode = e.toString().contains('REQUIRES_2FA');
      statusNotice = googleNeedsCode
          ? null
          : tr('Đăng nhập Google thất bại: $e', 'Google sign-in failed: $e');
      return false;
    } finally {
      googleAuthPending = false;
      authLoading = false;
      notifyListeners();
    }
  }

  /// Google đã nhận ra tài khoản nhưng tài khoản bật 2FA, còn chờ mã 6 số.
  bool googleNeedsCode = false;

  /// Gửi mã 2FA để hoàn tất đăng nhập Google. Trả về lỗi, hoặc null khi xong.
  Future<String?> completeGoogleTwoFactor(String code) async {
    try {
      authSession = await rust.authCompleteGoogle2Fa(code: code.trim());
      googleNeedsCode = false;
      await _finishGoogleSignIn();
      return null;
    } catch (e) {
      return '$e';
    }
  }

  Future<bool> _finishGoogleSignIn() async {
    if (authSession.authenticated) {
      final idKey = authSession.email.trim().isNotEmpty
          ? authSession.email.trim()
          : authSession.userId.trim();
      await upsertSavedAccount(
        SavedAccountEntry(
          identifier: idKey,
          displayName: authSession.displayName.trim().isNotEmpty
              ? authSession.displayName.trim()
              : idKey,
          email: authSession.email.trim(),
          provider: 'google',
          avatarUrl: profileAvatarPath,
        ),
      );
    }
    statusNotice = tr(
      'Đăng nhập Google thành công (${authSession.displayName}).',
      'Signed in with Google (${authSession.displayName}).',
    );
    _clearArtistMixes();
    _switchLibraryAccount();
    history = [];
    _startRealtimePresence();
    notifyListeners();
    unawaited(_loadAccountHistory());
    unawaited(syncLibraryCloud());
    unawaited(_preloadSpyJam());
    unawaited(loadCatalog());
    unawaited(syncCloudProfile());
    unawaited(refreshEntitlements());
    return authSession.authenticated;
  }

  Future<bool> sendOtpEmail(String email, {bool createUser = false}) async {
    if (!rustReady) return true;
    try {
      await rust.authSendOtp(email: email.trim(), createUser: createUser);
      statusNotice = tr(
        'Đã gửi mã OTP qua email tới ${email.trim()}.',
        'Code sent to ${email.trim()}.',
      );
      notifyListeners();
      return true;
    } catch (e) {
      statusNotice = tr('Lỗi gửi OTP: $e', "Couldn't send the code: $e");
      notifyListeners();
      return false;
    }
  }

  Future<bool> syncLibraryCloud() async {
    if (!rustReady) {
      statusNotice = tr(
        'Đã đồng bộ ${favorites.length} bài yêu thích (Preview).',
        'Synced ${favorites.length} liked songs (Preview).',
      );
      notifyListeners();
      return true;
    }
    try {
      final res = await rust.librarySyncCloud();
      await loadLibrary();
      await loadAlbums();
      unawaited(prefetchTopArtistMixes());
      statusNotice = tr(
        'Đồng bộ Cloud xong: đẩy ${res.pushedFavorites} yêu thích / ${res.pushedAlbums} album, nhận ${res.pulledFavorites} yêu thích / ${res.pulledAlbums} album.',
        'Cloud sync done: sent ${res.pushedFavorites} likes / ${res.pushedAlbums} albums, received ${res.pulledFavorites} likes / ${res.pulledAlbums} albums.',
      );
      notifyListeners();
      return true;
    } catch (e) {
      try {
        final count = await rust.authSyncFavorites();
        statusNotice = tr(
          'Đã đồng bộ $count bài yêu thích lên Spytify Cloud.',
          'Synced $count liked songs to Spytify Cloud.',
        );
        notifyListeners();
        return true;
      } catch (_) {
        statusNotice = tr('Lỗi đồng bộ Cloud: $e', 'Cloud sync failed: $e');
        notifyListeners();
        return false;
      }
    }
  }

  Future<String?> submitSupportTicket({
    required String email,
    required String category,
    required String title,
    required String description,
  }) async {
    if (!rustReady) {
      statusNotice = tr(
        'Đã ghi nhận ticket hỗ trợ (Preview).',
        'Support ticket recorded (Preview).',
      );
      notifyListeners();
      return 'TKT-PREVIEW';
    }
    try {
      final ticketId = await rust.supportSubmitTicket(
        email: email,
        category: category,
        title: title,
        description: description,
      );
      statusNotice = tr(
        'Đã gửi Ticket hỗ trợ ($ticketId).',
        'Support ticket sent ($ticketId).',
      );
      notifyListeners();
      return ticketId;
    } catch (e) {
      statusNotice = tr(
        'Gửi Ticket thất bại: $e',
        "Couldn't send the ticket: $e",
      );
      notifyListeners();
      return null;
    }
  }

  void togglePauseAccount() {
    accountPaused = !accountPaused;
    statusNotice = accountPaused
        ? tr(
            'Đã tạm dừng trạng thái tài khoản cục bộ.',
            'Account paused on this device.',
          )
        : tr('Đã kích hoạt lại tài khoản.', 'Account active again.');
    notifyListeners();
  }

  /// Lời báo khi máy chủ Spytify không cho tạo thêm, hoặc khi mất mạng.
  @visibleForTesting
  static String createServerError(Map<String, dynamic>? res) {
    if (res?['code'] != 'SERVER_LIMIT_REACHED') {
      return tr(
        'Chưa tạo được máy chủ. Kiểm tra mạng rồi thử lại.',
        "Couldn't create the server. Check your connection and try again.",
      );
    }
    final limit = res?['limit'];
    final owned = res?['owned'];
    final premiumLimit = res?['premiumLimit'];
    final canUpgrade =
        res?['isPremium'] != true &&
        limit is num &&
        premiumLimit is num &&
        premiumLimit > limit;
    return !canUpgrade
        ? tr(
            'Gói của bạn tạo được tối đa $limit máy chủ, bạn đang có $owned. Xóa bớt máy chủ cũ để tạo máy chủ mới.',
            'Your plan lets you create up to $limit servers and you have $owned. Delete an old one to create a new one.',
          )
        : tr(
            'Tài khoản Free tạo được tối đa $limit máy chủ, bạn đang có $owned. Xóa bớt máy chủ cũ, hoặc lên Premium để tạo tối đa $premiumLimit.',
            'Free accounts can create up to $limit servers and you have $owned. Delete an old one, or get Premium to create up to $premiumLimit.',
          );
  }

  /// Tạo máy chủ và lưu lên cloud. Chỉ hiện trong danh sách khi đã lưu được,
  /// lỗi thì trả về `false` và [statusNotice] nói lý do.
  Future<bool> createSpyJamServer({
    required String name,
    String description = '',
    String? iconPath,
    bool isPublic = false,
    List<({String name, String kind})>? channels,
  }) async {
    channels ??= [
      (name: tr('trò-chuyện-chung', 'general-chat'), kind: 'text'),
      (name: tr('Phòng nghe chung', 'Shared listening room'), kind: 'voice'),
    ];
    final cleanName = name.trim();
    if (cleanName.isEmpty) return false;
    if (rustReady && !authSession.authenticated) {
      statusNotice = tr(
        'Đăng nhập để tạo máy chủ.',
        'Sign in to create a server.',
      );
      notifyListeners();
      return false;
    }
    final id =
        'srv_custom_${DateTime.now().millisecondsSinceEpoch}_'
        '${math.Random().nextInt(1 << 20).toRadixString(36)}';
    final initials = String.fromCharCodes(cleanName.runes.take(2))
        .toUpperCase();
    String? iconUrl;
    if (iconPath != null && rustReady) {
      iconUrl = await uploadImageToR2(
        folder: 'servers',
        scope: id,
        filePath: iconPath,
      );
      if (iconUrl == null) {
        return false;
      }
    }
    final created = [
      for (final (i, ch) in channels.indexed)
        SpyJamChannelDto(
          id: 'ch_${id}_$i',
          serverId: id,
          name: ch.name,
          kind: ch.kind,
        ),
    ];
    if (rustReady) {
      final selfId = authSession.userId.trim();
      Map<String, dynamic>? failure;
      final ok = await _saveServerToCloud(id, create: true, (data) {
        data.addAll({
          'name': cleanName,
          'is_public': isPublic,
          'description': description.trim(),
          'icon': iconUrl ?? initials,
          'badge': 'OWNER',
          'is_custom': true,
          'max_members': 50,
          'member_ids': [selfId],
          'moderator_ids': <String>[],
          'channels': [
            for (final ch in created)
              {'id': ch.id, 'name': ch.name, 'type': ch.kind},
          ],
        });
      }, onFailed: (res) => failure = res);
      if (!ok) {
        statusNotice = createServerError(failure);
        notifyListeners();
        return false;
      }
      _serverRolesById[id] = (
        ownerId: selfId,
        modIds: <String>{},
        memberIds: {selfId},
      );
    }
    _spyServerChannelsCache[id] = created;
    spyServers = [
      ...spyServers,
      SpyJamServerDto(
        id: id,
        name: cleanName,
        iconText: initials,
        iconUrl: iconUrl,
        description: description.trim(),
      ),
    ];
    spyJamShowFriends = false;
    await selectServer(id);
    if (isPublic && rustReady) {
      unawaited(loadCommunities());
    }
    statusNotice = tr(
      'Đã tạo máy chủ $cleanName.',
      'Server $cleanName created.',
    );
    notifyListeners();
    return true;
  }

  /// Quản trị viên của Cộng đồng Spytify, khớp với `website/api/community.js`.
  /// Chỉ để hiện nút, máy chủ vẫn tự kiểm tra quyền.
  static const _officialAdminIds = {
    'usr_9481e0971887170122',
    'usr_ea9b7b2f6f64c38be1',
  };

  /// Mình là chủ hoặc Mod của máy chủ này.
  bool canManageServer(String serverId) =>
      managesServer(serverId, authSession.userId.trim());

  /// [userId] là chủ hoặc Mod của máy chủ này. Chỉ họ nhắc được `@everyone`.
  bool managesServer(String serverId, String? userId) {
    if (!rustReady) return true;
    if (userId == null || userId.isEmpty) return false;
    if (serverId == 'srv_spytify_official' &&
        _officialAdminIds.contains(userId)) {
      return true;
    }
    final roles = _serverRolesById[serverId];
    return roles != null &&
        (roles.ownerId == userId || roles.modIds.contains(userId));
  }

  bool isServerOwner(String serverId) =>
      !rustReady ||
      (authSession.userId.trim().isNotEmpty &&
          _serverRolesById[serverId]?.ownerId == authSession.userId.trim());

  SpyJamServerSettings spyJamServerSettings(String serverId) {
    final data = _rawServerDataById[serverId] ?? const <String, dynamic>{};
    final server = spyServers.where((s) => s.id == serverId).firstOrNull;
    return (
      name: server?.name ?? '',
      description:
          '${data['description'] ?? spyServerDescriptions[serverId] ?? server?.description ?? ''}'
              .trim(),
      icon: '${data['icon'] ?? server?.iconUrl ?? server?.iconText ?? ''}',
      memberLimit: (data['max_members'] as num?)?.toInt() ?? 50,
      allowInvites: data['allow_member_invites'] != false,
      isPublic: data['is_public'] == true,
      autoDeleteHours: (data['auto_delete_hours'] as num?)?.toInt() ?? 0,
    );
  }

  /// Lưu cài đặt máy chủ. [iconPath] là ảnh mới trên máy, `null` là giữ ảnh cũ.
  Future<bool> updateSpyJamServerSettings({
    required String serverId,
    required String name,
    required String description,
    required int memberLimit,
    required bool allowInvites,
    required bool isPublic,
    int? autoDeleteHours,
    String? iconPath,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return false;
    String? iconUrl;
    if (iconPath != null && rustReady) {
      iconUrl = await uploadImageToR2(
        folder: 'servers',
        scope: serverId,
        filePath: iconPath,
      );
      if (iconUrl == null) {
        return false;
      }
    }
    final ok =
        !rustReady ||
        await _saveServerToCloud(serverId, (data) {
          data['name'] = cleanName;
          data['description'] = description.trim();
          data['max_members'] = memberLimit;
          data['allow_member_invites'] = allowInvites;
          data['is_public'] = isPublic;
          if (autoDeleteHours != null) {
            data['auto_delete_hours'] = autoDeleteHours;
          }
          if (iconUrl != null) data['icon'] = iconUrl;
        });
    if (ok) {
      if (autoDeleteHours != null) {
        final raw = _rawServerDataById.putIfAbsent(
          serverId,
          () => <String, dynamic>{},
        );
        raw['auto_delete_hours'] = autoDeleteHours;
      }
      spyServerDescriptions[serverId] = description.trim();
      spyServers = [
        for (final s in spyServers)
          if (s.id == serverId)
            SpyJamServerDto(
              id: s.id,
              name: cleanName,
              iconText: s.iconText,
              iconUrl: iconUrl ?? s.iconUrl,
              description: description.trim(),
              accentColor: s.accentColor,
            )
          else
            s,
      ];
      if (rustReady) {
        unawaited(loadCommunities());
        unawaited(loadJoinRequests());
      }
    }
    statusNotice = ok
        ? tr('Đã lưu cài đặt máy chủ.', 'Server settings saved.')
        : tr(
            'Chưa lưu được. Chỉ chủ máy chủ và Mod mới đổi được cài đặt.',
            "Couldn't save. Only the server owner and Mods can change settings.",
          );
    notifyListeners();
    return ok;
  }

  /// Xóa hẳn máy chủ cùng tin nhắn. Chỉ chủ máy chủ làm được.
  Future<bool> deleteSpyJamServer(String serverId) async {
    if (rustReady) {
      final res = await _postSignedApi('/api/community', {
        'action': 'delete_server',
        'serverId': serverId,
      });
      if (res == null || res['_httpError'] == true || res['ok'] != true) {
        statusNotice = tr(
          'Chưa xóa được máy chủ. Kiểm tra mạng rồi thử lại.',
          "Couldn't delete the server. Check your connection and try again.",
        );
        notifyListeners();
        return false;
      }
    }
    _rawServerDataById.remove(serverId);
    _serverRolesById.remove(serverId);
    _spyServerChannelsCache.remove(serverId);
    spyServers = [
      for (final s in spyServers)
        if (s.id != serverId) s,
    ];
    if (activeServerId == serverId) {
      activeServerId = null;
      final next = spyServers.firstOrNull;
      if (next != null) await selectServer(next.id);
    }
    notifyListeners();
    return true;
  }

  List<SpyJamCommunity> communities = const [];
  bool communitiesLoading = false;
  bool communitiesFailed = false;

  /// Người đang chờ được duyệt vào các máy chủ mình quản lý.
  List<SpyJoinRequest> joinRequests = const [];

  List<SpyJoinRequest> joinRequestsForServer(String serverId) => [
    for (final r in joinRequests)
      if (r.serverId == serverId) r,
  ];

  Future<Map<String, dynamic>?> _communityAction(
    String action, [
    Map<String, dynamic> extra = const {},
  ]) async {
    final res = await _postSignedApi('/api/community', {
      'action': action,
      ...extra,
    });
    return res == null || res['_httpError'] == true || res['ok'] != true
        ? null
        : res;
  }

  Future<void> loadCommunities() async {
    if (!rustReady || !authSession.authenticated || communitiesLoading) return;
    communitiesLoading = true;
    communitiesFailed = false;
    notifyListeners();
    final list = (await _communityAction('list_communities'))?['communities'];
    communitiesLoading = false;
    communitiesFailed = list is! List;
    if (list is List) {
      communities = [
        for (final item in list.whereType<Map>())
          SpyJamCommunity.fromJson(item),
      ];
    }
    notifyListeners();
  }

  void _setCommunityRequested(String serverId, bool requested) {
    communities = [
      for (final item in communities)
        item.id == serverId ? item.copyWith(requested: requested) : item,
    ];
    notifyListeners();
  }

  /// Xin vào một cộng đồng. Chỉ vào được sau khi chủ máy chủ hoặc Mod đồng ý.
  Future<bool> requestJoinCommunity(String serverId) async {
    _setCommunityRequested(serverId, true);
    final ok =
        !rustReady ||
        await _communityAction('request_join', {'serverId': serverId}) != null;
    if (!ok) _setCommunityRequested(serverId, false);
    return ok;
  }

  Future<bool> cancelJoinRequest(String serverId) async {
    _setCommunityRequested(serverId, false);
    final ok =
        !rustReady ||
        await _communityAction('cancel_join_request', {'serverId': serverId}) !=
            null;
    if (!ok) _setCommunityRequested(serverId, true);
    return ok;
  }

  Future<void> loadJoinRequests() async {
    if (!rustReady || !authSession.authenticated) return;
    if (_rawServerDataById.isEmpty) await _loadServerRoleMetadata();
    final managed = [
      for (final server in spyServers)
        if (canManageServer(server.id) &&
            _rawServerDataById[server.id]?['is_public'] == true)
          server,
    ];
    final found = await Future.wait([
      for (final server in managed)
        _communityAction('fetch_join_requests', {
          'serverId': server.id,
        }).then((res) => (server, res?['requests'])),
    ]);
    joinRequests = [
      for (final (server, rows) in found)
        if (rows is List)
          for (final row in rows.whereType<Map>())
            (
              serverId: server.id,
              serverName: server.name,
              userId: '${row['user_id'] ?? ''}',
              username: '${row['username'] ?? ''}',
              displayName: '${row['display_name'] ?? row['username'] ?? ''}',
            ),
    ];
    notifyListeners();
  }

  Future<bool> answerJoinRequest(
    SpyJoinRequest request, {
    required bool accept,
  }) async {
    final ok =
        !rustReady ||
        await _communityAction('resolve_join_request', {
              'serverId': request.serverId,
              'targetUserId': request.userId,
              'accept': accept,
            }) !=
            null;
    if (!ok) return false;
    joinRequests = [
      for (final item in joinRequests)
        if (item != request) item,
    ];
    if (accept) {
      // Giữ dữ liệu gốc khớp với cloud, để lần lưu sau không ghi thiếu người mới.
      final members = _rawServerDataById[request.serverId]?['member_ids'];
      if (members is List && !members.contains(request.userId)) {
        _rawServerDataById[request.serverId]!['member_ids'] = [
          ...members,
          request.userId,
        ];
      }
      unawaited(
        loadSpyJamMembers(serverId: request.serverId, forceRefresh: true),
      );
    }
    notifyListeners();
    return true;
  }

  SpyJamServerDto _fallbackOfficialServer() => SpyJamServerDto(
    id: 'srv_spytify_official',
    name: 'Cộng đồng Spytify',
    iconText: 'SP',
    description: tr(
      'Máy chủ cộng đồng chính thức của Spytify',
      'The official Spytify community server',
    ),
    accentColor: '#FF2A55',
  );

  List<SpyJamChannelDto> _fallbackChannels(String serverId) {
    if (serverId == 'srv_spytify_official') {
      return const [
        SpyJamChannelDto(
          id: 'ch_official_welcome',
          serverId: 'srv_spytify_official',
          name: 'chào-mừng',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'ch_official_general',
          serverId: 'srv_spytify_official',
          name: 'chung',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'ch_official_music',
          serverId: 'srv_spytify_official',
          name: 'chia-sẻ-nhạc',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'ch_official_voice',
          serverId: 'srv_spytify_official',
          name: 'Phòng nghe nhạc',
          kind: 'voice',
        ),
      ];
    }
    if (serverId == 'srv_lofi') {
      return const [
        SpyJamChannelDto(
          id: 'srv_lofi_chill_chat',
          serverId: 'srv_lofi',
          name: 'chill-chat',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'srv_lofi_nhac_hay',
          serverId: 'srv_lofi',
          name: 'nhạc-hay',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'srv_lofi_study',
          serverId: 'srv_lofi',
          name: 'Phòng Học Tập & Chill',
          kind: 'voice',
        ),
        SpyJamChannelDto(
          id: 'srv_lofi_lounge',
          serverId: 'srv_lofi',
          name: 'Lounge',
          kind: 'voice',
        ),
      ];
    }
    return const [];
  }

  List<SpyJamMessageDto> _fallbackMessages(String channelId) {
    if (channelId == 'ch_official_welcome' ||
        channelId.endsWith('_chao_mung')) {
      return [
        SpyJamMessageDto(
          id: 'local_welcome',
          channelId: channelId,
          senderName: 'Spytify Administration',
          body: tr(
            'Chào mừng bạn đến với Cộng đồng Spytify!\n\n'
                'Cảm ơn bạn thật nhiều vì đã tải xuống, tin tưởng và sử dụng Spytify để nghe nhạc mỗi ngày ❤️\n'
                'Mỗi lượt cài đặt, góp ý sửa lỗi hay chia sẻ một bài hát từ bạn đều là động lực rất lớn giúp mình tiếp tục cải thiện ứng dụng tốt hơn từng bản cập nhật.\n\n'
                'Tại đây bạn có thể:\n'
                '• Ghé #chung để giao lưu, báo lỗi hoặc đề xuất tính năng mới\n'
                '• Ghé #chia-sẻ-nhạc để giới thiệu bài hát/album tâm đắc\n'
                '• Vào Phòng Nghe Nhạc nếu muốn nghe nhạc chung theo thời gian thực\n\n'
                '— Thank you so much for using Spytify! Enjoy your music. —',
            'Welcome to the Spytify Community!\n\nThank you so much for downloading, trusting and using Spytify to listen to music every day ❤️\nEvery install, bug report and shared song helps me make the app better with each update.\n\nHere you can:\n• Visit #chung to chat, report bugs or suggest features\n• Visit #chia-sẻ-nhạc to share songs and albums you love\n• Join the listening room to hear music together in real time\n\n— Thank you so much for using Spytify! Enjoy your music. —',
          ),
          reactions: const ['❤️ 2'],
          sharedAlbumCount: 0,
          createdAt: '12:46 PM',
        ),
      ];
    }
    if (channelId == 'srv_lofi_chill_chat') {
      return [
        SpyJamMessageDto(
          id: 'lofi_m1',
          channelId: channelId,
          senderName: 'Spytify User',
          body: tr(
            'Chào cả nhà, hôm nay mọi người đang nghe gì vậy?',
            'Hi everyone, what are you listening to today?',
          ),
          reactions: const ['❤️ 2'],
          sharedAlbumCount: 0,
          createdAt: '10:00 AM',
        ),
        SpyJamMessageDto(
          id: 'lofi_m2',
          channelId: channelId,
          senderName: 'Mai Linh',
          body: tr(
            'Mình đang cày lại album mới, chill lắm luôn ☕',
            'I have the new album on repeat, so chill ☕',
          ),
          reactions: const [],
          sharedAlbumCount: 0,
          createdAt: '10:03 AM',
        ),
        SpyJamMessageDto(
          id: 'lofi_m3',
          channelId: channelId,
          senderName: 'Tuấn',
          body: tr(
            'Cho mình xin vài playlist lofi để code buổi tối với!',
            'Any lofi playlists for coding tonight?',
          ),
          replyPreview: tr(
            'Mai Linh: Mình đang cày lại album mới, chill lắm luôn ☕',
            'Mai Linh: I have the new album on repeat, so chill ☕',
          ),
          reactions: const ['🔥 2'],
          sharedAlbumCount: 0,
          createdAt: '10:06 AM',
        ),
      ];
    }
    if (channelId == 'ch_official_general') {
      return [
        SpyJamMessageDto(
          id: 'official_general_1',
          channelId: channelId,
          senderName: 'Mai Linh',
          body: tr(
            'Chào mọi người! Hôm nay mọi người đang nghe album gì vậy?',
            'Hi everyone! Which album are you listening to today?',
          ),
          reactions: const [],
          sharedAlbumCount: 0,
          createdAt: '12:50 PM',
        ),
      ];
    }
    if (channelId == 'srv_lofi_nhac_hay' || channelId == 'ch_official_music') {
      return [
        SpyJamMessageDto(
          id: 'local_share_1',
          channelId: channelId,
          senderName: 'Spytify Administration',
          body: tr(
            'Chia sẻ album tâm đắc của bạn cho cộng đồng nhé 🎧',
            'Share an album you love with the community 🎧',
          ),
          reactions: const ['❤️ 2'],
          sharedAlbumTitle: 'Mộng Mơ',
          sharedAlbumCount: 4,
          createdAt: '12:55 PM',
        ),
      ];
    }
    return const [];
  }

  Future<void> loadSpyJam() async {
    if (!rustReady) {
      if (spyServers.isEmpty) {
        activeServerId = null;
        activeChannelId = null;
        spyChannels = [];
        spyMessages = [];
        spyJamLoaded = true;
        spyJamLoading = false;
        notifyListeners();
        return;
      }
      activeServerId ??= spyServers.first.id;
      if (spyChannels.isEmpty || spyChannels.first.serverId != activeServerId) {
        final serverId = activeServerId!;
        spyMessages = [];
        spyChannels = [
          SpyJamChannelDto(
            id: '${serverId}_general',
            serverId: serverId,
            name: 'trò-chuyện-chung',
            kind: 'text',
          ),
          SpyJamChannelDto(
            id: '${serverId}_voice',
            serverId: serverId,
            name: 'Phòng thoại chung',
            kind: 'voice',
          ),
        ];
      }
      if (activeChannelId == null ||
          !spyChannels.any((ch) => ch.id == activeChannelId)) {
        activeChannelId = spyChannels.first.id;
      }
      spyJamLoaded = true;
      spyJamLoading = false;
      notifyListeners();
      return;
    }
    spyJamLoading = true;
    _spyJamLoadFailed = false;
    notifyListeners();
    try {
      var fetched = await rust.spyjamFetchServers();
      if (fetched.isEmpty) {
        fetched = [_fallbackOfficialServer()];
      }
      if (_savedServerOrder.isEmpty) {
        try {
          final rawOrder = await rust.secureStoreGet(
            key: 'spytify_server_order',
          );
          if (rawOrder != null && rawOrder.trim().isNotEmpty) {
            final parsed = jsonDecode(rawOrder);
            if (parsed is List) {
              _savedServerOrder = parsed
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
            }
          }
        } catch (_) {}
      }
      if (_savedServerOrder.isNotEmpty) {
        final orderIndex = <String, int>{
          for (var i = 0; i < _savedServerOrder.length; i++)
            _savedServerOrder[i]: i,
        };
        fetched = [...fetched]
          ..sort((a, b) {
            final ia = orderIndex[a.id] ?? 999999;
            final ib = orderIndex[b.id] ?? 999999;
            return ia.compareTo(ib);
          });
      }
      final seenServerIds = <String>{};
      fetched = [
        for (final s in fetched)
          if (seenServerIds.add(s.id)) s,
      ];
      spyServers = fetched;
      for (final srv in spyServers) {
        if (srv.description != null && srv.description!.trim().isNotEmpty) {
          spyServerDescriptions.putIfAbsent(
            srv.id,
            () => srv.description!.trim(),
          );
        }
        if (srv.accentColor != null && srv.accentColor!.trim().isNotEmpty) {
          spyServerAccents.putIfAbsent(srv.id, () => srv.accentColor!.trim());
        }
      }
      if (spyServers.isEmpty) {
        activeServerId = null;
        activeChannelId = null;
        spyChannels = [];
        spyMessages = [];
      } else {
        if (activeServerId == null ||
            !spyServers.any((s) => s.id == activeServerId)) {
          activeServerId = spyServers.first.id;
        }
        await _loadServerRoleMetadata();
        unawaited(loadSpyJamMembers(serverId: activeServerId));
        await selectServer(activeServerId!);
      }
    } catch (e) {
      _spyJamLoadFailed = true;
      statusNotice = tr('Lỗi tải SpyJam: $e', "Couldn't load Spy Jam: $e");
      spyServers = [_fallbackOfficialServer()];
      activeServerId = spyServers.first.id;
      spyChannels = _fallbackChannels(activeServerId!);
      activeChannelId = spyChannels.isEmpty ? null : spyChannels.first.id;
      spyMessages = activeChannelId == null
          ? const []
          : _fallbackMessages(activeChannelId!);
    } finally {
      spyJamLoaded = true;
      spyJamLoading = false;
      notifyListeners();
    }
  }

  /// Tải sẵn kênh và tin nhắn gần đây của mọi máy chủ, để bấm vào kênh nào là
  /// hiện ngay kênh đó.
  Future<void> _preloadSpyJam() async {
    if (!rustReady || !authSession.authenticated) return;
    await loadSpyJam();
    if (_spyJamLoadFailed) return;
    final userId = authSession.userId;
    for (final server in [...spyServers]) {
      try {
        final channels =
            _spyServerChannelsCache[server.id] ??
            await _fetchSpyChannels(server.id);
        if (authSession.userId != userId) return;
        if (channels.isEmpty) continue;
        _spyServerChannelsCache[server.id] = channels;
        // Lõi Rust tải tin nhắn theo cả máy chủ, nên các kênh sau lấy từ bộ nhớ.
        for (final channel in channels) {
          final key = '${server.id}::${channel.id}';
          if (_chat.contains(key)) continue;
          await _chat.refresh(key);
          if (authSession.userId != userId) return;
        }
      } catch (_) {
        // Kênh chưa tải sẵn được sẽ tải khi người dùng mở.
      }
    }
  }

  bool _isValidCloudMedia(String raw) {
    return raw.startsWith('http://') ||
        raw.startsWith('https://') ||
        raw.startsWith('data:image/');
  }

  Future<void> syncCloudProfile() async {
    if (!rustReady || !authSession.authenticated) return;
    try {
      const selectCols =
          'id,username,display_name,avatar,banner,banner_color,bio,thought,accent_color,theme_mode,language';

      final selfId = authSession.userId.trim();
      final selfDisplayName = authSession.displayName.trim();
      final selfDisplayLower = selfDisplayName.toLowerCase();
      final emailPrefix = authSession.email.contains('@')
          ? authSession.email.split('@').first.trim().toLowerCase()
          : '';
      final parenMatch = RegExp(r'\(([^)]+)\)').firstMatch(selfDisplayName);
      final parenHandle = parenMatch?.group(1)?.trim().toLowerCase() ?? '';
      final compactDisplayName = selfDisplayLower.replaceAll(
        RegExp(r'\s+'),
        '',
      );

      Map<dynamic, dynamic>? matched;

      Future<List<dynamic>> fetchRows(String query) async {
        final body = await rust.supabaseGetProfiles(query: query);
        final decoded = jsonDecode(body);
        return decoded is List ? decoded : const [];
      }

      if (selfId.isNotEmpty) {
        final exactRows = await fetchRows(
          'select=$selectCols&id=eq.${Uri.encodeQueryComponent(selfId)}&limit=1',
        );
        if (exactRows.isNotEmpty && exactRows.first is Map) {
          matched = exactRows.first as Map;
        }
      }

      if (matched == null) {
        final rows = await fetchRows(
          'select=$selectCols&order=updated_at.desc&limit=100',
        );
        final maps = rows.whereType<Map>().toList();

        // Priority 1: exact id
        if (selfId.isNotEmpty) {
          for (final r in maps) {
            if (((r['id'] as String?)?.trim() ?? '') == selfId) {
              matched = r;
              break;
            }
          }
        }
        // Priority 2: exact display_name
        if (matched == null && selfDisplayLower.isNotEmpty) {
          for (final r in maps) {
            final dn = ((r['display_name'] as String?)?.trim() ?? '')
                .toLowerCase();
            if (dn == selfDisplayLower) {
              matched = r;
              break;
            }
          }
        }
        // Priority 3: username matches emailPrefix or parenthesized handle
        if (matched == null &&
            (emailPrefix.isNotEmpty || parenHandle.isNotEmpty)) {
          for (final r in maps) {
            final un = ((r['username'] as String?)?.trim() ?? '').toLowerCase();
            if (un.isEmpty) continue;
            if ((emailPrefix.isNotEmpty && un == emailPrefix) ||
                (parenHandle.isNotEmpty && un == parenHandle)) {
              matched = r;
              break;
            }
          }
        }
        // Priority 4: display_name contains parenHandle or username matches compactDisplayName
        if (matched == null) {
          for (final r in maps) {
            final dn = ((r['display_name'] as String?)?.trim() ?? '')
                .toLowerCase();
            final un = ((r['username'] as String?)?.trim() ?? '').toLowerCase();
            if (parenHandle.length >= 4 && dn.contains(parenHandle)) {
              matched = r;
              break;
            }
            if (compactDisplayName.isNotEmpty && un == compactDisplayName) {
              matched = r;
              break;
            }
          }
        }
      }

      if (matched == null) return;

      final cloudId = (matched['id'] as String?)?.trim() ?? '';
      final cloudAvatar = (matched['avatar'] as String?)?.trim() ?? '';
      final cloudBanner = (matched['banner'] as String?)?.trim() ?? '';
      final cloudBannerColor =
          (matched['banner_color'] as String?)?.trim() ?? '';
      final cloudUsername = (matched['username'] as String?)?.trim() ?? '';
      final cloudBio = (matched['bio'] as String?)?.trim() ?? '';
      final cloudThought = (matched['thought'] as String?)?.trim() ?? '';
      final cloudDisplay = (matched['display_name'] as String?)?.trim() ?? '';
      final cloudLang =
          (matched['language'] as String?)?.trim().toLowerCase() ?? '';
      var changed = false;

      if (cloudId.isNotEmpty && resolvedCloudUserId != cloudId) {
        resolvedCloudUserId = cloudId;
        changed = true;
      }

      if (cloudUsername.isNotEmpty && profileUsername != cloudUsername) {
        profileUsername = cloudUsername;
        changed = true;
      }
      if (cloudBio != profileBio) {
        profileBio = cloudBio;
        changed = true;
      }
      if (cloudThought != profileThought) {
        profileThought = cloudThought;
        changed = true;
      }
      if (cloudBannerColor.isNotEmpty &&
          profileBannerColor != cloudBannerColor) {
        profileBannerColor = cloudBannerColor;
        changed = true;
      }

      if (cloudAvatar.isNotEmpty &&
          _isValidCloudMedia(cloudAvatar) &&
          profileAvatarPath != cloudAvatar) {
        profileAvatarPath = cloudAvatar;
        changed = true;
      }
      if (cloudBanner.isNotEmpty &&
          _isValidCloudMedia(cloudBanner) &&
          profileBannerPath != cloudBanner) {
        profileBannerPath = cloudBanner;
        changed = true;
      }
      if (cloudDisplay.isNotEmpty &&
          (authSession.displayName.trim().isEmpty ||
              authSession.displayName.trim() == authSession.email.trim())) {
        authSession = AuthSessionDto(
          userId: authSession.userId,
          email: authSession.email,
          displayName: cloudDisplay,
          authenticated: authSession.authenticated,
        );
        changed = true;
      }
      if ((cloudLang == 'vi' || cloudLang == 'en') && locale != cloudLang) {
        locale = cloudLang;
        changed = true;
      }

      if (changed) {
        if (profileAvatarPath != null &&
            profileAvatarPath!.trim().isNotEmpty &&
            savedAccounts.isNotEmpty) {
          final emailLower = authSession.email.trim().toLowerCase();
          savedAccounts = savedAccounts.map((acc) {
            final match =
                emailLower.isNotEmpty &&
                acc.email.trim().toLowerCase() == emailLower;
            return match
                ? SavedAccountEntry(
                    identifier: acc.identifier,
                    displayName: authSession.displayName.trim().isNotEmpty
                        ? authSession.displayName.trim()
                        : acc.displayName,
                    email: acc.email,
                    provider: acc.provider,
                    avatarUrl: profileAvatarPath,
                    savedPassword: acc.savedPassword,
                  )
                : acc;
          }).toList();
          unawaited(_persistSavedAccounts());
        }
        _persistSettings();
        notifyListeners();
      }
      if (authSession.authenticated) {
        _startRealtimePresence();
      }
    } catch (_) {}
  }

  Future<void> _loadServerRoleMetadata() async {
    if (!rustReady || !authSession.authenticated) return;
    final res = await _postSignedApi('/api/community', {
      'action': 'fetch_servers_audit',
    });
    if (res == null || res['_httpError'] == true) return;

    void ingestServerMap(Map<dynamic, dynamic> rawData, {String? fallbackId}) {
      final id = ((rawData['id'] as String?)?.trim().isNotEmpty ?? false)
          ? (rawData['id'] as String).trim()
          : (fallbackId?.trim() ?? '');
      if (id.isEmpty || id == 'srv_none') return;
      if (rawData['deleted'] == true) {
        _serverRolesById.remove(id);
        _serverTagsById.remove(id);
        _memberTagIdsByServer.remove(id);
        _channelMetaByKey.removeWhere((k, _) => k.startsWith('$id::'));
        _rawServerDataById.remove(id);
        return;
      }
      _rawServerDataById[id] = Map<String, dynamic>.from(rawData);
      final ownerId = (rawData['owner_id'] as String?)?.trim() ?? '';
      final modIds = <String>{};
      final rawMods = rawData['moderator_ids'];
      if (rawMods is List) {
        for (final item in rawMods) {
          final uid = item?.toString().trim() ?? '';
          if (uid.isNotEmpty) modIds.add(uid);
        }
      }
      final memberIds = <String>{};
      for (final key in ['member_ids', 'members']) {
        final rawList = rawData[key];
        if (rawList is List) {
          for (final item in rawList) {
            if (item is String) {
              final uid = item.trim();
              if (uid.isNotEmpty) memberIds.add(uid);
            } else if (item is Map) {
              final uid =
                  (item['id'] ?? item['user_id'])?.toString().trim() ?? '';
              if (uid.isNotEmpty) memberIds.add(uid);
            }
          }
        }
      }
      _serverRolesById[id] = (
        ownerId: ownerId,
        modIds: modIds,
        memberIds: memberIds,
      );
      final rawTags = rawData['tags'];
      if (rawTags is List) {
        final parsedTags = <SpyJamTag>[];
        for (final t in rawTags) {
          if (t is! Map) continue;
          final tid = t['id']?.toString().trim() ?? '';
          final tname = t['name']?.toString().trim() ?? '';
          if (tid.isEmpty || tname.isEmpty) continue;
          final tcolor = t['color']?.toString().trim();
          final ticon = t['icon']?.toString().trim();
          parsedTags.add(
            SpyJamTag(
              id: tid,
              name: tname,
              color: (tcolor == null || tcolor.isEmpty) ? '#10B981' : tcolor,
              icon: (ticon == null || ticon.isEmpty) ? null : ticon,
            ),
          );
        }
        _serverTagsById[id] = parsedTags;
      }
      final rawMemberTags = rawData['member_tags'];
      if (rawMemberTags is Map) {
        final mtMap = <String, List<String>>{};
        rawMemberTags.forEach((k, v) {
          final uid = k?.toString().trim() ?? '';
          if (uid.isEmpty || v is! List) return;
          mtMap[uid] = v
              .map((e) => e?.toString().trim() ?? '')
              .where((e) => e.isNotEmpty)
              .toList();
        });
        _memberTagIdsByServer[id] = mtMap;
      }
      final rawChannels = rawData['channels'];
      if (rawChannels is List) {
        for (final ch in rawChannels) {
          if (ch is! Map) continue;
          final chId = ch['id']?.toString().trim() ?? '';
          final chName = ch['name']?.toString().trim() ?? '';
          final isRadio = ch['is_radio'] == true;
          final djBotId = ch['dj_bot_id']?.toString().trim();
          final botName = ch['custom_bot_name']?.toString().trim();
          final botAvatar = ch['custom_bot_avatar']?.toString().trim();
          final streamUrl = ch['custom_stream_url']?.toString().trim();
          final streamTitle = ch['custom_stream_title']?.toString().trim();
          final rawBackups = ch['custom_backup_streams'];
          final backups = <String>[];
          if (rawBackups is List) {
            for (final b in rawBackups) {
              final s = b?.toString().trim() ?? '';
              if (s.isNotEmpty) backups.add(s);
            }
          }
          if (!isRadio &&
              (djBotId == null || djBotId.isEmpty) &&
              (botName == null || botName.isEmpty) &&
              (streamUrl == null || streamUrl.isEmpty)) {
            continue;
          }
          final meta = SpyJamChannelMeta(
            isRadio:
                isRadio ||
                (djBotId != null && djBotId.isNotEmpty) ||
                (streamUrl != null && streamUrl.isNotEmpty),
            djBotId: (djBotId == null || djBotId.isEmpty) ? null : djBotId,
            botName: (botName == null || botName.isEmpty) ? null : botName,
            botAvatar: (botAvatar == null || botAvatar.isEmpty)
                ? null
                : botAvatar,
            streamUrl: (streamUrl == null || streamUrl.isEmpty)
                ? null
                : streamUrl,
            streamTitle: (streamTitle == null || streamTitle.isEmpty)
                ? null
                : streamTitle,
            backupStreams: backups,
          );
          if (chId.isNotEmpty) {
            _channelMetaByKey['$id::$chId'] = meta;
          }
          if (chName.isNotEmpty) {
            _channelMetaByKey['$id::name::${chName.toLowerCase()}'] = meta;
          }
        }
      }
    }

    final commRows = res['communityRows'];
    if (commRows is List) {
      for (final row in commRows) {
        if (row is! Map) continue;
        final rowId = (row['id'] as String?)?.trim();
        final sData = row['server_data'];
        Map<dynamic, dynamic>? dataMap;
        if (sData is Map) {
          dataMap = sData;
        } else if (sData is String) {
          try {
            final parsed = jsonDecode(sData);
            if (parsed is Map) dataMap = parsed;
          } catch (_) {}
        }
        if (dataMap != null) {
          ingestServerMap(dataMap, fallbackId: rowId);
        }
      }
    }

    final legRows = res['legacyRows'];
    if (legRows is List) {
      for (final row in legRows) {
        if (row is! Map) continue;
        final content = row['content'];
        if (content is! String) continue;
        try {
          final parsed = jsonDecode(content);
          if (parsed is Map) {
            ingestServerMap(parsed);
          }
        } catch (_) {}
      }
    }
    notifyListeners();
  }

  SpyJamChannelMeta? channelMetaFor(String serverId, SpyJamChannelDto ch) {
    return _channelMetaByKey['$serverId::${ch.id}'] ??
        _channelMetaByKey['$serverId::name::${ch.name.trim().toLowerCase()}'];
  }

  List<SpyJamTag> serverTagsFor(String serverId) {
    final map = <String, SpyJamTag>{
      for (final t in kDefaultServerTags) t.id: t,
    };
    final custom = _serverTagsById[serverId] ?? const <SpyJamTag>[];
    for (final t in custom) {
      map[t.id] = t;
    }
    return map.values.toList();
  }

  /// Thêm một sở thích riêng của máy chủ. `null` khi chưa lưu được.
  Future<SpyJamTag?> addServerTag(String serverId, String name) async {
    final tag = SpyJamTag(
      id: 'tag_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim(),
      color: '#9CA3AF',
    );
    final ok =
        !rustReady ||
        await _saveServerToCloud(serverId, (data) {
          final tags = data['tags'];
          data['tags'] = [
            if (tags is List) ...tags,
            {'id': tag.id, 'name': tag.name, 'color': tag.color},
          ];
        });
    if (!ok) return null;
    _serverTagsById[serverId] = [...?_serverTagsById[serverId], tag];
    notifyListeners();
    return tag;
  }

  List<String> mySelectedTagIdsForServer(String serverId) {
    final selfId = authSession.userId.trim();
    if (selfId.isEmpty) return const [];
    return _memberTagIdsByServer[serverId]?[selfId] ?? const [];
  }

  Future<bool> _saveServerToCloud(
    String serverId,
    void Function(Map<String, dynamic> data) mutate, {
    bool create = false,
    void Function(Map<String, dynamic>? res)? onFailed,
  }) async {
    if (!rustReady || !authSession.authenticated) return false;
    final existing = _rawServerDataById[serverId];
    // Chưa đọc được dữ liệu gốc mà vẫn lưu thì sẽ ghi đè mất kênh và vai trò.
    if (existing == null && !create) return false;
    final copy = existing != null
        ? Map<String, dynamic>.from(jsonDecode(jsonEncode(existing)) as Map)
        : <String, dynamic>{
            'id': serverId,
            'owner_id': authSession.userId.trim(),
            'channels': <Map<String, dynamic>>[],
            'tags': <Map<String, dynamic>>[],
            'member_tags': <String, List<String>>{},
          };
    mutate(copy);
    final res = await _postSignedApi('/api/community', {
      'action': 'save_server',
      'server': copy,
    });
    final ok = res != null && res['_httpError'] != true && res['ok'] == true;
    if (ok) {
      final serverData = res['server'];
      _rawServerDataById[serverId] = serverData is Map
          ? Map<String, dynamic>.from(serverData)
          : copy;
    } else {
      onFailed?.call(res);
    }
    return ok;
  }

  Future<bool> saveMemberTagsToCloud(
    String serverId,
    List<String> tagIds,
  ) async {
    final selfId = authSession.userId.trim();
    if (selfId.isNotEmpty) {
      _memberTagIdsByServer.putIfAbsent(serverId, () => {})[selfId] = [
        ...tagIds,
      ];
      _spyServerMembersCache.remove(serverId);
    }
    final ok = await _saveServerToCloud(serverId, (data) {
      final rawMt = data['member_tags'];
      final mt = rawMt is Map
          ? Map<String, dynamic>.from(rawMt)
          : <String, dynamic>{};
      if (selfId.isNotEmpty) {
        mt[selfId] = [...tagIds];
      }
      data['member_tags'] = mt;
    });
    if (ok) {
      unawaited(loadSpyJamMembers(serverId: serverId, forceRefresh: true));
    }
    notifyListeners();
    return ok;
  }

  Future<bool> updateRadioStationChannel({
    required String serverId,
    required String channelId,
    required String channelName,
    required String botName,
    String? botAvatar,
    String? streamUrl,
    String? streamTitle,
    List<String> backupStreams = const [],
  }) async {
    final existingMeta =
        _channelMetaByKey['$serverId::$channelId'] ??
        _channelMetaByKey['$serverId::name::${channelName.trim().toLowerCase()}'];
    final nextMeta = SpyJamChannelMeta(
      isRadio: true,
      djBotId: existingMeta?.djBotId ?? 'custom',
      botName: botName.trim().isEmpty ? null : botName.trim(),
      botAvatar: (botAvatar != null && botAvatar.trim().isNotEmpty)
          ? botAvatar.trim()
          : existingMeta?.botAvatar,
      streamUrl: (streamUrl != null && streamUrl.trim().isNotEmpty)
          ? streamUrl.trim()
          : null,
      streamTitle: (streamTitle != null && streamTitle.trim().isNotEmpty)
          ? streamTitle.trim()
          : null,
      backupStreams: backupStreams,
    );
    _channelMetaByKey['$serverId::$channelId'] = nextMeta;
    _channelMetaByKey['$serverId::name::${channelName.trim().toLowerCase()}'] =
        nextMeta;
    notifyListeners();

    return _saveServerToCloud(serverId, (data) {
      final rawChannels = data['channels'];
      final list = rawChannels is List
          ? rawChannels
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : <Map<String, dynamic>>[];
      var updated = false;
      for (final ch in list) {
        final idMatch = ch['id']?.toString().trim() == channelId;
        final nameMatch =
            ch['name']?.toString().trim().toLowerCase() ==
            channelName.trim().toLowerCase();
        if (idMatch || nameMatch) {
          ch['is_radio'] = true;
          ch['custom_bot_name'] = nextMeta.botName;
          ch['custom_bot_avatar'] = nextMeta.botAvatar;
          ch['custom_stream_url'] = nextMeta.streamUrl;
          ch['custom_stream_title'] = nextMeta.streamTitle;
          ch['custom_backup_streams'] = nextMeta.backupStreams;
          updated = true;
          break;
        }
      }
      if (!updated) {
        list.add({
          'id': channelId,
          'name': channelName,
          'type': 'voice',
          'is_radio': true,
          'dj_bot_id': nextMeta.djBotId,
          'custom_bot_name': nextMeta.botName,
          'custom_bot_avatar': nextMeta.botAvatar,
          'custom_stream_url': nextMeta.streamUrl,
          'custom_stream_title': nextMeta.streamTitle,
          'custom_backup_streams': nextMeta.backupStreams,
        });
      }
      data['channels'] = list;
    });
  }

  Set<String> _cachedFollowingIds = {};
  Set<String> _cachedFollowerIds = {};
  Set<String> _cachedDeclinedIds = {};
  bool _hasCachedFollowGraph = false;

  void _applyFollowGraphToMembers() {
    final pool = spyAllMembers.isNotEmpty ? spyAllMembers : spyMembers;
    if (!_hasCachedFollowGraph || pool.isEmpty) return;
    for (final m in pool) {
      final handle = m.username.toLowerCase();
      final iFollow = _cachedFollowingIds.contains(m.id);
      final followsMe = _cachedFollowerIds.contains(m.id);
      void mark(Set<String> set, bool on) =>
          on ? set.add(handle) : set.remove(handle);
      mark(spyFriendUsernames, iFollow && followsMe);
      mark(spySentRequestUsernames, iFollow && !followsMe);
      mark(
        spyPendingRequestUsernames,
        followsMe && !iFollow && !_cachedDeclinedIds.contains(m.id),
      );
    }
  }

  Future<void> loadCloudFollowGraph() async {
    if (!rustReady || !authSession.authenticated) return;
    if (spyAllMembers.isEmpty) {
      await loadSpyJamMembers(serverId: 'srv_spytify_official');
    }
    final res = await _postSignedApi('/api/community', {
      'action': 'fetch_follow_graph',
    });
    if (res == null || res['_httpError'] == true || res['ok'] != true) return;
    final followingIds = <String>{
      if (res['myFollowingIds'] is List)
        ...(res['myFollowingIds'] as List)
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty),
    };
    final followerIds = <String>{
      if (res['followersOfMe'] is List)
        ...(res['followersOfMe'] as List)
            .whereType<Map>()
            .map((m) => m['followerId']?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty),
    };
    // Nếu có bạn bè / lời mời không nằm trong top 500 hồ sơ vừa tải, tải bổ sung đúng ID đó.
    final knownIds = {
      for (final m in (spyAllMembers.isNotEmpty ? spyAllMembers : spyMembers))
        m.id,
    };
    final missingIds = <String>{...followingIds, ...followerIds}
        .where((id) => id.isNotEmpty && !knownIds.contains(id))
        .take(50)
        .toList();
    if (missingIds.isNotEmpty) {
      try {
        final safeIds = missingIds
            .where((id) => RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id))
            .join(',');
        if (safeIds.isNotEmpty) {
          final extraBody = await rust.supabaseGetProfiles(
            query:
                'select=id,username,display_name,avatar,banner,banner_color,bio,thought,updated_at&id=in.($safeIds)',
          );
          final extraDecoded = jsonDecode(extraBody);
          if (extraDecoded is List && extraDecoded.isNotEmpty) {
            final merged = <String, Map<String, dynamic>>{
              for (final p in (_cachedRawProfiles ?? const []))
                if ((p['id'] as String?)?.isNotEmpty == true)
                  p['id'] as String: p,
            };
            for (final raw in extraDecoded.whereType<Map>()) {
              final map = Map<String, dynamic>.from(raw);
              final id = (map['id'] as String?)?.trim() ?? '';
              if (id.isNotEmpty) merged[id] = map;
            }
            _cachedRawProfiles = merged.values.toList();
            _cachedRawProfilesAt = DateTime.now();
            await loadSpyJamMembers(serverId: 'srv_spytify_official');
          }
        }
      } catch (_) {}
    }
    final declined = await _loadDeclinedRequests();
    _cachedFollowingIds = followingIds;
    _cachedFollowerIds = followerIds;
    _cachedDeclinedIds = declined;
    _hasCachedFollowGraph = true;
    _applyFollowGraphToMembers();
    notifyListeners();
  }

  String dmRoomIdFor(String otherUserId) {
    final ids = [authSession.userId.trim(), otherUserId.trim()]..sort();
    return 'dm::dm_${ids[0]}_${ids[1]}';
  }

  /// Cache tin nhắn riêng theo userId đối phương để mở đoạn chat hiện ngay.
  final Map<String, List<SpyJamMessageDto>> dmMessagesCacheByUserId = {};

  /// Trả về `null` khi không tải được.
  Future<List<SpyJamMessageDto>?> fetchDmMessages(String otherUserId) async {
    if (!rustReady || !authSession.authenticated) return null;
    final roomId = dmRoomIdFor(otherUserId);
    try {
      final list = await rust.spyjamFetchMessages(channelId: roomId);
      dmMessagesCacheByUserId[otherUserId] = list;
      return list;
    } catch (_) {
      return null;
    }
  }

  Future<bool> sendDmMessage(String otherUserId, String text) async {
    final clean = text.trim();
    if (clean.isEmpty || !rustReady || !authSession.authenticated) return false;
    final roomId = dmRoomIdFor(otherUserId);
    try {
      await rust.spyjamSendMessage(
        channelId: roomId,
        body: clean,
        sharedAlbumCount: 0,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Người vừa nhắn riêng mà mình chưa mở đoạn chat.
  final Set<String> unreadDmUserIds = {};

  /// Số tin nhắn mới chưa đọc theo từng máy chủ.
  final Map<String, int> unreadCountByServerId = {};
  final Map<String, String> _lastSeenMessageIdByChannel = {};
  int _serverUnreadPollTick = 0;

  int unreadCountForServer(String serverId) =>
      unreadCountByServerId[serverId] ?? 0;

  void clearServerUnread(String serverId) {
    if (_dropServerUnread(serverId)) notifyListeners();
  }

  bool _dropServerUnread(String serverId) {
    _mentionCountByServerId.remove(serverId);
    return unreadCountByServerId.remove(serverId) != null;
  }

  /// Số lần mình được nhắc tên trong các tin chưa đọc.
  final Map<String, int> _mentionCountByServerId = {};

  int mentionCountForServer(String serverId) =>
      _mentionCountByServerId[serverId] ?? 0;

  /// Tin đã xét nhắc tên của từng kênh, để mỗi tin chỉ báo một lần.
  final Map<String, Set<String>> _mentionSeen = {};
  String? _lastMentionNotice;

  bool spyMessageMentionsMe(SpyJamMessageDto m, String serverId) {
    final selfId = authSession.userId.trim();
    if (selfId.isEmpty || m.senderId == selfId || !m.body.contains('@')) {
      return false;
    }
    return findSpyMentions(
      m.body,
      spyMembers.where((member) => member.id == selfId),
      everyone: managesServer(serverId, m.senderId),
    ).isNotEmpty;
  }

  /// Báo khi kênh đang mở có tin mới nhắc tên mình.
  void _noticeNewMentions(String key) {
    final serverId = activeServerId;
    if (serverId == null || key.startsWith('dm::')) return;
    final messages = _chat[key];
    final seen = _mentionSeen[key];
    _mentionSeen[key] = {for (final m in messages) m.id};
    if (seen == null) return;
    var count = 0;
    for (final m in messages) {
      if (seen.contains(m.id) || !spyMessageMentionsMe(m, serverId)) continue;
      // Tin gửi nhanh được đổi id khi máy chủ lưu xong.
      final notice = '${m.senderId}::${m.body}';
      if (notice == _lastMentionNotice) continue;
      _lastMentionNotice = notice;
      count++;
    }
    if (count == 0) return;
    if (spyPresenceStatus != 'dnd') {
      unawaited(VoiceSoundService.playMessageAlert());
    }
    if (section == NavSection.spyjam && !spyJamShowFriends) return;
    unreadCountByServerId.update(
      serverId,
      (n) => n + count,
      ifAbsent: () => count,
    );
    _mentionCountByServerId.update(
      serverId,
      (n) => n + count,
      ifAbsent: () => count,
    );
  }

  /// Ảnh vừa chụp hoặc sao chép, đã lưu thành tệp.
  Future<String?> clipboardImagePath() async {
    if (!rustReady) return null;
    try {
      return await rust.clipboardImagePath();
    } catch (_) {
      return null;
    }
  }

  /// Danh sách người đã nhắn tin riêng (kể cả chưa kết bạn), lưu trong SQLite
  /// bởi lõi Rust (`dm_contacts`), sắp xếp theo lần nhắn gần nhất ở đầu.
  final List<String> dmRecentContacts = [];
  String _loadedDmContactsUserId = '';

  String get _dmOwnerKey {
    final uid = authSession.userId.trim();
    return uid.isEmpty ? 'guest' : uid;
  }

  void ensureDmContactsLoaded() {
    final owner = _dmOwnerKey;
    if (_loadedDmContactsUserId == owner) return;
    _loadedDmContactsUserId = owner;
    dmRecentContacts.clear();
    if (!rustReady) return;
    unawaited(
      rust.dmListContacts(owner: owner).then((list) {
        if (_loadedDmContactsUserId != owner) return;
        dmRecentContacts
          ..clear()
          ..addAll(list);
        notifyListeners();
      }).catchError((_) {}),
    );
  }

  /// Lưu người nhận vào danh sách đoạn chat riêng trong SQLite Rust và đẩy lên đầu.
  void recordDmContactSent(String displayName) {
    final clean = displayName.trim();
    if (clean.isEmpty) return;
    final owner = _dmOwnerKey;
    _loadedDmContactsUserId = owner;
    dmRecentContacts.removeWhere((e) => e.toLowerCase() == clean.toLowerCase());
    dmRecentContacts.insert(0, clean);
    notifyListeners();
    if (rustReady) {
      unawaited(
        rust
            .dmRecordContact(owner: owner, displayName: clean)
            .then((list) {
              if (_loadedDmContactsUserId != owner) return;
              dmRecentContacts
                ..clear()
                ..addAll(list);
              notifyListeners();
            })
            .catchError((_) {}),
      );
    }
  }

  /// Cài đặt quyền riêng tư Spy Jam: không nhận tin nhắn & cuộc gọi từ người lạ.
  bool spyJamBlockStrangers = false;
  bool _privacyPrefsLoaded = false;

  File? _privacyPrefsFile() {
    final dir = AppPaths.dataDir;
    if (dir == null || dir.isEmpty) return null;
    return File('$dir${Platform.pathSeparator}ferrum_privacy_prefs.json');
  }

  void _ensurePrivacyPrefsLoaded() {
    if (_privacyPrefsLoaded) return;
    _privacyPrefsLoaded = true;
    try {
      final file = _privacyPrefsFile();
      if (file == null || !file.existsSync()) return;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map) {
        if (decoded['spyJamBlockStrangers'] is bool) {
          spyJamBlockStrangers = decoded['spyJamBlockStrangers'] as bool;
        }
        if (decoded['pauseInBackground'] is bool) {
          pauseInBackground = decoded['pauseInBackground'] as bool;
        }
      }
    } catch (_) {}
  }

  void _writePrivacyPrefs() {
    try {
      final file = _privacyPrefsFile();
      if (file != null) {
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(
          jsonEncode({
            'spyJamBlockStrangers': spyJamBlockStrangers,
            'pauseInBackground': pauseInBackground,
          }),
        );
      }
    } catch (_) {}
  }

  void setSpyJamBlockStrangers(bool enabled) {
    _ensurePrivacyPrefsLoaded();
    if (spyJamBlockStrangers == enabled) return;
    spyJamBlockStrangers = enabled;
    _writePrivacyPrefs();
    statusNotice = enabled
        ? tr(
            'Đã bật: không nhận tin nhắn và cuộc gọi từ người lạ.',
            'Enabled: blocking messages and calls from strangers.',
          )
        : tr(
            'Đã tắt chặn tin nhắn từ người lạ (gọi riêng vẫn cần kết bạn).',
            'Disabled stranger message block (private calls still require being friends).',
          );
    notifyListeners();
  }

  bool isSpyJamFriend({
    String? userId,
    String? username,
    SpyJamMember? member,
  }) {
    final directUser = (username ?? member?.username ?? '')
        .replaceFirst(RegExp(r'^@+'), '')
        .trim()
        .toLowerCase();
    if (directUser.isNotEmpty) {
      return spyFriendUsernames.contains(directUser);
    }
    final uid = (userId ?? member?.id ?? '').trim();
    if (uid.isEmpty) return false;
    final found = spyMembers.where((m) => m.id == uid).firstOrNull;
    if (found == null) return false;
    return spyFriendUsernames.contains(found.username.trim().toLowerCase());
  }

  int get unreadMessageCount =>
      unreadDmUserIds.length +
      joinRequests.length +
      unreadCountByServerId.values.fold<int>(0, (sum, n) => sum + n);

  void _handleDirectMessage(String senderId) {
    _ensurePrivacyPrefsLoaded();
    if (spyJamBlockStrangers && !isSpyJamFriend(userId: senderId)) {
      return;
    }
    final isNew = unreadDmUserIds.add(senderId);
    if (isNew && spyPresenceStatus != 'dnd') {
      unawaited(VoiceSoundService.playMessageAlert());
    }
    final sender = spyMembers.where((m) => m.id == senderId).firstOrNull;
    if (sender != null && sender.displayName.trim().isNotEmpty) {
      recordDmContactSent(sender.displayName);
      return;
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>?> _postDmAction(
    String action,
    String otherUserId, [
    Map<String, dynamic> extra = const {},
  ]) async {
    if (!authSession.authenticated) return null;
    final res = await _postSignedApi('/api/community', {
      'action': action,
      'roomId': dmRoomIdFor(otherUserId).substring('dm::'.length),
      ...extra,
    });
    return res == null || res['_httpError'] == true || res['ok'] != true
        ? null
        : res;
  }

  /// Giờ tự hủy của đoạn chat riêng, dùng chung cho cả hai người: 0 là tắt,
  /// -1 là 30 giây. Trả về `null` khi không đọc được.
  Future<int?> fetchDmAutoDelete(String otherUserId) async {
    final res = await _postDmAction('get_dm_auto_delete', otherUserId);
    return (res?['hours'] as num?)?.toInt();
  }

  Future<bool> setDmAutoDelete(String otherUserId, int hours) async =>
      await _postDmAction('set_dm_auto_delete', otherUserId, {
        'hours': hours,
      }) !=
      null;

  /// Xóa mọi tin của đoạn chat trên máy chủ, cho cả hai người.
  Future<bool> clearDmMessages(String otherUserId) async =>
      await _postDmAction('clear_dm', otherUserId) != null;

  /// Xóa các tin gửi trước [before] khỏi máy chủ.
  Future<bool> purgeDmMessages(String otherUserId, DateTime before) async =>
      await _postDmAction('purge_expired_messages', otherUserId, {
        'thresholdIso': before.toUtc().toIso8601String(),
      }) !=
      null;

  Future<String?> submitArtistProfile({
    required String stageName,
    required String bio,
    String? avatarPathOrUrl,
  }) async {
    final cleanName = stageName.trim();
    if (cleanName.length < 2) {
      return tr(
        'Tên nghệ sĩ phải có ít nhất 2 ký tự.',
        'The artist name needs at least 2 characters.',
      );
    }
    if (!rustReady || !authSession.authenticated) {
      return tr(
        'Vui lòng đăng nhập Spytify trước khi đăng ký Artist.',
        'Sign in to Spytify before applying as an Artist.',
      );
    }
    String? avatarUrl;
    final rawAvatar = avatarPathOrUrl?.trim() ?? '';
    if (rawAvatar.startsWith('http://') || rawAvatar.startsWith('https://')) {
      avatarUrl = rawAvatar;
    } else if (rawAvatar.isNotEmpty) {
      avatarUrl = await uploadImageToR2(
        folder: 'artists',
        scope: authSession.userId.trim(),
        filePath: rawAvatar,
      );
      if (avatarUrl == null) return uploadError;
    }
    final res = await _postSignedApi('/api/catalog', {
      'action': 'submit_artist_profile',
      'stageName': cleanName,
      'bio': bio.trim(),
      if (avatarUrl != null && avatarUrl.isNotEmpty) 'avatarUrl': avatarUrl,
    });
    if (res == null) {
      return tr(
        'Không thể kết nối Spytify Catalog API.',
        "Couldn't reach the Spytify Catalog API.",
      );
    }
    if (res['_httpError'] == true || res['ok'] != true) {
      final err = res['error']?.toString().trim();
      return (err != null && err.isNotEmpty)
          ? err
          : tr(
              'Gửi hồ sơ Artist thất bại.',
              "Couldn't send the Artist profile.",
            );
    }
    statusNotice = tr(
      'Đã gửi hồ sơ Artist "$cleanName" chờ xét duyệt.',
      'Artist profile "$cleanName" sent for review.',
    );
    notifyListeners();
    return null;
  }

  bool get isSpytifyAdmin {
    if (!authSession.authenticated) return false;
    final uid = authSession.userId.trim();
    final email = authSession.email.trim().toLowerCase();
    final user = profileUsername.trim().toLowerCase();
    final name = authSession.displayName.trim().toLowerCase();
    return uid == 'usr_ea9b7b2f6f64c38be1' ||
        uid == 'usr_9481e0971887170122' ||
        email == 'lenguyenminhtriet2077@gmail.com' ||
        email == 'spytifycorp@gmail.com' ||
        user == 'anhdangtutien' ||
        user == 'spytifycorp' ||
        user == 'spytifyadminstration' ||
        user == 'spytifyadministration' ||
        name == 'anhdangtutien' ||
        name == 'spytify administration' ||
        name == 'spytifyadminstration';
  }

  String _rawCatalogTrackId(String trackId) {
    final clean = trackId.trim();
    return clean.startsWith('cat_') ? clean.substring(4) : clean;
  }

  Future<
    ({
      bool isAdmin,
      List<Map<String, dynamic>> artistSubmissions,
      List<Map<String, dynamic>> pendingTracks,
      String? error,
    })
  >
  fetchAdminCatalogRequests() async {
    if (!rustReady || !authSession.authenticated) {
      return (
        isAdmin: false,
        artistSubmissions: const <Map<String, dynamic>>[],
        pendingTracks: const <Map<String, dynamic>>[],
        error: tr('Vui lòng đăng nhập tài khoản Admin.', 'Please sign in as an Admin.'),
      );
    }
    final res = await _postSignedApi('/api/catalog', {
      'action': 'list_catalog',
      'includeDrafts': true,
    });
    if (res == null) {
      return (
        isAdmin: false,
        artistSubmissions: const <Map<String, dynamic>>[],
        pendingTracks: const <Map<String, dynamic>>[],
        error: tr('Không thể kết nối Spytify Catalog API.', "Couldn't reach Spytify Catalog API."),
      );
    }
    if (res['_httpError'] == true || res['ok'] != true) {
      return (
        isAdmin: false,
        artistSubmissions: const <Map<String, dynamic>>[],
        pendingTracks: const <Map<String, dynamic>>[],
        error: res['error']?.toString() ??
            tr('Không tải được danh sách chờ duyệt.', "Couldn't load review queue."),
      );
    }
    final rawArtists = (res['artistSubmissions'] as List?) ?? const [];
    final artistSubmissions = [
      for (final item in rawArtists)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
    final rawTracks = (res['tracks'] as List?) ?? const [];
    final pendingTracks = [
      for (final item in rawTracks)
        if (item is Map &&
            (item['status']?.toString().toLowerCase() == 'pending' ||
                item['status']?.toString().toLowerCase() == 'changes_requested'))
          Map<String, dynamic>.from(item),
    ];
    return (
      isAdmin: res['isAdmin'] == true,
      artistSubmissions: artistSubmissions,
      pendingTracks: pendingTracks,
      error: null,
    );
  }

  Future<String?> reviewArtistSubmission({
    required String artistId,
    required String decision,
    String note = '',
  }) async {
    final res = await _postSignedApi('/api/catalog', {
      'action': 'review_artist_profile',
      'artistId': artistId,
      'decision': decision,
      if (note.trim().isNotEmpty) 'note': note.trim(),
    });
    if (res == null || res['_httpError'] == true || res['ok'] != true) {
      return res?['error']?.toString() ??
          tr('Chưa duyệt được hồ sơ Artist.', "Couldn't review Artist profile.");
    }
    unawaited(loadCatalog());
    return null;
  }

  Future<String?> reviewCatalogTrack({
    required String trackId,
    required String decision,
    String note = '',
  }) async {
    final res = await _postSignedApi('/api/catalog', {
      'action': 'review_track',
      'trackId': _rawCatalogTrackId(trackId),
      'decision': decision,
      if (note.trim().isNotEmpty) 'note': note.trim(),
    });
    if (res == null || res['_httpError'] == true || res['ok'] != true) {
      return res?['error']?.toString() ??
          tr('Chưa cập nhật được trạng thái bài hát.', "Couldn't review track.");
    }
    unawaited(loadCatalog());
    return null;
  }

  Future<String?> updateCatalogTrack({
    required String trackId,
    String? title,
    String? artist,
    String? album,
  }) async {
    if (!rustReady || !authSession.authenticated) {
      return tr('Vui lòng đăng nhập tài khoản Admin.', 'Please sign in as an Admin.');
    }
    final res = await _postSignedApi('/api/catalog', {
      'action': 'update_track',
      'trackId': _rawCatalogTrackId(trackId),
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      if (artist != null && artist.trim().isNotEmpty) 'artist': artist.trim(),
      if (album != null && album.trim().isNotEmpty) 'album': album.trim(),
    });
    if (res == null || res['_httpError'] == true || res['ok'] != true) {
      return res?['error']?.toString() ??
          tr('Chưa cập nhật được thông tin bài hát.', "Couldn't update track.");
    }
    unawaited(loadCatalog());
    return null;
  }

  Future<String?> deleteCatalogTrack(String trackId) async {
    if (!rustReady || !authSession.authenticated) {
      return tr('Vui lòng đăng nhập tài khoản Admin.', 'Please sign in as an Admin.');
    }
    final res = await _postSignedApi('/api/catalog', {
      'action': 'delete_track',
      'trackId': _rawCatalogTrackId(trackId),
    });
    if (res == null || res['_httpError'] == true || res['ok'] != true) {
      return res?['error']?.toString() ??
          tr('Chưa xóa được bài hát.', "Couldn't delete track.");
    }
    unawaited(loadCatalog());
    return null;
  }

  Future<String?> deleteCatalogAlbum(String albumId) async {
    if (!rustReady || !authSession.authenticated) {
      return tr('Vui lòng đăng nhập tài khoản Admin.', 'Please sign in as an Admin.');
    }
    final res = await _postSignedApi('/api/catalog', {
      'action': 'delete_album',
      'albumId': albumId.trim(),
    });
    if (res == null || res['_httpError'] == true || res['ok'] != true) {
      return res?['error']?.toString() ??
          tr('Chưa xóa được album.', "Couldn't delete album.");
    }
    if (selectedCatalogAlbumId == albumId.trim()) {
      selectedCatalogAlbumId = null;
      notifyListeners();
    }
    unawaited(loadCatalog());
    return null;
  }

  Future<void> fetchSecurityStatus() async {
    if (!rustReady || !authSession.authenticated) return;
    final res = await _postSignedApi('/api/account', {
      'action': 'get_security_status',
    });
    if (res == null || res['_httpError'] == true) return;
    final enabled =
        res['twoFactorEnabled'] == true || res['two_factor_enabled'] == true;
    if (twoFactorEnabled != enabled) {
      twoFactorEnabled = enabled;
      notifyListeners();
    }
  }

  Future<String?> setTwoFactorCloud({
    required bool enabled,
    String? secret,
    String? code,
  }) async {
    if (!rustReady || !authSession.authenticated) {
      return tr(
        'Vui lòng đăng nhập trước khi thay đổi 2FA.',
        'Sign in before changing two-step verification.',
      );
    }
    final res = await _postSignedApi('/api/account', {
      'action': 'set_two_factor',
      'enabled': enabled,
      if (secret != null && secret.trim().isNotEmpty) 'secret': secret.trim(),
      if (code != null && code.trim().isNotEmpty) 'code': code.trim(),
      'scope': 'both',
    });
    if (res == null) {
      return tr(
        'Không thể kết nối máy chủ bảo mật.',
        "Couldn't reach the security server.",
      );
    }
    if (res['_httpError'] == true || res['ok'] != true) {
      final err = res['error']?.toString().trim();
      // Máy chủ báo mã sai bằng tiếng Anh, lõi Rust chỉ chuyển lại câu đó.
      if (err != null && err.contains('authenticator code')) {
        if (enabled && res['status'] == 403) {
          twoFactorEnabled = true;
          _clearTotpSetup();
          notifyListeners();
          return tr(
            'Xác thực hai lớp đang bật sẵn. Muốn đổi khóa thì tắt trước.',
            'Two-step verification is already on. Turn it off to change the key.',
          );
        }
        return tr('Mã chưa đúng, thử lại nhé.', 'Wrong code. Try again.');
      }
      return (err != null && err.isNotEmpty)
          ? err
          : tr(
              'Cập nhật 2FA thất bại.',
              "Couldn't update two-step verification.",
            );
    }
    twoFactorEnabled = enabled;
    _clearTotpSetup();
    statusNotice = enabled
        ? tr(
            'Đã bật xác thực 2FA trên Cloud.',
            'Two-step verification is on in the Cloud.',
          )
        : tr('Đã tắt 2FA.', 'Two-step verification is off.');
    notifyListeners();
    return null;
  }

  Future<void> tuneIntoRadioChannel(SpyJamChannelDto ch) async {
    _botShareIdleTimer?.cancel();
    _botShareIdleTimer = null;
    final switchingRoom = !inVoiceCall || voiceChannelId != ch.id;
    // Cả phòng đang nghe bot thì mở lại phòng không được đổi nhạc của riêng ai.
    if (!switchingRoom && isRoomBotActive) return;
    if (switchingRoom) {
      _clearRadioBotState();
      _roomBotClock.reset();
      inVoiceCall = true;
      voiceRoomName = ch.name;
      voiceChannelId = ch.id;
      _voiceServerId = ch.serverId;
      livekitStatus = rustReady
          ? tr('Đang lấy token LiveKit...', 'Getting a LiveKit token...')
          : 'Preview';
      if (rustReady) {
        unawaited(VoiceSoundService.stopRingtone());
        unawaited(VoiceSoundService.playJoin());
        _connectVoiceRoom('spytify_srv_${ch.serverId}_${ch.id}', ch.serverId);
      }
      _syncPresenceRoom();
      _syncRoomChat();
    }
    final meta = channelMetaFor(ch.serverId, ch);
    final url = meta?.resolvedStreamUrl;
    if (meta == null || !meta.isRadio || url == null || url.isEmpty) {
      _clearRadioBotState();
      notifyListeners();
      return;
    }
    final cleanTitle =
        (meta.streamTitle != null && meta.streamTitle!.trim().isNotEmpty)
        ? meta.streamTitle!.trim()
        : (meta.preset?.subtitle.isNotEmpty == true
              ? meta.preset!.subtitle
              : ch.name);
    activeRadioChannelId = ch.id;
    activeRadioServerId = ch.serverId;
    activeRadioBotName = meta.resolvedBotName;
    activeRadioBotId = null;
    activeRadioBotAvatar = meta.botAvatar;
    activeRadioStreamTitle = cleanTitle;
    activeRadioStreamUrl = url;
    activeRadioIsStation = true;
    activeRadioVoiceRoomName = ch.name;
    activeRadioStartedAt = DateTime.now();
    _syncPresenceActivity();
    notifyListeners();
  }

  void _clearRadioBotState() {
    _roomBotStartTimer?.cancel();
    _roomBotStartTimer = null;
    _roomBotStartsHere = false;
    _radioBotPausedAt = null;
    activeRadioChannelId = null;
    activeRadioServerId = null;
    activeRadioBotName = null;
    activeRadioBotId = null;
    _musicBotServerId = null;
    activeRadioBotAvatar = null;
    activeRadioStreamTitle = null;
    activeRadioStreamUrl = null;
    activeRadioIsStation = false;
    activeRadioVoiceRoomName = null;
    activeRadioStartedAt = null;
    radioBotQueue.clear();
    radioBotQueueIndex = 0;
    _syncPresenceActivity();
  }

  /// Giữ trạng thái bot Rythm trong phòng cho đến khi phát hết bài hiện tại,
  /// tránh trường hợp chỉ có 1 người nghe thoát ra vào lại là mất bot ngay.
  final Map<
    String,
    ({
      String botId,
      String botName,
      String? botAvatar,
      String serverId,
      String channelId,
      String roomName,
      String title,
      String url,
      DateTime? startedAt,
      Duration? pausedAt,
      List<TrackItem> queue,
      int queueIndex,
      DateTime expiresAt,
    })
  >
  _retainedRoomBots = {};

  String? _roomBotRetentionKey(String? serverId, String? channelId) {
    final sid = serverId?.trim() ?? '';
    final cid = channelId?.trim() ?? '';
    if (sid.isEmpty || cid.isEmpty) return null;
    return '$sid::$cid';
  }

  void _retainRoomBotIfPlaying({
    required String? serverId,
    required String? channelId,
    required String roomName,
  }) {
    if (!isRoomBotActive) return;
    final botId = activeRadioBotId;
    final url = activeRadioStreamUrl;
    final key = _roomBotRetentionKey(serverId, channelId);
    if (botId == null || url == null || url.isEmpty || key == null) return;
    final currentTrack =
        (radioBotQueueIndex >= 0 && radioBotQueueIndex < radioBotQueue.length)
        ? radioBotQueue[radioBotQueueIndex]
        : null;
    final durSec =
        (currentTrack != null && currentTrack.durationSecs > BigInt.zero)
        ? currentTrack.durationSecs.toInt()
        : 240;
    final elapsedSec = activeRadioStartedAt == null
        ? 0
        : DateTime.now().difference(activeRadioStartedAt!).inSeconds;
    final remainingSec = _radioBotPausedAt != null
        ? 300
        : (durSec - elapsedSec).clamp(15, 3600);
    _retainedRoomBots[key] = (
      botId: botId,
      botName: activeRadioBotName ?? 'Rhythm',
      botAvatar: activeRadioBotAvatar,
      serverId: serverId!,
      channelId: channelId!,
      roomName: roomName,
      title: activeRadioStreamTitle ?? '',
      url: url,
      startedAt: activeRadioStartedAt,
      pausedAt: _radioBotPausedAt,
      queue: List<TrackItem>.from(radioBotQueue),
      queueIndex: radioBotQueueIndex,
      expiresAt: DateTime.now().add(Duration(seconds: remainingSec)),
    );
  }

  void _restoreRetainedRoomBot(String? serverId, String? channelId) {
    final key = _roomBotRetentionKey(serverId, channelId);
    if (key == null) return;
    final saved = _retainedRoomBots[key];
    if (saved == null) return;
    if (DateTime.now().isAfter(saved.expiresAt)) {
      _retainedRoomBots.remove(key);
      return;
    }
    activeRadioChannelId = saved.channelId;
    activeRadioServerId = saved.serverId;
    activeRadioBotName = saved.botName;
    activeRadioBotId = saved.botId;
    _musicBotServerId = saved.serverId;
    activeRadioBotAvatar = saved.botAvatar;
    activeRadioStreamTitle = saved.title;
    activeRadioStreamUrl = saved.url;
    activeRadioIsStation = false;
    activeRadioVoiceRoomName = saved.roomName;
    activeRadioStartedAt = saved.startedAt;
    _radioBotPausedAt = saved.pausedAt;
    radioBotQueue
      ..clear()
      ..addAll(saved.queue);
    radioBotQueueIndex = saved.queueIndex;
    _syncPresenceActivity();
  }

  /// Dừng bot. Bot theo yêu cầu thì dừng cho cả phòng.
  void _stopRoomBot() {
    final shared = activeRadioBotId != null;
    final key = _roomBotRetentionKey(_voiceServerId, voiceChannelId);
    if (key != null) _retainedRoomBots.remove(key);
    _clearRadioBotState();
    if (shared) _shareRoomBot();
  }

  /// Cho [bot] phát [url] trong phòng đang ở và báo cho cả phòng.
  void _startRoomBot(
    SpyMusicBot bot, {
    required String title,
    required String url,
  }) {
    activeRadioChannelId =
        activeRadioChannelId ?? activeChannelId ?? 'voice_bot';
    activeRadioServerId = activeRadioServerId ?? activeServerId;
    activeRadioBotName = bot.name;
    activeRadioBotId = bot.id;
    _musicBotServerId = activeServerId;
    activeRadioBotAvatar = bot.avatarUrl;
    activeRadioIsStation = false;
    activeRadioVoiceRoomName = voiceRoomName;
    _playRoomBotTrack(title: title, url: url);
  }

  void _playRoomBotTrack({required String title, required String url}) {
    activeRadioStreamTitle = title;
    activeRadioStreamUrl = url;
    radioBotMuted = false;
    _radioBotPausedAt = null;
    _roomBotStartsHere = sendToRoom != null;
    activeRadioStartedAt = _roomBotStartsHere ? null : DateTime.now();
    _waitForRoomBotStart();
    _syncPresenceActivity();
    _shareRoomBot();
  }

  /// Máy gọi bot có thể rời phòng hoặc không tải được bài, nên không chờ mãi.
  void _waitForRoomBotStart() {
    _roomBotStartTimer?.cancel();
    _roomBotStartTimer = activeRadioStartedAt != null || radioBotPaused
        ? null
        : Timer(const Duration(seconds: 15), _beginRoomBotTrack);
  }

  void _beginRoomBotTrack() {
    _roomBotStartTimer?.cancel();
    _roomBotStartTimer = null;
    final here = _roomBotStartsHere;
    _roomBotStartsHere = false;
    if (activeRadioStartedAt != null || !isRoomBotActive) return;
    if (!radioBotPaused) activeRadioStartedAt = DateTime.now();
    if (here) _shareRoomBot();
    notifyListeners();
  }

  /// Trình phát đã tải xong bài của bot.
  void radioBotLoaded() {
    if (_roomBotStartsHere) _beginRoomBotTrack();
  }

  /// Trình phát đã hết bài của bot.
  void radioBotEnded() {
    if (isRoomBotActive) unawaited(skipRadioBotTrack());
  }

  /// Tạm dừng hoặc phát tiếp bot cho cả phòng. Trạm radio không dừng được nên
  /// chỉ tắt tiếng trên máy này.
  void setRoomBotPaused(bool paused) {
    if (!isRoomBotActive) {
      setRadioBotMuted(paused);
      return;
    }
    if (paused == radioBotPaused) return;
    if (paused) {
      _radioBotPausedAt = radioBotPosition;
    } else {
      activeRadioStartedAt = DateTime.now().subtract(radioBotPosition);
      _radioBotPausedAt = null;
    }
    _roomBotStartsHere = false;
    _waitForRoomBotStart();
    _shareRoomBot();
    notifyListeners();
  }

  void _shareRoomBot() {
    _roomBotClock.advance();
    _sendRoomBot();
  }

  void _sendRoomBot({String? to}) {
    final send = sendToRoom;
    if (send == null || !_roomBotClock.started) return;
    final videoId = YoutubeVideoResolver.extractVideoId(
      activeRadioStreamUrl ?? '',
    );
    final playback = !isRoomBotActive || videoId == null
        ? null
        : RoomBotPlayback(
            botId: activeRadioBotId!,
            serverId: _musicBotServerId,
            name: activeRadioBotName ?? '',
            avatarUrl: activeRadioBotAvatar,
            title: activeRadioStreamTitle ?? '',
            videoId: videoId,
            position: activeRadioStartedAt == null && !radioBotPaused
                ? null
                : radioBotPosition,
            paused: radioBotPaused,
            queue: radioBotQueue,
            queueIndex: radioBotQueueIndex,
          );
    send({
      'type': 'bot',
      ..._roomBotClock.toJson(),
      'playback': playback?.toJson(),
    }, to: to);
  }

  /// Vừa vào hoặc vừa nối lại phòng: hỏi bot đang phát gì, và báo bot của mình.
  void roomBotConnected() {
    sendToRoom?.call({'type': 'botAsk'});
    _sendRoomBot();
  }

  /// Sự kiện đồng bộ Xem YouTube cùng nhau trong phòng thoại qua LiveKit DataChannel.
  final ValueNotifier<
    ({
      String videoId,
      bool? playing,
      double? positionSec,
      String by,
      DateTime at,
    })?
  >
  watchPartySync = ValueNotifier(null);

  void broadcastWatchPartyVideo(String videoId) =>
      broadcastWatchPartyState(videoId: videoId, playing: true, positionSec: 0);

  void broadcastWatchPartyState({
    required String videoId,
    bool? playing,
    double? positionSec,
  }) {
    final clean = videoId.trim();
    if (clean.isEmpty || !inVoiceCall) return;
    watchPartySync.value = (
      videoId: clean,
      playing: playing,
      positionSec: positionSec,
      by: effectivePresenceUserId,
      at: DateTime.now(),
    );
    sendToRoom?.call({
      'type': 'watchParty',
      'videoId': clean,
      'playing': ?playing,
      'positionSec': ?positionSec,
    });
  }

  /// Tin của một người cùng phòng, đã qua LiveKit nên [from] là thật.
  void handleRoomMessage(String from, Object? message) {
    if (message is! Map || !inVoiceCall) return;
    if (message['type'] == 'chatDelta') {
      final chatKey = (message['chatKey'] as String?)?.trim() ?? '';
      final rawDelta = message['delta'];
      if (chatKey.isNotEmpty && rawDelta is Map) {
        _applyIncomingChatDelta(
          chatKey,
          Map<String, dynamic>.from(rawDelta),
          verifiedFrom: from,
        );
      }
      return;
    }
    if (message['type'] == 'watchParty') {
      final vid = (message['videoId'] as String?)?.trim() ?? '';
      if (vid.isNotEmpty) {
        final playing = message['playing'] is bool
            ? message['playing'] as bool
            : null;
        final pos = message['positionSec'] is num
            ? (message['positionSec'] as num).toDouble()
            : null;
        watchPartySync.value = (
          videoId: vid,
          playing: playing,
          positionSec: pos,
          by: from,
          at: DateTime.now(),
        );
        notifyListeners();
      }
      return;
    }
    if (message['type'] == 'botAsk') {
      _sendRoomBot(to: from);
      final wp = watchPartySync.value;
      if (wp != null && wp.videoId.isNotEmpty) {
        final elapsed = wp.playing == true
            ? DateTime.now().difference(wp.at).inMilliseconds / 1000.0
            : 0.0;
        final livePos = (wp.positionSec ?? 0.0) + elapsed;
        sendToRoom?.call(
          {
            'type': 'watchParty',
            'videoId': wp.videoId,
            if (wp.playing != null) 'playing': wp.playing,
            'positionSec': livePos,
          },
          to: from,
        );
      }
      return;
    }
    if (message['type'] != 'bot') return;
    final playback = RoomBotPlayback.fromJson(message['playback']);
    if (playback == null && message['playback'] != null) return;
    if (!_roomBotClock.accept(message['rev'], message['by'])) return;
    if (playback == null) {
      // Bot nghỉ thì trạm radio của phòng, nếu có, vẫn phát tiếp.
      if (!activeRadioIsStation) _clearRadioBotState();
      notifyListeners();
      return;
    }
    // Tắt tiếng là chuyện của riêng từng máy, nên bài mới giữ nguyên.
    if (!isRoomBotActive) radioBotMuted = voiceDeafened;
    _roomBotStartsHere = false;
    activeRadioChannelId = voiceChannelId ?? 'voice_bot';
    activeRadioServerId = _voiceServerId;
    activeRadioBotName = playback.name.isEmpty ? 'Music Bot' : playback.name;
    activeRadioBotId = playback.botId;
    _musicBotServerId = playback.serverId;
    activeRadioBotAvatar = playback.avatarUrl;
    activeRadioStreamTitle = playback.title;
    activeRadioStreamUrl = playback.url;
    activeRadioIsStation = false;
    activeRadioVoiceRoomName = voiceRoomName;
    radioBotQueue
      ..clear()
      ..addAll(playback.queue);
    radioBotQueueIndex = playback.queueIndex;
    final position = playback.position;
    _radioBotPausedAt = playback.paused ? position ?? Duration.zero : null;
    activeRadioStartedAt = position == null
        ? null
        : DateTime.now().subtract(position);
    _waitForRoomBotStart();
    _syncPresenceActivity();
    notifyListeners();
  }

  /// Mã bot máy này đang dùng, để máy khác biết bot bận.
  String? get _activeBotKey {
    final server = _musicBotServerId, bot = activeRadioBotId;
    return isRoomBotActive && server != null && bot != null
        ? musicBotKey(server, bot)
        : null;
  }

  /// Câu báo khi [bot] đang phát ở phòng khác, hoặc null khi gọi được.
  String? _musicBotBusyNotice(SpyMusicBot bot) {
    final server = activeServerId;
    if (server == null) return null;
    final key = musicBotKey(server, bot.id);
    final voiceServer = _voiceServerId, voiceChannel = voiceChannelId;
    final here = voiceServer == null || voiceChannel == null
        ? null
        : listeningRoomKey(voiceServer, voiceChannel);
    final rooms = {
      for (final peer in _presenceService.onlinePeers)
        if (peer.botKey == key && peer.roomKey != null) peer.roomKey!,
    };
    if (rooms.isEmpty || rooms.contains(here)) return null;
    final room = spyChannels
        .where((ch) => rooms.contains(listeningRoomKey(server, ch.id)))
        .firstOrNull
        ?.name;
    return room == null
        ? tr(
            '${bot.name} đang phát nhạc ở phòng khác nên chưa dùng được. Hãy gọi bot khác hoặc chờ bot rảnh.',
            "${bot.name} is playing in another room, so you can't use it yet. Call another bot or wait until it's free.",
          )
        : tr(
            '${bot.name} đang phát nhạc ở phòng "$room" nên chưa dùng được. Hãy gọi bot khác hoặc chờ bot rảnh.',
            '${bot.name} is playing in "$room", so you can\'t use it yet. Call another bot or wait until it\'s free.',
          );
  }

  void setRadioBotVolume(double v) {
    final next = v.clamp(0.0, 1.0);
    if ((next - radioBotVolume).abs() < 0.005) return;
    radioBotVolume = next;
    if (next > 0 && radioBotMuted) {
      radioBotMuted = false;
    }
    notifyListeners();
  }

  /// Đang xem phòng nghe trong Spy Jam. Phòng có thanh điều khiển riêng nên
  /// khung app ẩn trình phát, và cả menu dưới trên điện thoại.
  bool get inListeningRoom =>
      _listeningRoomOpen &&
      inVoiceCall &&
      section == NavSection.spyjam &&
      !spyJamShowFriends &&
      spyServers.isNotEmpty;

  bool spyJamMobileFullScreenChat = false;

  void setSpyJamMobileFullScreenChat(bool open) {
    if (spyJamMobileFullScreenChat == open) return;
    spyJamMobileFullScreenChat = open;
    notifyListeners();
  }

  /// Trên máy tính, ô nhắn tin của Spy Jam đang chiếm góc dưới bên phải.
  bool spyJamChatInCorner = false;

  void setSpyJamChatInCorner(bool inCorner) {
    if (spyJamChatInCorner == inCorner) return;
    spyJamChatInCorner = inCorner;
    notifyListeners();
  }

  void setListeningRoomOpen(bool open) {
    if (_listeningRoomOpen == open) return;
    _listeningRoomOpen = open;
    _syncRoomChat();
    notifyListeners();
  }

  /// Mở lại phòng thoại đang nghe, kể cả khi đang xem máy chủ khác.
  Future<void> openCurrentListeningRoom() async {
    final serverId = _voiceServerId;
    if (serverId != null && serverId != activeServerId) {
      await selectServer(serverId);
    }
    if (inVoiceCall) setListeningRoomOpen(true);
  }

  /// Mỗi phòng thoại có đoạn chat riêng, lưu theo mã của phòng. Mở phòng thì
  /// hiện đoạn chat đó, thu nhỏ hoặc rời phòng thì trở về kênh chữ trước đó.
  void _syncRoomChat() {
    final inRoom =
        _listeningRoomOpen && inVoiceCall && _voiceServerId == activeServerId;
    final active = spyChannels
        .where((ch) => ch.id == activeChannelId)
        .firstOrNull;
    final String? target;
    if (inRoom && voiceChannelId != null) {
      if (active != null && active.kind == 'text') {
        _textChannelBeforeRoom = active.id;
      }
      target = voiceChannelId;
    } else {
      if (active == null || active.kind == 'text') return;
      final texts = spyChannels.where((ch) => ch.kind == 'text');
      target =
          (texts.where((ch) => ch.id == _textChannelBeforeRoom).firstOrNull ??
                  texts.firstOrNull)
              ?.id;
    }
    if (target == null || target == activeChannelId) return;
    unawaited(selectChannel(target).catchError((_) {}));
  }

  void setRadioBotMuted(bool muted) {
    if (radioBotMuted == muted) return;
    radioBotMuted = muted;
    notifyListeners();
  }

  void toggleRadioBotMute() {
    radioBotMuted = !radioBotMuted;
    notifyListeners();
  }

  void stopRadioBot() {
    _botShareIdleTimer?.cancel();
    _botShareIdleTimer = null;
    radioBotScreenSharing = false;
    if (activeRadioStreamUrl == null && activeRadioChannelId == null) return;
    _stopRoomBot();
    notifyListeners();
  }

  void requestRadioBotScreenShare() {
    if (!isRadioBotActive) return;
    _botShareIdleTimer?.cancel();
    _botShareIdleTimer = null;
    if (radioBotScreenSharing) return;
    radioBotScreenSharing = true;
    notifyListeners();
  }

  void stopRadioBotScreenShare() {
    _botShareIdleTimer?.cancel();
    _botShareIdleTimer = null;
    if (!radioBotScreenSharing) return;
    radioBotScreenSharing = false;
    notifyListeners();
  }

  void toggleRadioBotScreenShare() {
    if (radioBotScreenSharing) {
      stopRadioBotScreenShare();
    } else {
      requestRadioBotScreenShare();
    }
  }

  void updateCustomBotConfig({
    required String name,
    required String prefix,
    String? avatarUrl,
  }) {
    final cleanName = name.trim();
    if (cleanName.isNotEmpty) customBotName = cleanName;
    final cleanPrefix = prefix.trim();
    if (cleanPrefix == '/' || SpyMusicBot.extraPrefixes.contains(cleanPrefix)) {
      customBotPrefix = cleanPrefix;
    }
    if (avatarUrl != null && avatarUrl.trim().isNotEmpty) {
      customBotAvatarUrl = avatarUrl.trim();
    }
    if (activeRadioBotId == SpyMusicBot.baseId) {
      activeRadioBotName = customBotName;
      if (customBotAvatarUrl != null) {
        activeRadioBotAvatar = customBotAvatarUrl;
      }
    }
    notifyListeners();
    unawaited(
      _store.write('bot', {
        'name': customBotName,
        'prefix': customBotPrefix,
        'avatar': customBotAvatarUrl,
      }),
    );
  }

  SpyMusicBot get _baseMusicBot => musicBotsOf(activeServerId).first;

  static List<Map> _savedMusicBots(Map<String, dynamic>? data) {
    final raw = data?['custom_bots'];
    if (raw is! List) return const [];
    // Bản 1.5.9 đặt id bot theo yêu cầu là usr_music_bot_<số>; mã không có số
    // chính là bot gốc, còn bot trạm radio thì đi theo kênh của nó.
    return [
      for (final bot in raw.whereType<Map>())
        if (bot['id']?.toString().startsWith('usr_music_bot_') ?? false) bot,
    ];
  }

  /// Bot gốc đứng đầu, sau đó là các bot máy chủ thêm.
  List<SpyMusicBot> musicBotsOf(String? serverId) {
    final saved = _savedMusicBots(_rawServerDataById[serverId]);
    final taken = {
      for (final bot in saved)
        if (SpyMusicBot.extraPrefixes.contains(bot['prefix'])) bot['prefix'],
    };
    final used = <Object?>{};
    final bots = <SpyMusicBot>[];
    for (final bot in saved) {
      if (bots.length + 1 >= SpyMusicBot.maxPerServer) break;
      var prefix = bot['prefix']?.toString();
      // Bot từ bản cũ chưa có ký tự gọi, nên nhận ký tự còn trống đầu tiên.
      if (!SpyMusicBot.extraPrefixes.contains(prefix) ||
          used.contains(prefix)) {
        prefix = SpyMusicBot.extraPrefixes
            .where((item) => !taken.contains(item) && !used.contains(item))
            .firstOrNull;
        if (prefix == null) continue;
      }
      used.add(prefix);
      final name = bot['display_name']?.toString().trim() ?? '';
      final avatar = bot['avatar']?.toString().trim() ?? '';
      bots.add(
        SpyMusicBot(
          id: bot['id'].toString(),
          name: name.isEmpty ? 'Music Bot' : name,
          prefix: prefix!,
          avatarUrl: avatar.isEmpty ? null : avatar,
        ),
      );
    }
    // Ký tự của bot gốc lưu trên từng máy nên có thể trùng với bot thêm; khi
    // đó bot gốc quay về dấu /.
    return [
      SpyMusicBot(
        id: SpyMusicBot.baseId,
        name: customBotName,
        prefix: used.contains(customBotPrefix) ? '/' : customBotPrefix,
        avatarUrl: customBotAvatarUrl,
      ),
      ...bots,
    ];
  }

  /// Bot mà tin nhắn đang gọi. Bot gốc luôn gọi được bằng dấu /.
  SpyMusicBot? musicBotCalledBy(String text) {
    final bots = musicBotsOf(activeServerId);
    for (final bot in bots.skip(1)) {
      if (text.startsWith(bot.prefix)) return bot;
    }
    final base = bots.first;
    return text.startsWith(base.prefix) || text.startsWith('/') ? base : null;
  }

  /// Các ký tự còn trống cho bot đang chỉnh, hoặc cho bot mới.
  List<String> freeBotPrefixes(String serverId, {String? botId}) {
    final used = {
      for (final bot in musicBotsOf(serverId))
        if (bot.id != botId) bot.prefix,
    };
    return [
      for (final prefix in SpyMusicBot.extraPrefixes)
        if (!used.contains(prefix)) prefix,
    ];
  }

  /// Trả về lý do khi không lưu được, null khi đã lưu. [check] chạy trên danh
  /// sách bot mới nhất.
  Future<String?> _changeServerBots(
    String serverId,
    void Function(Map<String, dynamic> data) change, {
    String? Function()? check,
  }) async {
    final failed = tr(
      'Chưa lưu được. Kiểm tra mạng và quyền quản lý máy chủ rồi thử lại.',
      "Couldn't save. Check your connection and that you can manage this server.",
    );
    if (rustReady) {
      // Lấy bản mới nhất trước, để không ghi đè bot người khác vừa thêm.
      await _loadServerRoleMetadata();
    }
    final refused = check?.call();
    if (refused != null) return refused;
    if (!rustReady) {
      change(_rawServerDataById.putIfAbsent(serverId, () => {'id': serverId}));
    } else if (!await _saveServerToCloud(serverId, change)) {
      return failed;
    }
    notifyListeners();
    return null;
  }

  /// Thêm bot mới khi [botId] trống, ngược lại sửa bot đó. Trả về lý do khi
  /// không lưu được.
  Future<String?> saveServerMusicBot(
    String serverId, {
    String? botId,
    required String name,
    required String prefix,
    String? avatarUrl,
  }) async {
    final id =
        botId ?? 'usr_music_bot_${DateTime.now().millisecondsSinceEpoch}';
    final cleanName = name.trim().isEmpty ? 'Music Bot' : name.trim();
    final error = await _changeServerBots(
      serverId,
      (data) {
        final raw = data['custom_bots'];
        final bots = raw is List ? [...raw] : <dynamic>[];
        final at = bots.indexWhere((bot) => bot is Map && bot['id'] == id);
        final bot = <String, dynamic>{
          if (at >= 0)
            ...Map<String, dynamic>.from(bots[at] as Map)
          else ...{
            'id': id,
            'username': cleanName.toLowerCase().replaceAll(RegExp(r'\s+'), '_'),
            'role': 'ON-DEMAND',
            'status': 'online',
            'isHost': true,
            'joinedAt': DateTime.now().toUtc().toIso8601String(),
          },
          'display_name': cleanName,
          'avatar': avatarUrl,
          'prefix': prefix,
        };
        at >= 0 ? bots[at] = bot : bots.add(bot);
        data['custom_bots'] = bots;
      },
      check: () {
        if (botId == null &&
            musicBotsOf(serverId).length >= SpyMusicBot.maxPerServer) {
          return tr(
            'Máy chủ đã đủ ${SpyMusicBot.maxPerServer} bot nhạc. Hãy xóa bớt một bot rồi thêm lại.',
            'This server already has ${SpyMusicBot.maxPerServer} music bots. Delete one, then try again.',
          );
        }
        if (!freeBotPrefixes(serverId, botId: botId).contains(prefix)) {
          return tr(
            'Ký tự $prefix đã có bot khác dùng. Hãy chọn ký tự khác.',
            'Another bot already uses $prefix. Pick a different one.',
          );
        }
        return null;
      },
    );
    if (error == null && activeRadioBotId == id) {
      activeRadioBotName = cleanName;
      activeRadioBotAvatar = avatarUrl;
      notifyListeners();
    }
    return error;
  }

  Future<String?> deleteServerMusicBot(String serverId, String botId) async {
    final error = await _changeServerBots(serverId, (data) {
      for (final (key, isBot) in [
        ('custom_bots', (dynamic item) => item is Map && item['id'] == botId),
        ('member_ids', (dynamic item) => item == botId),
      ]) {
        final list = data[key];
        if (list is List) {
          data[key] = [
            for (final item in list)
              if (!isBot(item)) item,
          ];
        }
      }
    });
    if (error == null && activeRadioBotId == botId) stopRadioBot();
    return error;
  }

  final Map<String, List<String>> _savedTrackOrders = {};

  void _loadSavedTrackOrders() {
    final raw = _store.read('track_orders');
    if (raw is! Map) return;
    _savedTrackOrders.clear();
    for (final entry in raw.entries) {
      final k = entry.key?.toString() ?? '';
      final v = entry.value;
      if (k.isEmpty || v is! List) continue;
      _savedTrackOrders[k] = [
        for (final item in v)
          if (item is String && item.isNotEmpty) item,
      ];
    }
  }

  List<TrackItem> _applySavedOrder(String key, List<TrackItem> items) {
    final order = _savedTrackOrders[key];
    if (order == null || order.isEmpty || items.length < 2) return items;
    final rank = <String, int>{
      for (var i = 0; i < order.length; i++) order[i]: i,
    };
    final known = <TrackItem>[];
    final fresh = <TrackItem>[];
    for (final item in items) {
      if (rank.containsKey(item.id)) {
        known.add(item);
      } else {
        fresh.add(item);
      }
    }
    known.sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));
    return [...known, ...fresh];
  }

  void _saveTrackOrder(String key, List<TrackItem> items) {
    _savedTrackOrders[key] = [for (final t in items) t.id];
    if (rustReady) {
      unawaited(_store.write('track_orders', _savedTrackOrders));
    }
  }

  void reorderFavorites(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= favorites.length) return;
    if (newIndex < 0 || newIndex >= favorites.length || oldIndex == newIndex) {
      return;
    }
    final next = List<TrackItem>.from(favorites);
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    favorites = next;
    _saveTrackOrder('favorites', next);
    notifyListeners();
  }

  void reorderLocalTracks(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= localTracks.length) return;
    if (newIndex < 0 ||
        newIndex >= localTracks.length ||
        oldIndex == newIndex) {
      return;
    }
    final next = List<TrackItem>.from(localTracks);
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    localTracks = next;
    _saveTrackOrder('local', next);
    notifyListeners();
  }

  void reorderAlbumTracks(String albumId, int oldIndex, int newIndex) {
    if (selectedAlbumId != albumId) return;
    if (oldIndex < 0 || oldIndex >= selectedAlbumTracks.length) return;
    if (newIndex < 0 ||
        newIndex >= selectedAlbumTracks.length ||
        oldIndex == newIndex) {
      return;
    }
    final next = List<TrackItem>.from(selectedAlbumTracks);
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    selectedAlbumTracks = next;
    if (!rustReady) {
      _mockAlbumTracks[albumId] = List<TrackItem>.from(next);
    }
    _saveTrackOrder('album::$albumId', next);
    notifyListeners();
  }

  void _loadCustomBot() {
    final saved = _store.read('bot');
    if (saved is! Map) return;
    final name = saved['name'];
    final prefix = saved['prefix'];
    final avatar = saved['avatar'];
    if (name is String && name.trim().isNotEmpty) customBotName = name.trim();
    if (prefix is String &&
        (prefix == '/' || SpyMusicBot.extraPrefixes.contains(prefix))) {
      customBotPrefix = prefix;
    }
    if (avatar is String && avatar.isNotEmpty) customBotAvatarUrl = avatar;
  }

  void toggleCamera() {
    cameraEnabled = !cameraEnabled;
    notifyListeners();
  }

  void toggleVoiceDeafened() {
    voiceDeafened = !voiceDeafened;
    radioBotMuted = voiceDeafened;
    notifyListeners();
  }

  /// Bắt đầu hoặc dừng gửi màn hình. Trả về `false` khi chưa vào được phòng.
  bool setScreenSharing(bool on) {
    if (on && rustReady && !voiceRoom.value.connected) {
      statusNotice = tr(
        'Chưa kết nối được phòng nên chưa chia sẻ được màn hình.',
        "Not connected to the room yet, so the screen can't be shared.",
      );
      notifyListeners();
      return false;
    }
    if (on) _fitScreenShareToPlan();
    screenSharing = on;
    notifyListeners();
    return true;
  }

  void voiceRoomFailed(String message) {
    statusNotice = message;
    notifyListeners();
  }

  /// Trang thoại không mở được micro, camera hoặc màn hình.
  void voiceDeviceFailed(String kind, String message) {
    switch (kind) {
      case 'mic':
        micMuted = true;
        micFailed = true;
        statusNotice = tr(
          'Không mở được micro. Kiểm tra micro và quyền dùng micro.',
          "Couldn't open the microphone. Check it and the microphone permission.",
        );
      case 'camera':
        cameraEnabled = false;
        statusNotice = tr(
          'Không mở được camera. Kiểm tra camera có đang bận không.',
          "Couldn't open the camera. Check whether another app is using it.",
        );
      case 'speaker':
        statusNotice = tr(
          'Không chuyển được sang loa đã chọn.',
          "Couldn't switch to the chosen speaker.",
        );
      case 'screen':
        screenSharing = false;
        statusNotice = tr(
          'Đã dừng chia sẻ màn hình: $message',
          'Screen sharing stopped: $message',
        );
      default:
        statusNotice = tr(
          'Không vào được phòng thoại. Rời phòng rồi vào lại nhé.',
          "Couldn't join the voice room. Leave and join again.",
        );
    }
    notifyListeners();
  }

  double peerVoiceVolumeFor(String userId) => peerVoiceVolumes[userId] ?? 1.0;

  bool isPeerMuted(String userId) => mutedPeerIds.contains(userId);

  void setPeerVoiceVolume(String userId, double volume) {
    final clamped = volume.clamp(0.0, 2.0);
    peerVoiceVolumes[userId] = clamped;
    if (clamped > 0 && mutedPeerIds.contains(userId)) {
      mutedPeerIds.remove(userId);
    }
    notifyListeners();
  }

  void togglePeerMuted(String userId) {
    if (mutedPeerIds.contains(userId)) {
      mutedPeerIds.remove(userId);
    } else {
      mutedPeerIds.add(userId);
    }
    notifyListeners();
  }

  bool canModerateActiveServer() {
    final selfId = authSession.userId.trim();
    final selfName = authSession.displayName.trim().toLowerCase();
    for (final m in spyMembers) {
      final isSelf =
          (selfId.isNotEmpty && m.id == selfId) ||
          (selfName.isNotEmpty &&
              m.displayName.trim().toLowerCase() == selfName);
      if (!isSelf) continue;
      final role = (m.roleLabel ?? '').trim().toLowerCase();
      if (role == 'chủ' ||
          role == 'owner' ||
          role == 'admin' ||
          role == 'mod' ||
          role == 'quản trị') {
        return true;
      }
    }
    return false;
  }

  void kickMemberFromVoice(String userId, String displayName) {
    statusNotice = tr(
      'Đã ngắt kết nối thoại của $displayName.',
      'Disconnected $displayName from voice.',
    );
    notifyListeners();
  }

  void kickMemberFromServer(String userId, String displayName) {
    spyMembers = spyMembers.where((m) => m.id != userId).toList();
    final serverId = activeServerId;
    if (serverId != null && _spyServerMembersCache.containsKey(serverId)) {
      _spyServerMembersCache[serverId] = _spyServerMembersCache[serverId]!
          .where((m) => m.id != userId)
          .toList();
    }
    if (serverId != null && rustReady && authSession.authenticated) {
      unawaited(
        _saveServerToCloud(serverId, (data) {
          final members = data['members'];
          if (members is List) {
            data['members'] = members.where((e) {
              if (e is Map) {
                return (e['id'] ?? e['user_id'] ?? '').toString() != userId;
              }
              return e.toString() != userId;
            }).toList();
          }
          final memberIds = data['member_ids'];
          if (memberIds is List) {
            data['member_ids'] = memberIds
                .where((e) => e.toString() != userId)
                .toList();
          }
        }),
      );
    }
    statusNotice = tr(
      'Đã đá $displayName khỏi máy chủ.',
      'Kicked $displayName from the server.',
    );
    notifyListeners();
  }

  /// Premium vừa hết hạn thì lần chia sẻ tiếp theo tự về 720p, giữ số hình đã chọn.
  void _fitScreenShareToPlan() {
    if (!canShare1080p) screenShareResolution = '720p';
    if (screenShareFps > maxScreenShareFps) screenShareFps = maxScreenShareFps;
  }

  @visibleForTesting
  void applyEntitlements(String userId, Map<String, dynamic> data) {
    final hadFullHd = canShare1080p;
    final fps = data['maxScreenShareFps'];
    _plan = (
      userId: userId,
      premium: data['isPremium'] == true,
      fullHd: data['maxScreenShareResolution'] == '1080p',
      maxFps: fps is num ? fps.toInt().clamp(15, 60) : 60,
      until: DateTime.tryParse('${data['premiumExpiresAt']}'),
    );
    // Đang chia sẻ thì để yên, đổi giữa chừng làm hình bị ngắt.
    if (!screenSharing) {
      if (canShare1080p && !hadFullHd) screenShareResolution = '1080p';
      _fitScreenShareToPlan();
    }
    notifyListeners();
  }

  /// Hỏi máy chủ tài khoản này đang ở gói nào. Hỏi không được thì giữ gói đã biết.
  Future<void> refreshEntitlements() async {
    final userId = authSession.userId;
    final res = await _postSignedApi('/api/account', {
      'action': 'get_entitlements',
    });
    final data = res?['entitlements'];
    if (_disposed || data is! Map || userId != authSession.userId) return;
    applyEntitlements(userId, Map<String, dynamic>.from(data));
  }

  /// Đổi giftcode lấy Premium. Trả về lời báo lỗi, `null` khi đã đổi xong.
  Future<String?> redeemGiftCode(
    String raw, {
    @visibleForTesting
    Future<Map<String, dynamic>?> Function(Map<String, dynamic>)? post,
  }) async {
    // Mã dán từ tin nhắn hay kèm khoảng trắng hoặc gạch nối dài.
    final code = raw
        .replaceAll(RegExp(r'\s'), '')
        .replaceAll(RegExp('[\u2010-\u2015]'), '-')
        .toUpperCase();
    final wrongCode = tr(
      'Mã không đúng hoặc đã bị thu hồi.',
      "This code isn't valid or was withdrawn.",
    );
    if (!RegExp(r'^[A-Z0-9-]{6,40}$').hasMatch(code)) return wrongCode;
    final userId = authSession.userId;
    final payload = {'action': 'redeem_gift_code', 'code': code};
    final res = await (post?.call(payload) ??
        _postSignedApi('/api/account', payload));
    if (_disposed || userId != authSession.userId) return null;
    if (res?['ok'] == true) {
      final data = res?['entitlements'];
      if (data is Map) {
        applyEntitlements(userId, Map<String, dynamic>.from(data));
      } else {
        unawaited(refreshEntitlements());
      }
      return null;
    }
    // Mất mạng giữa chừng thì mã có thể đã đổi rồi, nên hỏi lại gói.
    unawaited(refreshEntitlements());
    // Lõi Rust chỉ chuyển lại câu báo lỗi, không kèm mã lỗi.
    final error = '${res?['error'] ?? ''}'.trim();
    return switch (res?['status']) {
      400 when error.contains('hết hạn') => tr(
        'Mã đã hết hạn.',
        'This code has expired.',
      ),
      400 when error.contains('hết lượt') => tr(
        'Mã đã hết lượt dùng.',
        'This code has been used up.',
      ),
      400 when error.contains('đã dùng mã') => tr(
        'Tài khoản này đã dùng mã đó rồi.',
        'This account has already used that code.',
      ),
      400 when error.contains('vĩnh viễn') => tr(
        'Tài khoản đã có Premium vĩnh viễn nên không cần đổi mã.',
        "This account has Premium for life, so there's no need for a code.",
      ),
      400 => wrongCode,
      401 => tr(
        'Phiên đăng nhập đã hết. Đăng nhập lại rồi thử tiếp nhé.',
        'Your session ended. Sign in again and retry.',
      ),
      429 => tr(
        'Bạn thử quá nhiều lần. Chờ 10 phút rồi thử lại nhé.',
        'Too many tries. Wait 10 minutes and try again.',
      ),
      _ => tr(
        'Chưa đổi được mã. Kiểm tra mạng rồi thử lại nhé.',
        "Couldn't use the code. Check your connection and try again.",
      ),
    };
  }

  void updateScreenShareConfig({
    String? sourceId,
    String? sourceTitle,
    String? resolution,
    int? fps,
  }) {
    if (sourceId != null && sourceId.trim().isNotEmpty) {
      screenShareSourceId = sourceId.trim();
    }
    if (sourceTitle != null && sourceTitle.trim().isNotEmpty) {
      screenShareSourceTitle = sourceTitle.trim();
    }
    if (resolution == '720p' || resolution == '1080p') {
      screenShareResolution = resolution!;
    }
    if (fps != null) {
      screenShareFps = fps.clamp(15, 60);
    }
    _fitScreenShareToPlan();
    notifyListeners();
  }

  late VoiceSettings _voiceSettings = _loadVoiceSettings();
  Timer? _voiceSettingsSave;

  VoiceSettings get voiceSettings => _voiceSettings;

  VoiceSettings _loadVoiceSettings() {
    try {
      final saved = _store.read('voice_settings');
      if (saved is Map) return VoiceSettings.fromJson(saved);
    } catch (_) {}
    return const VoiceSettings();
  }

  set voiceSettings(VoiceSettings value) {
    _voiceSettings = value;
    notifyListeners();
    // Kéo thanh âm lượng đổi liên tục nên chỉ ghi khi đã dừng tay.
    _voiceSettingsSave?.cancel();
    _voiceSettingsSave = Timer(
      const Duration(milliseconds: 400),
      () => _store.write('voice_settings', _voiceSettings.toJson()),
    );
  }

  static bool isLocalVideoPath(String? path) {
    if (path == null || path.trim().isEmpty) return false;
    final lower = path.trim().toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.m4v') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.mov');
  }

  String? currentLocalVideoPath() {
    final s = snapshot;
    if (!s.hasTrack) return null;
    String? candidate;
    for (final list in [
      queue,
      localTracks,
      selectedAlbumTracks,
      favorites,
      history,
    ]) {
      for (final t in list) {
        if (t.id == s.trackId && isLocalVideoPath(t.pathOrUrl)) {
          candidate = t.pathOrUrl;
          break;
        }
      }
      if (candidate != null) break;
    }
    if (candidate == null && isLocalVideoPath(s.trackId)) {
      candidate = s.trackId;
    }
    if (candidate == null) return null;
    final normalized = candidate.startsWith('file://')
        ? Uri.tryParse(candidate)?.toFilePath() ?? candidate
        : candidate;
    try {
      return File(normalized).existsSync() ? normalized : null;
    } catch (_) {
      return null;
    }
  }

  /// Toàn bộ hồ sơ người dùng đã tải (không bị lọc theo máy chủ riêng), dùng cho
  /// danh sách bạn bè, lời mời kết bạn và "Bạn bè đang nghe".
  List<SpyJamMember> spyAllMembers = [];

  Future<void> loadSpyJamMembers({
    String? serverId,
    bool forceRefresh = false,
  }) async {
    if (!rustReady) return;
    final activeSrv =
        serverId ??
        (spyJamShowFriends ? 'srv_spytify_official' : activeServerId);
    final cacheFresh =
        _cachedRawProfiles != null &&
        _cachedRawProfilesAt != null &&
        DateTime.now().difference(_cachedRawProfilesAt!) < _profilesCacheTtl;

    if (!forceRefresh &&
        activeSrv != null &&
        _spyServerMembersCache.containsKey(activeSrv)) {
      if (spyJamShowFriends && spyAllMembers.isNotEmpty) {
        spyMembers = spyAllMembers;
        notifyListeners();
      } else if (!spyJamShowFriends &&
          (activeServerId == activeSrv || activeServerId == null)) {
        spyMembers = _spyServerMembersCache[activeSrv]!;
        notifyListeners();
      }
      if (cacheFresh) return;
    }

    if (_serverRolesById.isEmpty && authSession.authenticated) {
      await _loadServerRoleMetadata();
    }

    List<Map<String, dynamic>>? decodedProfiles;
    if (!forceRefresh && cacheFresh) {
      decodedProfiles = _cachedRawProfiles;
    } else {
      try {
        final body = await rust.supabaseGetProfiles(
          query: 'select=id,username,display_name,avatar,banner,banner_color,bio,thought,updated_at&order=updated_at.desc&limit=500',
        );
        final decoded = jsonDecode(body);
        if (decoded is! List) return;
        decodedProfiles = decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _cachedRawProfiles = decodedProfiles;
        _cachedRawProfilesAt = DateTime.now();
      } catch (_) {
        return;
      }
    }

    if (decodedProfiles == null) return;
    try {
      final selfId = authSession.authenticated ? authSession.userId.trim() : '';
      final selfNameLower = authSession.authenticated
          ? authSession.displayName.trim().toLowerCase()
          : '';
      final parsed = <SpyJamMember>[];
      final allParsed = <SpyJamMember>[];

      final roles = activeSrv == null ? null : _serverRolesById[activeSrv];
      final isPrivateServer =
          activeSrv != null &&
          activeSrv != 'srv_spytify_official' &&
          roles != null &&
          roles.memberIds.isNotEmpty;

      for (final raw in decodedProfiles) {
        final id = (raw['id'] as String?)?.trim() ?? '';
        if (id.isEmpty || id == 'usr_music_bot') continue;
        final username = (raw['username'] as String?)?.trim() ?? '';
        final displayRaw = (raw['display_name'] as String?)?.trim() ?? '';
        final displayName = displayRaw.isNotEmpty
            ? displayRaw
            : (username.isNotEmpty ? username : 'Spytify User');
        final rawAvatar = (raw['avatar'] as String?)?.trim() ?? '';
        String? avatarUrl =
            (rawAvatar.startsWith('http://') ||
                rawAvatar.startsWith('https://') ||
                rawAvatar.startsWith('data:image/'))
            ? rawAvatar
            : null;
        final rawBanner = (raw['banner'] as String?)?.trim() ?? '';
        String? bannerUrl =
            (rawBanner.startsWith('http://') ||
                rawBanner.startsWith('https://') ||
                rawBanner.startsWith('data:image/'))
            ? rawBanner
            : null;
        final rawBannerColor = (raw['banner_color'] as String?)?.trim() ?? '';
        final bio = (raw['bio'] as String?)?.trim();
        final thought = (raw['thought'] as String?)?.trim();

        final isSelf =
            (effectivePresenceUserId.isNotEmpty &&
                id == effectivePresenceUserId) ||
            (selfId.isNotEmpty && id == selfId) ||
            (selfNameLower.isNotEmpty &&
                (displayName.toLowerCase() == selfNameLower ||
                    username.toLowerCase() == selfNameLower));
        if (isSelf &&
            avatarUrl == null &&
            profileAvatarPath != null &&
            profileAvatarPath!.trim().isNotEmpty) {
          avatarUrl = profileAvatarPath!.trim();
        }
        if (isSelf &&
            bannerUrl == null &&
            profileBannerPath != null &&
            profileBannerPath!.trim().isNotEmpty) {
          bannerUrl = profileBannerPath!.trim();
        }
        final excludedFromPrivate =
            isPrivateServer &&
            id != roles.ownerId &&
            !roles.modIds.contains(id) &&
            !roles.memberIds.contains(id) &&
            !isSelf;
        final peer = _presenceService.peerPresence(id, username: username);
        final isOnline =
            (isSelf && spyPresenceStatus != 'invisible') || peer != null;
        final mergedThought = (peer?.thought?.isNotEmpty == true)
            ? peer!.thought
            : thought;
        String? roleLabel;
        if (roles != null && roles.ownerId.isNotEmpty && id == roles.ownerId) {
          roleLabel = 'CHỦ';
        } else if (roles != null && roles.modIds.contains(id)) {
          roleLabel = 'MOD';
        } else if (username.toLowerCase() == 'spytifycorp') {
          roleLabel = 'ADMIN';
        }

        final srvTags = activeSrv == null
            ? kDefaultServerTags
            : serverTagsFor(activeSrv);
        final srvMemberTags = activeSrv == null
            ? null
            : _memberTagIdsByServer[activeSrv];
        final isSelfMember =
            authSession.userId.trim().isNotEmpty &&
            id == authSession.userId.trim();
        final candidateTagKeys = <String>[
          id,
          if (isSelfMember) authSession.userId.trim(),
          if (isSelfMember) 'usr_me',
        ];
        List<String> assignedTagIds = const <String>[];
        if (srvMemberTags != null) {
          for (final k in candidateTagKeys) {
            final found = srvMemberTags[k];
            if (found != null && found.isNotEmpty) {
              assignedTagIds = found;
              break;
            }
          }
        }
        final memberTags = assignedTagIds.isEmpty || srvTags.isEmpty
            ? const <SpyJamTag>[]
            : srvTags.where((tag) => assignedTagIds.contains(tag.id)).toList();

        final memberObj = SpyJamMember(
          id: id,
          username: username.isNotEmpty
              ? username
              : displayName.toLowerCase().replaceAll(RegExp(r'\s+'), ''),
          displayName: displayName,
          avatarUrl: avatarUrl,
          bannerUrl: bannerUrl,
          bannerColor: rawBannerColor.isEmpty ? null : rawBannerColor,
          bio: (bio == null || bio.isEmpty) ? null : bio,
          thought: (mergedThought == null || mergedThought.isEmpty)
              ? null
              : mergedThought,
          roleLabel: roleLabel,
          isOnline: isOnline,
          tags: memberTags,
        );
        allParsed.add(memberObj);
        if (!excludedFromPrivate) {
          parsed.add(memberObj);
        }
      }

      int rolePriority(String? r) {
        return switch (r) {
          'CHỦ' => 0,
          'ADMIN' => 1,
          'MOD' => 2,
          _ => 3,
        };
      }

      int compareMembers(SpyJamMember a, SpyJamMember b) {
        if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
        final rp = rolePriority(a.roleLabel)
            .compareTo(rolePriority(b.roleLabel));
        if (rp != 0) return rp;
        return a.displayName.toLowerCase().compareTo(
          b.displayName.toLowerCase(),
        );
      }

      parsed.sort(compareMembers);
      allParsed.sort(compareMembers);
      spyAllMembers = allParsed;

      if (activeSrv != null) {
        _spyServerMembersCache[activeSrv] = parsed;
      }
      _spyServerMembersCache['srv_spytify_official'] = allParsed;
      if (spyJamShowFriends) {
        spyMembers = allParsed;
        _applyFollowGraphToMembers();
        notifyListeners();
      } else if (activeSrv == null || activeServerId == activeSrv) {
        spyMembers = parsed;
        _applyFollowGraphToMembers();
        notifyListeners();
      } else {
        _applyFollowGraphToMembers();
      }
    } catch (_) {}
  }

  /// Lõi Rust giữ bản máy chủ của lần tải gần nhất nên chưa biết kênh vừa thêm
  /// hoặc vừa xóa, vì vậy ưu tiên dữ liệu đã lưu lên cloud.
  Future<List<SpyJamChannelDto>> _fetchSpyChannels(String serverId) async {
    final saved = _savedChannels(serverId);
    return saved.isNotEmpty
        ? saved
        : rust.spyjamFetchChannels(serverId: serverId);
  }

  List<SpyJamChannelDto> _savedChannels(String serverId) {
    final raw = _rawServerDataById[serverId]?['channels'];
    return [
      if (raw is List)
        for (final ch in raw.whereType<Map>())
          if ((ch['id']?.toString().trim() ?? '').isNotEmpty &&
              (ch['name']?.toString().trim() ?? '').isNotEmpty)
            SpyJamChannelDto(
              id: ch['id'].toString().trim(),
              serverId: serverId,
              name: ch['name'].toString().trim(),
              kind: (ch['type'] ?? ch['kind'] ?? 'text').toString().trim(),
            ),
    ];
  }

  Future<void> selectServer(String serverId) async {
    activeServerId = serverId;
    _dropServerUnread(serverId);
    if (rustReady && canManageServer(serverId)) {
      unawaited(loadJoinRequests());
    }
    if (!rustReady) {
      await loadSpyJam();
      return;
    }
    if (_spyServerMembersCache.containsKey(serverId)) {
      spyMembers = _spyServerMembersCache[serverId]!;
    }
    final cachedChannels = _spyServerChannelsCache[serverId];
    if (cachedChannels != null && cachedChannels.isNotEmpty) {
      spyChannels = cachedChannels;
      notifyListeners();
      unawaited(loadSpyJamMembers(serverId: serverId));
      final defaultCh =
          cachedChannels.where((ch) => ch.kind == 'text').firstOrNull ??
          cachedChannels.first;
      await selectChannel(defaultCh.id);
      unawaited(() async {
        var fetched = await _fetchSpyChannels(serverId);
        if (fetched.isEmpty) fetched = _fallbackChannels(serverId);
        _spyServerChannelsCache[serverId] = fetched;
        _followVoiceRoomName(serverId, fetched);
        if (activeServerId == serverId) {
          spyChannels = fetched;
          notifyListeners();
        }
      }());
      return;
    }
    notifyListeners();
    unawaited(loadSpyJamMembers(serverId: serverId));
    var fetchedChannels = await _fetchSpyChannels(serverId);
    if (fetchedChannels.isEmpty) {
      fetchedChannels = _fallbackChannels(serverId);
    }
    _spyServerChannelsCache[serverId] = fetchedChannels;
    _followVoiceRoomName(serverId, fetchedChannels);
    if (activeServerId != serverId) return;
    spyChannels = fetchedChannels;
    if (spyChannels.isNotEmpty) {
      final defaultCh =
          spyChannels.where((ch) => ch.kind == 'text').firstOrNull ??
          spyChannels.first;
      await selectChannel(defaultCh.id);
    } else {
      activeChannelId = null;
      spyMessages = [];
    }
    notifyListeners();
  }

  /// Thêm kênh chat, phòng nghe hoặc trạm radio vào máy chủ đang mở.
  ///
  /// Lưu lên cloud trước rồi mới hiện, để không có kênh chỉ mình người tạo thấy.
  Future<bool> createSpyJamChannel({
    required String name,
    required String kind,
    bool isRadio = false,
    String? djBotId,
    String? customStreamUrl,
    String? customStreamTitle,
    List<String> customBackupStreams = const [],
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) return false;
    final serverId = activeServerId ?? 'srv_lofi';
    final created = SpyJamChannelDto(
      id: '${serverId}_${kind}_${DateTime.now().millisecondsSinceEpoch}',
      serverId: serverId,
      name: clean,
      kind: kind,
    );
    SpyJamChannelMeta? meta;
    if (kind == 'voice' && isRadio) {
      final botId = djBotId ?? 'usr_host';
      final preset = kSpyJamRadioPresets
          .where((p) => p.id == botId && p.id != 'custom')
          .firstOrNull;
      final title = customStreamTitle?.trim() ?? '';
      final url = customStreamUrl?.trim() ?? '';
      meta = SpyJamChannelMeta(
        isRadio: true,
        djBotId: botId,
        botName: title.isNotEmpty ? title : preset?.name ?? clean,
        streamUrl: url.isEmpty ? null : url,
        streamTitle: title.isEmpty ? null : title,
        backupStreams: customBackupStreams,
      );
    }

    if (rustReady) {
      final ok = await _saveServerToCloud(serverId, (data) {
        final channels = data['channels'];
        data['channels'] = [
          if (channels is List) ...channels.whereType<Map>(),
          {
            'id': created.id,
            'name': clean,
            'type': kind,
            if (meta != null) ...{
              'is_radio': true,
              'dj_bot_id': meta.djBotId,
              'custom_bot_name': meta.botName,
              'custom_stream_url': meta.streamUrl,
              'custom_stream_title': meta.streamTitle,
              'custom_backup_streams': meta.backupStreams,
            },
          },
        ];
      });
      if (!ok) {
        statusNotice = tr(
          'Chưa thêm được "$clean". Chỉ chủ máy chủ và Mod mới thêm được kênh.',
          'Couldn\'t add "$clean". Only the server owner and Mods can add channels.',
        );
        notifyListeners();
        return false;
      }
    }

    final channels = [
      ...(_spyServerChannelsCache[serverId] ?? spyChannels),
      created,
    ];
    _spyServerChannelsCache[serverId] = channels;
    if (meta != null) {
      _channelMetaByKey['$serverId::${created.id}'] = meta;
      _channelMetaByKey['$serverId::name::${clean.toLowerCase()}'] = meta;
    }
    // Người dùng có thể đã sang máy chủ khác trong lúc lưu.
    if (activeServerId == serverId || activeServerId == null) {
      spyChannels = channels;
      if (meta != null) {
        unawaited(tuneIntoRadioChannel(created));
      } else if (kind == 'voice') {
        if (!inVoiceCall) {
          toggleVoiceCall(roomName: clean, channelId: created.id);
        }
      } else {
        activeChannelId = created.id;
        spyMessages = [];
      }
    }
    statusNotice = kind == 'voice'
        ? tr('Đã tạo phòng "$clean".', 'Room "$clean" created.')
        : tr('Đã tạo kênh #$clean.', 'Channel #$clean created.');
    notifyListeners();
    return true;
  }

  /// Kênh chat hoặc phòng nghe cuối cùng của máy chủ thì phải giữ lại.
  bool isLastChannelOfKind(SpyJamChannelDto channel) => !spyChannels.any(
    (ch) =>
        ch.id != channel.id && (ch.kind == 'text') == (channel.kind == 'text'),
  );

  /// Đổi tên phòng nghe. Mã phòng giữ nguyên nên người đang nghe không bị ngắt
  /// và đoạn chat của phòng vẫn còn. Trả về lỗi, hoặc `null` khi đã đổi xong.
  Future<String?> renameVoiceRoom(SpyJamChannelDto channel, String name) async {
    final isText = channel.kind != 'voice';
    final clean = name.trim();
    if (clean.isEmpty) {
      return isText
          ? tr('Tên kênh không được để trống.', 'Enter a channel name.')
          : tr('Tên phòng không được để trống.', 'Enter a room name.');
    }
    final serverId = channel.serverId;
    // Lấy bản mới nhất trước, để không ghi đè kênh người khác vừa thêm.
    if (rustReady) await _loadServerRoleMetadata();
    final saved = _savedChannels(serverId);
    final current = saved.isNotEmpty
        ? saved
        : _spyServerChannelsCache[serverId] ?? spyChannels;
    if (!current.any((ch) => ch.id == channel.id)) {
      return isText
          ? tr('Kênh này vừa bị xóa.', 'This channel has just been deleted.')
          : tr('Phòng này vừa bị xóa.', 'This room has just been deleted.');
    }
    // Không trùng tên giữa các kênh/phòng cùng loại trong máy chủ.
    final taken = current.any(
      (ch) =>
          ch.id != channel.id &&
          (ch.kind != 'voice') == isText &&
          ch.name.toLowerCase() == clean.toLowerCase(),
    );
    if (taken) {
      return isText
          ? tr(
              'Máy chủ đã có kênh tên "#$clean".',
              'This server already has a channel named "#$clean".',
            )
          : tr(
              'Máy chủ đã có phòng tên "$clean".',
              'This server already has a room named "$clean".',
            );
    }

    if (rustReady) {
      final ok = await _saveServerToCloud(serverId, (data) {
        final raw = data['channels'];
        data['channels'] = [
          if (saved.isNotEmpty)
            for (final ch in (raw as List).whereType<Map>())
              if (ch['id']?.toString().trim() == channel.id)
                {...ch, 'name': clean}
              else
                ch
          else
            for (final ch in current)
              {
                'id': ch.id,
                'name': ch.id == channel.id ? clean : ch.name,
                'type': ch.kind,
              },
        ];
      });
      if (!ok) {
        return tr(
          'Chưa đổi được tên phòng. Kiểm tra mạng và quyền quản lý máy chủ rồi thử lại.',
          "Couldn't rename the room. Check your connection and that you can manage this server.",
        );
      }
    }

    List<SpyJamChannelDto> renamed(List<SpyJamChannelDto> list) => [
      for (final ch in list)
        if (ch.id == channel.id)
          SpyJamChannelDto(
            id: ch.id,
            serverId: ch.serverId,
            name: clean,
            kind: ch.kind,
          )
        else
          ch,
    ];
    final channels = renamed(current);
    _spyServerChannelsCache[serverId] = channels;
    if (activeServerId == serverId) spyChannels = channels;
    final oldKey = '$serverId::name::${channel.name.trim().toLowerCase()}';
    final meta = _channelMetaByKey.remove(oldKey);
    if (meta != null) {
      _channelMetaByKey['$serverId::name::${clean.toLowerCase()}'] = meta;
    }
    if (activeRadioServerId == serverId &&
        activeRadioVoiceRoomName == channel.name) {
      activeRadioVoiceRoomName = clean;
    }
    _followVoiceRoomName(serverId, channels);
    notifyListeners();
    return null;
  }

  /// Phòng đang nghe được đổi tên thì tên hiện trên máy này đổi theo.
  void _followVoiceRoomName(String serverId, List<SpyJamChannelDto> channels) {
    if (!inVoiceCall || _voiceServerId != serverId) return;
    final name = channels
        .where((ch) => ch.id == voiceChannelId)
        .firstOrNull
        ?.name;
    if (name == null || name == voiceRoomName) return;
    if (activeRadioVoiceRoomName == voiceRoomName) {
      activeRadioVoiceRoomName = name;
    }
    voiceRoomName = name;
  }

  /// Xóa hẳn kênh chat hoặc phòng nghe cùng tin nhắn trong đó.
  Future<bool> deleteSpyJamChannel(SpyJamChannelDto channel) async {
    if (isLastChannelOfKind(channel)) return false;
    final serverId = channel.serverId;
    if (rustReady) {
      // Lấy bản mới nhất trước, để không ghi đè kênh người khác vừa thêm.
      await _loadServerRoleMetadata();
      final ok = await _saveServerToCloud(serverId, (data) {
        final raw = data['channels'];
        final saved = raw is List ? raw.whereType<Map>().toList() : const [];
        data['channels'] = [
          if (saved.isNotEmpty)
            ...saved.where((ch) => ch['id']?.toString().trim() != channel.id)
          else
            for (final ch in _spyServerChannelsCache[serverId] ?? spyChannels)
              if (ch.id != channel.id)
                {'id': ch.id, 'name': ch.name, 'type': ch.kind},
        ];
      });
      if (!ok) {
        statusNotice = tr(
          'Chưa xóa được "${channel.name}". Kiểm tra mạng và quyền quản lý máy chủ rồi thử lại.',
          'Couldn\'t delete "${channel.name}". Check your connection and that you can manage this server.',
        );
        notifyListeners();
        return false;
      }
      unawaited(
        _communityAction('delete_channel_messages', {
          'serverId': serverId,
          'channelId': channel.id,
        }),
      );
    }

    if (inVoiceCall && voiceChannelId == channel.id) toggleVoiceCall();
    List<SpyJamChannelDto> without(List<SpyJamChannelDto> list) => [
      for (final ch in list)
        if (ch.id != channel.id) ch,
    ];
    final cached = _spyServerChannelsCache[serverId];
    if (cached != null) _spyServerChannelsCache[serverId] = without(cached);
    _chat.remove('$serverId::${channel.id}');
    _channelMetaByKey
      ..remove('$serverId::${channel.id}')
      ..remove('$serverId::name::${channel.name.toLowerCase()}');
    if (activeServerId == serverId) {
      spyChannels = without(spyChannels);
      if (activeChannelId == channel.id) {
        final next =
            spyChannels.where((ch) => ch.kind == 'text').firstOrNull ??
            spyChannels.first;
        unawaited(selectChannel(next.id).catchError((_) {}));
      }
    }
    statusNotice = channel.kind == 'text'
        ? tr('Đã xóa kênh #${channel.name}.', '#${channel.name} deleted.')
        : tr('Đã xóa phòng "${channel.name}".', '"${channel.name}" deleted.');
    notifyListeners();
    return true;
  }

  void _handleIncomingVoiceInvite(IncomingVoiceInvite invite) {
    _ensurePrivacyPrefsLoaded();
    if (invite.isDmCall &&
        (spyJamBlockStrangers || !isSpyJamFriend(userId: invite.fromUserId))) {
      return;
    }
    pendingIncomingInvite = invite;
    startCallRingtone(loop: true, volume: 950);
    notifyListeners();
  }

  void _handleIncomingVoiceCancel(String callId) {
    final current = pendingIncomingInvite;
    if (current != null && (callId.isEmpty || current.callId == callId)) {
      pendingIncomingInvite = null;
      stopCallRingtone();
      notifyListeners();
      return;
    }
    // Đối phương từ chối cuộc gọi đi -> dừng chuông và thoát trạng thái đang gọi ngay.
    if (_outgoingCallId != null &&
        (callId.isEmpty || _outgoingCallId == callId)) {
      _outgoingCallTargetUserId = null;
      _outgoingCallId = null;
      stopCallRingtone();
      statusNotice = tr(
        'Đối phương đã từ chối cuộc gọi.',
        'The call was declined.',
      );
      if (inVoiceCall && !dmCallAccepted) {
        toggleVoiceCall();
      } else {
        notifyListeners();
      }
    }
  }

  Future<void> acceptIncomingInvite() async {
    final invite = pendingIncomingInvite;
    if (invite == null) return;
    pendingIncomingInvite = null;
    stopCallRingtone();
    setSection(NavSection.spyjam);
    if (invite.isDmCall) {
      spyJamShowFriends = true;
      final dmRoom = 'DM · ${invite.fromName}';
      if (inVoiceCall && voiceRoomName != dmRoom) {
        toggleVoiceCall();
      }
      if (!inVoiceCall) {
        toggleVoiceCall(
          roomName: dmRoom,
          dmUserId: invite.fromUserId,
        );
      }
      dmCallAccepted = true;
      _activeDmCallFriend = invite.fromName;
      _activeDmCallStartedAt = DateTime.now();
      notifyListeners();
      return;
    }
    spyJamShowFriends = false;
    if (invite.serverId.isNotEmpty) {
      await selectServer(invite.serverId);
    }
    if (invite.isVoice) {
      // Phòng có thể đã đổi tên sau khi lời mời được gửi.
      final name =
          spyChannels
              .where((ch) => ch.id == invite.channelId)
              .firstOrNull
              ?.name ??
          invite.channelName;
      if (!inVoiceCall || voiceRoomName != name) {
        toggleVoiceCall(roomName: name);
      }
    } else if (invite.channelId.isNotEmpty) {
      await selectChannel(invite.channelId);
    }
    notifyListeners();
  }

  void declineIncomingInvite() {
    final invite = pendingIncomingInvite;
    if (invite == null) return;
    pendingIncomingInvite = null;
    stopCallRingtone();
    if (rustReady &&
        authSession.authenticated &&
        invite.fromUserId.trim().isNotEmpty) {
      unawaited(
        _postSignedApi('/api/community', {
          'action': 'cancel_voice_invite',
          'targetUserId': invite.fromUserId.trim(),
          'roomId': _ringRoomId(invite.fromUserId.trim()),
          'callId': invite.callId,
        }),
      );
    }
    notifyListeners();
  }

  bool _isPublicChatServer(String? serverId) {
    final sid = serverId?.trim() ?? '';
    if (sid.isEmpty) return false;
    if (sid == 'srv_official' || sid == 'official') return true;
    return spyJamServerSettings(sid).isPublic;
  }

  void _emitChannelChatDelta(String chatKey, Map<String, dynamic> delta) {
    // Đang trong phòng thoại -> đẩy thẳng qua LiveKit DataChannel (đã mã hóa
    // DTLS & cách ly theo đúng phòng, 0 bytes băng thông Supabase!).
    if (inVoiceCall && sendToRoom != null && _listeningRoomOpen) {
      sendToRoom?.call({
        'type': 'chatDelta',
        'chatKey': chatKey,
        'delta': delta,
      });
      return;
    }
    // Ngoài phòng thoại: chỉ đính kèm nội dung delta cho máy chủ công khai;
    // máy chủ riêng tư chỉ bắn ping rỗng để không bao giờ lộ nội dung tin nhắn
    // ra topic broadcast chung.
    final isPublic = !chatKey.startsWith('dm::') &&
        _isPublicChatServer(activeServerId);
    _presenceService.broadcastChannelMessagePing(
      chatKey,
      delta: isPublic ? delta : null,
    );
  }

  void _applyIncomingChatDelta(
    String chatKey,
    Map<String, dynamic> delta, {
    String? verifiedFrom,
  }) {
    if (chatKey != _activeChatKey) return;
    final op = delta['op']?.toString() ?? '';
    final id = delta['id']?.toString().trim() ?? '';
    if (id.isEmpty) return;

    bool canMutateExisting(SpyJamMessageDto existing) {
      if (verifiedFrom == null || verifiedFrom.isEmpty) return true;
      if (existing.senderId != null && existing.senderId == verifiedFrom) {
        return true;
      }
      final sid = activeServerId;
      if (sid != null) {
        final roles = _serverRolesById[sid];
        if (roles != null &&
            (roles.ownerId == verifiedFrom ||
                roles.modIds.contains(verifiedFrom))) {
          return true;
        }
        if (_officialAdminIds.contains(verifiedFrom)) return true;
      }
      return false;
    }

    if (op == 'delete') {
      final existing = spyMessages.where((m) => m.id == id).firstOrNull;
      if (existing != null && !canMutateExisting(existing)) {
        unawaited(_chat.refresh(chatKey));
        return;
      }
      _changeChat(chatKey, () => _chat.removeMessage(chatKey, id));
      return;
    }
    if (op == 'add') {
      final clientId = delta['clientId']?.toString().trim() ?? '';
      final incoming = SpyJamMessageDto(
        id: id,
        channelId: delta['channelId']?.toString() ?? chatKey,
        senderId: (verifiedFrom != null && verifiedFrom.isNotEmpty)
            ? verifiedFrom
            : delta['senderId']?.toString(),
        senderName: delta['senderName']?.toString() ?? 'Agent',
        body: delta['body']?.toString() ?? '',
        createdAt:
            delta['createdAt']?.toString() ??
            DateTime.now().toUtc().toIso8601String(),
        replyToId: delta['replyToId']?.toString(),
        replyPreview: delta['replyPreview']?.toString(),
        reactions: const [],
        sharedAlbumTitle: delta['sharedAlbumTitle']?.toString(),
        sharedAlbumCount: (delta['sharedAlbumCount'] as num?)?.toInt() ?? 0,
        imageUrl: delta['imageUrl']?.toString(),
      );
      if (clientId.isNotEmpty && spyMessages.any((m) => m.id == clientId)) {
        _changeChat(chatKey, () => _chat.replace(chatKey, clientId, incoming));
        return;
      }
      if (spyMessages.any((m) => m.id == id)) return;
      _changeChat(chatKey, () {
        _chat.addLocal(chatKey, incoming);
        _noticeNewMentions(chatKey);
      });
      return;
    }
    if (op == 'replace') {
      final existing = spyMessages.where((m) => m.id == id).firstOrNull;
      if (existing == null) return;
      if (!canMutateExisting(existing)) {
        unawaited(_chat.refresh(chatKey));
        return;
      }
      final updated = copySpyMessage(
        existing,
        body: delta['body']?.toString(),
        editedAt: delta['editedAt']?.toString(),
        pinnedAt: delta.containsKey('pinnedAt')
            ? () => delta['pinnedAt']?.toString()
            : null,
      );
      _changeChat(chatKey, () => _chat.replace(chatKey, id, updated));
    }
  }

  void _handleChannelMessagePing(String chatKey, Map<String, dynamic>? delta) {
    if (!rustReady || chatKey.isEmpty) return;
    if (chatKey != _activeChatKey) return;
    if (delta != null && delta.isNotEmpty) {
      _applyIncomingChatDelta(chatKey, delta);
      return;
    }
    unawaited(_chat.refresh(chatKey));
  }

  int _voiceReconnectAttempts = 0;

  void onVoiceRoomReconnecting() {
    if (!inVoiceCall) return;
    livekitStatus = tr(
      'Đang nối lại phòng thoại...',
      'Reconnecting to voice room...',
    );
    notifyListeners();
  }

  void onVoiceRoomDisconnected() {
    if (!inVoiceCall || !rustReady) return;
    voiceRoom.value = const VoiceRoomState();
    if (_voiceReconnectAttempts < 2) {
      _voiceReconnectAttempts++;
      livekitStatus = tr(
        'Mất kết nối — đang tự nối lại...',
        'Disconnected — reconnecting...',
      );
      notifyListeners();
      final dmPeer = _activeDmPeerId;
      final room = (dmPeer != null && dmPeer.isNotEmpty)
          ? _ringRoomId(dmPeer)
          : voiceRoomName;
      final srvId = (dmPeer != null && dmPeer.isNotEmpty)
          ? null
          : _voiceServerId;
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (_disposed || !inVoiceCall || voiceRoom.value.connected) return;
        _connectVoiceRoom(room, srvId);
      });
      return;
    }
    livekitStatus = tr(
      'Mất kết nối phòng thoại.',
      'Disconnected from voice room.',
    );
    notifyListeners();
  }

  /// Bạn bè chưa ở trong máy chủ [serverId], người đang trực tuyến lên trước.
  List<SpyJamMember> invitableFriends(String serverId) {
    final joined = _serverRolesById[serverId]?.memberIds ?? const <String>{};
    final friends = <SpyJamMember>[];
    for (final raw in _cachedRawProfiles ?? const <Map<String, dynamic>>[]) {
      final id = (raw['id'] as String?)?.trim() ?? '';
      final username = (raw['username'] as String?)?.trim() ?? '';
      if (id.isEmpty || joined.contains(id)) continue;
      if (!spyFriendUsernames.contains(username.toLowerCase())) continue;
      final name = (raw['display_name'] as String?)?.trim() ?? '';
      friends.add(
        SpyJamMember(
          id: id,
          username: username,
          displayName: name.isEmpty ? username : name,
          avatarUrl: raw['avatar'] as String?,
          isOnline: peerPresenceFor(id, username: username) != null,
        ),
      );
    }
    friends.sort((a, b) {
      if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return friends;
  }

  Future<bool> sendServerInviteToFriend(
    SpyJamMember friend,
    SpyJamServerDto server,
  ) => _sendInvite(
    friend,
    serverId: server.id,
    serverName: server.name,
    channelId: '',
    channelName: server.name,
    isVoice: false,
  );

  Future<bool> sendVoiceInviteToMember(
    SpyJamMember member, {
    required bool isVoice,
    required String channelName,
    String? channelId,
  }) {
    final serverId = activeServerId ?? 'srv_spytify_official';
    return _sendInvite(
      member,
      serverId: serverId,
      serverName:
          spyServers.where((s) => s.id == serverId).firstOrNull?.name ??
          'Spy Jam',
      channelId:
          channelId ??
          (isVoice ? voiceChannelId : activeChannelId) ??
          channelName,
      channelName: channelName,
      isVoice: isVoice,
    );
  }

  /// Báo ngay cho người đang trực tuyến và lưu lên máy chủ cho người vắng mặt.
  Future<bool> _sendInvite(
    SpyJamMember member, {
    required String serverId,
    required String serverName,
    required String channelId,
    required String channelName,
    required bool isVoice,
  }) async {
    if (!rustReady || !authSession.authenticated) return false;
    final res = await _postSignedApi('/api/community', {
      'action': 'send_invite',
      'invite': {
        'id': 'inv_${DateTime.now().millisecondsSinceEpoch}_${member.id}',
        'serverId': serverId,
        'serverName': serverName,
        'channelId': channelId,
        'channelName': channelName,
        'isVoice': isVoice,
        'targetUserId': member.id,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      },
    });
    return res != null && res['_httpError'] != true;
  }

  /// Mã đoạn chat riêng theo cách máy chủ ghi.
  String _ringRoomId(String userId) =>
      dmRoomIdFor(userId).substring('dm::'.length);

  void startDmPrivateCall({required String friendName, SpyJamMember? member}) {
    final roomName = 'DM · $friendName';
    if (inVoiceCall && voiceRoomName == roomName) {
      toggleVoiceCall();
      return;
    }
    var resolvedMember = member;
    if (resolvedMember == null || resolvedMember.id.trim().isEmpty) {
      final needle = friendName.trim().toLowerCase();
      resolvedMember = spyMembers
          .where(
            (m) =>
                m.displayName.trim().toLowerCase() == needle ||
                m.username.trim().toLowerCase() == needle,
          )
          .firstOrNull;
    }
    if (rustReady && !isSpyJamFriend(member: resolvedMember)) {
      statusNotice = tr(
        'Chỉ có thể gọi thoại khi hai bạn đã kết bạn.',
        'You can only make private calls after becoming friends.',
      );
      notifyListeners();
      return;
    }
    if (inVoiceCall) {
      toggleVoiceCall();
    }
    final peerId = resolvedMember?.id.trim() ?? '';
    toggleVoiceCall(
      roomName: roomName,
      dmUserId: peerId.isEmpty ? null : peerId,
    );
    dmCallAccepted = false;
    _activeDmCallFriend = friendName;
    _activeDmCallStartedAt = DateTime.now();
    if (peerId.isNotEmpty) {
      final callId = 'dm_call_${DateTime.now().millisecondsSinceEpoch}';
      _outgoingCallTargetUserId = peerId;
      _outgoingCallId = callId;
      unawaited(
        _communityAction('ring_dm', {
          'targetUserId': _outgoingCallTargetUserId,
          'roomId': _ringRoomId(_outgoingCallTargetUserId!),
          'callId': callId,
        }),
      );
    }
    startCallRingtone(loop: true, volume: 850);
    _outgoingRingTimer?.cancel();
    _outgoingRingTimer = Timer(const Duration(seconds: 90), () {
      _outgoingRingTimer = null;
      stopCallRingtone();
      final pendingFriend = _activeDmCallFriend ?? friendName;
      if (inVoiceCall && voiceRoomName == 'DM · $pendingFriend') {
        _recordDmCallHistory(
          pendingFriend,
          tr(
            '📞 Cuộc gọi nhỡ · Không trả lời (1:30)',
            '📞 Missed call · No answer (1:30)',
          ),
        );
        _activeDmCallFriend = null;
        _activeDmCallStartedAt = null;
        toggleVoiceCall();
      }
    });
  }

  String buildRealInviteLink({
    required String serverId,
    String? channelId,
    required bool isVoice,
  }) {
    final cleanSrv = serverId.trim().isEmpty
        ? 'srv_spytify_official'
        : serverId.trim();
    final ch = (channelId ?? '').trim();
    final query = <String, String>{
      'join': cleanSrv,
      if (ch.isNotEmpty) 'ch': ch,
      if (isVoice) 'voice': '1',
    };
    return Uri.https('www.spytify.stream', '/', query).toString();
  }

  Future<String?> joinByInviteLink(String rawLink) async {
    final trimmed = rawLink.trim();
    if (trimmed.isEmpty) {
      return tr('Link mời trống.', 'The invite link is empty.');
    }
    String serverId = '';
    String channelId = '';
    bool isVoice = false;

    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.scheme == 'https' && isSpytifyLink(trimmed)) {
      serverId = (uri.queryParameters['join'] ?? '').trim();
      if (serverId.isEmpty) {
        final segs = uri.pathSegments;
        final joinIdx = segs.indexOf('join');
        if (joinIdx >= 0 && joinIdx + 1 < segs.length) {
          serverId = segs[joinIdx + 1].trim();
        }
      }
      channelId = (uri.queryParameters['ch'] ?? '').trim();
      isVoice = uri.queryParameters['voice'] == '1';
    } else if (uri != null && uri.scheme == 'spytify') {
      if (uri.host == 'join') {
        serverId =
            (uri.queryParameters['server'] ?? uri.queryParameters['code'] ?? '')
                .trim();
        channelId = (uri.queryParameters['ch'] ?? '').trim();
        isVoice = uri.queryParameters['voice'] == '1';
      } else {
        final segs = uri.pathSegments;
        if (segs.isNotEmpty) {
          if (segs.length >= 2 && segs.first == 'join') {
            serverId = segs.last.trim();
          } else if (segs.length >= 3 &&
              segs[0] == 'join' &&
              (segs[1] == 'voice' || segs[1] == 'chat')) {
            isVoice = segs[1] == 'voice';
            channelId = segs[2].trim();
          } else {
            serverId = segs.last.trim();
          }
        }
      }
    } else {
      serverId = trimmed
          .replaceFirst(RegExp(r'^spytify://station/join/'), '')
          .replaceAll('/', '')
          .trim();
    }

    if (serverId.isEmpty && channelId.isEmpty) {
      return tr('Link mời không hợp lệ.', 'The invite link is not valid.');
    }

    if (serverId.isNotEmpty && rustReady && authSession.authenticated) {
      final selfId = authSession.userId.trim();
      final member =
          _serverRolesById[serverId]?.memberIds.contains(selfId) ?? false;
      if (selfId.isNotEmpty && !member) {
        // Chỉ gửi phần của mình, máy chủ tự ghép vào danh sách thành viên.
        final res = await _postSignedApi('/api/community', {
          'action': 'save_server',
          'server': {
            'id': serverId,
            'member_ids': [selfId],
          },
        });
        if (res != null &&
            res['ok'] != true &&
            '${res['error']}'.contains('requires approval')) {
          return await requestJoinCommunity(serverId)
              ? tr(
                  'Cộng đồng này cần duyệt. Đã gửi lời xin vào, chờ chủ máy chủ đồng ý.',
                  'This community needs approval. Your request was sent, wait for the owner to accept.',
                )
              : tr(
                  'Cộng đồng này cần duyệt nhưng chưa gửi được lời xin vào.',
                  "This community needs approval, but the request couldn't be sent.",
                );
        }
      }
      await loadSpyJam();
    }

    if (serverId.isNotEmpty) {
      final matched = spyServers.any(
        (s) =>
            s.id.toLowerCase() == serverId.toLowerCase() ||
            s.name.toLowerCase().contains(serverId.toLowerCase()),
      );
      if (!matched && !rustReady) {
        final pretty = serverId.startsWith('srv_')
            ? serverId.substring(4).replaceAll('_', ' ').trim()
            : serverId;
        final serverName = pretty.isEmpty
            ? tr('Trạm Spy Jam', 'Spy Jam station')
            : pretty;
        final id = 'srv_join_${DateTime.now().millisecondsSinceEpoch}';
        spyServers = [
          ...spyServers,
          SpyJamServerDto(id: id, name: serverName, iconText: '🎧'),
        ];
        activeServerId = id;
        spyChannels = [
          SpyJamChannelDto(
            id: '${id}_general',
            serverId: id,
            name: 'trò-chuyện-chung',
            kind: 'text',
          ),
          SpyJamChannelDto(
            id: '${id}_voice',
            serverId: id,
            name: 'Phòng thoại chung',
            kind: 'voice',
          ),
        ];
        activeChannelId = spyChannels.first.id;
        spyMessages = [];
        statusNotice = tr(
          'Đã tham gia máy chủ "$serverName".',
          'Joined server "$serverName".',
        );
        spyJamShowFriends = false;
        setSection(NavSection.spyjam);
        notifyListeners();
        return null;
      }
      await selectServer(serverId);
    }

    spyJamShowFriends = false;
    setSection(NavSection.spyjam);
    if (isVoice) {
      final target =
          spyChannels.where((ch) => ch.id == channelId).firstOrNull ??
          spyChannels.where((ch) => ch.kind == 'voice').firstOrNull;
      if (target == null) {
        return tr(
          'Máy chủ này không có phòng thoại đó.',
          "This server doesn't have that voice room.",
        );
      }
      final targetName = target.name;
      if (!inVoiceCall || voiceRoomName != targetName) {
        joinVoiceRoom(targetName);
      }
    } else if (channelId.isNotEmpty) {
      await selectChannel(channelId);
    }
    return null;
  }

  /// Mở link mời từ trình duyệt hoặc ứng dụng khác. Lỗi hiện ở thanh thông báo
  /// vì lúc này không có hộp thoại nào đang mở.
  Future<void> openExternalLink(String link) async {
    if (!isSpytifyLink(link)) return;
    final error = await joinByInviteLink(link);
    if (error == null) return;
    statusNotice = error;
    notifyListeners();
  }

  Future<bool> joinSpyJamByInvite(String rawLink) async {
    final err = await joinByInviteLink(rawLink);
    return err == null;
  }

  Future<Map<String, dynamic>?> _postSignedApi(
    String path,
    Map<String, dynamic> payload,
  ) async {
    if (!rustReady || !authSession.authenticated) return null;
    try {
      final body = await rust.cloudSignedPost(
        path: path,
        payloadJson: jsonEncode(payload),
      );
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic>
          ? decoded
          : (decoded is Map ? Map<String, dynamic>.from(decoded) : null);
    } catch (_) {
      return null;
    }
  }

  void reorderSpyJamServers(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= spyServers.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    if (newIndex < 0 || newIndex >= spyServers.length || oldIndex == newIndex) {
      return;
    }
    final list = [...spyServers];
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);
    spyServers = list;
    _savedServerOrder = list.map((s) => s.id).toList();
    if (rustReady) {
      unawaited(
        rust
            .secureStoreSet(
              key: 'spytify_server_order',
              value: jsonEncode(_savedServerOrder),
            )
            .catchError((_) {}),
      );
    }
    notifyListeners();
  }

  PeerPresenceState? peerPresenceFor(String userId, {String? username}) =>
      _presenceService.peerPresence(userId, username: username);

  List<PeerPresenceState> get onlinePeers => _presenceService.onlinePeers;

  /// Những người đang ở cùng phòng thoại hiện tại theo Supabase Realtime Presence.
  List<RoomListener> get currentVoicePresencePeers {
    final serverId = _voiceServerId;
    final channelId = voiceChannelId;
    if (!inVoiceCall || serverId == null || channelId == null) return const [];
    final key = listeningRoomKey(serverId, channelId);
    final selfId = effectivePresenceUserId;
    return [
      for (final peer in onlinePeers)
        if (peer.roomKey == key && peer.id != selfId)
          RoomListener(
            id: peer.id,
            name: peer.displayName,
            avatarUrl: peer.avatarUrl,
          ),
    ];
  }

  /// Người đang ở trong một phòng nghe, mình đứng đầu nếu cũng ở đó.
  List<RoomListener> listenersIn(String serverId, String channelId) {
    final here =
        inVoiceCall &&
        _voiceServerId == serverId &&
        voiceChannelId == channelId;
    final selfId = effectivePresenceUserId;
    final name = authSession.authenticated
        ? authSession.displayName.trim()
        : '';
    final key = listeningRoomKey(serverId, channelId);
    final pool = spyAllMembers.isNotEmpty ? spyAllMembers : spyMembers;
    final seen = <String>{if (here && selfId.isNotEmpty) selfId};
    final list = <RoomListener>[
      if (here)
        RoomListener(
          id: selfId,
          name: name.isEmpty ? tr('Khách', 'Guest') : name,
          avatarUrl: profileAvatarPath,
        ),
    ];
    if (here && voiceRoom.value.connected) {
      for (final person in voiceRoom.value.people) {
        if (person.id.isNotEmpty && seen.add(person.id)) {
          list.add(
            RoomListener(
              id: person.id,
              name: person.name,
              avatarUrl:
                  pool.where((m) => m.id == person.id).firstOrNull?.avatarUrl ??
                  peerPresenceFor(person.id)?.avatarUrl,
            ),
          );
        }
      }
    } else {
      for (final peer in onlinePeers) {
        if (peer.roomKey == key && peer.id.isNotEmpty && seen.add(peer.id)) {
          list.add(
            RoomListener(
              id: peer.id,
              name: peer.displayName,
              avatarUrl: peer.avatarUrl,
            ),
          );
        }
      }
    }
    return list;
  }

  void _syncPresenceRoom() {
    final serverId = _voiceServerId, channelId = voiceChannelId;
    final dmPeerId = _activeDmPeerId;
    final roomKey = !inVoiceCall
        ? null
        : (serverId != null && channelId != null
              ? listeningRoomKey(serverId, channelId)
              : (dmPeerId != null && dmPeerId.isNotEmpty
                    ? _ringRoomId(dmPeerId)
                    : null));
    _presenceService.updateRoom(roomKey);
  }

  /// Ảnh đại diện của máy chủ Cộng đồng Spytify (lấy từ hồ sơ spytifycorp trong
  /// danh sách thành viên hoặc cache hồ sơ cloud để không bị mất khi đang xem
  /// máy chủ khác hoặc mục Bạn bè).
  String? get officialServerAvatarUrl {
    for (final m in spyMembers) {
      if (m.username.trim().toLowerCase() == 'spytifycorp') {
        final url = m.avatarUrl?.trim() ?? '';
        if (url.isNotEmpty) return url;
      }
    }
    for (final raw in _cachedRawProfiles ?? const <Map<String, dynamic>>[]) {
      final uname = (raw['username'] as String?)?.trim().toLowerCase() ?? '';
      if (uname == 'spytifycorp') {
        final url = (raw['avatar'] as String?)?.trim() ?? '';
        if (url.isNotEmpty) return url;
      }
    }
    return null;
  }

  /// Lấy ảnh đại diện của một người dùng từ presence, danh sách thành viên
  /// hoặc cache hồ sơ cloud.
  String? avatarUrlForUser(
    String userId, {
    String? username,
    String? fallbackUrl,
  }) {
    bool isValidUrl(String? raw) {
      final v = raw?.trim() ?? '';
      return v.startsWith('http://') ||
          v.startsWith('https://') ||
          v.startsWith('data:image/');
    }

    if (isValidUrl(fallbackUrl)) return fallbackUrl!.trim();
    final uid = userId.trim();
    final uname = (username ?? '').trim().toLowerCase();
    for (final m in spyMembers) {
      final match =
          (uid.isNotEmpty && m.id == uid) ||
          (uname.isNotEmpty && m.username.trim().toLowerCase() == uname);
      if (match && isValidUrl(m.avatarUrl)) return m.avatarUrl!.trim();
    }
    for (final raw in _cachedRawProfiles ?? const <Map<String, dynamic>>[]) {
      final rid = (raw['id'] as String?)?.trim() ?? '';
      final runame = (raw['username'] as String?)?.trim().toLowerCase() ?? '';
      final match =
          (uid.isNotEmpty && rid == uid) ||
          (uname.isNotEmpty && runame == uname);
      if (match) {
        final avatar = raw['avatar']?.toString();
        if (isValidUrl(avatar)) return avatar!.trim();
      }
    }
    return null;
  }

  /// Bạn bè đang trực tuyến và đang phát nhạc.
  List<PeerPresenceState> get listeningFriends => [
    for (final peer in onlinePeers)
      if ((peer.listening ?? '').trim().isNotEmpty &&
          spyFriendUsernames.contains(peer.username.trim().toLowerCase()))
        peer,
  ];

  String memberStatusFor(String userId, {String? username}) {
    final selfId = effectivePresenceUserId;
    if (authSession.authenticated &&
        selfId.isNotEmpty &&
        userId.trim() == selfId) {
      return spyPresenceStatus == 'invisible' ? 'offline' : spyPresenceStatus;
    }
    return _presenceService.peerPresence(userId, username: username)?.status ??
        'offline';
  }

  bool isUserOnline(String userId, {String? username}) {
    final selfId = effectivePresenceUserId;
    if (authSession.authenticated &&
        selfId.isNotEmpty &&
        userId.trim() == selfId) {
      return spyPresenceStatus != 'invisible';
    }
    return _presenceService.isOnline(userId, username: username);
  }

  void _startRealtimePresence() {
    if (!rustReady || !authSession.authenticated) return;
    final uid = effectivePresenceUserId;
    if (uid.isEmpty) return;
    final uname = profileUsername.trim().isNotEmpty
        ? profileUsername.trim()
        : authSession.email.trim().split('@').first;
    _presenceService.start(
      userId: uid,
      username: uname,
      displayName: authSession.displayName.trim(),
      status: spyPresenceStatus,
      avatarUrl: profileAvatarPath,
      bio: profileBio,
      thought: profileThought,
    );
    _syncPresenceActivity(force: true);
  }

  void _syncPresenceActivity({bool force = false}) {
    if (!rustReady || !authSession.authenticated) return;
    final hasPlaying = snapshot.hasTrack && snapshot.isPlaying;
    final listening = hasPlaying
        ? (snapshot.artist.trim().isNotEmpty
              ? '${snapshot.title.trim()} — ${snapshot.artist.trim()}'
              : snapshot.title.trim())
        : null;
    final listeningTrack = hasPlaying
        ? <String, dynamic>{
            'id': snapshot.trackId,
            'title': snapshot.title,
            'artist': snapshot.artist,
            if (snapshot.coverArt != null && snapshot.coverArt!.isNotEmpty)
              'coverArt': snapshot.coverArt,
            'source': snapshot.source,
          }
        : null;
    _presenceService.updateActivity(
      displayName: authSession.displayName.trim(),
      bio: profileBio,
      thought: profileThought,
      listening: listening,
      listeningTrack: listeningTrack,
      botKey: _activeBotKey,
      force: force,
    );
  }

  void _checkOutgoingDmCallAccepted() {
    if (!inVoiceCall ||
        !voiceRoomName.startsWith('DM · ') ||
        dmCallAccepted) {
      return;
    }
    final livekitPeerJoined =
        voiceRoom.value.connected && voiceRoom.value.people.isNotEmpty;
    final targetId = _outgoingCallTargetUserId?.trim() ?? '';
    var peerJoinedDm = livekitPeerJoined;
    if (!peerJoinedDm && targetId.isNotEmpty) {
      final peer = _presenceService.peerPresence(targetId);
      final peerRoom = peer?.roomKey?.trim() ?? '';
      peerJoinedDm =
          peerRoom.isNotEmpty &&
          (peerRoom == _ringRoomId(targetId) ||
              peerRoom.contains(targetId) ||
              peerRoom.startsWith('dm'));
    }
    if (peerJoinedDm) {
      dmCallAccepted = true;
      _outgoingRingTimer?.cancel();
      _outgoingRingTimer = null;
      stopCallRingtone();
      statusNotice = tr('Đã chấp nhận cuộc gọi', 'Call accepted');
      notifyListeners();
    }
  }

  /// Được gọi khi trạng thái phòng LiveKit cập nhật (vd: đầu bên kia vừa vào).
  void onVoiceRoomStateChanged() {
    _checkOutgoingDmCallAccepted();
  }

  void _refreshMemberOnlineStates() {
    _checkOutgoingDmCallAccepted();
    if (spyMembers.isEmpty) return;
    final selfId = effectivePresenceUserId;
    final authUid = authSession.userId.trim();
    final selfUserLower = profileUsername.trim().toLowerCase();
    final selfNameLower = authSession.displayName.trim().toLowerCase();
    var changed = false;
    final updated = spyMembers.map((m) {
      final isSelf =
          (selfId.isNotEmpty && m.id == selfId) ||
          (authUid.isNotEmpty && m.id == authUid) ||
          (selfUserLower.isNotEmpty &&
              m.username.trim().toLowerCase() == selfUserLower) ||
          (selfNameLower.isNotEmpty &&
              (m.displayName.trim().toLowerCase() == selfNameLower ||
                  m.username.trim().toLowerCase() == selfNameLower));
      final peer = isSelf
          ? null
          : _presenceService.peerPresence(m.id, username: m.username);
      final nextOnline = isSelf
          ? (spyPresenceStatus != 'invisible')
          : peer != null;
      final nextThought = (!isSelf && peer?.thought?.isNotEmpty == true)
          ? peer!.thought
          : m.thought;
      if (nextOnline != m.isOnline || nextThought != m.thought) {
        changed = true;
        return SpyJamMember(
          id: m.id,
          username: m.username,
          displayName: m.displayName,
          avatarUrl: m.avatarUrl,
          bannerUrl: m.bannerUrl,
          bannerColor: m.bannerColor,
          bio: m.bio,
          thought: nextThought,
          roleLabel: m.roleLabel,
          isOnline: nextOnline,
          tags: m.tags,
        );
      }
      return m;
    }).toList();
    if (!changed) {
      notifyListeners();
      return;
    }

    int rolePriority(String? r) {
      return switch (r) {
        'CHỦ' => 0,
        'ADMIN' => 1,
        'MOD' => 2,
        _ => 3,
      };
    }

    updated.sort((a, b) {
      if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
      final rp = rolePriority(a.roleLabel).compareTo(rolePriority(b.roleLabel));
      if (rp != 0) return rp;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    spyMembers = updated;
    if (activeServerId != null) {
      _spyServerMembersCache[activeServerId!] = updated;
    }
    notifyListeners();
  }

  void setSpyPresenceStatus(String status) {
    if (spyPresenceStatus == status) return;
    spyPresenceStatus = status;
    _presenceService.updateStatus(status);
    _refreshMemberOnlineStates();
    notifyListeners();
  }

  Future<bool> updateCloudProfile({
    String? displayName,
    String? avatar,
    String? banner,
    String? bannerColor,
    String? bio,
    String? thought,
    String? language,
  }) async {
    final fields = <String, dynamic>{};
    if (displayName != null) fields['display_name'] = displayName;
    if (avatar != null) fields['avatar'] = avatar;
    if (banner != null) fields['banner'] = banner;
    if (bannerColor != null) fields['banner_color'] = bannerColor;
    if (bio != null) fields['bio'] = bio;
    if (thought != null) fields['thought'] = thought;
    if (language != null) fields['language'] = language;
    if (fields.isEmpty) return false;
    final res = await _postSignedApi('/api/account', {
      'action': 'update_profile',
      'fields': fields,
    });
    final ok = res != null && res['_httpError'] != true && res['ok'] == true;
    if (displayName != null && displayName.trim().isNotEmpty) {
      authSession = AuthSessionDto(
        userId: authSession.userId,
        email: authSession.email,
        displayName: displayName.trim(),
        authenticated: authSession.authenticated,
      );
    }
    if (bannerColor != null) profileBannerColor = bannerColor.trim();
    if (bio != null) profileBio = bio.trim();
    if (thought != null) profileThought = thought.trim();
    _cachedRawProfiles = null;
    _spyServerMembersCache.clear();
    _syncPresenceActivity(force: true);
    notifyListeners();
    return ok;
  }

  Future<AccountLookupDto?> lookupAccount(String identifier) async {
    if (!rustReady) return null;
    try {
      return await rust.authLookupAccount(identifier: identifier.trim());
    } catch (_) {
      return null;
    }
  }

  Future<String?> resetPasswordWithOtp({
    required String email,
    required String otpCode,
    required String newPassword,
    String? userId,
  }) async {
    if (!rustReady) {
      return tr(
        'Cần lõi Rust để đặt lại mật khẩu.',
        'The Rust core is needed to reset the password.',
      );
    }
    try {
      await rust.authResetPasswordWithOtp(
        email: email.trim(),
        otpCode: otpCode.trim(),
        newPassword: newPassword,
        userId: userId,
      );
      statusNotice = tr(
        'Đã đặt lại mật khẩu thành công. Vui lòng đăng nhập lại.',
        'Password reset. Sign in again.',
      );
      notifyListeners();
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  Future<String?> resetPasswordWith2fa({
    required String userId,
    required String totpCode,
    required String newPassword,
  }) async {
    if (!rustReady) {
      return tr(
        'Cần lõi Rust để đặt lại mật khẩu.',
        'The Rust core is needed to reset the password.',
      );
    }
    try {
      await rust.authResetPasswordWith2Fa(
        userId: userId.trim(),
        totpCode: totpCode.trim(),
        newPassword: newPassword,
      );
      statusNotice = tr(
        'Đã đặt lại mật khẩu thành công. Vui lòng đăng nhập lại.',
        'Password reset. Sign in again.',
      );
      notifyListeners();
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (newPassword.length < 6) {
      return tr(
        'Mật khẩu mới phải có ít nhất 6 ký tự.',
        'The new password needs at least 6 characters.',
      );
    }
    if (!rustReady) {
      return tr(
        'Cần lõi Rust để đổi mật khẩu.',
        'The Rust core is needed to change the password.',
      );
    }
    try {
      await rust.authChangePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      statusNotice = tr('Đã đổi mật khẩu thành công.', 'Password changed.');
      notifyListeners();
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      return msg.isNotEmpty
          ? msg
          : tr(
              'Đổi mật khẩu thất bại. Vui lòng kiểm tra lại.',
              "Couldn't change the password. Check it and try again.",
            );
    }
  }

  Future<bool> logoutAllDevices() async {
    var ok = false;
    if (rustReady) {
      try {
        await rust.authLogoutAllDevices();
        ok = true;
      } catch (_) {
        ok = false;
      }
    }
    await signOut();
    statusNotice = ok
        ? tr('Đã đăng xuất khỏi tất cả thiết bị.', 'Signed out of all devices.')
        : tr('Đã đăng xuất khỏi thiết bị này.', 'Signed out of this device.');
    notifyListeners();
    return ok;
  }

  void _syncSpyJamPollTimer() {
    final shouldPoll =
        rustReady &&
        authSession.authenticated &&
        section == NavSection.spyjam &&
        isAppVisible &&
        activeChannelId != null &&
        activeChannelId!.isNotEmpty;
    if (!shouldPoll) {
      _spyJamPollTimer?.cancel();
      _spyJamPollTimer = null;
      return;
    }
    if (_spyJamPollTimer != null) return;
    _spyJamPollTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      if (!rustReady ||
          !authSession.authenticated ||
          section != NavSection.spyjam ||
          !isAppVisible) {
        _syncSpyJamPollTimer();
        return;
      }
      final chId = activeChannelId;
      if (chId != null && chId.isNotEmpty) {
        try {
          await _chat.refresh(_activeChatKey);
          if (spyMessages.isNotEmpty && activeServerId != null) {
            _lastSeenMessageIdByChannel['${activeServerId!}::$chId'] =
                spyMessages.last.id;
          }
        } catch (_) {}
      }
      _serverUnreadPollTick++;
      if (_serverUnreadPollTick % 3 == 0) {
        unawaited(_pollOtherServersUnread());
      }
    });
  }

  Future<void> _pollOtherServersUnread() async {
    if (!rustReady || !authSession.authenticated || !isAppVisible) return;
    final viewingServerId =
        (section == NavSection.spyjam && !spyJamShowFriends)
        ? activeServerId
        : null;
    final selfName = authSession.displayName.trim().toLowerCase();
    var gained = 0;
    for (final srv in spyServers) {
      if (srv.id == viewingServerId) continue;
      final channels = _spyServerChannelsCache[srv.id];
      final textCh = channels?.where((ch) => ch.kind != 'voice').firstOrNull;
      if (textCh == null) continue;
      final key = '${srv.id}::${textCh.id}';
      try {
        final msgs = await rust.spyjamFetchMessages(channelId: textCh.id);
        if (msgs.isEmpty) continue;
        final latestId = msgs.last.id;
        final prevId = _lastSeenMessageIdByChannel[key];
        _lastSeenMessageIdByChannel[key] = latestId;
        if (prevId == null || prevId == latestId) continue;
        final idx = msgs.lastIndexWhere((m) => m.id == prevId);
        final newer = idx >= 0 ? msgs.sublist(idx + 1) : [msgs.last];
        final fromOthers = newer
            .where((m) => m.senderName.trim().toLowerCase() != selfName)
            .length;
        final mentions = newer
            .where((m) => spyMessageMentionsMe(m, srv.id))
            .length;
        if (mentions > 0) {
          _mentionCountByServerId[srv.id] =
              mentionCountForServer(srv.id) + mentions;
        }
        if (fromOthers > 0) {
          unreadCountByServerId[srv.id] =
              (unreadCountByServerId[srv.id] ?? 0) + fromOthers;
          gained += fromOthers;
        }
      } catch (_) {}
    }
    if (gained > 0) {
      if (spyPresenceStatus != 'dnd') {
        unawaited(VoiceSoundService.playMessageAlert());
      }
      notifyListeners();
    }
  }

  String _chatKeyOf(String channelId) => channelId.startsWith('dm::')
      ? channelId
      : '${activeServerId ?? 'srv_spytify_official'}::$channelId';

  String get _activeChatKey =>
      _chatKeyOf(activeChannelId ?? 'srv_spytify_general');

  final Set<String> _previewRequested = {};

  /// Tin cuối của một kênh, để hiện dưới tên kênh. Kênh chưa mở thì lấy từ
  /// máy trước, rồi tải ngầm một lần.
  SpyJamMessageDto? lastChannelMessage(String channelId) {
    final key = _chatKeyOf(channelId);
    if (key == _activeChatKey && spyMessages.isNotEmpty) {
      return spyMessages.last;
    }
    if (_chat.contains(key)) return _chat[key].lastOrNull;
    if (!rustReady) return null;
    if (_previewRequested.add(key)) {
      unawaited(
        _chat.refresh(key).then((_) => notifyListeners()).catchError((_) {
          _previewRequested.remove(key);
        }),
      );
    }
    return _readCachedChannelMessages(key).lastOrNull;
  }

  /// Đổi tin nhắn của một kênh, rồi hiện ra nếu kênh đó đang mở.
  void _changeChat(String key, void Function() change) {
    if (key == _activeChatKey) _chat[key] = spyMessages;
    change();
    if (key == _activeChatKey) spyMessages = _chat[key];
    notifyListeners();
  }

  /// Việc cần làm để gửi lại, theo id của tin chưa gửi được.
  final Map<String, Future<void> Function()> _failedSpyMessages = {};

  bool spyMessageFailed(String id) => _failedSpyMessages.containsKey(id);

  Future<void> retrySpyJamMessage(String id) async {
    final resend = _failedSpyMessages.remove(id);
    if (resend == null) return;
    final key = _activeChatKey;
    _changeChat(key, () => _chat.removeMessage(key, id));
    await resend();
  }

  /// Tin mới chỉ có trên máy này: đang gửi, gửi hỏng hoặc do bot trả lời.
  bool _isLocalSpyMessage(SpyJamMessageDto m) =>
      m.id.startsWith('opt_') || m.id.startsWith('bot_');

  bool _isMySpyMessage(SpyJamMessageDto m) =>
      m.senderId != null && m.senderId == authSession.userId.trim();

  /// Chỉ sửa được tin chữ của mình, không sửa được tin chia sẻ nhạc hay tệp.
  bool canEditSpyMessage(SpyJamMessageDto m) =>
      _isMySpyMessage(m) &&
      !_isLocalSpyMessage(m) &&
      m.sharedAlbumTitle == null &&
      m.body.trim().isNotEmpty &&
      !m.body.contains('📎 ') &&
      !m.body.startsWith('🎵 ');

  /// Tin của mình, hoặc mọi tin khi là chủ hay Mod. Máy chủ cũng kiểm tra lại.
  bool canDeleteSpyMessage(SpyJamMessageDto m) =>
      spyMessageFailed(m.id) ||
      (!_isLocalSpyMessage(m) &&
          (_isMySpyMessage(m) || canManageServer(activeServerId ?? '')));

  bool canPinSpyMessage(SpyJamMessageDto m) =>
      !_isLocalSpyMessage(m) && canManageServer(activeServerId ?? '');

  List<SpyJamMessageDto> get pinnedSpyMessages => [
    for (final m in spyMessages)
      if (m.pinnedAt != null) m,
  ];

  /// Hiện [next] ngay, rồi trả lại tin cũ nếu máy chủ không nhận.
  Future<bool> _replaceSpyMessage(
    SpyJamMessageDto old,
    SpyJamMessageDto next,
    Future<void> Function(String key) save,
  ) async {
    final key = _activeChatKey;
    _changeChat(key, () => _chat.replace(key, old.id, next));
    if (!rustReady) return true;
    return _chat.write(key, () async {
      try {
        await save(key);
        _emitChannelChatDelta(key, {
          'op': 'replace',
          'id': next.id,
          'body': next.body,
          'editedAt': ?next.editedAt,
          'pinnedAt': next.pinnedAt,
        });
        return true;
      } catch (_) {
        _changeChat(key, () => _chat.replace(key, old.id, old));
        return false;
      }
    });
  }

  Future<bool> editSpyJamMessage(SpyJamMessageDto message, String body) async {
    final clean = body.trim();
    if (clean.isEmpty) return false;
    if (clean == message.body.trim()) return true;
    final now = DateTime.now().toUtc().toIso8601String();
    return _replaceSpyMessage(
      message,
      copySpyMessage(message, body: clean, editedAt: now),
      (key) => rust.spyjamEditMessage(
        channelId: key,
        messageId: message.id,
        body: clean,
        editedAt: now,
      ),
    );
  }

  Future<bool> togglePinSpyJamMessage(SpyJamMessageDto message) {
    final pin = message.pinnedAt == null;
    final now = DateTime.now().toUtc().toIso8601String();
    return _replaceSpyMessage(
      message,
      copySpyMessage(message, pinnedAt: () => pin ? now : null),
      (key) => rust.spyjamPinMessage(
        channelId: key,
        messageId: message.id,
        pinned: pin,
      ),
    );
  }

  Future<bool> deleteSpyJamMessage(SpyJamMessageDto message) async {
    final key = _activeChatKey;
    void remove() =>
        _changeChat(key, () => _chat.removeMessage(key, message.id));
    if (!rustReady || _failedSpyMessages.remove(message.id) != null) {
      remove();
      return true;
    }
    return _chat.write(key, () async {
      try {
        await rust.spyjamDeleteMessage(channelId: key, messageId: message.id);
        remove();
        _emitChannelChatDelta(key, {'op': 'delete', 'id': message.id});
        return true;
      } catch (_) {
        return false;
      }
    });
  }

  String _channelCacheStoreKey(String chatKey) =>
      'spy_ch_msgs_${chatKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}';

  List<SpyJamMessageDto> _readCachedChannelMessages(String chatKey) {
    final raw = _store.read(_channelCacheStoreKey(chatKey));
    if (raw is! List) return const [];
    final out = <SpyJamMessageDto>[];
    for (final item in raw.whereType<Map>()) {
      final id = (item['id'] as String?) ?? '';
      final sender = (item['s'] as String?) ?? '';
      if (id.isEmpty || sender.isEmpty) continue;
      out.add(
        SpyJamMessageDto(
          id: id,
          channelId: (item['c'] as String?) ?? chatKey,
          senderName: sender,
          body: (item['b'] as String?) ?? '',
          createdAt: (item['t'] as String?) ?? '',
          replyToId: item['r'] as String?,
          replyPreview: item['rp'] as String?,
          editedAt: item['e'] as String?,
          pinnedAt: item['p'] as String?,
          sharedAlbumCount: (item['ac'] as num?)?.toInt() ?? 0,
          reactions: const [],
        ),
      );
    }
    return out;
  }

  void _saveCachedChannelMessages(String chatKey, List<SpyJamMessageDto> msgs) {
    if (msgs.isEmpty) return;
    final tail = msgs.length > 30 ? msgs.sublist(msgs.length - 30) : msgs;
    unawaited(
      _store.write(_channelCacheStoreKey(chatKey), [
        for (final m in tail)
          {
            'id': m.id,
            'c': m.channelId,
            's': m.senderName,
            'b': m.body,
            't': m.createdAt,
            if (m.replyToId != null) 'r': m.replyToId,
            if (m.replyPreview != null) 'rp': m.replyPreview,
            if (m.editedAt != null) 'e': m.editedAt,
            if (m.pinnedAt != null) 'p': m.pinnedAt,
          },
      ]),
    );
  }

  Future<void> selectChannel(String channelId) async {
    final serverId = activeServerId ?? 'srv_spytify_official';
    if (!rustReady && activeChannelId != channelId) {
      // Bản xem trước không có máy chủ, tin nhắn chỉ nằm trong bộ nhớ này.
      _chat['$serverId::$activeChannelId'] = spyMessages;
      final next = '$serverId::$channelId';
      _chat[next] = _chat[next];
    }
    activeChannelId = channelId;
    final key = _chatKeyOf(channelId);

    if (_chat.contains(key)) {
      spyMessages = _chat[key];
      spyMessagesLoading = false;
      _syncSpyJamPollTimer();
      notifyListeners();
    } else if (rustReady) {
      // Hiện ngay tin nhắn gần nhất đã cache cục bộ trong lúc tải tin mới ở nền.
      final diskCached = _readCachedChannelMessages(key);
      if (diskCached.isNotEmpty) {
        _chat[key] = diskCached;
        spyMessages = diskCached;
        spyMessagesLoading = false;
      } else {
        spyMessages = [];
        spyMessagesLoading = true;
      }
      notifyListeners();
    }

    if (rustReady) {
      try {
        await _chat.refresh(key);
        if (_chat.contains(key)) {
          _saveCachedChannelMessages(key, _chat[key]);
        }
      } finally {
        if (activeChannelId == channelId) {
          spyMessagesLoading = false;
        }
      }
    }
    _mentionSeen[key] ??= {for (final m in _chat[key]) m.id};
    _syncSpyJamPollTimer();
    notifyListeners();
  }

  Future<void> sendSpyJamMessage(
    String body, {
    String? replyToId,
    String? replyPreview,
    String? sharedAlbumTitle,
    int sharedAlbumCount = 0,
    String? imageUrl,
    String? fileName,
    String? fileUrl,
  }) async {
    final clean = body.trim();
    final chId = activeChannelId ?? 'srv_spytify_general';
    final hasImage = imageUrl != null && imageUrl.trim().isNotEmpty;
    final hasFile = fileUrl != null && fileUrl.trim().isNotEmpty;
    final hasAlbum = sharedAlbumTitle != null && sharedAlbumTitle.isNotEmpty;
    if (clean.isEmpty && !hasAlbum && !hasImage && !hasFile) {
      return;
    }
    final key = _chatKeyOf(chId);
    final now = DateTime.now();
    final message = SpyJamMessageDto(
      id: '${rustReady ? 'opt' : 'm'}_${now.microsecondsSinceEpoch}',
      channelId: chId,
      senderName: authSession.authenticated
          ? authSession.displayName
          : tr('Bạn', 'You'),
      body: clean.isNotEmpty
          ? clean
          : (hasFile
                ? '📎 ${fileName ?? tr('Tệp', 'File')} — ${fileUrl.trim()}'
                : ''),
      replyToId: replyToId,
      replyPreview: replyPreview,
      reactions: const [],
      sharedAlbumTitle: sharedAlbumTitle,
      sharedAlbumCount: sharedAlbumCount,
      imageUrl: hasImage ? imageUrl.trim() : null,
      createdAt: now.toUtc().toIso8601String(),
      senderId: authSession.userId.trim(),
    );
    _changeChat(key, () => _chat.add(key, message));
    if (musicBotCalledBy(clean) != null) {
      unawaited(_handleSpyJamBotCommand(clean, chId));
    }
    if (!rustReady) return;
    await _deliverSpyMessage(
      key,
      message,
      () => rust.spyjamSendMessage(
        channelId: key,
        body: clean,
        replyToId: replyToId,
        replyPreview: replyPreview,
        sharedAlbumTitle: sharedAlbumTitle,
        sharedAlbumCount: sharedAlbumCount,
        imageUrl: hasImage ? imageUrl.trim() : null,
        fileName: fileName?.trim().isNotEmpty == true ? fileName!.trim() : null,
        fileUrl: hasFile ? fileUrl.trim() : null,
      ),
    );
  }

  Future<void> _deliverSpyMessage(
    String key,
    SpyJamMessageDto message,
    Future<SpyJamMessageDto> Function() send,
  ) => _chat.write(key, () async {
    // Bắn trước delta lạc quan (chỉ áp dụng cho phòng thoại LiveKit & kênh công khai;
    // kênh riêng tư chờ ghi xong DB rồi mới bắn ping rỗng để giữ bảo mật).
    final canOptimistic =
        (inVoiceCall && sendToRoom != null && _listeningRoomOpen) ||
        (!key.startsWith('dm::') && _isPublicChatServer(activeServerId));
    if (canOptimistic) {
      _emitChannelChatDelta(key, {
        'op': 'add',
        'id': message.id,
        'channelId': message.channelId,
        'senderId': ?message.senderId,
        'senderName': message.senderName,
        'body': message.body,
        'createdAt': message.createdAt,
        'replyToId': ?message.replyToId,
        'replyPreview': ?message.replyPreview,
        'sharedAlbumTitle': ?message.sharedAlbumTitle,
        'sharedAlbumCount': message.sharedAlbumCount,
        'imageUrl': ?message.imageUrl,
      });
    }
    try {
      final sent = await send();
      _emitChannelChatDelta(key, {
        'op': 'add',
        'id': sent.id,
        'clientId': message.id,
        'channelId': sent.channelId,
        'senderId': ?sent.senderId,
        'senderName': sent.senderName,
        'body': sent.body,
        'createdAt': sent.createdAt,
        'replyToId': ?sent.replyToId,
        'replyPreview': ?sent.replyPreview,
        'sharedAlbumTitle': ?sent.sharedAlbumTitle,
        'sharedAlbumCount': sent.sharedAlbumCount,
        'imageUrl': ?sent.imageUrl,
      });
      _changeChat(
        key,
        () => _chat.replace(
          key,
          message.id,
          copySpyMessage(sent, createdAt: message.createdAt),
        ),
      );
    } catch (e) {
      statusNotice = tr(
        'Lỗi gửi tin nhắn: $e',
        "Couldn't send the message: $e",
      );
      _failedSpyMessages[message.id] = () {
        _changeChat(key, () => _chat.add(key, message));
        return _deliverSpyMessage(key, message, send);
      };
      _changeChat(key, () => _chat.keepLocal(key, message.id));
    }
  });

  void _appendLocalBotMessage(String chId, String botName, String text) {
    final key = _chatKeyOf(chId);
    final now = DateTime.now();
    final msg = SpyJamMessageDto(
      id: 'bot_${now.microsecondsSinceEpoch}',
      channelId: chId,
      senderName: botName,
      body: text,
      reactions: const [],
      sharedAlbumCount: 0,
      createdAt: now.toUtc().toIso8601String(),
    );
    _changeChat(key, () => _chat.addLocal(key, msg));
  }

  Future<void> playAlbumInVoiceBot(
    AlbumSummary album, {
    String? channelId,
    SpyMusicBot? bot,
  }) async {
    final chId = channelId ?? activeChannelId ?? 'srv_spytify_general';
    final caller = bot ?? _baseMusicBot;
    final botName = caller.name;
    if (!inVoiceCall) {
      statusNotice = tr(
        'Hãy tham gia một phòng thoại trước khi dùng lệnh /pa.',
        'Join a voice room before using /pa.',
      );
      notifyListeners();
      return;
    }
    final busy = _musicBotBusyNotice(caller);
    if (busy != null) {
      _appendLocalBotMessage(chId, botName, busy);
      return;
    }

    List<TrackItem> tracks;
    try {
      tracks = rustReady
          ? await rust.libraryAlbumGetTracks(albumId: album.id)
          : List<TrackItem>.from(_mockAlbumTracks[album.id] ?? const []);
    } catch (e) {
      _appendLocalBotMessage(
        chId,
        botName,
        tr(
          'Không thể tải danh sách bài trong album "${album.name}": $e',
          'Couldn\'t load the songs in album "${album.name}": $e',
        ),
      );
      return;
    }

    if (tracks.isEmpty) {
      _appendLocalBotMessage(
        chId,
        botName,
        tr(
          'Album "${album.name}" chưa có bài hát nào.',
          'Album "${album.name}" has no songs yet.',
        ),
      );
      return;
    }

    final first = tracks.first;
    String? url;
    final directVid =
        YoutubeVideoResolver.extractVideoId(first.pathOrUrl) ??
        YoutubeVideoResolver.extractVideoId(first.id);
    if (directVid != null) {
      url = 'https://www.youtube.com/watch?v=$directVid';
    } else if (rustReady) {
      try {
        final query = first.artist.isNotEmpty
            ? '${first.title} ${first.artist}'
            : first.title;
        final results = await rust.searchTracks(
          query: query,
          sourceFilter: 'youtube',
        );
        if (results.isEmpty) {
          _appendLocalBotMessage(
            chId,
            botName,
            tr(
              'Không tìm thấy nguồn phát YouTube cho "${first.title}".',
              'No YouTube source found for "${first.title}".',
            ),
          );
          return;
        }
        final top = results.first;
        final foundVid = YoutubeVideoResolver.extractVideoId(top.urlOrId);
        url = foundVid != null
            ? 'https://www.youtube.com/watch?v=$foundVid'
            : top.urlOrId;
      } catch (e) {
        _appendLocalBotMessage(
          chId,
          botName,
          tr(
            'Lỗi tìm nguồn phát cho "${first.title}": $e',
            'Couldn\'t find a source for "${first.title}": $e',
          ),
        );
        return;
      }
    } else {
      url = first.pathOrUrl.isNotEmpty ? first.pathOrUrl : first.id;
    }

    radioBotQueue
      ..clear()
      ..addAll(tracks);
    radioBotQueueIndex = 0;
    _startRoomBot(caller, title: '${album.name} · ${first.title}', url: url);
    _appendLocalBotMessage(
      chId,
      botName,
      tr(
        '💿 Đang phát album "${album.name}" (${tracks.length} bài) · Bắt đầu với: ${first.title}',
        '💿 Playing album "${album.name}" (${tracks.length} songs) · Starting with: ${first.title}',
      ),
    );
  }

  Future<void> skipRadioBotTrack({String? channelId}) async {
    final chId = channelId ?? activeChannelId ?? 'srv_spytify_general';
    final botName =
        (activeRadioBotName != null && activeRadioBotName!.isNotEmpty)
        ? activeRadioBotName!
        : customBotName;
    if (radioBotQueue.isEmpty ||
        radioBotQueueIndex + 1 >= radioBotQueue.length) {
      if (!activeRadioIsStation) {
        stopRadioBot();
        _appendLocalBotMessage(
          chId,
          botName,
          tr(
            '👋 Đã phát hết nhạc — $botName đã rời phòng thoại.',
            '👋 The music is over. $botName left the voice room.',
          ),
        );
      } else {
        _appendLocalBotMessage(
          chId,
          botName,
          tr('Đã hết danh sách phát của bot.', "The bot's queue is finished."),
        );
      }
      return;
    }
    final nextIndex = radioBotQueueIndex + 1;
    final next = radioBotQueue[nextIndex];
    final before = _roomBotClock.mark;
    String? url;
    final directVid =
        YoutubeVideoResolver.extractVideoId(next.pathOrUrl) ??
        YoutubeVideoResolver.extractVideoId(next.id);
    if (directVid != null) {
      url = 'https://www.youtube.com/watch?v=$directVid';
    } else if (rustReady) {
      try {
        final query = next.artist.isNotEmpty
            ? '${next.title} ${next.artist}'
            : next.title;
        final results = await rust.searchTracks(
          query: query,
          sourceFilter: 'youtube',
        );
        if (results.isEmpty) {
          _appendLocalBotMessage(
            chId,
            botName,
            tr(
              'Không tìm thấy nguồn phát YouTube cho "${next.title}".',
              'No YouTube source found for "${next.title}".',
            ),
          );
          return;
        }
        final top = results.first;
        final foundVid = YoutubeVideoResolver.extractVideoId(top.urlOrId);
        url = foundVid != null
            ? 'https://www.youtube.com/watch?v=$foundVid'
            : top.urlOrId;
      } catch (e) {
        _appendLocalBotMessage(
          chId,
          botName,
          tr('Lỗi chuyển bài: $e', "Couldn't change songs: $e"),
        );
        return;
      }
    } else {
      url = next.pathOrUrl.isNotEmpty ? next.pathOrUrl : next.id;
    }
    final title = next.artist.isNotEmpty
        ? '${next.title} · ${next.artist}'
        : next.title;
    // Trong lúc tìm bài, người khác đã chuyển hoặc dừng bot rồi.
    if (!isRoomBotActive || _roomBotClock.mark != before) return;
    radioBotQueueIndex = nextIndex;
    _playRoomBotTrack(title: title, url: url);
    _appendLocalBotMessage(
      chId,
      botName,
      tr('⏭️ Chuyển bài tiếp theo: $title', '⏭️ Next song: $title'),
    );
  }

  Future<bool> _handleSpyJamBotCommand(String clean, String chId) async {
    final parts = clean.split(RegExp(r'\s+'));
    var rawCmd = parts.first.toLowerCase();
    final caller = musicBotCalledBy(clean) ?? _baseMusicBot;
    if (!rawCmd.startsWith('/')) {
      rawCmd = '/${rawCmd.substring(caller.prefix.length)}';
    }
    final cmd = rawCmd;
    final arg = parts.length > 1
        ? clean.substring(parts.first.length).trim()
        : '';
    // Lệnh phát do bot được gọi trả lời, các lệnh khác do bot đang phát.
    final startsMusic = const [
      '/p',
      '/play',
      '/pa',
      '/playalbum',
    ].contains(cmd);
    final botName = startsMusic || (activeRadioBotName ?? '').isEmpty
        ? caller.name
        : activeRadioBotName!;

    // Bot đang phát ở phòng khác thì chỉ báo, trừ lệnh cho bot của phòng này.
    if (inVoiceCall &&
        (startsMusic ||
            (!isRadioBotActive &&
                const [
                  '/stop',
                  '/pause',
                  '/resume',
                  '/skip',
                  '/np',
                  '/share',
                ].contains(cmd)))) {
      final busy = _musicBotBusyNotice(caller);
      if (busy != null) {
        _appendLocalBotMessage(chId, caller.name, busy);
        return true;
      }
    }

    if (cmd == '/pa' || cmd == '/playalbum') {
      if (!inVoiceCall) {
        statusNotice = tr(
          'Hãy tham gia một phòng thoại trước khi dùng lệnh /pa.',
          'Join a voice room before using /pa.',
        );
        notifyListeners();
        return true;
      }
      if (arg.isEmpty) {
        if (albums.isEmpty) {
          _appendLocalBotMessage(
            chId,
            botName,
            tr(
              'Bạn chưa có album nào trong thư viện.',
              'You have no albums in your library yet.',
            ),
          );
        } else {
          final lines = albums
              .map(
                (a) => tr(
                  '• ${a.name} (${a.trackCount} bài)',
                  '• ${a.name} (${a.trackCount} songs)',
                ),
              )
              .join('\n');
          _appendLocalBotMessage(
            chId,
            botName,
            tr(
              '💿 Danh sách album của bạn (gõ /pa <tên album> để phát):\n$lines',
              '💿 Your albums (type /pa <album name> to play):\n$lines',
            ),
          );
        }
        return true;
      }
      final q = arg.toLowerCase();
      AlbumSummary? match;
      for (final a in albums) {
        if (a.name.toLowerCase().contains(q)) {
          match = a;
          break;
        }
      }
      if (match == null) {
        _appendLocalBotMessage(
          chId,
          botName,
          tr(
            'Không tìm thấy album phù hợp với "$arg".',
            'No album matches "$arg".',
          ),
        );
        return true;
      }
      await playAlbumInVoiceBot(match, channelId: chId, bot: caller);
      return true;
    }

    if (cmd == '/p' || cmd == '/play') {
      if (!inVoiceCall) {
        statusNotice = tr(
          'Hãy tham gia một phòng thoại trước khi dùng lệnh /p.',
          'Join a voice room before using /p.',
        );
        notifyListeners();
        return true;
      }
      if (arg.isEmpty) {
        _appendLocalBotMessage(
          chId,
          botName,
          tr(
            'Cú pháp: ${caller.prefix}p <tên bài hát hoặc link YouTube>',
            'Usage: ${caller.prefix}p <song name or YouTube link>',
          ),
        );
        return true;
      }
      String? url;
      String title = arg;
      final vid = YoutubeVideoResolver.extractVideoId(arg);
      if (vid != null) {
        url = 'https://www.youtube.com/watch?v=$vid';
        title = 'YouTube ($vid)';
      } else if (rustReady) {
        try {
          final results = await rust.searchTracks(
            query: arg,
            sourceFilter: 'youtube',
          );
          if (results.isEmpty) {
            _appendLocalBotMessage(
              chId,
              botName,
              tr(
                'Không tìm thấy bài hát phù hợp cho "$arg".',
                'No song matches "$arg".',
              ),
            );
            return true;
          }
          final first = results.first;
          final foundVid = YoutubeVideoResolver.extractVideoId(first.urlOrId);
          url = foundVid != null
              ? 'https://www.youtube.com/watch?v=$foundVid'
              : first.urlOrId;
          title = first.artist.isNotEmpty
              ? '${first.title} · ${first.artist}'
              : first.title;
        } catch (e) {
          _appendLocalBotMessage(
            chId,
            botName,
            tr('Lỗi tìm bài "$arg": $e', 'Couldn\'t search for "$arg": $e'),
          );
          return true;
        }
      } else {
        url = arg;
      }
      _startRoomBot(caller, title: title, url: url);
      _appendLocalBotMessage(
        chId,
        botName,
        tr(
          '🎵 Đang phát trong phòng thoại: $title',
          '🎵 Playing in the voice room: $title',
        ),
      );
      return true;
    }

    if (cmd == '/stop') {
      if (!inVoiceCall) return false;
      _stopRoomBot();
      _appendLocalBotMessage(
        chId,
        botName,
        tr(
          '⏹️ Đã dừng phát nhạc trong phòng thoại.',
          '⏹️ Stopped the music in the voice room.',
        ),
      );
      return true;
    }

    if (cmd == '/pause') {
      if (!inVoiceCall) return false;
      setRoomBotPaused(true);
      _appendLocalBotMessage(
        chId,
        botName,
        tr('⏸️ Đã tạm dừng nhạc bot.', '⏸️ Bot paused.'),
      );
      return true;
    }

    if (cmd == '/resume') {
      if (!inVoiceCall) return false;
      setRoomBotPaused(false);
      _appendLocalBotMessage(
        chId,
        botName,
        tr('▶️ Đã tiếp tục phát nhạc bot.', '▶️ Bot resumed.'),
      );
      return true;
    }

    if (cmd == '/skip') {
      if (!inVoiceCall) return false;
      await skipRadioBotTrack(channelId: chId);
      return true;
    }

    if (cmd == '/queue') {
      if (radioBotQueue.isEmpty || radioBotQueueIndex >= radioBotQueue.length) {
        _appendLocalBotMessage(
          chId,
          botName,
          tr('Hàng đợi bot đang trống.', "The bot's queue is empty."),
        );
        return true;
      }
      final upcoming = radioBotQueue.skip(radioBotQueueIndex).take(10).toList();
      final lines = [
        for (var i = 0; i < upcoming.length; i++)
          '${i == 0 ? '▶' : '$i.'} ${upcoming[i].title}${upcoming[i].artist.isNotEmpty ? ' · ${upcoming[i].artist}' : ''}',
      ].join('\n');
      _appendLocalBotMessage(
        chId,
        botName,
        tr(
          '📃 Hàng đợi bot (${radioBotQueue.length - radioBotQueueIndex} bài):\n$lines',
          '📃 Bot queue (${radioBotQueue.length - radioBotQueueIndex} songs):\n$lines',
        ),
      );
      return true;
    }

    if (cmd == '/np') {
      final now = activeRadioStreamTitle;
      _appendLocalBotMessage(
        chId,
        botName,
        (now != null && now.isNotEmpty)
            ? tr('🎧 Đang phát: $now', '🎧 Now playing: $now')
            : tr(
                'Bot hiện chưa phát bài nào.',
                "The bot isn't playing anything.",
              ),
      );
      return true;
    }

    if (cmd == '/share') {
      if (!isRadioBotActive) {
        _appendLocalBotMessage(
          chId,
          botName,
          tr(
            'Bot chưa phát nguồn nhạc nào để chia sẻ màn hình.',
            'The bot has nothing playing to share.',
          ),
        );
        return true;
      }
      toggleRadioBotScreenShare();
      _appendLocalBotMessage(
        chId,
        botName,
        radioBotScreenSharing
            ? tr(
                '🖥️ Đang chia sẻ màn hình luồng phát trực tiếp...',
                '🖥️ Sharing the live stream...',
              )
            : tr('🖥️ Đã tắt chia sẻ màn hình.', '🖥️ Screen share stopped.'),
      );
      return true;
    }

    return false;
  }

  void startCallRingtone({bool loop = true, int volume = 950}) {
    if (!rustReady) return;
    unawaited(VoiceSoundService.startRingtone(loop: loop, volume: volume));
  }

  void stopCallRingtone() {
    if (!rustReady) return;
    unawaited(VoiceSoundService.stopRingtone());
  }

  void joinVoiceRoom(String roomName) {
    final target = roomName.trim();
    if (target.isEmpty) return;
    // Hai máy chủ có thể có phòng trùng tên.
    if (inVoiceCall &&
        voiceRoomName == target &&
        voiceChannelId == _voiceChannelIdFor(target)) {
      return;
    }
    if (inVoiceCall) {
      toggleVoiceCall();
    }
    toggleVoiceCall(roomName: target);
  }

  /// Xin vé vào phòng. Vé về trễ, khi người dùng đã sang phòng khác, bị bỏ qua.
  void _connectVoiceRoom(String room, String? serverId) {
    final attempt = ++_voiceAttempt;
    // Gói có thể vừa được cấp hoặc vừa hết hạn từ lúc mở app.
    unawaited(refreshEntitlements());
    livekitServerUrl = null;
    livekitRoomToken = null;
    final name = authSession.displayName.trim();
    unawaited(
      rust
          .livekitFetchRoomToken(
            roomName: room,
            serverId: serverId,
            participantName: name.isEmpty ? 'Spytify Listener' : name,
          )
          .then((info) {
            if (!inVoiceCall || attempt != _voiceAttempt) return;
            livekitServerUrl = info.serverUrl;
            livekitRoomToken = info.token;
            livekitStatus = '';
            notifyListeners();
          })
          .catchError((Object e) {
            if (!inVoiceCall || attempt != _voiceAttempt) return;
            livekitStatus = tr(
              'Chưa vào được phòng thoại: $e',
              "Couldn't join the voice room: $e",
            );
            statusNotice = livekitStatus;
            notifyListeners();
          }),
    );
  }

  /// Kênh thoại có tên [name] trong máy chủ đang mở.
  String? _voiceChannelIdFor(String name) => spyChannels
      .where((ch) => ch.kind != 'text' && ch.name == name)
      .firstOrNull
      ?.id;

  /// [dmUserId] là người ở đầu bên kia khi đây là cuộc gọi riêng.
  void toggleVoiceCall({
    String? roomName,
    String? channelId,
    String? dmUserId,
  }) {
    roomName ??= tr('Phòng thoại Jam', 'Jam voice room');

    if (inVoiceCall) {
      _voiceAttempt++;
      _outgoingRingTimer?.cancel();
      _outgoingRingTimer = null;
      dmCallAccepted = false;
      if (_outgoingCallTargetUserId != null &&
          _outgoingCallTargetUserId!.isNotEmpty) {
        unawaited(
          _communityAction('cancel_ring', {
            'targetUserId': _outgoingCallTargetUserId,
            'roomId': _ringRoomId(_outgoingCallTargetUserId!),
            'callId': _outgoingCallId,
          }),
        );
      }
      _outgoingCallTargetUserId = null;
      _outgoingCallId = null;
      _activeDmPeerId = null;
      if (voiceRoomName.startsWith('DM · ') && _activeDmCallFriend != null) {
        final started = _activeDmCallStartedAt;
        final secs = started == null
            ? 0
            : DateTime.now().difference(started).inSeconds;
        final durLabel = secs > 0
            ? ' (${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')})'
            : '';
        _recordDmCallHistory(
          _activeDmCallFriend!,
          tr(
            '📞 Cuộc gọi thoại đã kết thúc$durLabel',
            '📞 Voice call ended$durLabel',
          ),
        );
        _activeDmCallFriend = null;
        _activeDmCallStartedAt = null;
      }
      final prevServerId = _voiceServerId;
      final prevChannelId = voiceChannelId;
      final prevRoomName = voiceRoomName;
      inVoiceCall = false;
      _listeningRoomOpen = false;
      voiceRoomName = '';
      // Mic hỏng thì phòng sau thử lại. Còn người dùng đã tắt thì giữ nguyên.
      if (micFailed) micMuted = false;
      micFailed = false;
      micMutedByTray = false;
      cameraEnabled = false;
      screenSharing = false;
      voiceDeafened = false;
      voiceChannelId = null;
      _voiceServerId = null;
      voiceRoom.value = const VoiceRoomState();
      livekitServerUrl = null;
      livekitRoomToken = null;
      livekitStatus = '';
      if (radioBotScreenSharing) {
        _botShareIdleTimer?.cancel();
        _botShareIdleTimer = Timer(const Duration(minutes: 5), () {
          if (!inVoiceCall && radioBotScreenSharing) {
            radioBotScreenSharing = false;
            notifyListeners();
          }
        });
      }
      // Giữ bot Rythm đến khi phát hết bài hiện tại nếu người nghe cuối rời đi.
      _retainRoomBotIfPlaying(
        serverId: prevServerId,
        channelId: prevChannelId,
        roomName: prevRoomName,
      );
      _clearRadioBotState();
      _roomBotClock.reset();
      if (rustReady) {
        unawaited(VoiceSoundService.stopRingtone());
        unawaited(VoiceSoundService.playLeave());
      }
    } else {
      _botShareIdleTimer?.cancel();
      _botShareIdleTimer = null;
      inVoiceCall = true;
      voiceRoomName = roomName;
      final cleanDmPeer = dmUserId?.trim() ?? '';
      _activeDmPeerId = cleanDmPeer.isEmpty ? null : cleanDmPeer;
      voiceChannelId = cleanDmPeer.isEmpty
          ? channelId ?? _voiceChannelIdFor(roomName)
          : null;
      _voiceServerId = cleanDmPeer.isEmpty ? activeServerId : null;
      _clearRadioBotState();
      _roomBotClock.reset();
      if (cleanDmPeer.isEmpty) {
        _restoreRetainedRoomBot(_voiceServerId, voiceChannelId);
      }
      livekitStatus = rustReady
          ? tr('Đang lấy token LiveKit...', 'Getting a LiveKit token...')
          : 'Preview';
      if (rustReady) {
        unawaited(VoiceSoundService.stopRingtone());
        unawaited(VoiceSoundService.playJoin());
      }
      if (rustReady) {
        if (dmUserId != null && dmUserId.trim().isNotEmpty) {
          final ids = [authSession.userId.trim(), dmUserId.trim()]..sort();
          _connectVoiceRoom('spytify_dm_dm_voice_dm_${ids.join('_')}', null);
        } else if (activeServerId != null && voiceChannelId != null) {
          _connectVoiceRoom(
            'spytify_srv_${activeServerId}_$voiceChannelId',
            activeServerId,
          );
        } else {
          livekitStatus = '';
          statusNotice = tr(
            'Không tìm thấy phòng thoại "$roomName".',
            'Couldn\'t find voice room "$roomName".',
          );
        }
      }
    }
    _syncPresenceRoom();
    _syncRoomChat();
    notifyListeners();
  }

  void toggleMicMute() {
    micMuted = !micMuted;
    micFailed = false;
    micMutedByTray = false;
    unawaited(_store.write('mic_muted', micMuted));
    notifyListeners();
  }

  bool _loadMicMuted() {
    try {
      return _store.read('mic_muted') == true;
    } catch (_) {
      return false;
    }
  }

  /// App vừa ẩn xuống khay. Người dùng dễ tưởng đã thoát nên không để mic mở.
  /// Đây không phải lựa chọn của họ nên không ghi lại.
  void onHiddenToTray() {
    if (!inVoiceCall || micMuted) return;
    micMuted = true;
    micMutedByTray = true;
    notifyListeners();
  }

  /// Lời giải thích trạng thái mic, `null` khi nút mic đã đủ rõ.
  String? get micHint {
    if (inVoiceCall) {
      return micMutedByTray
          ? tr(
              'Mic đã tắt khi app ẩn xuống khay',
              'Mic was muted when the app was hidden',
            )
          : null;
    }
    return micMuted
        ? tr('Mic sẽ tắt khi vào phòng', 'Mic will be off when you join')
        : tr('Mic sẽ bật khi vào phòng', 'Mic will turn on when you join');
  }

  void setSnowEnabled(bool enabled) {
    if (snowEnabled == enabled) return;
    snowEnabled = enabled;
    _persistSettings();
    notifyListeners();
  }

  void setSnowMeltEnabled(bool enabled) {
    if (snowMeltEnabled == enabled) return;
    snowMeltEnabled = enabled;
    _persistSettings();
    notifyListeners();
  }

  void setLocale(String code) {
    final next = code == 'en' ? 'en' : 'vi';
    if (locale == next) return;
    locale = next;
    _persistSettings();
    notifyListeners();
    if (authSession.authenticated) {
      unawaited(updateCloudProfile(language: next));
    }
  }

  Future<void> toggleMute() async {
    if (snapshot.volume > 0.01) {
      _preMuteVolume = snapshot.volume;
      await setVolume(0.0);
    } else {
      await setVolume(_preMuteVolume > 0.05 ? _preMuteVolume : 0.8);
    }
  }

  String _titleKey(String title) =>
      rustReady ? rust.titleKey(title: title) : title.trim().toLowerCase();

  Map<String, dynamic> _trackToJson(TrackItem t) => {
    'id': t.id,
    'title': t.title,
    'artist': t.artist,
    'album': t.album,
    'durationSecs': t.durationSecs.toInt(),
    'pathOrUrl': t.pathOrUrl,
    'coverArt': t.coverArt,
    'source': t.source.name,
  };

  TrackItem? _trackFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'] as String?;
    final title = raw['title'] as String?;
    final artist = raw['artist'] as String?;
    if (id == null || title == null || artist == null) return null;
    final srcName = raw['source'] as String? ?? TrackSource.youTube.name;
    final source = TrackSource.values.firstWhere(
      (s) => s.name == srcName,
      orElse: () => TrackSource.youTube,
    );
    final dur = raw['durationSecs'];
    final durInt = dur is num ? dur.toInt() : 0;
    return TrackItem(
      id: id,
      title: title,
      artist: artist,
      album: (raw['album'] as String?) ?? '',
      durationSecs: BigInt.from(durInt),
      pathOrUrl: (raw['pathOrUrl'] as String?) ?? id,
      coverArt: raw['coverArt'] as String?,
      source: source,
    );
  }

  List<TrackItem> getCachedArtistMix(
    String artistName, {
    List<TrackItem> seedTracks = const [],
  }) => dedupeWaveMixTracks(
    rustReady
        ? rust.cachedArtistMix(artist: artistName, seeds: seedTracks)
        : seedTracks,
    limit: mixSize,
  );

  Future<List<TrackItem>> fetchArtistMix(
    String artistName, {
    List<TrackItem> seedTracks = const [],
  }) async => dedupeWaveMixTracks(
    rustReady
        ? await rust.artistMix(artist: artistName, seeds: seedTracks)
        : seedTracks,
    limit: mixSize,
  );

  List<TrackItem> getCachedGroupMix(
    List<String> artists, {
    List<TrackItem> seedTracks = const [],
  }) {
    final clean = [
      for (final a in artists)
        if (canonicalArtistName(a).isNotEmpty) canonicalArtistName(a),
    ];
    return dedupeWaveMixTracks(
      rustReady && clean.isNotEmpty
          ? rust.cachedGroupMix(artists: clean, seeds: seedTracks)
          : seedTracks,
      limit: mixSize,
    );
  }

  Future<List<TrackItem>> fetchGroupMix(
    List<String> artists, {
    List<TrackItem> seedTracks = const [],
  }) async {
    final clean = [
      for (final a in artists)
        if (canonicalArtistName(a).isNotEmpty) canonicalArtistName(a),
    ];
    return dedupeWaveMixTracks(
      rustReady && clean.isNotEmpty
          ? await rust.groupMix(artists: clean, seeds: seedTracks)
          : seedTracks,
      limit: mixSize,
    );
  }

  Future<void> prefetchTopArtistMixes() async {
    if (!rustReady) return;
    try {
      await rust.prepareArtistMixes(
        library_: [...history, ...favorites, ...localTracks],
      );
      final groups = _cachedDailyMixGroups;
      final slot = _cachedDailyMixSlot;
      final acct = _cachedDailyMixAccount;
      if (groups != null &&
          slot != null &&
          acct != null &&
          groups.any((g) => g.length < mixEnough)) {
        var changed = false;
        final updated = <List<TrackItem>>[];
        for (final g in groups) {
          final next = _topUpDailyMixGroup(g);
          if (next.length != g.length) changed = true;
          updated.add(next);
        }
        if (changed) {
          _cachedDailyMixGroups = updated;
          unawaited(
            _store.write('daily_mix_cache_$acct', {
              'slot': slot,
              'groups': [
                for (final group in updated) group.map(_trackToJson).toList(),
              ],
            }),
          );
        }
      }
      notifyListeners();
    } catch (_) {}
  }

  void _clearArtistMixes() {
    if (rustReady) rust.clearArtistMixes();
  }

  List<String> _smartDjLanguageQueries(String lang, {String seedArtist = ''}) {
    final artist = seedArtist.trim();
    switch (lang) {
      case 'vi':
        return [
          if (artist.isNotEmpty) '$artist nhạc việt vpop official audio',
          'nhạc việt nam hot nhất v-pop ballad indie official audio',
          'top nhạc trẻ việt nam hay nhất official audio',
        ];
      case 'en':
        return [
          if (artist.isNotEmpty) '$artist english pop hits official audio',
          'us uk top pop hits english songs official audio',
          'best english indie pop chill songs official audio',
        ];
      case 'ja':
        return [
          if (artist.isNotEmpty) '$artist j-pop japanese official audio',
          'j-pop top japanese songs anime hits official audio',
          'japanese city pop chill songs official audio',
        ];
      case 'ko':
        return [
          if (artist.isNotEmpty) '$artist k-pop korean official audio',
          'k-pop top korean hits ost official audio',
          'korean ballad r&b indie songs official audio',
        ];
      case 'zh':
        return [
          if (artist.isNotEmpty) '$artist c-pop mandopop official audio',
          'c-pop mandopop top chinese songs official audio',
          'nhạc hoa lời trung hay nhất official audio',
        ];
      default:
        return const [];
    }
  }

  Future<List<TrackItem>> _fetchSmartDjLanguageTracks({
    TrackItem? seed,
    required String lang,
    required Set<String> excludeIds,
    required Set<String> excludeKeys,
    int needed = 12,
  }) async {
    if (!rustReady || lang == 'auto' || needed <= 0) return const [];
    final seedArtist = seed != null && matchesSmartDjLanguage(seed, lang)
        ? seed.artist.trim()
        : '';
    final queries = _smartDjLanguageQueries(lang, seedArtist: seedArtist);
    final out = <TrackItem>[];
    for (final q in queries) {
      if (out.length >= needed) break;
      try {
        final found = await rust.searchTracks(query: q, sourceFilter: 'youtube');
        for (final item in found) {
          final t = searchResultToTrackItem(item);
          if (!matchesSmartDjLanguage(t, lang)) continue;
          final key = _historyDedupeKey(t);
          if (excludeIds.add(t.id) && excludeKeys.add(key)) {
            out.add(t);
            if (out.length >= needed) break;
          }
        }
      } catch (_) {}
    }
    return out;
  }

  /// Chọn ngôn ngữ nhạc tiếp theo cho Smart DJ (`auto`, `vi`, `en`, `ja`, `ko`, `zh`).
  Future<void> setSmartDjLanguage(String lang) async {
    const allowed = {'auto', 'vi', 'en', 'ja', 'ko', 'zh'};
    final next = allowed.contains(lang) ? lang : 'auto';
    if (smartDjLanguage == next) return;
    smartDjLanguage = next;
    _similarSeedId = null;

    if (next != 'auto') {
      // Lọc bỏ ngay các bài do Smart DJ tự nối trước đó không khớp ngôn ngữ mới.
      final curIdx = snapshot.hasTrack &&
              snapshot.queueIndex >= 0 &&
              snapshot.queueIndex < queue.length
          ? snapshot.queueIndex
          : -1;
      if (rustReady) {
        for (var i = queue.length - 1; i > curIdx; i--) {
          final t = queue[i];
          final isAuto = _autoEnrichedTrackIds.contains(t.id) ||
              mixedQueueTrackIds.contains(t.id);
          if (isAuto && !matchesSmartDjLanguage(t, next)) {
            try {
              snapshot = await rust.audioRemoveFromQueue(index: i);
              _autoEnrichedTrackIds.remove(t.id);
              mixedQueueTrackIds.remove(t.id);
            } catch (_) {}
          }
        }
        try {
          queue = await rust.audioGetQueue();
        } catch (_) {}
      } else {
        final kept = <TrackItem>[];
        for (var i = 0; i < queue.length; i++) {
          final t = queue[i];
          final isAuto = _autoEnrichedTrackIds.contains(t.id) ||
              mixedQueueTrackIds.contains(t.id);
          if (i <= curIdx || !isAuto || matchesSmartDjLanguage(t, next)) {
            kept.add(t);
          } else {
            _autoEnrichedTrackIds.remove(t.id);
            mixedQueueTrackIds.remove(t.id);
          }
        }
        queue = kept;
        snapshot = _copySnapshot(queueLen: kept.length);
      }
      similarTracks =
          similarTracks.where((t) => matchesSmartDjLanguage(t, next)).toList();
    }

    statusNotice = next == 'auto'
        ? tr('Smart DJ: Gợi ý tự động theo bài đang nghe.', 'Smart DJ: Auto recommendations.')
        : tr(
            'Smart DJ: Ưu tiên nhạc ${smartDjLanguageLabel(next, vi: true)} tiếp theo.',
            'Smart DJ: ${smartDjLanguageLabel(next, vi: false)} tracks up next.',
          );
    notifyListeners();

    await loadSmartDjForCurrentTrack(force: true);

    // Nối thêm bài mới đúng ngôn ngữ vào hàng chờ nếu đang phát và hàng chờ sắp hết.
    if (rustReady && next != 'auto' && snapshot.hasTrack) {
      final curIdx = snapshot.queueIndex.clamp(0, queue.length);
      final remaining = queue.length - curIdx - 1;
      if (remaining < 5 && similarTracks.isNotEmpty) {
        final seenIds = {for (final t in queue) t.id};
        var added = 0;
        for (final t in similarTracks) {
          if (seenIds.contains(t.id) || !matchesSmartDjLanguage(t, next)) {
            continue;
          }
          try {
            await rust.audioAppendToQueue(track: t);
            _autoEnrichedTrackIds.add(t.id);
            seenIds.add(t.id);
            added++;
            if (added >= 6) break;
          } catch (_) {}
        }
        if (added > 0) {
          try {
            queue = await rust.audioGetQueue();
          } catch (_) {}
          notifyListeners();
        }
      }
    }
  }

  Future<void> loadSmartDjForCurrentTrack({bool force = false}) async {
    final trackId = snapshot.trackId;
    final lang = smartDjLanguage;
    if (!rustReady || !snapshot.hasTrack) {
      if (lang != 'auto') {
        similarTracks = similarTracks
            .where((t) => matchesSmartDjLanguage(t, lang))
            .toList();
      } else {
        similarTracks = [];
      }
      _similarSeedId = null;
      if (smartDjTracks.isEmpty) await loadSmartDj(selectedMood);
      notifyListeners();
      return;
    }
    if (!force && _similarSeedId == trackId && similarTracks.isNotEmpty) {
      return;
    }
    final seed = TrackItem(
      id: trackId,
      title: snapshot.title,
      artist: snapshot.artist,
      album: snapshot.source,
      durationSecs: snapshot.durationSec,
      pathOrUrl: snapshot.path,
      source: TrackSource.youTube,
    );
    var related = const <TrackItem>[];
    try {
      related = await rust.relatedTracks(seed: seed, already: const []);
    } catch (_) {}
    // Đã sang bài khác hoặc đổi ngôn ngữ trong lúc chờ.
    if (snapshot.trackId != trackId || smartDjLanguage != lang) return;

    final filtered = <TrackItem>[];
    final seenIds = <String>{trackId};
    final seenKeys = <String>{_historyDedupeKey(seed)};
    for (final item in related) {
      if (!matchesSmartDjLanguage(item, lang)) continue;
      final key = _historyDedupeKey(item);
      if (seenIds.add(item.id) && seenKeys.add(key)) {
        filtered.add(item);
        if (filtered.length >= 12) break;
      }
    }

    if (lang != 'auto' && filtered.length < 10) {
      final extra = await _fetchSmartDjLanguageTracks(
        seed: seed,
        lang: lang,
        excludeIds: seenIds,
        excludeKeys: seenKeys,
        needed: 12 - filtered.length,
      );
      if (snapshot.trackId != trackId || smartDjLanguage != lang) return;
      filtered.addAll(extra);
    }

    similarTracks = filtered.take(12).toList();
    _similarSeedId = similarTracks.isEmpty ? null : trackId;
    if (similarTracks.isEmpty && smartDjTracks.isEmpty) {
      await loadSmartDj(selectedMood);
    }
    notifyListeners();
  }

  Future<void> loadSmartDj(String mood) async {
    final seq = ++_smartDjSeq;
    // Không để bài của mục cũ nằm dưới tên mục mới trong lúc chờ.
    if (selectedMood != mood) smartDjTracks = [];
    selectedMood = mood;
    smartDjLoading = true;
    smartDjFailed = false;
    notifyListeners();

    if (!rustReady) {
      smartDjTracks = [
        TrackItem(
          id: 'dj_${mood}_1',
          title: '$mood Signal Mix',
          artist: 'Spytify Smart DJ',
          album: mood,
          durationSecs: BigInt.from(218),
          pathOrUrl: 'mock_dj_1',
          source: TrackSource.youTube,
        ),
        TrackItem(
          id: 'dj_${mood}_2',
          title: 'Midnight Telemetry ($mood)',
          artist: 'Audius 320K',
          album: mood,
          durationSecs: BigInt.from(195),
          pathOrUrl: 'https://api.audius.co/v1/tracks/mock_dj/stream',
          source: TrackSource.audius,
        ),
      ];
      smartDjLoading = false;
      notifyListeners();
      return;
    }

    var chart = const <TrackItem>[];
    try {
      chart = await rust.fetchChart(mood: mood);
    } catch (_) {}
    // Đã chọn mục khác trong lúc chờ bảng xếp hạng này.
    if (seq != _smartDjSeq) return;
    if (chart.isNotEmpty) smartDjTracks = chart.take(15).toList();
    smartDjFailed = smartDjTracks.isEmpty;
    smartDjLoading = false;
    notifyListeners();
  }

  Future<void> loadLyricsForCurrentTrack() async {
    final seq = ++_lyricsRequestSeq;
    if (!snapshot.hasTrack) {
      currentLyrics = null;
      _lyricsTrackId = '';
      lyricsLoading = false;
      notifyListeners();
      return;
    }
    final reqTrackId = snapshot.trackId;
    final reqTitle = snapshot.title;
    final reqArtist = snapshot.artist;
    final reqDur = snapshot.durationSec;
    currentLyrics = null;
    _lyricsTrackId = '';
    lyricsLoading = true;
    lyricsFailed = false;
    notifyListeners();

    if (!rustReady) {
      if (seq != _lyricsRequestSeq) return;
      currentLyrics = LyricsDataDto(
        synced: true,
        lines: const [
          LyricLineDto(timeSecs: 0, text: 'I am giving you a night call...'),
          LyricLineDto(timeSecs: 8, text: 'To tell you how I feel'),
          LyricLineDto(
            timeSecs: 16,
            text: 'We will go all, all, all night long',
          ),
        ],
        plainText: 'I am giving you a night call to tell you how I feel.',
        source: 'Preview Lyrics',
      );
      _lyricsTrackId = reqTrackId;
      lyricsLoading = false;
      notifyListeners();
      return;
    }

    final current = _queuedCurrentTrack();
    final saved =
        _offlineInstrumentals.at(snapshot.path) ??
        (current == null
            ? null
            : savedInstrumental(current, durationSecs: reqDur));
    if (saved?.lyrics case final lyrics?) {
      currentLyrics = lyrics;
      _lyricsTrackId = reqTrackId;
      lyricsLoading = false;
      notifyListeners();
      return;
    }

    try {
      final fetched = await rust.fetchTrackLyrics(
        title: saved?.original.title ?? reqTitle,
        artist: saved?.original.artist ?? reqArtist,
        durationSecs: reqDur > BigInt.zero ? reqDur : null,
      );
      if (saved != null) {
        saved.lyrics = fetched;
        unawaited(_saveOfflineDownloads());
      }
      if (seq != _lyricsRequestSeq || snapshot.trackId != reqTrackId) {
        return;
      }
      currentLyrics = fetched;
      _lyricsTrackId = reqTrackId;
    } catch (e) {
      if (seq != _lyricsRequestSeq || snapshot.trackId != reqTrackId) {
        return;
      }
      currentLyrics = null;
      _lyricsTrackId = '';
      lyricsFailed = !RegExp('Không tìm thấy|No lyrics').hasMatch(e.toString());
    } finally {
      if (seq == _lyricsRequestSeq) {
        lyricsLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> generateTotp() async {
    final label = authSession.email.isNotEmpty ? authSession.email : '@ferrum';
    if (!rustReady) {
      totpSecret = 'GEZDGNBVGY3TQOJQ';
      totpUri =
          'otpauth://totp/Spytify:$label?secret=$totpSecret&issuer=Spytify';
      totpQr = null;
      totpVerified = null;
      notifyListeners();
      return;
    }
    final (sec, uri) = await rust.totpGenerateSecret(accountLabel: label);
    (int, Uint8List)? qr;
    try {
      qr = await rust.totpQrModules(uri: uri);
    } catch (_) {
      // Vẫn còn khóa chữ để nhập tay.
    }
    totpSecret = sec;
    totpUri = uri;
    totpQr = qr;
    totpVerified = null;
    notifyListeners();
  }

  /// Bỏ khóa đang thiết lập để nó không còn nằm trên màn hình.
  void _clearTotpSetup() {
    totpSecret = null;
    totpUri = null;
    totpQr = null;
    totpVerified = null;
  }

  Future<void> verifyTotp(String code) async {
    final sec = totpSecret;
    if (sec == null || sec.isEmpty) return;
    if (!rustReady) {
      totpVerified = code.trim().length == 6;
      notifyListeners();
      return;
    }
    totpVerified = await rust.totpVerifyCode(secret: sec, code: code.trim());
    notifyListeners();
  }

  Future<void> setDiscordRpc(bool enabled, String clientId) async {
    discordRpcEnabled = enabled;
    if (clientId.trim().isNotEmpty) {
      discordClientId = clientId.trim();
    }
    if (rustReady) {
      if (enabled && snapshot.hasTrack) {
        final error = await _syncDiscordRpc();
        if (error != null) statusNotice = error;
      } else {
        _discordRetryTimer?.cancel();
        await rust.discordClearPresence();
      }
    }
    _persistSettings();
    notifyListeners();
  }

  void setCrossfadeSecs(int secs) {
    final clamped = secs.clamp(0, 12);
    if (crossfadeSecs == clamped) return;
    crossfadeSecs = clamped;
    if (rustReady) {
      unawaited(rust.audioSetCrossfade(secs: clamped));
    }
    _persistSettings();
    notifyListeners();
  }

  void cycleCrossfadeSecs() {
    const steps = [0, 3, 6, 12];
    final idx = steps.indexOf(crossfadeSecs);
    final next = steps[(idx + 1) % steps.length];
    setCrossfadeSecs(next);
  }

  void setVisualizerStyle(String style) {
    final next = switch (style) {
      'dots' => 'dots',
      'ribbon' => 'ribbon',
      _ => 'bars',
    };
    if (visualizerStyle == next) return;
    visualizerStyle = next;
    _persistSettings();
    notifyListeners();
  }

  void cycleVisualizerStyle() {
    const order = ['bars', 'dots', 'ribbon'];
    final idx = order.indexOf(visualizerStyle);
    setVisualizerStyle(order[(idx + 1) % order.length]);
  }

  Future<void> toggleFloatingMiniPlayer() async {
    floatingMiniPlayer = !floatingMiniPlayer;
    triggerSnowMelt();
    notifyListeners();
    await Win32Bridge.setFloatingMiniPlayer(floatingMiniPlayer);
  }

  void openStandby() {
    if (standbyOpen) return;
    standbyOpen = true;
    if (snapshot.hasTrack &&
        (currentLyrics == null || _lyricsTrackId != snapshot.trackId)) {
      unawaited(loadLyricsForCurrentTrack());
    }
    notifyListeners();
  }

  void closeStandby() {
    if (!standbyOpen) return;
    standbyOpen = false;
    notifyListeners();
  }

  void toggleStandby() {
    if (standbyOpen) {
      closeStandby();
    } else {
      openStandby();
    }
  }

  void openKaraokeOverlay() {
    miniTheatreOpen = false;
    karaokeOpen = true;
    if (currentLyrics == null || _lyricsTrackId != snapshot.trackId) {
      loadLyricsForCurrentTrack();
    }
    notifyListeners();
  }

  void closeKaraokeOverlay() {
    if (!karaokeOpen) return;
    karaokeOpen = false;
    _vocalsRemoved = false;
    notifyListeners();
  }

  void toggleKaraokeOverlay() {
    if (karaokeOpen) {
      closeKaraokeOverlay();
    } else {
      openKaraokeOverlay();
    }
  }

  /// Rạp hát đang chiếm trọn cửa sổ, phần còn lại của app ẩn đi.
  bool get theatreFillsWindow =>
      miniTheatreOpen && miniTheatreSize == MiniTheatreSize.fullscreen;

  void openMiniTheatre() {
    karaokeOpen = false;
    _vocalsRemoved = false;
    miniTheatreOpen = true;
    loadLyricsForCurrentTrack();
    notifyListeners();
  }

  void closeMiniTheatre() {
    if (!miniTheatreOpen) return;
    miniTheatreOpen = false;
    notifyListeners();
  }

  void toggleMiniTheatre() {
    if (miniTheatreOpen) {
      closeMiniTheatre();
    } else {
      openMiniTheatre();
    }
  }

  void setMiniTheatreSize(MiniTheatreSize size) {
    if (miniTheatreSize == size) return;
    miniTheatreSize = size;
    notifyListeners();
  }

  void closeAlbum() {
    selectedAlbumId = null;
    selectedAlbumTracks = const [];
    notifyListeners();
  }

  void openRecentBucket(String bucket) {
    selectedRecentBucket = bucket;
    notifyListeners();
  }

  void closeRecentBucket() {
    if (selectedRecentBucket == null) return;
    selectedRecentBucket = null;
    notifyListeners();
  }

  void selectCatalogAlbum(String? albumId) {
    selectedCatalogAlbumId = albumId;
    notifyListeners();
  }

  Future<void> loadCatalog() async {
    catalogLoading = true;
    notifyListeners();
    if (!rustReady) {
      catalogOverview = const CatalogOverviewDto(
        artistsCount: 0,
        albums: [],
        tracks: [],
      );
      catalogLoading = false;
      notifyListeners();
      return;
    }

    try {
      catalogOverview = await rust.fetchCatalogOverview();
    } catch (_) {
    } finally {
      catalogLoading = false;
      notifyListeners();
    }
  }

  void _persistSettings() {
    if (!rustReady) return;
    unawaited(
      rust
          .saveAppSettings(
            settings: AppSettingsDto(
              themeMode: themeMode.name,
              accentId: accentPreset.id,
              performanceMode: profile.mode,
              locale: locale,
              volume: snapshot.volume,
              crossfadeSecs: crossfadeSecs,
              snowEnabled: snowEnabled,
              snowMeltEnabled: snowMeltEnabled,
              discordRpcEnabled: discordRpcEnabled,
              discordClientId: discordClientId,
              visualizerStyle: visualizerStyle,
              minimizeToTray: minimizeToTray,
              launchAtStartup: launchAtStartup,
              profileAvatarPath: profileAvatarPath ?? '',
              profileBannerPath: profileBannerPath ?? '',
              profileAvatarPreset: profileAvatarPreset,
              preampDb: snapshot.preampDb,
              spatial3D: snapshot.spatial3D,
              eqEnabled: snapshot.eqEnabled,
              eqBands: snapshot.eqBands,
            ),
          )
          .catchError((_) {}),
    );
  }

  void _loadOnboardingPrefs() {
    try {
      final decoded = _store.read('ferrum_onboarding_prefs');
      if (decoded is Map) {
        if (decoded['enabled'] is bool) {
          showOnboardingOnInstallOrUpdate = decoded['enabled'] as bool;
        }
        if (decoded['lastSeenVersion'] is String) {
          _lastSeenOnboardingVersion = decoded['lastSeenVersion'] as String;
        }
        iconSet = SpyIconSet.fromName(decoded['iconSet']);
        if (decoded['mixWithOtherApps'] is bool) {
          mixWithOtherApps = decoded['mixWithOtherApps'] as bool;
        }
        if (decoded['duckWithOtherApps'] is bool) {
          duckWithOtherApps = decoded['duckWithOtherApps'] as bool;
        }
        if (mixWithOtherApps || duckWithOtherApps) {
          unawaited(
            PhoneBridge.setMixWithOtherApps(
              mixWithOtherApps,
              duck: duckWithOtherApps,
            ),
          );
        }
        if (decoded['guideDone'] case final List<dynamic> done) {
          guideDone.addAll(done.whereType<String>());
        }
      }
    } catch (_) {}
  }

  void _saveOnboardingPrefs() => unawaited(
    _store.write('ferrum_onboarding_prefs', {
      'enabled': showOnboardingOnInstallOrUpdate,
      'lastSeenVersion': _lastSeenOnboardingVersion,
      'iconSet': iconSet.name,
      'mixWithOtherApps': mixWithOtherApps,
      'duckWithOtherApps': duckWithOtherApps,
      'guideDone': guideDone.toList(),
    }),
  );

  void setMixWithOtherApps(bool enabled) {
    if (mixWithOtherApps == enabled) return;
    mixWithOtherApps = enabled;
    if (!enabled && _preDuckVolume != null) {
      unawaited(setAudioDuckFactor(null));
    }
    _saveOnboardingPrefs();
    unawaited(
      PhoneBridge.setMixWithOtherApps(enabled, duck: duckWithOtherApps),
    );
    notifyListeners();
  }

  void setDuckWithOtherApps(bool enabled) {
    if (duckWithOtherApps == enabled) return;
    duckWithOtherApps = enabled;
    if (enabled && !mixWithOtherApps) {
      mixWithOtherApps = true;
    }
    if (!enabled && _preDuckVolume != null) {
      unawaited(setAudioDuckFactor(null));
    }
    _saveOnboardingPrefs();
    unawaited(
      PhoneBridge.setMixWithOtherApps(mixWithOtherApps, duck: enabled),
    );
    notifyListeners();
  }

  /// Hạ dần hoặc khôi phục âm lượng mượt khi có âm thanh từ ứng dụng khác.
  Future<void> setAudioDuckFactor(double? factor) async {
    if (!rustReady) return;
    final gen = ++_duckRampGen;
    double target;
    if (factor != null) {
      if (!duckWithOtherApps || !mixWithOtherApps) return;
      _preDuckVolume ??= snapshot.volume.clamp(0.0, 1.0);
      target = (_preDuckVolume! * factor.clamp(0.1, 0.8)).clamp(0.04, 1.0);
    } else {
      final restore = _preDuckVolume;
      _preDuckVolume = null;
      if (restore == null) return;
      target = restore.clamp(0.0, 1.0);
    }
    final start = snapshot.volume.clamp(0.0, 1.0);
    const steps = 5;
    for (var i = 1; i <= steps; i++) {
      if (gen != _duckRampGen) return;
      final v = start + (target - start) * (i / steps);
      try {
        await rust.audioSetVolume(volume: v);
      } catch (_) {
        return;
      }
      if (i < steps) {
        await Future<void>.delayed(const Duration(milliseconds: 45));
      }
    }
    await refreshPlaybackSnapshot();
  }

  void markGuideStepDone(String id) {
    if (!guideDone.add(id)) return;
    _saveOnboardingPrefs();
    notifyListeners();
  }

  void restartGuide() {
    guideDone.clear();
    _saveOnboardingPrefs();
    notifyListeners();
  }

  /// Màn hình mở app đã tan hết, từ đây mới được mở cửa sổ khác lên trên.
  bool splashDone = false;

  void markSplashDone() {
    if (splashDone) return;
    splashDone = true;
    notifyListeners();
  }

  /// Chưa mở app mới lần nào: vừa cài, hoặc vừa từ bản 1.5.9 lên.
  bool get isFirstLaunch => _lastSeenOnboardingVersion.isEmpty;

  bool shouldShowStartupOnboarding() {
    _loadOnboardingPrefs();
    if (!showOnboardingOnInstallOrUpdate) return false;
    final currentVer = coreInfo?.version ?? kSpytifyBuildVersion;
    return _lastSeenOnboardingVersion != currentVer;
  }

  void markOnboardingSeenForCurrentVersion() {
    _loadOnboardingPrefs();
    _lastSeenOnboardingVersion = coreInfo?.version ?? kSpytifyBuildVersion;
    _saveOnboardingPrefs();
  }

  void setShowOnboardingOnInstallOrUpdate(bool enabled) {
    if (showOnboardingOnInstallOrUpdate == enabled) return;
    showOnboardingOnInstallOrUpdate = enabled;
    _saveOnboardingPrefs();
    statusNotice = enabled
        ? tr(
            'Spytify Recap sẽ hiện sau khi cài hoặc cập nhật.',
            'Spytify Recap will open after installs and updates.',
          )
        : tr(
            'Spytify Recap sẽ không tự hiện nữa.',
            "Spytify Recap won't open by itself.",
          );
    notifyListeners();
  }

  void setIconSet(SpyIconSet next) {
    if (iconSet == next) return;
    iconSet = next;
    _saveOnboardingPrefs();
    notifyListeners();
  }

  /// Đổi sóng nền. Kiểu chưa mở khóa thì bỏ qua.
  void setWave(SpyWave next) {
    if (unlockedWave == next) unlockedWave = null;
    if (waves.isUnlocked(next)) {
      waves
        ..selected = next
        ..save();
    }
    notifyListeners();
  }

  /// Lần bấm đổi sóng gần nhất, để nền vẽ hiệu ứng lan ra từ chỗ bấm.
  final ValueNotifier<WaveSwitch?> waveSwitch = ValueNotifier(null);

  /// Chuyển sang kiểu sóng kế tiếp đã mở khóa. [at] là chỗ bấm trong cửa sổ.
  void nextWave(Offset at) {
    final from = waves.selected;
    final open = SpyWave.values.where(waves.isUnlocked).toList();
    final to = open[(open.indexOf(from) + 1) % open.length];
    waveSwitch.value = WaveSwitch(from: from, to: to, at: at);
    setWave(to);
  }

  void dismissUnlockedWave() {
    unlockedWave = null;
    notifyListeners();
  }

  void setMinimizeToTray(bool enabled) {
    if (minimizeToTray == enabled) return;
    minimizeToTray = enabled;
    unawaited(Win32Bridge.setMinimizeToTray(enabled));
    _persistSettings();
    statusNotice = enabled
        ? tr(
            'Đã bật chạy nền khi đóng cửa sổ.',
            'Spytify keeps running when you close the window.',
          )
        : tr(
            'Đã tắt chế độ chạy nền.',
            'Spytify no longer runs in the background.',
          );
    notifyListeners();
  }

  Future<void> setLaunchAtStartup(bool enabled) async {
    if (launchAtStartup == enabled) return;
    launchAtStartup = enabled;
    _persistSettings();
    if (!kIsWeb && Platform.isWindows && rustReady) {
      try {
        // Các bản thử trước 2.0 ghi mục này bằng tên cũ.
        await Process.run('reg', [
          'delete',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run',
          '/v',
          'SpytifyFerrum',
          '/f',
        ]);
        if (enabled) {
          await Process.run('reg', [
            'add',
            r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run',
            '/v',
            'Spytify',
            '/t',
            'REG_SZ',
            '/d',
            '"${Platform.resolvedExecutable}"',
            '/f',
          ]);
        } else {
          await Process.run('reg', [
            'delete',
            r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run',
            '/v',
            'Spytify',
            '/f',
          ]);
        }
      } catch (_) {}
    } else if (rustReady) {
      await setUnixLoginItem(enabled);
    }
    statusNotice = enabled
        ? tr(
            'Đã bật tự khởi động cùng máy.',
            'Spytify opens when the computer starts.',
          )
        : tr(
            'Đã tắt tự khởi động cùng máy.',
            'Spytify no longer opens when the computer starts.',
          );
    notifyListeners();
  }

  Future<void> testDpapiStore() async {
    if (!rustReady) {
      dpapiStatus = tr(
        'Rust DLL chưa kết nối (test mode)',
        'Rust DLL not connected (test mode)',
      );
      notifyListeners();
      return;
    }
    const key = 'ferrum_dpapi_selftest';
    const sample = 'spytify_v1.dpapi_verified_ok';
    try {
      await rust.secureStoreSet(key: key, value: sample);
      final readBack = await rust.secureStoreGet(key: key);
      await rust.secureStoreRemove(key: key);
      dpapiStatus = readBack == sample
          ? (Platform.isIOS
                ? 'Keychain OK'
                : !Platform.isWindows
                ? 'secure-store.json OK'
                : 'DPAPI Encrypt/Decrypt OK (%APPDATA%\\snutify\\secure-store.json)')
          : 'DPAPI mismatch';
    } catch (e) {
      dpapiStatus = tr('Lỗi DPAPI: $e', 'DPAPI error: $e');
    }
    notifyListeners();
  }

  Timer? _discordRetryTimer;
  bool _disposed = false;

  /// Trả về lý do khi Discord không nhận, và tự thử lại sau 30 giây để bắt kịp
  /// lúc Discord được mở sau Spytify.
  Future<String?> _syncDiscordRpc() async {
    _discordRetryTimer?.cancel();
    if (!rustReady || !discordRpcEnabled || !snapshot.hasTrack) return null;
    final dur = snapshot.durationSec.toInt();
    final rem = dur > snapshot.positionSec.floor()
        ? BigInt.from((dur - snapshot.positionSec.floor()) / snapshot.speed)
        : null;
    try {
      await rust.discordUpdatePresence(
        clientId: discordClientId,
        details: snapshot.title,
        state: 'by ${snapshot.artist}',
        largeText: 'Spytify',
        isPlaying: snapshot.isPlaying,
        elapsedSecs: BigInt.from(snapshot.positionSec / snapshot.speed),
        remainingSecs: rem,
      );
      return null;
    } catch (e) {
      if (!_disposed && discordRpcEnabled) {
        _discordRetryTimer?.cancel();
        _discordRetryTimer = Timer(
          const Duration(seconds: 30),
          () => unawaited(_syncDiscordRpc()),
        );
      }
      return e.toString();
    }
  }

  /// Re-reads playback state after iOS interrupts or restores the audio session.
  Future<void> refreshPlaybackSnapshot() async {
    if (!rustReady) return;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    try {
      snapshot = await rust.audioSnapshot();
    } catch (_) {}
    notifyListeners();
  }

  /// Phổ âm lúc này, đọc thẳng từ lõi Rust theo nhịp vẽ của hình sóng.
  Float32List get spectrumLevels => rustReady && snapshot.isPlaying
      ? rust.audioSpectrum()
      : snapshot.spectrumLevels;

  void _listenToPlayback() {
    _playbackEvents?.cancel();
    _playbackEvents = rust.playbackEvents().listen(_onPlaybackEvent);
    unawaited(rust.playbackSetVisible(visible: isAppVisible));
  }

  void _onPlaybackEvent(PlaybackEventDto event) {
    if (event.playedTrack case final track?) _recordHistoryEntry(track);
    final unlocked = waves.tick(
      playing: event.snapshot.isPlaying && !event.snapshot.isLoading,
      now: _listenClock.elapsed,
    );
    if (unlocked != null) unlockedWave = unlocked;
    if (event.sleepFired) {
      cancelSleepTimer();
      unawaited(stopPlayback());
      return;
    }
    // Video trực tiếp không phát qua lõi Rust. Bài đang được tìm thì giữ
    // nguyên trạng thái đang tải của bài đó.
    if (isLiveStream || _resolvingTrack) return;
    final next = event.snapshot;
    final trackChanged = next.trackId != snapshot.trackId;
    final playingChanged = next.isPlaying != snapshot.isPlaying;
    final timingChanged =
        next.isLoading != snapshot.isLoading ||
        next.durationSec != snapshot.durationSec ||
        // Lặp một bài: vị trí nhảy về đầu mà bài không đổi.
        next.positionSec < snapshot.positionSec - 2;
    snapshot = next;
    if (trackChanged) _resetLyricsForTrackChange();
    if (trackChanged || playingChanged) _syncPresenceActivity();
    if (trackChanged || playingChanged || timingChanged) {
      unawaited(_syncDiscordRpc());
    }
    notifyListeners();
  }

  PlaybackSnapshot _copySnapshot({
    bool? isPlaying,
    bool? isLoading,
    bool? hasTrack,
    String? trackId,
    String? title,
    String? artist,
    String? source,
    String? path,
    String? coverArt,
    double? positionSec,
    BigInt? durationSec,
    double? volume,
    bool? eqEnabled,
    bool? vocalCut,
    double? preampDb,
    bool? spatial3D,
    double? speed,
    Float32List? eqBands,
    double? bassDb,
    double? midDb,
    double? trebleDb,
    String? repeatMode,
    bool? shuffle,
    int? queueLen,
    int? queueIndex,
    String? lastError,
    bool clearLastError = false,
  }) {
    return PlaybackSnapshot(
      isPlaying: isPlaying ?? snapshot.isPlaying,
      isLoading: isLoading ?? snapshot.isLoading,
      hasTrack: hasTrack ?? snapshot.hasTrack,
      trackId: trackId ?? snapshot.trackId,
      title: title ?? snapshot.title,
      artist: artist ?? snapshot.artist,
      source: source ?? snapshot.source,
      path: path ?? snapshot.path,
      coverArt: coverArt ?? snapshot.coverArt,
      positionSec: positionSec ?? snapshot.positionSec,
      durationSec: durationSec ?? snapshot.durationSec,
      volume: volume ?? snapshot.volume,
      eqEnabled: eqEnabled ?? snapshot.eqEnabled,
      vocalCut: vocalCut ?? snapshot.vocalCut,
      preampDb: preampDb ?? snapshot.preampDb,
      spatial3D: spatial3D ?? snapshot.spatial3D,
      speed: speed ?? snapshot.speed,
      eqBands: eqBands ?? snapshot.eqBands,
      bassDb: bassDb ?? snapshot.bassDb,
      midDb: midDb ?? snapshot.midDb,
      trebleDb: trebleDb ?? snapshot.trebleDb,
      repeatMode: repeatMode ?? snapshot.repeatMode,
      shuffle: shuffle ?? snapshot.shuffle,
      queueLen: queueLen ?? snapshot.queueLen,
      queueIndex: queueIndex ?? snapshot.queueIndex,
      spectrumLevels: snapshot.spectrumLevels,
      lastError: clearLastError ? null : (lastError ?? snapshot.lastError),
      substituteSource: trackId == null || trackId == snapshot.trackId
          ? snapshot.substituteSource
          : null,
    );
  }

  String _portableUrlForTrack(TrackItem t) {
    final p = t.pathOrUrl.trim();
    if (p.startsWith('http://') || p.startsWith('https://')) return p;
    if (t.source == TrackSource.youTube) {
      final vid =
          YoutubeVideoResolver.extractVideoId(p) ??
          YoutubeVideoResolver.extractVideoId(t.id) ??
          YoutubeVideoResolver.extractVideoId(t.coverArt ?? '');
      if (vid != null) {
        return 'https://www.youtube.com/watch?v=$vid';
      }
    }
    return p;
  }

  Map<String, dynamic> _serializePortableTrack(TrackItem t) {
    return {
      'id': t.id,
      'title': t.title,
      'artist': t.artist,
      'album': t.album,
      'durationSecs': t.durationSecs.toInt(),
      'source': t.source.name,
      'url': _portableUrlForTrack(t),
      'pathOrUrl': t.pathOrUrl,
      'coverArt': t.coverArt,
    };
  }

  TrackSource _parseTrackSource(String? raw) {
    final lower = (raw ?? '').trim().toLowerCase();
    return switch (lower) {
      'local' => TrackSource.local,
      'audius' => TrackSource.audius,
      'soundcloud' => TrackSource.soundCloud,
      'catalog' => TrackSource.catalog,
      _ => TrackSource.youTube,
    };
  }

  TrackItem? _deserializePortableTrack(Map<String, dynamic> raw) {
    final id = (raw['id'] as String? ?? '').trim();
    if (id.isEmpty) return null;
    final url = (raw['url'] as String? ?? '').trim();
    final pathOrUrl = (raw['pathOrUrl'] as String? ?? '').trim();
    final resolvedPath =
        (url.startsWith('http://') || url.startsWith('https://'))
        ? url
        : (pathOrUrl.isNotEmpty ? pathOrUrl : id);
    return TrackItem(
      id: id,
      title: (raw['title'] as String? ?? 'Unknown Track').trim(),
      artist: (raw['artist'] as String? ?? 'Unknown Artist').trim(),
      album: (raw['album'] as String? ?? '').trim(),
      durationSecs: BigInt.from((raw['durationSecs'] as num?)?.toInt() ?? 0),
      pathOrUrl: resolvedPath,
      coverArt: (raw['coverArt'] as String?)?.trim(),
      source: _parseTrackSource(raw['source'] as String?),
    );
  }

  Future<({String json, String? savedPath, int albumCount, int trackCount})>
  exportBackupJson() async {
    final exportedAlbums = <Map<String, dynamic>>[];
    var totalTracks = 0;

    for (final alb in albums) {
      final tracks = rustReady
          ? await rust.libraryAlbumGetTracks(albumId: alb.id)
          : (_mockAlbumTracks[alb.id] ?? const <TrackItem>[]);
      totalTracks += tracks.length;
      exportedAlbums.add({
        'id': alb.id,
        'name': alb.name,
        'coverArt': alb.coverArt,
        'tracks': tracks.map(_serializePortableTrack).toList(),
      });
    }

    final payload = {
      'version': kSpytifyBuildVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': {
        'locale': locale,
        'themeMode': themeMode.name,
        'accentId': accentPreset.id,
        'crossfadeSecs': crossfadeSecs,
      },
      'favorites': favorites.map(_serializePortableTrack).toList(),
      'albums': exportedAlbums,
    };

    final prettyJson = const JsonEncoder.withIndent('  ').convert(payload);
    String? savedPath;
    if (!kIsWeb && rustReady) {
      try {
        final userDir = AppPaths.userFilesDir;
        if (userDir != null) {
          final sep = Platform.pathSeparator;
          final dir = Directory(userDir);
          if (!dir.existsSync()) dir.createSync(recursive: true);
          final ts = DateTime.now().millisecondsSinceEpoch;
          final file = File('${dir.path}${sep}spytify-backup-$ts.json');
          await file.writeAsString(prettyJson);
          savedPath = file.path;
          lastBackupFilePath = savedPath;
        }
      } catch (_) {}
    }

    statusNotice = savedPath != null
        ? tr(
            'Đã xuất sao lưu ${exportedAlbums.length} album ($totalTracks bài) tới $savedPath',
            'Exported a backup of ${exportedAlbums.length} albums ($totalTracks songs) to $savedPath',
          )
        : tr(
            'Đã sao chép JSON sao lưu ${exportedAlbums.length} album ($totalTracks bài).',
            'Copied the backup JSON of ${exportedAlbums.length} albums ($totalTracks songs).',
          );
    notifyListeners();
    return (
      json: prettyJson,
      savedPath: savedPath,
      albumCount: exportedAlbums.length,
      trackCount: totalTracks,
    );
  }

  Future<String> importBackupJson(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw FormatException(
        tr(
          'Tệp JSON sao lưu không đúng định dạng.',
          'The backup JSON file has the wrong format.',
        ),
      );
    }

    var restoredAlbums = 0;
    var restoredTracks = 0;
    var restoredFavs = 0;

    final rawAlbums = decoded['albums'];
    if (rawAlbums is List) {
      for (final entry in rawAlbums) {
        if (entry is! Map) continue;
        final map = Map<String, dynamic>.from(entry);
        final name = (map['name'] as String? ?? map['title'] as String? ?? '')
            .trim();
        if (name.isEmpty) continue;

        String? targetId;
        for (final existing in albums) {
          if (existing.name.toLowerCase() == name.toLowerCase()) {
            targetId = existing.id;
            break;
          }
        }
        if (targetId == null) {
          await createAlbum(name);
          targetId = selectedAlbumId;
          if (targetId != null) restoredAlbums++;
        }
        if (targetId == null) continue;

        final rawTracks = map['tracks'];
        if (rawTracks is List) {
          for (final tRaw in rawTracks) {
            if (tRaw is! Map) continue;
            final track = _deserializePortableTrack(
              Map<String, dynamic>.from(tRaw),
            );
            if (track != null) {
              await addTrackToAlbum(targetId, track);
              restoredTracks++;
            }
          }
        }
      }
    }

    final rawFavs = decoded['favorites'];
    if (rawFavs is List) {
      for (final fRaw in rawFavs) {
        if (fRaw is! Map) continue;
        final track = _deserializePortableTrack(
          Map<String, dynamic>.from(fRaw),
        );
        if (track != null && !favoriteIds.contains(track.id)) {
          await toggleFavorite(track);
          restoredFavs++;
        }
      }
    }

    await loadLibrary();
    await loadAlbums();
    final msg = tr(
      'Đã khôi phục $restoredAlbums album ($restoredTracks bài hát kèm URL) và $restoredFavs bài yêu thích.',
      'Restored $restoredAlbums albums ($restoredTracks songs with links) and $restoredFavs liked songs.',
    );
    statusNotice = msg;
    notifyListeners();
    return msg;
  }

  @override
  void dispose() {
    _roomBotStartTimer?.cancel();
    _disposed = true;
    _albumSyncTimer?.cancel();
    _favoritesSyncTimer?.cancel();
    _voiceSettingsSave?.cancel();
    unawaited(_playbackEvents?.cancel());
    _spyJamUnmountTimer?.cancel();
    _spyJamPollTimer?.cancel();
    _liveHistoryTimer?.cancel();
    _outgoingRingTimer?.cancel();
    _botShareIdleTimer?.cancel();
    downloads.dispose();
    vesper.dispose();
    _presenceService.dispose();
    remoteHost
      ..removeListener(notifyListeners)
      ..dispose();
    voiceRoom.dispose();
    _updateTimer?.cancel();
    _themeRefreshTimer?.cancel();
    _themeRefreshTimer = null;
    _announcementTimer?.cancel();
    _themeEdgeTimer?.cancel();
    _discordRetryTimer?.cancel();
    if (rustReady) {
      unawaited(VoiceSoundService.stopRingtone());
    }
    super.dispose();
  }
}

const List<String> kSmartDjLanguages = ['auto', 'vi', 'en', 'ko', 'ja', 'zh'];

String smartDjLanguageLabel(String code, {required bool vi}) {
  return switch (code) {
    'vi' => 'V-Pop',
    'en' => 'US-UK',
    'ko' => 'K-Pop',
    'ja' => 'J-Pop',
    'zh' => 'C-Pop',
    _ => vi ? 'Tự động' : 'Auto',
  };
}

final RegExp _kViDiacritics = RegExp(
  r'[ăâđêôơưĂÂĐÊÔƠƯàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ]',
);
final RegExp _kJapaneseScript = RegExp(r'[\u3040-\u309F\u30A0-\u30FF]');
final RegExp _kKoreanScript = RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F]');
final RegExp _kHanScript = RegExp(r'[\u4E00-\u9FFF]');
final RegExp _kLatinWord = RegExp(r'[a-zA-Z]{2,}');

const List<String> _kViKeywords = [
  'v-pop',
  'vpop',
  'nhac viet',
  'nhạc việt',
  'rap viet',
  'lofi viet',
  'indie viet',
  'son tung',
  'den vau',
  'hoang dung',
  'buitruonglinh',
  'hieuthuhai',
  'tlinh',
  'low g',
  'amee',
  'duc phuc',
  'hoa minzy',
  'bich phuong',
  'phan manh quynh',
  'ha anh tuan',
  'my tam',
  'truc nhan',
  'noo phuoc thinh',
  'soobin',
  'justatee',
  'phuong ly',
  'van mai huong',
  'wren evans',
  'grey d',
  'vstra',
  'chillies',
  'da lab',
];

const List<String> _kJaKeywords = [
  'j-pop',
  'jpop',
  'japanese',
  'anime',
  'vocaloid',
  'yoasobi',
  'kenshi yonezu',
  'radwimps',
  'aimyon',
  'official hige dandism',
  'vaundy',
  'fujii kaze',
  'king gnu',
  'mrs. green apple',
  'creepy nuts',
];

const List<String> _kKoKeywords = [
  'k-pop',
  'kpop',
  'korean',
  'blackpink',
  'newjeans',
  'aespa',
  'seventeen',
  'stray kids',
  'le sserafim',
  'g-dragon',
  'bigbang',
  'jungkook',
  'babymonster',
  'enhypen',
];

const List<String> _kZhKeywords = [
  'c-pop',
  'cpop',
  'mandopop',
  'cantopop',
  'chinese',
  'nhạc hoa',
  'nhac hoa',
  'douyin',
];

bool matchesSmartDjLanguage(TrackItem track, String language) {
  if (language == 'auto' || language.isEmpty) return true;
  final raw = '${track.title} ${track.artist} ${track.album}';
  final lower = raw.toLowerCase();

  switch (language) {
    case 'vi':
      if (_kJapaneseScript.hasMatch(raw) ||
          _kKoreanScript.hasMatch(raw) ||
          _kHanScript.hasMatch(raw)) {
        return false;
      }
      return _kViDiacritics.hasMatch(raw) ||
          _kViKeywords.any((k) => lower.contains(k));
    case 'ja':
      return _kJapaneseScript.hasMatch(raw) ||
          _kJaKeywords.any((k) => lower.contains(k));
    case 'ko':
      return _kKoreanScript.hasMatch(raw) ||
          _kKoKeywords.any((k) => lower.contains(k));
    case 'zh':
      if (_kJapaneseScript.hasMatch(raw) || _kKoreanScript.hasMatch(raw)) {
        return false;
      }
      return _kHanScript.hasMatch(raw) ||
          _kZhKeywords.any((k) => lower.contains(k));
    case 'en':
      if (_kViDiacritics.hasMatch(raw) ||
          _kJapaneseScript.hasMatch(raw) ||
          _kKoreanScript.hasMatch(raw) ||
          _kHanScript.hasMatch(raw)) {
        return false;
      }
      if (_kViKeywords.any((k) => lower.contains(k)) ||
          _kJaKeywords.any((k) => lower.contains(k)) ||
          _kKoKeywords.any((k) => lower.contains(k)) ||
          _kZhKeywords.any((k) => lower.contains(k))) {
        return false;
      }
      return _kLatinWord.hasMatch(raw);
    default:
      return true;
  }
}
