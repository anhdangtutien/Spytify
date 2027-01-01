import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/voice_room.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FerrumController build() {
    final c = FerrumController(rustReady: false)
      ..locale = 'vi'
      ..activeServerId = 'srv_a'
      ..activeChannelId = 'chat_1'
      ..spyChannels = const [
        SpyJamChannelDto(
          id: 'chat_1',
          serverId: 'srv_a',
          name: 'chung',
          kind: 'text',
        ),
        SpyJamChannelDto(
          id: 'voice_1',
          serverId: 'srv_a',
          name: 'Phòng Chill',
          kind: 'voice',
        ),
      ];
    addTearDown(c.dispose);
    return c;
  }

  test('phòng thoại đi theo kênh thoại, không theo kênh chat đang xem', () {
    final c = build()..toggleVoiceCall(roomName: 'Phòng Chill');
    expect(c.voiceChannelId, 'voice_1');
    c.toggleVoiceCall();
    expect(c.voiceChannelId, isNull);
  });

  test('rời phòng thì tắt camera, màn hình và quên người trong phòng', () {
    final c = build()
      ..toggleVoiceCall(roomName: 'Phòng Chill')
      ..toggleCamera()
      ..toggleVoiceDeafened()
      ..setScreenSharing(true);
    c.voiceRoom.value = VoiceRoomState.fromJson({
      'connected': true,
      'videos': 2,
      'people': [
        {'id': 'u1', 'name': 'Minh Anh', 'mic': true, 'speaking': true},
      ],
    });
    expect(c.voiceRoom.value.people.single.speaking, isTrue);
    c.toggleVoiceCall();
    expect(c.cameraEnabled || c.screenSharing || c.voiceDeafened, isFalse);
    expect(c.voiceRoom.value.connected, isFalse);
    expect(c.voiceRoom.value.people, isEmpty);
  });

  test('đã tắt mic thì rời và đổi phòng vẫn tắt', () {
    final c = build()
      ..toggleVoiceCall(roomName: 'Phòng Chill')
      ..toggleMicMute()
      ..joinVoiceRoom('Phòng khác');
    expect(c.voiceRoomName, 'Phòng khác');
    expect(c.micMuted, isTrue);
    c.toggleVoiceCall();
    expect(c.micMuted, isTrue);
    expect(c.micHint, contains('sẽ tắt'));
  });

  test('mic hỏng thì phòng sau thử mở lại', () {
    final c = build()
      ..toggleVoiceCall(roomName: 'Phòng Chill')
      ..voiceDeviceFailed('mic', 'NotAllowedError');
    expect(c.micMuted, isTrue);
    c.toggleVoiceCall();
    expect(c.micMuted, isFalse);
  });

  test('ẩn xuống khay khi đang trong phòng thì tắt mic', () {
    final c = build()..onHiddenToTray();
    expect(c.micMuted, isFalse);
    expect(c.micHint, contains('sẽ bật'));
    c.toggleVoiceCall(roomName: 'Phòng Chill');
    expect(c.micHint, isNull);
    c.onHiddenToTray();
    expect(c.micMuted, isTrue);
    expect(c.micHint, contains('ẩn xuống khay'));
    c.toggleMicMute();
    expect(c.micMuted, isFalse);
    expect(c.micHint, isNull);
  });

  test('camera hỏng thì nút camera trở về tắt và có lời báo', () {
    final c = build()
      ..toggleVoiceCall(roomName: 'Phòng Chill')
      ..toggleCamera()
      ..voiceDeviceFailed('camera', 'NotAllowedError');
    expect(c.cameraEnabled, isFalse);
    expect(c.statusNotice, contains('camera'));
  });
}
