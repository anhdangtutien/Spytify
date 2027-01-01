import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/dart.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/presence_identity.dart';
import 'package:flutter/foundation.dart'
    show ValueChanged, VoidCallback, kIsWeb, visibleForTesting;

class IncomingVoiceInvite {
  const IncomingVoiceInvite({
    required this.callId,
    required this.fromUserId,
    required this.fromName,
    this.fromAvatar,
    required this.serverId,
    required this.serverName,
    required this.channelId,
    required this.channelName,
    required this.isVoice,
    required this.isDmCall,
    required this.receivedAt,
  });

  final String callId;
  final String fromUserId;
  final String fromName;
  final String? fromAvatar;
  final String serverId;
  final String serverName;
  final String channelId;
  final String channelName;
  final bool isVoice;
  final bool isDmCall;
  final DateTime receivedAt;
}

/// Mã phòng nghe gửi kèm trạng thái trực tuyến. Trạng thái tới mọi người đã
/// đăng nhập, nên chỉ ai biết sẵn mã phòng mới nhận ra đó là phòng nào.
String listeningRoomKey(String serverId, String channelId) =>
    _privateKey('spytify_room_v1:$serverId::$channelId');

/// Mã bot nhạc đang phát trong phòng của một người, cũng chỉ ai biết sẵn bot
/// mới nhận ra.
String musicBotKey(String serverId, String botId) =>
    _privateKey('spytify_bot_v1:$serverId::$botId');

String _privateKey(String label) =>
    base64UrlEncode(const DartSha256().hashSync(utf8.encode(label)).bytes);

class PeerPresenceState {
  const PeerPresenceState({
    required this.id,
    required this.username,
    required this.displayName,
    required this.status,
    required this.lastSeen,
    this.listening,
    this.listeningCover,
    this.thought,
    this.bio,
    this.avatarUrl,
    this.roomKey,
    this.botKey,
  });

  final String id;
  final String username;
  final String displayName;
  final String status; // 'online' | 'idle' | 'dnd' | 'offline'
  final String? listening;

  /// Bìa bài đang nghe, chỉ nhận đường dẫn web.
  final String? listeningCover;
  final String? thought;
  final String? bio;
  final String? avatarUrl;

  /// Phòng nghe người này đang ở, xem [listeningRoomKey].
  final String? roomKey;

  /// Bot nhạc đang phát trong phòng đó, xem [musicBotKey].
  final String? botKey;
  final DateTime lastSeen;

  bool get isOnline => status != 'offline' && status != 'invisible';

  PeerPresenceState copyWith({
    String? id,
    String? username,
    String? displayName,
    String? status,
    String? listening,
    bool clearListening = false,
    String? thought,
    String? bio,
    String? avatarUrl,
    DateTime? lastSeen,
  }) {
    return PeerPresenceState(
      id: id ?? this.id,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      status: status ?? this.status,
      listening: clearListening ? null : (listening ?? this.listening),
      listeningCover: clearListening ? null : listeningCover,
      thought: thought ?? this.thought,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      roomKey: roomKey,
      botKey: botKey,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}

/// Tên hai kênh máy chủ cấp cho người đã đăng nhập.
class RealtimeTopics {
  const RealtimeTopics({
    required this.inbox,
    required this.presence,
    required this.refreshIn,
    required this.certificate,
    required this.serverKey,
    this.clockOffset = Duration.zero,
  });

  /// Trả về null khi máy chủ không cấp đủ tên kênh.
  static RealtimeTopics? fromJson(Map<String, dynamic>? json) {
    final inbox = json?['inbox'];
    final presence = json?['presence'];
    final seconds = json?['refreshInSec'];
    if (inbox is! String || presence is! String || seconds is! num) return null;
    final certificate = json?['certificate'];
    final serverKey = json?['serverKey'];
    final serverNow = json?['serverNowMs'];
    if (certificate is! String || serverKey is! String || serverNow is! num) {
      return null;
    }
    if (inbox.isEmpty || presence.isEmpty) return null;
    return RealtimeTopics(
      inbox: inbox,
      presence: presence,
      refreshIn: Duration(seconds: seconds.toInt()),
      certificate: certificate,
      serverKey: serverKey,
      clockOffset: DateTime.fromMillisecondsSinceEpoch(serverNow.toInt())
          .difference(DateTime.now()),
    );
  }

  final String inbox;
  final String presence;
  final Duration refreshIn;

  /// Giấy máy chủ ký, chứng nhận khóa của máy này thuộc về người đang đăng nhập.
  final String certificate;

  /// Khóa công khai để kiểm tra giấy của người khác.
  final String serverKey;

  /// Đồng hồ máy chủ trừ đồng hồ máy này.
  final Duration clockOffset;

  int get nowMs => DateTime.now().add(clockOffset).millisecondsSinceEpoch;
}

/// Ký và kiểm tra trạng thái trực tuyến bằng lõi Rust.
class PresenceSigner {
  const PresenceSigner();

  String sign(String body) => rust.presenceSign(body: body);

  PresenceOwner? open(
    RealtimeTopics topics, {
    required String certificate,
    required String body,
    required String signature,
  }) => rust.presenceOpen(
    serverKey: topics.serverKey,
    certificate: certificate,
    body: body,
    signature: signature,
    nowMs: topics.nowMs,
  );
}

/// Báo ai đang trực tuyến, ai vừa nhắn và ai đang gọi.
///
/// Trạng thái đi qua kênh chung của người đã đăng nhập. Tin báo và cuộc gọi chỉ
/// đi qua kênh riêng, do máy chủ gửi sau khi kiểm tra người gửi; những sự kiện
/// đó đến từ kênh chung đều bị bỏ qua.
class RealtimePresenceService {
  RealtimePresenceService({this.signer = const PresenceSigner()});

  final PresenceSigner signer;

  /// Trạng thái cũ hơn mức này bị bỏ, để không ai phát lại trạng thái đã ghi.
  static const Duration _maxStateAge = Duration(minutes: 2);
  final Map<String, int> _lastStateMs = {};
  static const String _wsUrl =
      'wss://ggfbbmdyughnhrmyrwea.supabase.co/realtime/v1/websocket'
      '?apikey=sb_publishable_v6t5_lUSc8snoAtuntaWKQ_TBTh4nUT&vsn=1.0.0';
  static const Duration _ttl = Duration(seconds: 95);
  static const Duration _phoenixHeartbeatInterval = Duration(seconds: 25);
  static const Duration _presenceHeartbeatInterval = Duration(seconds: 40);
  static const Duration _replyBroadcastCooldown = Duration(seconds: 3);
  static const Duration _syncRequestCooldown = Duration(seconds: 15);
  static const Duration _reconnectDelay = Duration(seconds: 5);

  /// Lấy tên kênh từ máy chủ. Gọi lại mỗi lần kết nối.
  Future<RealtimeTopics?> Function()? loadTopics;

  String _topic = '';
  String _inboxTopic = '';
  Timer? _topicTimer;
  RealtimeTopics? _topics;
  DateTime _topicsExpireAt = DateTime(0);
  int _failedAttempts = 0;

  final Map<String, PeerPresenceState> _presenceById = {};
  final Map<String, PeerPresenceState> _presenceByUsername = {};

  WebSocket? _socket;
  StreamSubscription<dynamic>? _sub;
  Timer? _phoenixTimer;
  Timer? _presenceTimer;
  Timer? _reconnectTimer;
  Timer? _pruneTimer;

  bool _active = false;
  bool _connecting = false;
  bool _joined = false;
  int _refSeq = 1;
  DateTime? _lastReplySentAt;
  DateTime? _lastSyncRequestAt;
  String? _lastBroadcastSignature;

  String _userId = '';
  String _username = '';
  String _displayName = '';
  String _status = 'online';
  String? _avatarUrl;
  String? _bio;
  String? _thought;
  String? _listening;
  Map<String, dynamic>? _listeningTrack;
  String? _roomKey;
  int _lastSentMs = 0;
  String? _botKey;

  VoidCallback? onPresenceChanged;
  ValueChanged<IncomingVoiceInvite>? onVoiceInviteReceived;
  ValueChanged<String>? onVoiceInviteCancelled;

  /// Có người vừa nhắn riêng cho mình, kèm id người gửi.
  ValueChanged<String>? onDirectMessage;

  /// Gói của tài khoản vừa đổi, kèm quyền mới do máy chủ gửi.
  ValueChanged<Map<String, dynamic>>? onEntitlementsChanged;

  /// Có tin nhắn mới / sửa / xóa trong kênh chat (nhận tức thì qua broadcast).
  void Function(String chatKey, Map<String, dynamic>? delta)?
  onChannelMessagePing;

  void broadcastChannelMessagePing(
    String chatKey, {
    Map<String, dynamic>? delta,
  }) {
    if (!_joined || _socket == null || _topic.isEmpty || chatKey.isEmpty) {
      return;
    }
    _sendJson({
      'topic': _topic,
      'event': 'broadcast',
      'payload': {
        'type': 'broadcast',
        'event': 'channel_message_ping',
        'payload': {
          'chatKey': chatKey,
          'senderId': _userId,
          'delta': ?delta,
        },
      },
      'ref': '${_refSeq++}',
    });
  }

  PeerPresenceState? peerPresence(String userId, {String? username}) {
    final now = DateTime.now();
    final cleanId = userId.trim();
    if (cleanId.isNotEmpty) {
      final entry = _presenceById[cleanId];
      if (entry != null &&
          entry.isOnline &&
          now.difference(entry.lastSeen) <= _ttl) {
        return entry;
      }
    }
    final cleanUser = (username ?? '').trim().toLowerCase().replaceFirst(
      '@',
      '',
    );
    if (cleanUser.isNotEmpty) {
      final entry = _presenceByUsername[cleanUser];
      if (entry != null &&
          entry.isOnline &&
          now.difference(entry.lastSeen) <= _ttl) {
        return entry;
      }
    }
    return null;
  }

  List<PeerPresenceState> get onlinePeers {
    final now = DateTime.now();
    final seen = <String>{};
    final out = <PeerPresenceState>[];
    for (final entry in _presenceById.values) {
      if (!entry.isOnline || now.difference(entry.lastSeen) > _ttl) continue;
      if (entry.id.isNotEmpty && entry.id == _userId) continue;
      if (seen.add(entry.id)) out.add(entry);
    }
    return out;
  }

  bool isOnline(String userId, {String? username}) {
    return peerPresence(userId, username: username) != null;
  }

  void start({
    required String userId,
    required String username,
    required String displayName,
    String status = 'online',
    String? avatarUrl,
    String? bio,
    String? thought,
  }) {
    if (kIsWeb) return;
    final cleanId = userId.trim();
    if (cleanId.isEmpty) return;

    final identityChanged = _userId != cleanId;
    _userId = cleanId;
    _username = username.trim();
    _displayName = displayName.trim().isNotEmpty
        ? displayName.trim()
        : _username;
    _status = status.trim().isEmpty ? 'online' : status.trim();
    _avatarUrl =
        (avatarUrl != null &&
            (avatarUrl.startsWith('http://') ||
                avatarUrl.startsWith('https://')))
        ? avatarUrl.trim()
        : null;
    if (bio != null) _bio = bio.trim();
    if (thought != null) _thought = thought.trim();

    if (!_active || identityChanged) {
      _topics = null;
      _failedAttempts = 0;
      _active = true;
      _lastBroadcastSignature = null;
      unawaited(_connect());
    } else if (_joined &&
        _socket != null &&
        _socket!.readyState == WebSocket.open) {
      _sendUserPresence(force: true);
    }
  }

  void updateStatus(String status) {
    final next = status.trim().isEmpty ? 'online' : status.trim();
    final changed = _status != next;
    _status = next;
    if (changed &&
        _active &&
        _joined &&
        _socket != null &&
        _socket!.readyState == WebSocket.open) {
      // Broadcast offline immediately when switching to invisible so Main updates too.
      _sendUserPresence(force: true);
    }
  }

  /// Báo phòng nghe đang ở, `null` khi đã rời phòng.
  void updateRoom(String? roomKey) {
    if (_roomKey == roomKey) return;
    _roomKey = roomKey;
    if (_active && _joined && _status != 'invisible' && _status != 'offline') {
      _sendUserPresence();
    }
  }

  void updateActivity({
    String? displayName,
    String? username,
    String? bio,
    String? thought,
    String? listening,
    Map<String, dynamic>? listeningTrack,
    String? botKey,
    bool force = false,
  }) {
    final previousName = (_displayName, _username);
    _botKey = botKey;
    if (displayName != null && displayName.trim().isNotEmpty) {
      _displayName = displayName.trim();
    }
    if (username != null && username.trim().isNotEmpty) {
      _username = username.trim();
    }
    if (_joined && previousName != (_displayName, _username)) {
      // Giấy chứng nhận mang tên cũ nên phải xin lại.
      _topics = null;
      unawaited(_connect());
      return;
    }
    if (bio != null) _bio = bio.trim();
    if (thought != null) _thought = thought.trim();
    final cleanListening = listening?.trim();
    _listening = (cleanListening == null || cleanListening.isEmpty)
        ? null
        : cleanListening;
    _listeningTrack = _listening == null ? null : listeningTrack;

    if (!_active ||
        !_joined ||
        _status == 'invisible' ||
        _status == 'offline' ||
        _socket == null ||
        _socket!.readyState != WebSocket.open) {
      return;
    }
    _sendUserPresence(force: force);
  }

  void stop() {
    if (_active &&
        _joined &&
        _userId.isNotEmpty &&
        _socket != null &&
        _socket!.readyState == WebSocket.open) {
      _sendUserPresence(overrideStatus: 'offline', force: true);
    }
    _active = false;
    _joined = false;
    _topics = null;
    _lastBroadcastSignature = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _disconnectSocket();
    _presenceById.clear();
    _presenceByUsername.clear();
  }

  void dispose() {
    onPresenceChanged = null;
    onVoiceInviteReceived = null;
    onVoiceInviteCancelled = null;
    onDirectMessage = null;
    onEntitlementsChanged = null;
    stop();
  }

  void _disconnectSocket() {
    _joined = false;
    _topicTimer?.cancel();
    _topicTimer = null;
    _phoenixTimer?.cancel();
    _phoenixTimer = null;
    _presenceTimer?.cancel();
    _presenceTimer = null;
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _sub?.cancel();
    _sub = null;
    final ws = _socket;
    _socket = null;
    if (ws != null) {
      unawaited(ws.close().catchError((_) {}));
    }
  }

  Future<void> _connect() async {
    if (!_active || _connecting || kIsWeb) return;
    _connecting = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _disconnectSocket();

    try {
      final topics = await _currentTopics();
      if (!_active) return;
      if (topics == null) {
        _scheduleReconnect();
        return;
      }
      _topic = 'realtime:${topics.presence}';
      _inboxTopic = 'realtime:${topics.inbox}';
      final ws = await WebSocket.connect(_wsUrl)
          .timeout(const Duration(seconds: 10));
      if (!_active) {
        await ws.close().catchError((_) {});
        return;
      }
      _socket = ws;
      _sub = ws.listen(
        _handleRawMessage,
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );

      for (final topic in [_topic, _inboxTopic]) {
        _sendJson({
          'topic': topic,
          'event': 'phx_join',
          'payload': {
            'config': {
              'broadcast': {'ack': false, 'self': false},
            },
          },
          'ref': '${_refSeq++}',
        });
      }
      // Kênh riêng đổi tên mỗi ngày. Máy chủ còn gửi vào tên cũ thêm một ngày,
      // nên mỗi máy chuyển ở một lúc khác nhau trong giờ đầu.
      _topicTimer = Timer(
        _topicsExpireAt.difference(DateTime.now()) +
            Duration(seconds: 30 + Random().nextInt(3600)),
        () => unawaited(_connect()),
      );

      _phoenixTimer = Timer.periodic(_phoenixHeartbeatInterval, (_) {
        _sendJson({
          'topic': 'phoenix',
          'event': 'heartbeat',
          'payload': const {},
          'ref': '${_refSeq++}',
        });
      });

      _presenceTimer = Timer.periodic(_presenceHeartbeatInterval, (_) {
        if (_status != 'invisible' && _status != 'offline') {
          _sendUserPresence(force: true);
        }
      });

      _pruneTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (_pruneExpired()) {
          onPresenceChanged?.call();
        }
      });
    } catch (_) {
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  /// Tên kênh còn hạn thì dùng lại, để mất mạng chập chờn không gọi máy chủ mãi.
  Future<RealtimeTopics?> _currentTopics() async {
    final cached = _topics;
    if (cached != null && DateTime.now().isBefore(_topicsExpireAt)) {
      return cached;
    }
    final userId = _userId;
    final fresh = await loadTopics?.call();
    if (fresh == null || userId != _userId) return null;
    _topicsExpireAt = DateTime.now().add(fresh.refreshIn);
    return _topics = fresh;
  }

  void _scheduleReconnect() {
    if (!_active || _reconnectTimer != null) return;
    _disconnectSocket();
    final delay = _reconnectDelay * (1 << min(_failedAttempts++, 6));
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (_active) unawaited(_connect());
    });
  }

  void _sendJson(Map<String, dynamic> msg) {
    final ws = _socket;
    if (ws == null || ws.readyState != WebSocket.open) return;
    try {
      ws.add(jsonEncode(msg));
    } catch (_) {}
  }

  void _sendPresenceSyncRequest({bool force = false}) {
    if (!force) {
      final now = DateTime.now();
      if (_lastSyncRequestAt != null &&
          now.difference(_lastSyncRequestAt!) < _syncRequestCooldown) {
        return;
      }
      _lastSyncRequestAt = now;
    } else {
      _lastSyncRequestAt = DateTime.now();
    }
    _sendJson({
      'topic': _topic,
      'event': 'broadcast',
      'payload': {
        'type': 'broadcast',
        'event': 'user_presence_sync_request',
        'payload': const <String, dynamic>{},
      },
      'ref': '${_refSeq++}',
    });
  }

  void _sendUserPresence({String? overrideStatus, bool force = false}) {
    final topics = _topics;
    if (_userId.isEmpty || topics == null) return;
    final rawStatus = overrideStatus ?? _status;
    final wireStatus = rawStatus == 'invisible' ? 'offline' : rawStatus;
    final isOffline = wireStatus == 'offline';
    final sig =
        '$_userId|$_username|$_displayName|$wireStatus|$_bio|$_thought|$_listening|$_roomKey|$_botKey';
    if (!force && sig == _lastBroadcastSignature) return;
    _lastBroadcastSignature = sig;

    // Bên nhận bỏ trạng thái trùng giờ, mà đổi phòng thì gửi hai lần liền nhau.
    _lastSentMs = max(topics.nowMs, _lastSentMs + 1);
    final body = jsonEncode({
      'ts': _lastSentMs,
      'avatar': _avatarUrl,
      'status': wireStatus,
      if (_bio != null) 'bio': _bio,
      if (_thought != null) 'thought': _thought,
      'listening': isOffline ? null : _listening,
      'listeningTrack': isOffline ? null : _listeningTrack,
      if (!isOffline && _roomKey != null) 'room': _roomKey,
      if (!isOffline && _botKey != null) 'bot': _botKey,
    });
    _sendJson({
      'topic': _topic,
      'event': 'broadcast',
      'payload': {
        'type': 'broadcast',
        'event': 'user_presence',
        'payload': {
          'certificate': topics.certificate,
          'body': body,
          'signature': signer.sign(body),
        },
      },
      'ref': '${_refSeq++}',
    });
  }

  @visibleForTesting
  void handleRawMessage(dynamic raw) => _handleRawMessage(raw);

  @visibleForTesting
  void useTopicsForTest(RealtimeTopics topics, String userId) {
    _topic = 'realtime:${topics.presence}';
    _inboxTopic = 'realtime:${topics.inbox}';
    _topics = topics;
    _userId = userId;
  }

  void _handleRawMessage(dynamic raw) {
    if (raw is! String) return;
    Map<String, dynamic> frame;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      frame = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }

    final event = frame['event']?.toString() ?? '';
    final payload = frame['payload'];

    if (event == 'phx_reply') {
      if (frame['topic'] == _topic &&
          payload is Map &&
          payload['status'] == 'ok') {
        _joined = true;
        _failedAttempts = 0;
        _sendPresenceSyncRequest(force: true);
        if (_status != 'invisible' && _status != 'offline') {
          _sendUserPresence(force: true);
        }
      }
      return;
    }

    if (event == 'broadcast' && payload is Map) {
      final bEvent = payload['event']?.toString() ?? '';
      final inner = payload['payload'];
      final isInbox = frame['topic'] == _inboxTopic;
      if (isInbox) {
        if (inner is Map) _handleInboxEvent(bEvent, inner);
        return;
      }
      if (bEvent == 'user_presence_sync_request') {
        _answerWithPresence();
      } else if (bEvent == 'channel_message_ping' && inner is Map) {
        final chatKey = inner['chatKey']?.toString().trim() ?? '';
        final senderId = inner['senderId']?.toString().trim() ?? '';
        final rawDelta = inner['delta'];
        final delta = rawDelta is Map
            ? Map<String, dynamic>.from(rawDelta)
            : null;
        if (chatKey.isNotEmpty && senderId != _userId) {
          onChannelMessagePing?.call(chatKey, delta);
        }
      } else if (bEvent == 'user_presence' && inner is Map) {
        final state = _openState(inner);
        if (state == null) return;
        final isNewPeer = !isOnline(state['id'].toString());
        if (_ingestPresencePayload(state)) onPresenceChanged?.call();
        if (isNewPeer) _answerWithPresence();
      }
    }
  }

  void _answerWithPresence() {
    if (_status == 'invisible' || _status == 'offline') return;
    final now = DateTime.now();
    final last = _lastReplySentAt;
    if (last != null && now.difference(last) < _replyBroadcastCooldown) return;
    _lastReplySentAt = now;
    _sendUserPresence(force: true);
  }

  /// Trạng thái đã kiểm tra chữ ký, mang mã và tên do máy chủ xác nhận.
  Map<String, dynamic>? _openState(Map<dynamic, dynamic> envelope) {
    final topics = _topics;
    final certificate = envelope['certificate'];
    final body = envelope['body'];
    final signature = envelope['signature'];
    if (topics == null ||
        certificate is! String ||
        body is! String ||
        signature is! String) {
      return null;
    }
    final owner = signer.open(
      topics,
      certificate: certificate,
      body: body,
      signature: signature,
    );
    if (owner == null || owner.userId == _userId) return null;
    try {
      final state = Map<String, dynamic>.from(jsonDecode(body) as Map);
      final sentMs = (state['ts'] as num).toInt();
      final age = Duration(milliseconds: topics.nowMs - sentMs);
      if (age.abs() > _maxStateAge) return null;
      if (sentMs <= (_lastStateMs[owner.userId] ?? 0)) return null;
      _lastStateMs[owner.userId] = sentMs;
      return {
        ...state,
        'id': owner.userId,
        'username': owner.username,
        'display_name': owner.displayName,
      };
    } catch (_) {
      return null;
    }
  }

  /// Kênh riêng chỉ chở sự kiện gửi cho chính người đang đăng nhập.
  void _handleInboxEvent(String bEvent, Map<dynamic, dynamic> inner) {
    String text(String key) => inner[key]?.toString().trim() ?? '';
    String or(String value, String fallback) =>
        value.isEmpty ? fallback : value;

    if (bEvent == 'dm_message_notify') {
      if (text('senderId').isNotEmpty) onDirectMessage?.call(text('senderId'));
    } else if (bEvent == 'entitlements_changed') {
      if (inner['entitlements'] case final Map<dynamic, dynamic> rights) {
        onEntitlementsChanged?.call(Map<String, dynamic>.from(rights));
      }
    } else if (bEvent == 'voice_call_cancel') {
      onVoiceInviteCancelled?.call(text('callId'));
    } else if (bEvent == 'voice_call_invite') {
      final now = DateTime.now();
      final isDm = inner['isDmCall'] == true;
      onVoiceInviteReceived?.call(
        IncomingVoiceInvite(
          callId: or(text('callId'), 'call_${now.millisecondsSinceEpoch}'),
          fromUserId: text('fromUserId'),
          fromName: or(text('fromDisplayName'), tr('Người dùng', 'User')),
          serverId: text('serverId'),
          serverName: or(text('serverName'), 'Spy Jam'),
          channelId: text('channelId'),
          channelName: or(text('channelName'), tr('Phòng thoại', 'Voice room')),
          isVoice: isDm || inner['isVoice'] != false,
          isDmCall: isDm,
          receivedAt: now,
        ),
      );
    }
  }

  bool _ingestPresencePayload(Map<dynamic, dynamic> data) {
    final id = data['id']?.toString().trim() ?? '';
    if (id.isEmpty || id == _userId) return false;
    final username = (data['username']?.toString().trim() ?? '')
        .toLowerCase()
        .replaceFirst('@', '');
    final displayName = (data['display_name']?.toString().trim() ?? '');
    final status =
        (data['status']?.toString().trim().toLowerCase() ?? 'online');

    if (status == 'invisible' || status == 'offline') {
      var removed = false;
      final prev = _presenceById.remove(id);
      if (prev != null) {
        removed = true;
        if (prev.username.isNotEmpty) {
          _presenceByUsername.remove(prev.username.toLowerCase());
        }
      }
      if (username.isNotEmpty && _presenceByUsername.remove(username) != null) {
        removed = true;
      }
      return removed;
    }

    final prev =
        _presenceById[id] ??
        (username.isNotEmpty ? _presenceByUsername[username] : null);
    final rawListening = data.containsKey('listening')
        ? data['listening']?.toString().trim()
        : prev?.listening;
    final nextListening = (rawListening == null || rawListening.isEmpty)
        ? null
        : rawListening;
    final rawTrack = data['listeningTrack'];
    final rawCover = rawTrack is Map
        ? rawTrack['coverArt']?.toString().trim() ?? ''
        : '';
    final nextCover =
        rawCover.startsWith('https://') || rawCover.startsWith('http://')
        ? rawCover
        : (nextListening != null && nextListening == prev?.listening
              ? prev?.listeningCover
              : null);
    final rawThought = data.containsKey('thought')
        ? data['thought']?.toString().trim()
        : prev?.thought;
    final rawBio = data.containsKey('bio')
        ? data['bio']?.toString().trim()
        : prev?.bio;
    final rawAvatar = data['avatar']?.toString().trim();
    final nextAvatar =
        (rawAvatar != null &&
            (rawAvatar.startsWith('http://') ||
                rawAvatar.startsWith('https://')))
        ? rawAvatar
        : prev?.avatarUrl;

    final next = PeerPresenceState(
      id: id,
      username: username.isNotEmpty ? username : (prev?.username ?? ''),
      displayName: displayName.isNotEmpty
          ? displayName
          : (prev?.displayName ?? username),
      status: status,
      listening: nextListening,
      listeningCover: nextCover,
      thought: (rawThought != null && rawThought.isEmpty) ? null : rawThought,
      bio: (rawBio != null && rawBio.isEmpty) ? null : rawBio,
      avatarUrl: nextAvatar,
      roomKey: data['room']?.toString(),
      botKey: data['bot']?.toString(),
      lastSeen: DateTime.now(),
    );

    _presenceById[id] = next;
    if (next.username.isNotEmpty) {
      _presenceByUsername[next.username.toLowerCase()] = next;
    }

    if (prev == null) return true;
    return prev.status != next.status ||
        prev.listening != next.listening ||
        prev.roomKey != next.roomKey ||
        prev.thought != next.thought ||
        prev.displayName != next.displayName;
  }

  bool _pruneExpired() {
    final now = DateTime.now();
    var removed = false;
    _presenceById.removeWhere((_, entry) {
      final expired = now.difference(entry.lastSeen) > _ttl;
      if (expired) removed = true;
      return expired;
    });
    _presenceByUsername.removeWhere((_, entry) {
      final expired = now.difference(entry.lastSeen) > _ttl;
      if (expired) removed = true;
      return expired;
    });
    return removed;
  }
}
