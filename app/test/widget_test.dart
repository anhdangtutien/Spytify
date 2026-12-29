import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/services/remote/remote_wire.dart';
import 'package:spytify_ferrum/screens/settings_screen.dart';
import 'package:spytify_ferrum/screens/home_screen.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/download_options_modal.dart';
import 'package:spytify_ferrum/widgets/onboarding_modal.dart';
import 'package:spytify_ferrum/widgets/shelf_carousel.dart';
import 'package:spytify_ferrum/widgets/mini_player.dart';
import 'package:spytify_ferrum/widgets/mini_theatre_overlay.dart';
import 'package:spytify_ferrum/widgets/spyjam/voice_video_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam_dialogs.dart';
import 'package:spytify_ferrum/widgets/spyjam/bot_dialog.dart';
import 'package:spytify_ferrum/widgets/spyjam/member_profile_dialog.dart';

void main() {
  testWidgets(
    'Spytify Ferrum shell covers Home, Search, Library/Albums, SpyJam, Settings, EQ, Queue & Recap',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = FerrumController(rustReady: false)..locale = 'vi';
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();

      // The rail is collapsed by default; expanding it lists the library.
      expect(controller.sidebarExpanded, isFalse);
      expect(find.text('Sóng'), findsOneWidget);
      expect(find.text('Tìm kiếm'), findsOneWidget);
      expect(find.text('Kho nhạc'), findsOneWidget);
      expect(find.text('Spy Jam'), findsOneWidget);
      controller.toggleSidebar();
      await tester.pumpAndSettle();
      expect(find.text('Album của bạn'), findsOneWidget);
      expect(find.text('Nhạc trên máy'), findsOneWidget);
      expect(find.text('Nghe gần đây'), findsOneWidget);
      expect(find.text('Spytify Artist'), findsOneWidget);
      expect(find.text('YouTube'), findsNothing);
      expect(find.text('SoundCloud'), findsNothing);
      expect(find.text('Audius'), findsNothing);
      expect(find.text('Yêu thích'), findsOneWidget);
      controller.toggleSidebar();
      await tester.pumpAndSettle();
      expect(find.text('Remote'), findsOneWidget);
      expect(find.byTooltip('Menu Spytify'), findsOneWidget);

      // Idle footer instead of a permanently expanded player bar.
      expect(find.text('Chưa phát bài hát'), findsOneWidget);
      expect(find.text('Mở thanh phát nhạc'), findsOneWidget);

      // Open & verify idle Home first (empty history hides personalized recommendations).
      expect(find.text('Tần số\ncủa bạn'), findsOneWidget);
      expect(
        find.text('Nghe bài đầu tiên, Spytify sẽ dò ra gu của bạn.'),
        findsOneWidget,
      );
      expect(find.text('Nghệ sĩ nghe nhiều'), findsNothing);
      expect(find.text('Mix nhiều nghệ sĩ'), findsNothing);
      expect(find.text('Hồ sơ nhạc hôm nay'), findsNothing);
      expect(find.text('Đang thịnh hành'), findsOneWidget);
      expect(
        find.text('Đăng nhập để thấy bạn bè đang nghe bài gì.'),
        findsOneWidget,
      );

      // Seed 12 artists into listening history -> Hero, Top Artists (<= 10), Top Mix (<= 10), Daily Mix appear.
      controller.history = [
        for (var i = 1; i <= 12; i++)
          TrackItem(
            id: 'hist_$i',
            title: 'Song $i',
            artist: 'Artist ${i.toString().padLeft(2, '0')}',
            album: 'Album $i',
            durationSecs: BigInt.from(180 + i),
            pathOrUrl: 'hist_$i',
            source: TrackSource.audius,
          ),
      ];
      await controller.loadSmartDj(controller.selectedMood);
      await tester.pumpAndSettle();

      final homeScroll = find
          .descendant(
            of: find.byType(HomeScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      expect(find.text('Hồ sơ nhạc hôm nay'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Mix nhiều nghệ sĩ'),
        300.0,
        scrollable: homeScroll,
      );
      await tester.pumpAndSettle();
      expect(find.text('Nghệ sĩ nghe nhiều'), findsOneWidget);
      expect(find.text('Artist 11'), findsNothing);
      expect(find.text('Artist 12'), findsNothing);

      await tester.ensureVisible(find.text('1 lượt nghe').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 lượt nghe').first);
      await tester.pumpAndSettle();
      expect(find.text('Album Mix'), findsOneWidget);
      expect(find.text('Lưu thành album'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng').last);
      await tester.pumpAndSettle();

      final artistShelf = find.ancestor(
        of: find.text('1 lượt nghe').first,
        matching: find.byType(SpyShelf),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(artistShelf));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(artistShelf));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.chevron_right_rounded), findsWidgets);
      final nextArtists = find.descendant(
        of: artistShelf,
        matching: find.byIcon(Icons.chevron_right_rounded),
      );
      final shelfScrollable = find
          .descendant(of: artistShelf, matching: find.byType(Scrollable))
          .first;
      final before = tester
          .state<ScrollableState>(shelfScrollable)
          .position
          .pixels;
      await tester.tap(nextArtists);
      await tester.pumpAndSettle();
      final after = tester
          .state<ScrollableState>(shelfScrollable)
          .position
          .pixels;
      expect(after, greaterThan(before));

      await tester.scrollUntilVisible(
        find.text('Đang thịnh hành'),
        -300.0,
        scrollable: homeScroll,
      );
      expect(find.text('Đang thịnh hành'), findsOneWidget);

      // Remote modal from the top bar.
      await tester.tap(find.text('Remote'));
      await tester.pumpAndSettle();
      expect(find.text('Chế độ Remote'), findsOneWidget);
      expect(find.text('Bật Remote'), findsOneWidget);
      // Bật Remote mở một cổng mạng thật nên phải chạy ngoài đồng hồ giả.
      Future<void> tapAndWait(String label, bool Function() done) =>
          tester.runAsync(() async {
            await tester.tap(find.text(label));
            for (var i = 0; i < 100 && !done(); i++) {
              await Future<void>.delayed(const Duration(milliseconds: 20));
            }
            // Cho cổng mạng đóng hẳn rồi hộp thoại mới tự tắt.
            await Future<void>.delayed(const Duration(milliseconds: 200));
          });
      final host = controller.remoteHost;
      await tapAndWait('Bật Remote', () => host.pairingCode != null);
      await tester.pumpAndSettle();
      expect(controller.remoteRunning, isTrue);
      expect(find.text(formatRemoteCode(host.pairingCode!)), findsOneWidget);
      await tapAndWait('Tắt Remote', () => !host.running);
      await tester.pumpAndSettle();
      expect(controller.remoteRunning, isFalse);
      expect(find.text('Chế độ Remote'), findsNothing);

      // Sidebar expand / collapse.
      await tester.tap(find.byTooltip('Mở rộng menu'));
      await tester.pumpAndSettle();
      expect(controller.sidebarExpanded, isTrue);
      await tester.tap(find.byTooltip('Thu gọn menu'));
      await tester.pumpAndSettle();
      expect(controller.sidebarExpanded, isFalse);

      // Open the player bar from the idle footer, change crossfade, mini mode.
      await tester.tap(find.text('Mở thanh phát nhạc'));
      await tester.pumpAndSettle();
      expect(controller.crossfadeSecs, 12);
      await tester.tap(
        find.byTooltip('Cài đặt âm thanh (EQ, Crossfade, Sóng nhạc, Hẹn giờ)'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chỉnh âm và hẹn giờ'), findsOneWidget);
      await tester.tap(find.text('3s'));
      await tester.pumpAndSettle();
      expect(controller.crossfadeSecs, 3);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();
      // Pin icon toggles floating Mini Player; Theater icon removed.
      expect(find.byTooltip('Thu gọn Mini Player'), findsNothing);
      expect(find.byTooltip('Chế độ Rạp hát (Theater)'), findsNothing);
      await tester.tap(find.byTooltip('Thêm'));
      await tester.pumpAndSettle();
      expect(find.text('Ghim Mini Player nổi'), findsOneWidget);
      await tester.tap(find.text('Thu nhỏ thanh phát nhạc'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa phát bài hát'), findsOneWidget);

      // The collapsed rail keeps every library page behind one menu.
      await tester.tap(find.text('Kho nhạc'));
      await tester.pumpAndSettle();
      expect(find.text('Nghe gần đây'), findsOneWidget);
      expect(find.text('Spytify Artist'), findsOneWidget);
      await tester.tap(find.text('Yêu thích'));
      await tester.pumpAndSettle();
      expect(find.text('Bài hát yêu thích'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Mở rộng menu'));
      await tester.pumpAndSettle();

      // Navigate to Spytify Artist catalog embedded inside Library.
      await tester.tap(find.text('Spytify Artist').first);
      await tester.pumpAndSettle();
      expect(controller.libraryTab, 7);
      expect(find.textContaining('Chưa có nghệ sĩ nào'), findsOneWidget);
      await tester.tap(find.text('Đăng ký Artist'));
      await tester.pumpAndSettle();
      expect(find.text('Tên nghệ sĩ'), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(find.text('Tên nghệ sĩ'), findsNothing);

      // Nghe gần đây hiện ngay danh sách, bên trên là nút lọc theo nguồn.
      await tester.tap(find.text('Nghe gần đây').first);
      await tester.pumpAndSettle();
      expect(controller.libraryTab, 1);
      Finder recentCard(String label) => find.descendant(
        of: find.byKey(const ValueKey('library-recent-filters')),
        matching: find.text(label),
      );
      expect(recentCard('Tất cả'), findsOneWidget);
      expect(recentCard('YouTube'), findsOneWidget);
      expect(recentCard('SoundCloud'), findsOneWidget);
      expect(recentCard('Audius'), findsOneWidget);
      await tester.tap(recentCard('YouTube'));
      await tester.pumpAndSettle();
      expect(controller.selectedRecentBucket, 'youtube');
      expect(find.text('Quay lại Nghe gần đây'), findsNothing);
      expect(
        find.text('Chưa có bài nghe gần đây nào từ YouTube.'),
        findsOneWidget,
      );
      await tester.tap(recentCard('Tất cả'));
      await tester.pumpAndSettle();
      expect(controller.selectedRecentBucket, isNull);
      expect(find.text('Thịnh hành YouTube'), findsNothing);
      await tester.tap(find.text('Yêu thích'));
      await tester.pumpAndSettle();
      expect(controller.libraryTab, 0);
      expect(find.textContaining('Chưa có bài yêu thích'), findsOneWidget);

      // Search from the top bar search pill.
      await tester.tap(find.text('Tìm kiếm'));
      await tester.pumpAndSettle();
      expect(find.text('Hôm nay dò kênh nào'), findsOneWidget);
      expect(find.text('Tất cả'), findsOneWidget);
      expect(find.text('Trên máy'), findsOneWidget);
      await tester.tap(find.text('Trên máy'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chưa có bài hát trên máy'), findsOneWidget);
      await tester.tap(find.text('Tất cả'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Nightcall');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Nightcall (Official Audio)'), findsOneWidget);
      expect(find.text('Các bài khác'), findsOneWidget);
      expect(find.text('Nightcall (320K Lossless Mix)'), findsOneWidget);

      // Tap track to play so Queue gets populated and the PlayerBar appears.
      await tester.tap(find.text('Phát'));
      await tester.pumpAndSettle();
      expect(controller.snapshot.hasTrack, isTrue);

      await tester.tap(find.byTooltip('Hàng chờ'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Lưu album'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Karaoke & Lời bài hát đồng bộ'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Đóng karaoke'), findsOneWidget);
      expect(find.text('Tách giọng ca sĩ'), findsOneWidget);
      expect(controller.karaokeOpen, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.karaokeOpen, isFalse);

      await tester.tap(find.byTooltip('Chế độ rạp hát'));
      await tester.pumpAndSettle();
      expect(find.text('Mini Theatre'), findsNothing);
      expect(find.text('Nhỏ'), findsNothing);
      expect(find.text('Lớn'), findsNothing);
      expect(controller.miniTheatreSize, MiniTheatreSize.small);
      await tester.tap(find.byTooltip('Tùy chọn cửa sổ video'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cửa sổ lớn hơn'));
      await tester.pumpAndSettle();
      expect(controller.miniTheatreSize, MiniTheatreSize.medium);
      await tester.tap(find.byTooltip('Phóng to toàn cửa sổ'));
      await tester.pumpAndSettle();
      expect(controller.miniTheatreSize, MiniTheatreSize.fullscreen);
      // Danh sách ẩn sẵn, bấm nút mới hiện.
      final theatreQueueTitle = find.descendant(
        of: find.byType(MiniTheatreOverlay),
        matching: find.text('Hàng chờ'),
      );
      expect(theatreQueueTitle, findsNothing);
      await tester.tap(find.text('Danh sách'));
      await tester.pumpAndSettle();
      expect(theatreQueueTitle, findsOneWidget);
      await tester.tap(find.text('Thu nhỏ'));
      await tester.pumpAndSettle();
      expect(controller.miniTheatreSize, MiniTheatreSize.small);
      await tester.tap(find.byTooltip('Đóng').last);
      await tester.pumpAndSettle();
      expect(controller.miniTheatreOpen, isFalse);

      await tester.tap(
        find.byTooltip('Cài đặt âm thanh (EQ, Crossfade, Sóng nhạc, Hẹn giờ)'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chỉnh âm và hẹn giờ'), findsOneWidget);
      await tester.tap(find.text('Vocal Cut (Karaoke)'));
      await tester.pumpAndSettle();
      expect(controller.snapshot.vocalCut, isTrue);
      await tester.ensureVisible(find.text('Nightcore'));
      await tester.tap(find.text('Nightcore'));
      await tester.pumpAndSettle();
      expect(controller.snapshot.speed, 1.2);
      expect(find.text('1.20x · Nightcore'), findsOneWidget);
      final preamp = find.descendant(
        of: find.ancestor(
          of: find.text('Preamp'),
          matching: find.byType(Column),
        ),
        matching: find.byType(Slider),
      );
      await tester.ensureVisible(preamp.first);
      await tester.drag(preamp.first, const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(controller.snapshot.preampDb, isNot(0));
      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      expect(controller.snapshot.spatial3D, isTrue);
      await tester.ensureVisible(find.text('Đặt Flat'));
      await tester.tap(find.text('Đặt Flat'));
      await tester.pumpAndSettle();
      expect(controller.snapshot.preampDb, 0);
      expect(controller.snapshot.spatial3D, isFalse);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();

      // Albums page (Album của bạn) with reference empty state and create flow.
      await tester.tap(find.text('Album của bạn'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Bạn chưa có album nào'), findsOneWidget);
      await tester.tap(find.text('Tạo album mới'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(TextField),
            )
            .first,
        'Midnight Drive',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tạo album'));
      await tester.pumpAndSettle();
      expect(find.text('Midnight Drive'), findsWidgets);

      // Spy Jam defaults to Friends view when no servers exist, then creates a server.
      await tester.tap(find.text('Spy Jam'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Chưa có bạn bè nào trực tuyến'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('spyjam-create-server')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('server-name')),
          matching: find.byType(TextField),
        ),
        'Cyber Lounge',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tạo máy chủ').last);
      await tester.pumpAndSettle();
      expect(
        controller.spyServers.any((s) => s.name == 'Cyber Lounge'),
        isTrue,
      );
      expect(find.text('trò-chuyện-chung'), findsWidgets);
      expect(find.text('Đang online'), findsOneWidget);
      expect(find.text('Rhythm'), findsOneWidget);

      await tester.tap(find.byTooltip('Cài đặt máy chủ & Quản lý thành viên'));
      await tester.pumpAndSettle();
      expect(find.text('Lưu thay đổi'), findsOneWidget);
      expect(find.text('Hiện trong Cộng đồng'), findsOneWidget);
      expect(find.text('Sao chép'), findsOneWidget);
      expect(find.text('DJ CyberHawk'), findsNothing);
      expect(find.text('Yêu Âm Nhạc'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Thêm kênh chat mới'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(TextField),
            )
            .first,
        'nhạc-đêm',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tạo kênh'));
      await tester.pumpAndSettle();
      expect(find.text('nhạc-đêm'), findsWidgets);

      await tester.tap(find.byTooltip('Đính kèm & Chia sẻ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chia sẻ Album'));
      await tester.pumpAndSettle();
      expect(find.text('Chia sẻ album'), findsOneWidget);
      await tester.tap(find.text('Midnight Drive'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Midnight Drive (0 bài)'), findsOneWidget);

      await tester.tap(find.text('Phòng nghe chung'));
      await tester.pumpAndSettle();
      expect(controller.inVoiceCall, isTrue);
      expect(controller.inListeningRoom, isTrue);
      expect(find.byTooltip('Rời phòng'), findsOneWidget);
      expect(find.textContaining('Phòng thoại chung của'), findsOneWidget);
      await tester.tap(find.byTooltip('Thu nhỏ về kênh chat'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Đang ở phòng thoại:'), findsNothing);
      expect(find.text('Đã nối thoại'), findsOneWidget);
      await tester.tap(find.text('Đã nối thoại'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Rời phòng'), findsOneWidget);
      await tester.tap(find.byTooltip('Thu nhỏ về kênh chat'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('spyjam-toggle-friends')));
      await tester.pumpAndSettle();
      expect(find.text('Bạn bè đang nghe'), findsOneWidget);
      expect(find.textContaining('Chưa có ai mở nhạc'), findsOneWidget);
      expect(
        find.textContaining('Chưa có bạn bè nào trực tuyến'),
        findsOneWidget,
      );

      // Cài đặt: mọi nhóm trên một trang cuộn, ô tìm lọc danh sách nhóm.
      controller.setSection(NavSection.settings);
      await tester.pumpAndSettle();
      final settingsPage = find.byKey(const ValueKey('settings-list'));
      Finder inPage(String text) =>
          find.descendant(of: settingsPage, matching: find.text(text));
      Future<void> tapInPage(String text) async {
        await tester.ensureVisible(inPage(text));
        await tester.pumpAndSettle();
        await tester.tap(inPage(text));
        await tester.pumpAndSettle();
      }

      Future<void> openCategory(String label) async {
        await tester.tap(
          find
              .descendant(
                of: find.byType(SettingsScreen),
                matching: find.text(label),
              )
              .first,
        );
        await tester.pumpAndSettle();
      }

      await tester.enterText(
        find.widgetWithText(TextField, 'Tìm cài đặt'),
        'crossfade',
      );
      await tester.pumpAndSettle();
      // Một ở danh sách nhóm, một là tiêu đề trên trang.
      expect(find.text('Âm thanh'), findsNWidgets(2));
      expect(find.text('Hệ thống'), findsOneWidget);
      await openCategory('Âm thanh');
      await tapInPage('5s');
      expect(controller.crossfadeSecs, 5);
      await tester.enterText(find.widgetWithText(TextField, 'Tìm cài đặt'), '');
      await tester.pumpAndSettle();

      await openCategory('Tải xuống và sao lưu');
      expect(inPage('Đồng bộ đám mây'), findsOneWidget);
      await tapInPage('Khôi phục');
      expect(find.text('Đường dẫn file'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng').last);
      await tester.pumpAndSettle();

      await openCategory('Trợ giúp');
      expect(inPage('spytifycorp@gmail.com'), findsOneWidget);
      await tapInPage('Gửi yêu cầu');
      expect(find.text('Gửi yêu cầu hỗ trợ'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng').last);
      await tester.pumpAndSettle();

      await openCategory('Hệ thống');
      expect(inPage('Khởi động cùng máy'), findsOneWidget);
      expect(inPage('Hiện bài đang nghe trên Discord'), findsOneWidget);
      await tapInPage('Sửa và cài lại');
      expect(find.textContaining('bản mới nhất'), findsWidgets);

      await openCategory('Lịch sử nghe');
      expect(inPage('Lượt nghe'), findsOneWidget);
      await tapInPage('Xem Spytify Recap');
      expect(find.text('CHƯA CÓ GÌ ĐỂ TỔNG KẾT'), findsOneWidget);
      await tester.tap(find.text('Đóng').last);
      await tester.pumpAndSettle();

      await openCategory('Tài khoản và bảo mật');
      await tapInPage('Đăng nhập / Đăng ký');
      expect(find.text('Đăng nhập Spytify'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();
      await tapInPage('Bật xác thực hai lớp');
      expect(controller.totpSecret, isNotNull);

      await openCategory('Giao diện');
      await tapInPage('Thấp');
      expect(controller.profile.mode, 'low');
      await tapInPage('Cao');
      await tapInPage('English');
      expect(controller.locale, 'en');
      expect(find.text('Appearance'), findsWidgets);

      await tapInPage('White');
      expect(controller.themeMode, SpyThemeMode.light);
      expect(controller.palette.canvas, const Color(0xFFFFFFFF));
      await tapInPage('Black');
      expect(controller.themeMode, SpyThemeMode.dark);
      expect(controller.palette.canvas, const Color(0xFF000000));

      await tester.ensureVisible(inPage('Christmas'));
      await tester.pumpAndSettle();
      await tester.tap(inPage('Christmas'));
      await tester.pump();
      expect(controller.themeMode, SpyThemeMode.christmas);
      expect(controller.palette.isChristmas, isTrue);
      expect(inPage('Snow effect'), findsOneWidget);

      controller.setThemeMode(SpyThemeMode.christmasLight);
      await tester.pump();
      expect(controller.themeMode, SpyThemeMode.christmasLight);
      expect(find.text('Melting snow'), findsOneWidget);

      controller.setThemeMode(SpyThemeMode.light);
      controller.setSection(NavSection.search);
      await tester.pumpAndSettle();
      expect(controller.palette.isLight, isTrue);
      expect(find.text('On device'), findsOneWidget);

      controller.setThemeMode(SpyThemeMode.dark);
      await tester.pump();
      controller.toggleFloatingMiniPlayer().ignore();
      await tester.pumpAndSettle();
      expect(find.byType(SpyMiniPlayer), findsOneWidget);
      controller.toggleFloatingMiniPlayer().ignore();
      await tester.pumpAndSettle();
      expect(find.byType(SpyMiniPlayer), findsNothing);
    },
  );

  testWidgets(
    'Extra modals: Download Options, Guide, Bot Customizer, Invite Chat/Voice, Forgot Password',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = FerrumController(rustReady: false)..locale = 'vi';
      late BuildContext rootCtx;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSpytifyThemeData(controller.palette),
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                rootCtx = ctx;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final track = TrackItem(
        id: 't1',
        title: 'Midnight Echo',
        artist: 'Spytify Artist',
        album: 'Ferrum',
        durationSecs: BigInt.from(210),
        pathOrUrl: 't1',
        source: TrackSource.catalog,
      );

      // 1. Download Options modal (audio + MP4 video options)
      showDownloadOptionsModal(rootCtx, controller, track);
      await tester.pumpAndSettle();
      expect(find.text('Tải xuống ngay'), findsOneWidget);
      expect(find.text('Chỉ tải nhạc'), findsOneWidget);
      expect(find.text('Tải kèm video'), findsOneWidget);
      await tester.tap(find.text('Tải kèm video'));
      await tester.pump();
      expect(find.text('1080p'), findsOneWidget);
      expect(find.text('720p'), findsOneWidget);
      expect(find.text('480p'), findsOneWidget);
      await tester.tap(find.text('720p'));
      await tester.pump();
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(find.text('Tải xuống ngay'), findsNothing);

      // 2. Màn chọn chặng của hướng dẫn, các bước có guide_test.dart lo
      showOnboardingModal(rootCtx, controller);
      await tester.pumpAndSettle();
      expect(find.text('Làm quen với Spytify'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng'));
      await tester.pumpAndSettle();

      // 3. Bot Customizer dialog
      showBotCustomizerDialog(
        rootCtx,
        controller,
        serverId: controller.activeServerId ?? '',
        bot: controller.musicBotsOf(controller.activeServerId).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Bot nhạc'), findsOneWidget);
      await tester.tap(find.text('Lưu bot'));
      await tester.pumpAndSettle();
      expect(find.text('Bot nhạc'), findsNothing);

      // 4. SpyJam Invite Chat & Voice dialogs
      showSpyJamInviteDialog(
        rootCtx,
        controller,
        controller.palette,
        isVoice: false,
        channelName: 'chung',
      );
      await tester.pumpAndSettle();
      expect(find.text('Mời vào kênh'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      showSpyJamInviteDialog(
        rootCtx,
        controller,
        controller.palette,
        isVoice: true,
        channelName: 'Phòng Chill',
      );
      await tester.pumpAndSettle();
      expect(find.text('Mời vào phòng nghe'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // 5. Forgot Password flow inside Auth modal
      showAuthModal(rootCtx, controller);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quên mật khẩu?'));
      await tester.pumpAndSettle();
      expect(find.text('Khôi phục mật khẩu'), findsOneWidget);
      await tester.tap(find.text('Gửi mã OTP khôi phục'));
      await tester.pump();
      expect(
        find.text('Vui lòng nhập email hoặc username cần khôi phục.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Quay lại đăng nhập'));
      await tester.pumpAndSettle();
      expect(find.text('Khôi phục mật khẩu'), findsNothing);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // 6. Voice & Video Settings modal
      showVoiceVideoSettingsDialog(rootCtx, controller);
      await tester.pumpAndSettle();
      expect(find.text('Thoại và video'), findsOneWidget);
      expect(find.text('Lọc tiếng ồn'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng').last);
      await tester.pumpAndSettle();
      expect(find.text('Thoại và video'), findsNothing);

      // 7. Member Profile popover
      showMemberProfileDialog(
        rootCtx,
        controller,
        name: 'N Ddawng!',
        handle: 'nguyenhuynhdang000',
      );
      await tester.pumpAndSettle();
      expect(find.text('Thành viên'), findsOneWidget);
      expect(find.text('Nhắn tin'), findsOneWidget);
      await tester.tap(find.text('Nhắn tin'));
      await tester.pumpAndSettle();
      expect(find.text('Thành viên'), findsNothing);
    },
  );

  testWidgets(
    'Mobile responsive shell (390x844) switches tabs and renders cleanly in Dark & Light mode',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = FerrumController(rustReady: false)..locale = 'vi';
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('Sóng'), findsOneWidget);
      expect(find.text('Tìm kiếm'), findsOneWidget);
      expect(find.text('Kho nhạc'), findsOneWidget);
      expect(find.text('Spy Jam'), findsOneWidget);
      expect(find.byTooltip('Hồ sơ và cài đặt'), findsOneWidget);

      await tester.tap(find.text('Tìm kiếm'));
      await tester.pumpAndSettle();
      expect(controller.section, NavSection.search);

      await tester.tap(find.text('Kho nhạc'));
      await tester.pumpAndSettle();
      expect(controller.section, NavSection.library);

      await tester.tap(find.byTooltip('Hồ sơ và cài đặt'));
      await tester.pumpAndSettle();
      expect(controller.section, NavSection.settings);
      await tester.tap(find.text('Âm thanh'));
      await tester.pumpAndSettle();
      expect(find.text('Chuyển bài mượt'), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      expect(find.text('Trợ giúp'), findsOneWidget);

      controller.setThemeMode(SpyThemeMode.light);
      await tester.pumpAndSettle();
      expect(controller.palette.isLight, isTrue);
    },
  );
}
