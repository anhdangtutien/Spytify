import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/platform/unix_login_item.dart';

void main() {
  test('đường dẫn lạ vẫn ra file tự khởi động hợp lệ', () {
    expect(
      autostartEntry('/opt/my "app" 100%/spytify'),
      contains(r'Exec="/opt/my \\"app\\" 100%%/spytify"'),
    );
    expect(launchAgentPlist('/a & b/Spytify'), contains('/a &amp; b/Spytify'));
  });
}
