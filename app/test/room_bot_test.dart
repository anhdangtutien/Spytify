import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/services/realtime_presence_service.dart';
import 'package:spytify_ferrum/src/rust/presence_identity.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

class _FakeSigner extends PresenceSigner {
  @override
  String sign(String body) => '';

  @override
  PresenceOwner? open(
    RealtimeTopics topics, {
    required String certificate,
    required String body,
    required String signature,
  }) => PresenceOwner(userId: certificate, username: 'an', displayName: 'An');
}

const _channels = [
  SpyJamChannelDto(id: 'c1', serverId: 's1', name: 'sảnh', kind: 'text'),
  SpyJamChannelDto(id: 'c2', serverId: 's1', name: 'Hầm Cú', kind: 'voice'),
  SpyJamChannelDto(id: 'c3', serverId: 's1', name: 'Gác Mái', kind: 'voice'),
];

const _song = 'https://www.youtube.com/watch?v=jfKfPfyJRdk';
const _nextSong = 'https://www.youtube.com/watch?v=5qap5aO4i9A';

FerrumController _person({RealtimePresenceService? presence}) =>
    FerrumController(presence: presence)
      ..locale = 'vi'
      ..activeServerId = 's1'
      ..activeChannelId = 'c1'
      ..spyChannels = _channels;

/// Phòng thật gửi tin dạng chữ, nên ở đây tin cũng đi qua JSON.
class _Room {
  final people = <String, FerrumController>{};
  bool online = true;

  void join(String id, FerrumController person) {
    people[id] = person;
    person
      ..toggleVoiceCall(roomName: 'Hầm Cú', channelId: 'c2')
      ..sendToRoom = (message, {to}) {
        if (!online) return;
        final wire = jsonEncode(message);
        for (final other in [...people.entries]) {
          if (other.key == id || (to != null && other.key != to)) continue;
          other.value.handleRoomMessage(id, jsonDecode(wire));
        }
      }
      ..roomBotConnected();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Room room;
  late FerrumController an;
  late FerrumController binh;

  setUp(() {
    room = _Room();
    room
      ..join('an', an = _person())
      ..join('binh', binh = _person());
  });
  tearDown(() {
    for (final person in room.people.values) {
      if (person.inVoiceCall) person.toggleVoiceCall();
    }
  });

  String lastReply(FerrumController c) => c.spyMessages.last.body;

  void sameSpot() => expect(
    (an.radioBotPosition - binh.radioBotPosition).inMilliseconds.abs(),
    lessThan(100),
  );

  test('cả phòng nghe cùng bài, bắt đầu khi máy gọi bot tải xong', () async {
    await an.sendSpyJamMessage('/p $_song');
    expect(binh.isRoomBotActive, isTrue);
    expect(binh.activeRadioStreamUrl, _song);
    expect(binh.activeRadioBotName, 'Rhythm');
    expect(binh.radioBotPlaying, isFalse);

    // Người nghe tải xong trước thì vẫn chờ.
    binh.radioBotLoaded();
    expect(an.radioBotPlaying, isFalse);
    an.radioBotLoaded();
    expect(an.radioBotPlaying && binh.radioBotPlaying, isTrue);
    sameSpot();
  });

  test('tạm dừng, phát tiếp và dừng có hiệu lực cho cả phòng', () async {
    await an.sendSpyJamMessage('/p $_song');
    an.radioBotLoaded();
    await binh.sendSpyJamMessage('/pause');
    expect(an.radioBotPaused && binh.radioBotPaused, isTrue);
    sameSpot();
    expect(an.radioBotMuted, isFalse);
    await an.sendSpyJamMessage('/resume');
    expect(binh.radioBotPlaying, isTrue);
    sameSpot();
    await binh.sendSpyJamMessage('/stop');
    expect(an.isRadioBotActive || binh.isRadioBotActive, isFalse);
  });

  test('tắt tiếng chỉ áp dụng cho máy mình', () async {
    await an.sendSpyJamMessage('/p $_song');
    binh.setRadioBotMuted(true);
    expect(an.radioBotMuted, isFalse);
    await an.sendSpyJamMessage('/p $_nextSong');
    expect(binh.activeRadioStreamUrl, _nextSong);
    expect(binh.radioBotMuted, isTrue);
  });

  test('vào sau thì nghe đúng đoạn, người gọi rời đi bot vẫn phát', () async {
    await an.sendSpyJamMessage('/p $_song');
    an
      ..radioBotLoaded()
      ..activeRadioStartedAt = DateTime.now().subtract(
        const Duration(seconds: 90),
      );
    final chi = _person();
    room.join('chi', chi);
    expect(chi.activeRadioStreamUrl, _song);
    expect(chi.radioBotPosition.inSeconds, 90);
    an.toggleVoiceCall();
    room.people.remove('an');
    expect(an.isRadioBotActive, isFalse);
    expect(chi.isRoomBotActive && binh.isRoomBotActive, isTrue);
  });

  test('hai người gọi cùng lúc thì mọi máy vẫn dừng ở một bài', () async {
    room.online = false;
    await an.sendSpyJamMessage('/p $_song');
    await binh.sendSpyJamMessage('/p $_nextSong');
    room.online = true;
    an.roomBotConnected();
    binh.roomBotConnected();
    expect(an.activeRadioStreamUrl, binh.activeRadioStreamUrl);
  });

  test('tin hỏng từ người khác bị bỏ qua', () {
    for (final playback in [
      {'id': 'b', 'video': 'https://evil.example/x'},
      {'video': 'jfKfPfyJRdk'},
      'rác',
    ]) {
      binh.handleRoomMessage('an', {
        'type': 'bot',
        'rev': 5,
        'by': 1,
        'playback': playback,
      });
      expect(binh.isRadioBotActive, isFalse);
    }
  });

  test('bot đang ở phòng khác thì chỉ báo, không phát', () async {
    final presence = RealtimePresenceService(signer: _FakeSigner())
      ..useTopicsForTest(
        const RealtimeTopics(
          inbox: 'hop_thu',
          presence: 'chung',
          refreshIn: Duration(hours: 1),
          certificate: 'giay',
          serverKey: 'khoa',
        ),
        'usr_toi',
      );
    var sent = DateTime.now().millisecondsSinceEpoch;
    void peerPlays(String? channel) => presence.handleRawMessage(
      jsonEncode({
        'topic': 'realtime:chung',
        'event': 'broadcast',
        'payload': {
          'event': 'user_presence',
          'payload': {
            'certificate': 'usr_an',
            'signature': '',
            'body': jsonEncode({
              'status': 'online',
              'ts': sent++,
              if (channel != null) ...{
                'room': listeningRoomKey('s1', channel),
                'bot': musicBotKey('s1', SpyMusicBot.baseId),
              },
            }),
          },
        },
      }),
    );
    final me = _person(presence: presence)
      ..toggleVoiceCall(roomName: 'Hầm Cú', channelId: 'c2');

    peerPlays('c3');
    await me.sendSpyJamMessage('/p $_song');
    expect(me.isRadioBotActive, isFalse);
    expect(lastReply(me), contains('đang phát nhạc ở phòng "Gác Mái"'));

    // Bot khác của máy chủ vẫn gọi được.
    expect(await me.saveServerMusicBot('s1', name: 'Lofi', prefix: '!'), null);
    await me.sendSpyJamMessage('!p $_song');
    expect(me.activeRadioBotName, 'Lofi');
    await me.sendSpyJamMessage('!stop');

    // Cùng phòng, hoặc bot đã rảnh, thì gọi được.
    for (final channel in ['c2', null]) {
      peerPlays(channel);
      await me.sendSpyJamMessage('/p $_song');
      expect(me.activeRadioBotName, 'Rhythm');
      await me.sendSpyJamMessage('/stop');
    }
  });

  test('mỗi máy chủ tối đa 10 bot, mỗi bot một ký tự', () async {
    final me = _person()..updateCustomBotConfig(name: 'Rhythm', prefix: '!');
    expect(me.freeBotPrefixes('s1'), isNot(contains('!')));
    for (var i = 1; i < SpyMusicBot.maxPerServer; i++) {
      // Id lấy theo mili giây.
      await Future<void>.delayed(const Duration(milliseconds: 2));
      final prefix = me.freeBotPrefixes('s1').first;
      expect(
        await me.saveServerMusicBot('s1', name: 'Bot $i', prefix: prefix),
        null,
      );
    }
    final bots = me.musicBotsOf('s1');
    expect(bots, hasLength(10));
    expect({for (final bot in bots) bot.prefix}, hasLength(10));
    expect(
      await me.saveServerMusicBot('s1', name: 'Thừa', prefix: '~'),
      contains('đủ 10 bot'),
    );
    expect(
      await me.saveServerMusicBot(
        's1',
        botId: bots.last.id,
        name: 'Trùng',
        prefix: bots[1].prefix,
      ),
      contains('đã có bot khác dùng'),
    );
  });
}
