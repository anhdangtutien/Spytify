import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/foundation.dart'
    show ValueChanged, VoidCallback, kIsWeb;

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
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}

/// Lightweight Supabase Realtime Phoenix-channel client for `spytify_global_social`.
///
/// Mirrors Spytify Main's presence broadcast protocol so users online on the
/// desktop/web Main app appear immediately under `TRỰC TUYẾN` and `ĐANG HOẠT ĐỘNG`
/// in Ferrum (and vice versa).
class RealtimePresenceService {
  static const String _wsUrl =
      'wss://ggfbbmdyughnhrmyrwea.supabase.co/realtime/v1/websocket'
      '?apikey=sb_publishable_v6t5_lUSc8snoAtuntaWKQ_TBTh4nUT&vsn=1.0.0';
  static const String _topic = 'realtime:spytify_global_social';
  static const Duration _ttl = Duration(seconds: 95);
  static const Duration _phoenixHeartbeatInterval = Duration(seconds: 25);
  static const Duration _presenceHeartbeatInterval = Duration(seconds: 40);
  static const Duration _replyBroadcastCooldown = Duration(seconds: 10);
  static const Duration _syncRequestCooldown = Duration(seconds: 15);
  static const Duration _reconnectDelay = Duration(seconds: 5);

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

  VoidCallback? onPresenceChanged;
  ValueChanged<IncomingVoiceInvite>? onVoiceInviteReceived;
  ValueChanged<String>? onVoiceInviteCancelled;

  /// Có người vừa nhắn riêng cho mình, kèm id người gửi.
  ValueChanged<String>? onDirectMessage;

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

  void updateActivity({
    String? displayName,
    String? username,
    String? bio,
    String? thought,
    String? listening,
    Map<String, dynamic>? listeningTrack,
    bool force = false,
  }) {
    if (displayName != null && displayName.trim().isNotEmpty) {
      _displayName = displayName.trim();
    }
    if (username != null && username.trim().isNotEmpty) {
      _username = username.trim();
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
    stop();
  }

  void sendVoiceCallInvite({
    required String targetUserId,
    required String serverId,
    required String serverName,
    required String channelId,
    required String channelName,
    required bool isVoice,
    required bool isDmCall,
    String? callId,
  }) {
    if (_userId.isEmpty || targetUserId.trim().isEmpty) return;
    _sendJson({
      'topic': _topic,
      'event': 'broadcast',
      'payload': {
        'type': 'broadcast',
        'event': 'voice_call_invite',
        'payload': {
          'callId': callId ?? 'call_${DateTime.now().millisecondsSinceEpoch}',
          'fromUserId': _userId,
          'fromDisplayName': _displayName,
          'fromUsername': _username,
          if (_avatarUrl != null) 'fromAvatar': _avatarUrl,
          'targetUserId': targetUserId.trim(),
          'serverId': serverId,
          'serverName': serverName,
          'channelId': channelId,
          'channelName': channelName,
          'isVoice': isVoice,
          'isDmCall': isDmCall,
        },
      },
      'ref': '${_refSeq++}',
    });
  }

  /// Báo cho người nhận là có tin mới. Kênh này ai đăng nhập cũng nghe được
  /// nên chỉ gửi id, không gửi nội dung.
  void sendDirectMessageNotice({
    required String targetUserId,
    required String roomId,
  }) {
    if (_userId.isEmpty || targetUserId.trim().isEmpty) return;
    _sendJson({
      'topic': _topic,
      'event': 'broadcast',
      'payload': {
        'type': 'broadcast',
        'event': 'dm_message_notify',
        'payload': {
          'roomId': roomId,
          'senderId': _userId,
          'receiverId': targetUserId.trim(),
        },
      },
      'ref': '${_refSeq++}',
    });
  }

  void sendVoiceCallCancel({required String targetUserId, String? callId}) {
    if (_userId.isEmpty || targetUserId.trim().isEmpty) return;
    _sendJson({
      'topic': _topic,
      'event': 'broadcast',
      'payload': {
        'type': 'broadcast',
        'event': 'voice_call_cancel',
        'payload': {
          if (callId != null && callId.isNotEmpty) 'callId': callId,
          'fromUserId': _userId,
          'targetUserId': targetUserId.trim(),
        },
      },
      'ref': '${_refSeq++}',
    });
  }

  void _disconnectSocket() {
    _joined = false;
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

      // Join spytify_global_social Phoenix channel matching Spytify Main config
      _sendJson({
        'topic': _topic,
        'event': 'phx_join',
        'payload': {
          'config': {
            'broadcast': {'ack': false, 'self': false},
            'presence': {'key': _userId},
          },
        },
        'ref': '${_refSeq++}',
      });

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
          _sendUserPresenceHeartbeat();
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

  void _scheduleReconnect() {
    if (!_active || _reconnectTimer != null) return;
    _disconnectSocket();
    _reconnectTimer = Timer(_reconnectDelay, () {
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
    if (_userId.isEmpty) return;
    final rawStatus = overrideStatus ?? _status;
    final wireStatus = rawStatus == 'invisible' ? 'offline' : rawStatus;
    final isOffline = wireStatus == 'offline';
    final sig =
        '$_userId|$_username|$_displayName|$wireStatus|$_bio|$_thought|$_listening';
    if (!force && sig == _lastBroadcastSignature) return;
    _lastBroadcastSignature = sig;

    _sendJson({
      'topic': _topic,
      'event': 'broadcast',
      'payload': {
        'type': 'broadcast',
        'event': 'user_presence',
        'payload': {
          'id': _userId,
          'username': _username,
          'display_name': _displayName,
          'avatar': _avatarUrl,
          'status': wireStatus,
          if (_bio != null) 'bio': _bio,
          if (_thought != null) 'thought': _thought,
          if (_thought != null) 'custom_status': _thought,
          'listening': isOffline ? null : _listening,
          'listeningTrack': isOffline ? null : _listeningTrack,
        },
      },
      'ref': '${_refSeq++}',
    });
  }

  void _sendUserPresenceHeartbeat() {
    if (_userId.isEmpty) return;
    _sendJson({
      'topic': _topic,
      'event': 'broadcast',
      'payload': {
        'type': 'broadcast',
        'event': 'user_presence_heartbeat',
        'payload': {'id': _userId},
      },
      'ref': '${_refSeq++}',
    });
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
      if (bEvent == 'user_presence_sync_request') {
        if (_status != 'invisible' && _status != 'offline') {
          _sendUserPresence(force: true);
        }
        return;
      }
      if (inner is! Map) return;
      if (bEvent == 'user_presence') {
        final changed = _ingestPresencePayload(inner);
        if (changed) onPresenceChanged?.call();

        final peerId = inner['id']?.toString().trim() ?? '';
        if (peerId.isNotEmpty &&
            peerId != _userId &&
            _status != 'invisible' &&
            _status != 'offline') {
          final now = DateTime.now();
          if (_lastReplySentAt == null ||
              now.difference(_lastReplySentAt!) >= _replyBroadcastCooldown) {
            _lastReplySentAt = now;
            _sendUserPresence(force: true);
          }
        }
      } else if (bEvent == 'user_presence_heartbeat') {
        final peerId = inner['id']?.toString().trim() ?? '';
        if (peerId.isNotEmpty && peerId != _userId) {
          final known = _presenceById[peerId];
          final changed = _markSeen(peerId, null);
          if (known == null || known.username.isEmpty) {
            _sendPresenceSyncRequest();
          }
          if (changed) onPresenceChanged?.call();
        }
      } else if (bEvent == 'voice_call_invite') {
        final targetId = inner['targetUserId']?.toString().trim() ?? '';
        if (_userId.isNotEmpty && targetId == _userId) {
          final isDm =
              inner['isDmCall'] == true ||
              inner['serverId']?.toString() == 'dm_private';
          final invite = IncomingVoiceInvite(
            callId: inner['callId']?.toString().trim().isNotEmpty == true
                ? inner['callId'].toString().trim()
                : 'call_${DateTime.now().millisecondsSinceEpoch}',
            fromUserId: inner['fromUserId']?.toString().trim() ?? '',
            fromName:
                (inner['fromDisplayName'] ??
                        inner['fromName'] ??
                        inner['fromUsername'] ??
                        tr('Người dùng', 'User'))
                    .toString()
                    .trim(),
            fromAvatar: inner['fromAvatar']?.toString().trim(),
            serverId: inner['serverId']?.toString().trim() ?? '',
            serverName: inner['serverName']?.toString().trim() ?? 'Spy Jam',
            channelId: inner['channelId']?.toString().trim() ?? '',
            channelName:
                inner['channelName']?.toString().trim() ??
                tr('Phòng thoại', 'Voice room'),
            isVoice: isDm || inner['isVoice'] != false,
            isDmCall: isDm,
            receivedAt: DateTime.now(),
          );
          onVoiceInviteReceived?.call(invite);
        }
      } else if (bEvent == 'dm_message_notify') {
        final senderId = inner['senderId']?.toString().trim() ?? '';
        if (_userId.isNotEmpty &&
            inner['receiverId']?.toString().trim() == _userId &&
            senderId.isNotEmpty) {
          onDirectMessage?.call(senderId);
        }
      } else if (bEvent == 'voice_call_cancel' || bEvent == 'dm_call_ended') {
        final targetId = inner['targetUserId']?.toString().trim() ?? '';
        if (_userId.isNotEmpty && (targetId.isEmpty || targetId == _userId)) {
          final cid = inner['callId']?.toString().trim() ?? '';
          onVoiceInviteCancelled?.call(cid);
        }
      }
      return;
    }

    if (event == 'presence_state' && payload is Map) {
      var changed = false;
      payload.forEach((key, _) {
        final id = key?.toString().trim() ?? '';
        if (id.isNotEmpty && id != _userId) {
          if (_markSeen(id, null)) changed = true;
        }
      });
      if (changed) onPresenceChanged?.call();
      return;
    }

    if (event == 'presence_diff' && payload is Map) {
      var changed = false;
      final joins = payload['joins'];
      if (joins is Map) {
        joins.forEach((key, _) {
          final id = key?.toString().trim() ?? '';
          if (id.isNotEmpty && id != _userId) {
            if (_markSeen(id, null)) changed = true;
          }
        });
      }
      final leaves = payload['leaves'];
      if (leaves is Map) {
        leaves.forEach((key, _) {
          final id = key?.toString().trim() ?? '';
          if (id.isNotEmpty && id != _userId) {
            final removed = _presenceById.remove(id);
            if (removed != null) {
              if (removed.username.isNotEmpty) {
                _presenceByUsername.remove(removed.username.toLowerCase());
              }
              changed = true;
            }
          }
        });
      }
      if (changed) onPresenceChanged?.call();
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
        : (data.containsKey('custom_status')
              ? data['custom_status']?.toString().trim()
              : prev?.thought);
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
      lastSeen: DateTime.now(),
    );

    _presenceById[id] = next;
    if (next.username.isNotEmpty) {
      _presenceByUsername[next.username.toLowerCase()] = next;
    }

    if (prev == null) return true;
    return prev.status != next.status ||
        prev.listening != next.listening ||
        prev.thought != next.thought ||
        prev.displayName != next.displayName;
  }

  bool _markSeen(String id, String? username) {
    final now = DateTime.now();
    final cleanUser = (username ?? '').trim().toLowerCase().replaceFirst(
      '@',
      '',
    );
    final prev =
        (id.isNotEmpty ? _presenceById[id] : null) ??
        (cleanUser.isNotEmpty ? _presenceByUsername[cleanUser] : null);
    final wasOffline =
        prev == null || !prev.isOnline || now.difference(prev.lastSeen) > _ttl;
    final updated =
        (prev ??
                PeerPresenceState(
                  id: id,
                  username: cleanUser,
                  displayName: cleanUser.isNotEmpty
                      ? cleanUser
                      : 'Spytify User',
                  status: 'online',
                  lastSeen: now,
                ))
            .copyWith(lastSeen: now);
    if (id.isNotEmpty) _presenceById[id] = updated;
    if (updated.username.isNotEmpty) {
      _presenceByUsername[updated.username.toLowerCase()] = updated;
    }
    return wasOffline;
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
