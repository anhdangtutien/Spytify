import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('chỉ nhận link của Spytify', () {
    expect(isSpytifyLink('spytify://station/join/srv_1'), isTrue);
    expect(isSpytifyLink('https://www.spytify.stream/?join=srv_1'), isTrue);
    expect(isSpytifyLink('https://spytify.stream/join/srv_1'), isTrue);
    expect(isSpytifyLink('http://www.spytify.stream/?join=srv_1'), isFalse);
    expect(isSpytifyLink('https://spytify.stream.evil.com/?join=a'), isFalse);
    expect(isSpytifyLink('--flag'), isFalse);
  });

  test('link app tạo ra thì app mở lại được', () async {
    final c = FerrumController(rustReady: false)..locale = 'vi';
    addTearDown(c.dispose);
    final link = c.buildRealInviteLink(serverId: 'srv_ban_be', isVoice: false);
    expect(isSpytifyLink(link), isTrue);
    expect(await c.joinByInviteLink(link), isNull);
    expect(c.activeServerId, isNotNull);
  });
}
